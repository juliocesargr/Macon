"""Aba Visita: cadastro de Lojas externas e registro das visitas do obreiro.

Duas entidades distintas convivem aqui:

* `LojaExterna` — o registro de identificação de uma Loja que não usa o app.
  É um cadastro *compartilhado*: uma Loja cadastrada por um irmão aparece
  para todos, para não encher o banco de duplicatas da mesma Loja.
* `Visita` — o comparecimento de um obreiro específico àquela Loja numa
  data. Enquanto está "aberta" é *pessoal*: só o autor a enxerga e edita.
  Ao ser finalizada com anfitrião, relato e fotos, ela vira um relatório
  visível aos irmãos da própria Loja — que é a função do relatório de
  visita: prestar contas à Loja de origem.
"""

import io
from datetime import datetime
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Response, status
from fpdf import FPDF
from sqlalchemy import func
from sqlalchemy.orm import Session

from app.api_deps import get_current_user, get_current_user_from_header_or_query
from app.core.pdf import baixar_imagem, dimensionar, texto_seguro
from app.db.models import LojaExterna, Usuario, Visita, VisitaFoto
from app.db.session import get_db
from app.schemas import (
    GRAUS_MACONICOS,
    MAX_FOTOS_POR_VISITA,
    POTENCIAS_MACONICAS,
    RITOS_MACONICOS,
    TIPOS_SESSAO,
    LojaExternaIn,
    LojaExternaOut,
    LojaExternaUpdate,
    VisitaFinalizarIn,
    VisitaFotoIn,
    VisitaFotoOut,
    VisitaIn,
    VisitaOpcoes,
    VisitaOut,
    VisitaUpdate,
    pode_assistir_sessao,
)

router = APIRouter()


def _pode_editar_loja(current_user: Usuario, loja: LojaExterna) -> bool:
    """A Loja externa é um cadastro coletivo, então só quem a cadastrou (ou
    um admin) corrige os dados — evita que um irmão sobrescreva o registro
    que outro fez."""
    return current_user.perfil_acesso == "admin" or current_user.id == loja.criado_por_id


def _com_total_visitas(loja: LojaExterna, db: Session, usuario_id: UUID) -> LojaExterna:
    """Anexa quantas visitas o usuário logado já fez a esta Loja — usado na
    lista para marcar as Lojas que ele já conhece."""
    loja.total_visitas = (
        db.query(func.count(Visita.id))
        .filter(Visita.loja_externa_id == loja.id, Visita.usuario_id == usuario_id)
        .scalar()
        or 0
    )
    return loja


@router.get("/opcoes", response_model=VisitaOpcoes)
def listar_opcoes():
    """Listas fixas que alimentam os selects do formulário."""
    return VisitaOpcoes(
        ritos=list(RITOS_MACONICOS),
        potencias=list(POTENCIAS_MACONICAS),
        tipos_sessao=list(TIPOS_SESSAO),
        graus=list(GRAUS_MACONICOS),
    )


## Lojas externas ##############################################################


