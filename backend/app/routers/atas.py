import io
from datetime import datetime, timezone
from uuid import UUID

import httpx
from fastapi import APIRouter, BackgroundTasks, Depends, File, HTTPException, Response, UploadFile, status
from fpdf import FPDF
from PIL import Image
from sqlalchemy.orm import Session

from app.api_deps import (
    get_current_user,
    get_current_user_from_header_or_query,
    require_mestre_ou_admin,
)
from app.core.ai_ata import processar_audio
from app.core.storage import upload_audio
from app.db.models import AtaReuniao, Evento, Usuario
from app.db.session import SessionLocal, get_db
from app.schemas import AtaReuniaoOut, AtaReuniaoUpdate

router = APIRouter()


def _pode_gerenciar_ata(current_user: Usuario, evento: Evento) -> bool:
    """Mesma regra da chamada de frequência: admin, Venerável Mestre ou
    quem organizou a reunião pode gerenciar a ata do evento."""
    return (
        current_user.perfil_acesso in ("admin", "veneravel_mestre")
        or current_user.id == evento.organizador_id
    )


def _bloquear_se_finalizada(evento: Evento) -> None:
    """Uma vez que a reunião é finalizada, o registro da ata fica travado —
    nada mais pode ser alterado (só visualização/exportação do PDF)."""
    if evento.status_reuniao == "finalizada":
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Esta reunião já foi finalizada; a ata não pode mais ser alterada",
        )


def _resolve_loja(current_user: Usuario, loja_id: UUID | None) -> UUID | None:
    if loja_id is not None and current_user.perfil_acesso == "admin":
        return loja_id
    return current_user.loja_id


def _enriquecer(ata: AtaReuniao) -> AtaReuniao:
    """Anexa título/data do evento (atributos dinâmicos, fora do modelo)
    para a resposta, evitando uma consulta extra no cliente."""
    if ata.evento is not None:
        ata.evento_titulo = ata.evento.titulo
        ata.evento_data = ata.evento.data
    return ata


async def _processar_ata_bg(ata_id: UUID) -> None:
    """Executa em segundo plano: chama o AI worker (transcrição + geração)
    e grava o resultado na ata. Abre sessão própria porque a sessão da
    requisição já foi fechada quando a tarefa roda."""
    db = SessionLocal()
    try:
        ata = db.get(AtaReuniao, ata_id)
        if ata is None or not ata.audio_url:
            return
        try:
            artefatos = await processar_audio(ata.audio_url)
            for campo, valor in artefatos.items():
                setattr(ata, campo, valor)
            ata.status = "concluido"
            ata.erro_msg = None
        except HTTPException as e:
            ata.status = "erro"
            ata.erro_msg = str(e.detail)
        except Exception as e:  # noqa: BLE001 - qualquer falha vira status de erro
            ata.status = "erro"
            ata.erro_msg = str(e)
        ata.atualizado_em = datetime.utcnow()
        db.commit()
    finally:
        db.close()