@router.get("/lojas", response_model=list[LojaExternaOut])
def listar_lojas(
    q: str | None = None,
    estado: str | None = None,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    """Lojas cadastradas, com busca por nome/oriente e filtro por UF."""
    query = db.query(LojaExterna)
    if q:
        termo = f"%{q}%"
        query = query.filter(
            (LojaExterna.nome.ilike(termo)) | (LojaExterna.oriente.ilike(termo))
        )
    if estado:
        query = query.filter(LojaExterna.estado == estado.upper())
    lojas = query.order_by(LojaExterna.nome).all()
    return [_com_total_visitas(loja, db, current_user.id) for loja in lojas]


@router.post("/lojas", response_model=LojaExternaOut, status_code=status.HTTP_201_CREATED)
def criar_loja(
    payload: LojaExternaIn,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    duplicada = (
        db.query(LojaExterna)
        .filter(
            LojaExterna.numero == payload.numero,
            LojaExterna.potencia == payload.potencia,
        )
        .first()
    )
    if duplicada is not None:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=(
                f"Já existe a Loja '{duplicada.nome}' nº {duplicada.numero} "
                f"nesta potência (Oriente de {duplicada.oriente})"
            ),
        )
    loja = LojaExterna(**payload.model_dump(), criado_por_id=current_user.id)
    db.add(loja)
    db.commit()
    db.refresh(loja)
    return _com_total_visitas(loja, db, current_user.id)


@router.patch("/lojas/{loja_externa_id}", response_model=LojaExternaOut)
def atualizar_loja(
    loja_externa_id: UUID,
    payload: LojaExternaUpdate,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    loja = db.get(LojaExterna, loja_externa_id)
    if loja is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Loja não encontrada")
    if not _pode_editar_loja(current_user, loja):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Apenas quem cadastrou a Loja ou um administrador pode editá-la",
        )

    dados = payload.model_dump(exclude_unset=True)
    if "rito" in dados and dados["rito"] not in RITOS_MACONICOS:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"Rito deve ser um de: {', '.join(RITOS_MACONICOS)}",
        )
    if "potencia" in dados and dados["potencia"] not in POTENCIAS_MACONICAS:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"Potência deve ser uma de: {', '.join(POTENCIAS_MACONICAS)}",
        )
    if "estado" in dados and dados["estado"]:
        dados["estado"] = dados["estado"].upper()

    # Mexer em número ou potência pode colidir com outra Loja já cadastrada.
    novo_numero = dados.get("numero", loja.numero)
    nova_potencia = dados.get("potencia", loja.potencia)
    if (novo_numero, nova_potencia) != (loja.numero, loja.potencia):
        colisao = (
            db.query(LojaExterna)
            .filter(
                LojaExterna.numero == novo_numero,
                LojaExterna.potencia == nova_potencia,
                LojaExterna.id != loja.id,
            )
            .first()
        )
        if colisao is not None:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail=f"Já existe a Loja '{colisao.nome}' com este número nesta potência",
            )

    for campo, valor in dados.items():
        setattr(loja, campo, valor)
    db.commit()
    db.refresh(loja)
    return _com_total_visitas(loja, db, current_user.id)


@router.delete("/lojas/{loja_externa_id}", status_code=status.HTTP_204_NO_CONTENT)
def excluir_loja(
    loja_externa_id: UUID,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    loja = db.get(LojaExterna, loja_externa_id)
    if loja is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Loja não encontrada")
    if not _pode_editar_loja(current_user, loja):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Apenas quem cadastrou a Loja ou um administrador pode excluí-la",
        )
    # A Loja é cadastro compartilhado: se qualquer irmão já registrou visita
    # a ela, apagá-la levaria junto o histórico de outra pessoa.
    total = db.query(func.count(Visita.id)).filter(Visita.loja_externa_id == loja.id).scalar() or 0
    if total > 0:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Esta Loja já tem {total} visita(s) registrada(s) e não pode ser excluída",
        )
    db.delete(loja)
    db.commit()


## Visitas #####################################################################


@router.get("/", response_model=list[VisitaOut])
def listar_visitas(
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    """Histórico de visitas do próprio usuário, da mais recente para a mais
    antiga."""
    return (
        db.query(Visita)
        .filter(Visita.usuario_id == current_user.id)
        .order_by(Visita.data.desc(), Visita.criado_em.desc())
        .all()
    )


@router.post("/", response_model=VisitaOut, status_code=status.HTTP_201_CREATED)
def criar_visita(
    payload: VisitaIn,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    loja = db.get(LojaExterna, payload.loja_externa_id)
    if loja is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Loja não encontrada")

    if not pode_assistir_sessao(current_user.grau, payload.grau_sessao):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail=(
                f"Um {current_user.grau or 'Aprendiz'} não pode assistir a uma "
                f"sessão no grau de {payload.grau_sessao}"
            ),
        )

    # Mesma Loja, mesmo dia, mesmo obreiro: é a mesma visita registrada duas
    # vezes (a constraint no banco garante, mas aqui a mensagem é legível).
    ja_existe = (
        db.query(Visita)
        .filter(
            Visita.usuario_id == current_user.id,
            Visita.loja_externa_id == loja.id,
            Visita.data == payload.data,
        )
        .first()
    )
    if ja_existe is not None:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Você já registrou uma visita a esta Loja em {payload.data.strftime('%d/%m/%Y')}",
        )

    visita = Visita(**payload.model_dump(), usuario_id=current_user.id)
    db.add(visita)
    db.commit()
    db.refresh(visita)
    return visita