@router.get("/events/{event_id}/ata", response_model=AtaReuniaoOut)
def get_ata(
    event_id: UUID,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    """Retorna a ata (e o status de processamento) de um evento. O cliente
    usa este endpoint tanto para exibir quanto para acompanhar o
    processamento em andamento (polling)."""
    evento = db.get(Evento, event_id)
    if evento is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Evento não encontrado")
    if not _pode_gerenciar_ata(current_user, evento):
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Sem permissão para ver esta ata")

    ata = db.query(AtaReuniao).filter(AtaReuniao.evento_id == event_id).first()
    if ata is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Ata não encontrada")
    return _enriquecer(ata)


@router.post("/events/{event_id}/ata/audio", response_model=AtaReuniaoOut, status_code=status.HTTP_201_CREATED)
async def enviar_audio(
    event_id: UUID,
    background: BackgroundTasks,
    file: UploadFile = File(...),
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    """Recebe o áudio da reunião (gravado no app ou enviado), guarda no
    Storage e dispara a transcrição + geração dos artefatos em segundo
    plano. A ata começa com status 'processando'."""
    evento = db.get(Evento, event_id)
    if evento is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Evento não encontrado")
    if not _pode_gerenciar_ata(current_user, evento):
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Sem permissão para gerar a ata")
    if evento.status_reuniao in ("cancelada", "finalizada"):
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"Não é possível gravar: esta reunião está {evento.status_reuniao}",
        )

    content = await file.read()
    audio_url = await upload_audio(content, file.content_type or "", folder="atas")

    ata = db.query(AtaReuniao).filter(AtaReuniao.evento_id == event_id).first()
    if ata is None:
        ata = AtaReuniao(
            evento_id=event_id,
            loja_id=evento.loja_id,
            criado_por_id=current_user.id,
        )
        db.add(ata)

    # Reenviar áudio reinicia o processamento e descarta artefatos antigos.
    # `iniciado_por_id` registra quem de fato gravou desta vez — pode não
    # ser o organizador (ex.: Venerável Mestre/admin gravando por ele).
    ata.iniciado_por_id = current_user.id
    ata.audio_url = audio_url
    ata.status = "processando"
    ata.erro_msg = None
    ata.transcricao = None
    ata.ata = None
    ata.resumo_executivo = None
    ata.decisoes = None
    ata.pendencias = None
    ata.tarefas = None
    ata.proximos_eventos = None
    ata.aprovada = False
    ata.aprovada_por_id = None
    ata.aprovada_em = None
    ata.atualizado_em = datetime.utcnow()
    db.commit()
    db.refresh(ata)

    background.add_task(_processar_ata_bg, ata.id)
    return _enriquecer(ata)


@router.post("/atas/{ata_id}/reprocess", response_model=AtaReuniaoOut)
def reprocessar(
    ata_id: UUID,
    background: BackgroundTasks,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    """Tenta gerar os artefatos de novo (ex.: quando o worker estava fora
    do ar na primeira tentativa). Usa o áudio já enviado."""
    ata = db.get(AtaReuniao, ata_id)
    if ata is None or ata.evento is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Ata não encontrada")
    if not _pode_gerenciar_ata(current_user, ata.evento):
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Sem permissão")
    _bloquear_se_finalizada(ata.evento)
    if not ata.audio_url:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Esta ata não tem áudio")

    ata.status = "processando"
    ata.erro_msg = None
    ata.atualizado_em = datetime.utcnow()
    db.commit()
    db.refresh(ata)

    background.add_task(_processar_ata_bg, ata.id)
    return _enriquecer(ata)


@router.patch("/atas/{ata_id}", response_model=AtaReuniaoOut)
def editar_ata(
    ata_id: UUID,
    payload: AtaReuniaoUpdate,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    """Edição manual dos artefatos gerados pela IA (revisão humana)."""
    ata = db.get(AtaReuniao, ata_id)
    if ata is None or ata.evento is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Ata não encontrada")
    if not _pode_gerenciar_ata(current_user, ata.evento):
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Sem permissão")
    _bloquear_se_finalizada(ata.evento)

    dados = payload.model_dump(exclude_unset=True)
    for campo, valor in dados.items():
        setattr(ata, campo, valor)
    ata.atualizado_em = datetime.utcnow()
    db.commit()
    db.refresh(ata)
    return _enriquecer(ata)


@router.post("/atas/{ata_id}/approve", response_model=AtaReuniaoOut)
def aprovar_ata(
    ata_id: UUID,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    ata = db.get(AtaReuniao, ata_id)
    if ata is None or ata.evento is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Ata não encontrada")
    if not _pode_gerenciar_ata(current_user, ata.evento):
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Sem permissão")
    _bloquear_se_finalizada(ata.evento)
    if ata.status != "concluido":
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Só é possível aprovar uma ata já processada",
        )

    ata.aprovada = True
    ata.aprovada_por_id = current_user.id
    ata.aprovada_em = datetime.now(timezone.utc)
    ata.atualizado_em = datetime.utcnow()
    db.commit()
    db.refresh(ata)
    return _enriquecer(ata)


@router.delete("/atas/{ata_id}", status_code=status.HTTP_204_NO_CONTENT)
def excluir_ata(
    ata_id: UUID,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    ata = db.get(AtaReuniao, ata_id)
    if ata is None or ata.evento is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Ata não encontrada")
    if not _pode_gerenciar_ata(current_user, ata.evento):
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Sem permissão")
    _bloquear_se_finalizada(ata.evento)
    db.delete(ata)
    db.commit()


@router.get("/atas", response_model=list[AtaReuniaoOut])
def buscar_atas(
    loja_id: UUID | None = None,
    q: str | None = None,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(require_mestre_ou_admin),
):
    """Lista/pesquisa as atas da loja (título do evento, ata ou resumo).
    Restrito a Venerável Mestre / administradores."""
    resolved = _resolve_loja(current_user, loja_id)
    if resolved is None:
        return []

    query = (
        db.query(AtaReuniao)
        .join(Evento, AtaReuniao.evento_id == Evento.id)
        .filter(AtaReuniao.loja_id == resolved)
    )
    if q:
        termo = f"%{q}%"
        query = query.filter(
            Evento.titulo.ilike(termo)
            | AtaReuniao.ata.ilike(termo)
            | AtaReuniao.resumo_executivo.ilike(termo)
        )
    atas = query.order_by(AtaReuniao.criado_em.desc()).limit(100).all()
    return [_enriquecer(a) for a in atas]


def _baixar_logo(url: str) -> bytes | None:
    """Baixa a logo da loja para embutir no PDF. Se falhar por
    qualquer motivo, o PDF é gerado sem a logo (não é crítico)."""
    try:
        with httpx.Client(timeout=10.0) as client:
            resp = client.get(url)
        if resp.status_code == 200:
            return resp.content
    except httpx.HTTPError:
        pass
    return None


_LOGO_MAX_MM = 22.0


def _dimensionar_logo(logo_bytes: bytes) -> tuple[float, float]:
    """Calcula largura/altura (em mm) para a logo caber num quadrado de até
    22mm sem distorcer a proporção original da imagem."""
    try:
        with Image.open(io.BytesIO(logo_bytes)) as img:
            largura, altura = img.size
        if largura >= altura:
            return _LOGO_MAX_MM, _LOGO_MAX_MM * altura / largura
        return _LOGO_MAX_MM * largura / altura, _LOGO_MAX_MM
    except Exception:
        return _LOGO_MAX_MM, _LOGO_MAX_MM


def _pdf_safe(texto: str | None) -> str:
    """As fontes internas do FPDF só suportam latin-1. Os textos gerados
    pela IA podem ter caracteres fora disso (aspas curvas, emojis) — troca
    o que não couber por '?' para não quebrar a geração do PDF."""
    if not texto:
        return ""
    return texto.encode("latin-1", "replace").decode("latin-1")


@router.get("/atas/{ata_id}/pdf")
def exportar_pdf(
    ata_id: UUID,
    baixar: bool = False,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user_from_header_or_query),
):
    """Exporta a ata completa (todos os artefatos) em PDF. Exige que a
    frequência de todos os membros da loja já tenha sido registrada
    (presença, falta ou falta justificada) — sem isso, a ata ficaria sem
    o registro de quem participou da reunião."""
    ata = db.get(AtaReuniao, ata_id)
    if ata is None or ata.evento is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Ata não encontrada")
    if not _pode_gerenciar_ata(current_user, ata.evento):
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Sem permissão")

    evento = ata.evento
    membros = (
        db.query(Usuario)
        .filter(Usuario.loja_id == evento.loja_id)
        .order_by(Usuario.nome)
        .all()
    )
    presencas = {p.usuario_id: p.status for p in evento.presencas}
    pendentes = [m.nome for m in membros if presencas.get(m.id) is None]
    if pendentes:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=(
                "Registre a frequência de todos os membros antes de exportar a ata. "
                f"Faltando: {', '.join(pendentes)}"
            ),
        )

    pdf = FPDF()
    pdf.add_page()

    logo_bytes = _baixar_logo(evento.loja.logo_url) if evento.loja and evento.loja.logo_url else None
    y_titulo = 10.0
    if logo_bytes:
        try:
            logo_w, logo_h = _dimensionar_logo(logo_bytes)
            pdf.image(io.BytesIO(logo_bytes), x=(pdf.w - logo_w) / 2, y=10, w=logo_w, h=logo_h)
            y_titulo = 10 + logo_h + 4
        except Exception:
            pass

    pdf.set_font("Helvetica", "B", 16)
    pdf.set_xy(pdf.l_margin, y_titulo)
    pdf.cell(pdf.epw, 12, "Ata de Reunião - Conecta Maçon", align="C")
    pdf.set_y(y_titulo + 16)

    pdf.set_font("Helvetica", "", 11)
    cabecalho = [
        f"Evento: {evento.titulo}",
        f"Data: {evento.data.strftime('%d/%m/%Y')} as {evento.hora.strftime('%H:%M')}",
        f"Local: {evento.local}",
    ]
    if ata.criado_em:
        cabecalho.append(f"Início da gravação: {ata.criado_em.strftime('%d/%m/%Y %H:%M')}")
    if evento.finalizada_em:
        cabecalho.append(f"Reunião finalizada às: {evento.finalizada_em.strftime('%d/%m/%Y %H:%M')}")
    if ata.aprovada and ata.aprovada_por is not None:
        cabecalho.append(f"Aprovada por: {ata.aprovada_por.nome}")
    for linha in cabecalho:
        pdf.set_x(pdf.l_margin)
        pdf.multi_cell(pdf.epw, 7, _pdf_safe(linha))
    pdf.ln(4)

    secoes = [
        ("Resumo Executivo", ata.resumo_executivo),
        ("Ata da Reunião", ata.ata),
        ("Decisões Tomadas", ata.decisoes),
        ("Pendências", ata.pendencias),
        ("Tarefas e Responsáveis", ata.tarefas),
        ("Próximos Eventos", ata.proximos_eventos),
        ("Transcrição Completa", ata.transcricao),
    ]
    for titulo, conteudo in secoes:
        if not conteudo:
            continue
        pdf.set_font("Helvetica", "B", 13)
        pdf.set_x(pdf.l_margin)
        pdf.multi_cell(pdf.epw, 8, _pdf_safe(titulo))
        pdf.set_font("Helvetica", "", 11)
        pdf.set_x(pdf.l_margin)
        pdf.multi_cell(pdf.epw, 6, _pdf_safe(conteudo))
        pdf.ln(3)

    pdf.add_page()
    pdf.set_font("Helvetica", "B", 16)
    pdf.set_x(pdf.l_margin)
    pdf.cell(pdf.epw, 12, "Frequência da Reunião", align="C")
    pdf.ln(16)

    grupos = [
        ("Presentes", [m.nome for m in membros if presencas.get(m.id) == "Presente"]),
        ("Faltas Justificadas", [m.nome for m in membros if presencas.get(m.id) == "Falta Justificada"]),
        ("Faltas Não Justificadas", [m.nome for m in membros if presencas.get(m.id) == "Falta Não Justificada"]),
    ]
    for titulo, nomes in grupos:
        pdf.set_font("Helvetica", "B", 13)
        pdf.set_x(pdf.l_margin)
        pdf.multi_cell(pdf.epw, 8, _pdf_safe(f"{titulo} ({len(nomes)})"))
        pdf.set_font("Helvetica", "", 11)
        if nomes:
            for nome in nomes:
                pdf.set_x(pdf.l_margin)
                pdf.multi_cell(pdf.epw, 6, _pdf_safe(f"- {nome}"))
        else:
            pdf.set_x(pdf.l_margin)
            pdf.multi_cell(pdf.epw, 6, "Nenhum")
        pdf.ln(4)

    pdf_bytes = bytes(pdf.output())
    disposicao = "attachment" if baixar else "inline"
    return Response(
        content=pdf_bytes,
        media_type="application/pdf",
        headers={"Content-Disposition": f'{disposicao}; filename="ata-{ata.id}.pdf"'},
    )