@router.patch("/{visita_id}", response_model=VisitaOut)
def atualizar_visita(
    visita_id: UUID,
    payload: VisitaUpdate,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    visita = db.get(Visita, visita_id)
    if visita is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Visita não encontrada")
    # O histórico é pessoal — nem admin edita a visita de outro obreiro.
    if visita.usuario_id != current_user.id:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Você só pode editar as próprias visitas",
        )

    dados = payload.model_dump(exclude_unset=True)
    # Revalida com os valores finais, já que o PATCH pode mudar só um dos
    # campos que se condicionam (grau x tipo de sessão).
    nova_data = dados.get("data", visita.data)
    novo_grau = dados.get("grau_sessao", visita.grau_sessao)
    novo_tipo = dados.get("tipo_sessao", visita.tipo_sessao)

    try:
        VisitaIn(
            loja_externa_id=visita.loja_externa_id,
            data=nova_data,
            grau_sessao=novo_grau,
            tipo_sessao=novo_tipo,
        )
    except ValueError as exc:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail=str(exc))

    if not pode_assistir_sessao(current_user.grau, novo_grau):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail=(
                f"Um {current_user.grau or 'Aprendiz'} não pode assistir a uma "
                f"sessão no grau de {novo_grau}"
            ),
        )

    if nova_data != visita.data:
        colisao = (
            db.query(Visita)
            .filter(
                Visita.usuario_id == current_user.id,
                Visita.loja_externa_id == visita.loja_externa_id,
                Visita.data == nova_data,
                Visita.id != visita.id,
            )
            .first()
        )
        if colisao is not None:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail=f"Você já registrou uma visita a esta Loja em {nova_data.strftime('%d/%m/%Y')}",
            )

    for campo, valor in dados.items():
        setattr(visita, campo, valor)
    db.commit()
    db.refresh(visita)
    return visita


@router.delete("/{visita_id}", status_code=status.HTTP_204_NO_CONTENT)
def excluir_visita(
    visita_id: UUID,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    visita = db.get(Visita, visita_id)
    if visita is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Visita não encontrada")
    if visita.usuario_id != current_user.id:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Você só pode excluir as próprias visitas",
        )
    db.delete(visita)
    db.commit()


## Relatório da visita #########################################################


def _minha_visita(visita_id: UUID, db: Session, current_user: Usuario) -> Visita:
    visita = db.get(Visita, visita_id)
    if visita is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Visita não encontrada")
    if visita.usuario_id != current_user.id:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Você só pode editar as próprias visitas",
        )
    return visita


def _exigir_aberta(visita: Visita) -> None:
    if visita.status == "finalizada":
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Esta visita já foi finalizada. Reabra o relatório para alterá-lo.",
        )


@router.get("/loja", response_model=list[VisitaOut])
def listar_visitas_da_loja(
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    """Relatórios finalizados dos irmãos da própria Loja.

    Só entram os finalizados: uma visita ainda aberta é rascunho pessoal do
    autor e não deve aparecer para os demais."""
    if current_user.loja_id is None:
        return []
    return (
        db.query(Visita)
        .join(Usuario, Visita.usuario_id == Usuario.id)
        .filter(Usuario.loja_id == current_user.loja_id, Visita.status == "finalizada")
        .order_by(Visita.data.desc())
        .all()
    )


@router.post(
    "/{visita_id}/fotos", response_model=VisitaFotoOut, status_code=status.HTTP_201_CREATED
)
def adicionar_foto(
    visita_id: UUID,
    payload: VisitaFotoIn,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    """Anexa uma foto já enviada ao Storage (via /uploads/image, pasta
    'visitas') ao relatório da visita."""
    visita = _minha_visita(visita_id, db, current_user)
    _exigir_aberta(visita)

    total = db.query(func.count(VisitaFoto.id)).filter(VisitaFoto.visita_id == visita.id).scalar() or 0
    if total >= MAX_FOTOS_POR_VISITA:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"O relatório aceita no máximo {MAX_FOTOS_POR_VISITA} fotos",
        )

    foto = VisitaFoto(visita_id=visita.id, url=payload.url, legenda=payload.legenda)
    db.add(foto)
    db.commit()
    db.refresh(foto)
    return foto


@router.delete("/{visita_id}/fotos/{foto_id}", status_code=status.HTTP_204_NO_CONTENT)
def remover_foto(
    visita_id: UUID,
    foto_id: UUID,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    visita = _minha_visita(visita_id, db, current_user)
    _exigir_aberta(visita)

    foto = db.get(VisitaFoto, foto_id)
    if foto is None or foto.visita_id != visita.id:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Foto não encontrada")
    db.delete(foto)
    db.commit()


@router.post("/{visita_id}/finalizar", response_model=VisitaOut)
def finalizar_visita(
    visita_id: UUID,
    payload: VisitaFinalizarIn,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    """Encerra o relatório: trava a edição, libera o PDF e o torna visível
    aos irmãos da Loja."""
    visita = _minha_visita(visita_id, db, current_user)
    _exigir_aberta(visita)

    visita.anfitriao = payload.anfitriao
    visita.anfitriao_cargo = payload.anfitriao_cargo
    visita.relato = payload.relato
    visita.status = "finalizada"
    visita.finalizada_em = datetime.utcnow()
    db.commit()
    db.refresh(visita)
    return visita


@router.post("/{visita_id}/reabrir", response_model=VisitaOut)
def reabrir_visita(
    visita_id: UUID,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    """Volta o relatório para edição — para corrigir um erro sem precisar
    apagar a visita e registrar tudo de novo. Enquanto reaberto, ele sai da
    lista da Loja."""
    visita = _minha_visita(visita_id, db, current_user)
    if visita.status != "finalizada":
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT, detail="Esta visita não está finalizada"
        )
    visita.status = "aberta"
    visita.finalizada_em = None
    db.commit()
    db.refresh(visita)
    return visita


@router.get("/{visita_id}/relatorio")
def relatorio_pdf(
    visita_id: UUID,
    baixar: bool = False,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user_from_header_or_query),
):
    """Relatório da visita em PDF, com o relato, o anfitrião e as fotos.

    Usa `get_current_user_from_header_or_query` porque o PDF é aberto como
    link direto pelo navegador, onde não dá para anexar o header
    Authorization — mesmo padrão da ata e do recibo."""
    visita = db.get(Visita, visita_id)
    if visita is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Visita não encontrada")

    # Autor sempre; irmãos da mesma Loja só depois de finalizado.
    autor = visita.usuario_id == current_user.id
    mesma_loja = (
        visita.usuario is not None
        and current_user.loja_id is not None
        and visita.usuario.loja_id == current_user.loja_id
    )
    if not autor and not (mesma_loja and visita.status == "finalizada"):
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Visita não encontrada")

    if visita.status != "finalizada":
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Finalize a visita para gerar o relatório",
        )

    loja_ext = visita.loja_externa
    pdf = FPDF()
    pdf.set_auto_page_break(auto=True, margin=15)
    pdf.add_page()

    y_titulo = 10
    logo_url = visita.usuario.loja.logo_url if visita.usuario and visita.usuario.loja else None
    if logo_url:
        logo_bytes = baixar_imagem(logo_url)
        if logo_bytes:
            try:
                lw, lh = dimensionar(logo_bytes)
                pdf.image(io.BytesIO(logo_bytes), x=(pdf.w - lw) / 2, y=10, w=lw, h=lh)
                y_titulo = 10 + lh + 4
            except Exception:
                pass

    pdf.set_font("Helvetica", "B", 16)
    pdf.set_xy(pdf.l_margin, y_titulo)
    pdf.cell(pdf.epw, 12, "Relatório de Visita - Conecta Maçon", align="C")
    pdf.set_y(y_titulo + 16)

    pdf.set_font("Helvetica", "", 11)
    anfitriao = visita.anfitriao or "-"
    if visita.anfitriao_cargo:
        anfitriao = f"{anfitriao} ({visita.anfitriao_cargo})"
    cabecalho = [
        f"Visitante: {visita.usuario.nome}" if visita.usuario else "",
        f"Grau do visitante: {visita.usuario.grau or 'Aprendiz'}" if visita.usuario else "",
        f"Loja visitada: {loja_ext.nome} n {loja_ext.numero}",
        f"Oriente: {loja_ext.oriente}/{loja_ext.estado} - {loja_ext.pais}",
        f"Rito: {loja_ext.rito}",
        f"Potencia: {loja_ext.potencia}",
        f"Data da visita: {visita.data.strftime('%d/%m/%Y')}",
        f"Sessao: {visita.tipo_sessao} - grau de {visita.grau_sessao}",
        f"Anfitriao: {anfitriao}",
    ]
    if visita.finalizada_em:
        cabecalho.append(
            f"Relatorio finalizado em: {visita.finalizada_em.strftime('%d/%m/%Y %H:%M')}"
        )
    for linha in cabecalho:
        if not linha:
            continue
        pdf.set_x(pdf.l_margin)
        pdf.multi_cell(pdf.epw, 7, texto_seguro(linha))
    pdf.ln(4)

    for titulo, conteudo in (("Relato da Visita", visita.relato), ("Observações", visita.observacoes)):
        if not conteudo:
            continue
        pdf.set_font("Helvetica", "B", 13)
        pdf.set_x(pdf.l_margin)
        pdf.multi_cell(pdf.epw, 8, texto_seguro(titulo))
        pdf.set_font("Helvetica", "", 11)
        pdf.set_x(pdf.l_margin)
        pdf.multi_cell(pdf.epw, 6, texto_seguro(conteudo))
        pdf.ln(3)

    fotos = list(visita.fotos)
    if fotos:
        pdf.add_page()
        pdf.set_font("Helvetica", "B", 13)
        pdf.set_x(pdf.l_margin)
        pdf.multi_cell(pdf.epw, 8, texto_seguro(f"Fotos da Visita ({len(fotos)})"))
        pdf.ln(2)
        for foto in fotos:
            conteudo = baixar_imagem(foto.url, timeout=20.0)
            if not conteudo:
                continue
            try:
                # 55% da largura útil: uma foto quadrada mede ~105mm de
                # altura, então cabem duas por página (uma foto deitada,
                # três). Centralizada e com altura proporcional, nunca
                # esticada.
                largura = pdf.epw * 0.55
                lw, lh = dimensionar(conteudo, max_mm=largura)
                if pdf.get_y() + lh + 12 > pdf.h - pdf.b_margin:
                    pdf.add_page()
                pdf.image(io.BytesIO(conteudo), x=(pdf.w - lw) / 2, y=pdf.get_y(), w=lw, h=lh)
                pdf.set_y(pdf.get_y() + lh + 2)
                if foto.legenda:
                    pdf.set_font("Helvetica", "I", 10)
                    pdf.set_x(pdf.l_margin)
                    pdf.multi_cell(pdf.epw, 5, texto_seguro(foto.legenda), align="C")
                pdf.ln(4)
            except Exception:
                # Uma foto corrompida não pode impedir a geração do resto.
                continue

    pdf_bytes = bytes(pdf.output())
    disposicao = "attachment" if baixar else "inline"
    return Response(
        content=pdf_bytes,
        media_type="application/pdf",
        headers={"Content-Disposition": f'{disposicao}; filename="visita-{visita.id}.pdf"'},
    )
