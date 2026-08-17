from datetime import date, datetime, timedelta, timezone
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Response, status
from fpdf import FPDF
from sqlalchemy import func
from sqlalchemy.orm import Session

from app.api_deps import get_current_user, get_current_user_from_header_or_query, require_mestre_ou_admin
from app.db.models import (
    AtaReuniao,
    Evento,
    LancamentoFinanceiro,
    Notificacao,
    Presenca,
    SocialPost,
    Usuario,
)
from app.db.session import get_db
from app.routers.social import _to_post_out
from app.schemas import (
    STATUS_PRESENCA_VALIDOS,
    STATUS_REUNIAO_VALIDOS,
    EventoIn,
    EventoOut,
    EventoRejectIn,
    EventoUpdate,
    PresencaOut,
    PresencaUpdate,
    SocialPostOut,
    StatusReuniaoIn,
)

router = APIRouter()


def _resolve_loja(current_user: Usuario, loja_id: UUID | None) -> UUID | None:
    """Resolve qual loja usar nas consultas de eventos. Membros/mestres
    sempre usam o própria loja; administradores sem loja fixa podem
    escolher via `?loja_id=` (ex.: a loja selecionada na sessão)."""
    if loja_id is not None and current_user.perfil_acesso == "admin":
        return loja_id
    return current_user.loja_id


def _require_loja(current_user: Usuario, loja_id: UUID | None = None) -> UUID:
    resolved = _resolve_loja(current_user, loja_id)
    if resolved is None:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Selecione uma loja para continuar",
        )
    return resolved


def _com_minha_presenca(db: Session, eventos: list[Evento], current_user: Usuario) -> list[Evento]:
    """Anexa a cada evento (atributo dinâmico, fora do modelo) o status de
    presença do usuário logado, usado pelo botão 'Confirmar Presença'."""
    if not eventos:
        return eventos
    ids = [e.id for e in eventos]
    presencas = {
        p.evento_id: p.status
        for p in db.query(Presenca)
        .filter(Presenca.evento_id.in_(ids), Presenca.usuario_id == current_user.id)
        .all()
    }
    for evento in eventos:
        evento.minha_presenca = presencas.get(evento.id)
    return eventos


@router.get("", response_model=list[EventoOut])
def list_events(
    loja_id: UUID | None = None,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    """Lista os eventos já aprovados da loja (agenda pública)."""
    resolved_loja_id = _resolve_loja(current_user, loja_id)
    if resolved_loja_id is None:
        return []
    query = db.query(Evento).filter(
        Evento.status == "aprovado", Evento.loja_id == resolved_loja_id
    )
    eventos = query.order_by(Evento.data).all()
    return _com_minha_presenca(db, eventos, current_user)


@router.get("/mine", response_model=list[EventoOut])
def list_my_events(
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    """Lista os eventos criados pelo próprio usuário, em qualquer status,
    para que ele acompanhe se foram aprovados/rejeitados."""
    eventos = (
        db.query(Evento)
        .filter(Evento.organizador_id == current_user.id)
        .order_by(Evento.criado_em.desc())
        .all()
    )
    return _com_minha_presenca(db, eventos, current_user)


@router.get("/pending", response_model=list[EventoOut])
def list_pending_events(
    loja_id: UUID | None = None,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(require_mestre_ou_admin),
):
    """Fila de aprovação: eventos pendentes da loja, visível apenas
    para Venerável Mestre ou administradores."""
    resolved_loja_id = _resolve_loja(current_user, loja_id)
    if resolved_loja_id is None:
        return []
    query = db.query(Evento).filter(
        Evento.status == "pendente", Evento.loja_id == resolved_loja_id
    )
    return query.order_by(Evento.criado_em).all()


def _notificar_membros_evento(db: Session, evento: Evento) -> None:
    """Cria uma notificação de 'confirme sua presença' para cada membro da
    loja do evento (exceto quem organizou), disparada assim que o
    evento fica aprovado — seja por auto-aprovação na criação (admin/mestre)
    ou pela aprovação explícita de um evento que estava pendente."""
    membros = (
        db.query(Usuario)
        .filter(Usuario.loja_id == evento.loja_id, Usuario.id != evento.organizador_id)
        .all()
    )
    if not membros:
        return

    mensagem = (
        f"Confirme sua presença em \"{evento.titulo}\" — "
        f"{evento.data.strftime('%d/%m/%Y')} às {evento.hora.strftime('%H:%M')}"
    )
    db.add_all(
        [
            Notificacao(
                usuario_id=membro.id,
                evento_id=evento.id,
                tipo="confirmar_presenca",
                mensagem=mensagem,
            )
            for membro in membros
        ]
    )
    db.commit()


@router.post("", response_model=EventoOut, status_code=status.HTTP_201_CREATED)
def create_event(
    payload: EventoIn,
    loja_id: UUID | None = None,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    resolved_loja_id = _require_loja(current_user, loja_id)

    responsavel = db.get(Usuario, payload.organizador_id)
    if responsavel is None:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST, detail="Responsável inválido"
        )

    # Venerável Mestre e administradores já têm autoridade para aprovar
    # eventos, então o próprio evento que criam nasce aprovado.
    auto_aprovado = current_user.perfil_acesso in ("admin", "veneravel_mestre")

    evento = Evento(
        loja_id=resolved_loja_id,
        organizador_id=payload.organizador_id,
        titulo=payload.titulo,
        descricao=payload.descricao,
        data=payload.data,
        hora=payload.hora,
        local=payload.local,
        cep=payload.cep,
        cidade=payload.cidade,
        estado=payload.estado,
        limite_participantes=payload.limite_participantes,
        tipo=payload.tipo,
        status="aprovado" if auto_aprovado else "pendente",
        aprovado_por_id=current_user.id if auto_aprovado else None,
        aprovado_em=datetime.now(timezone.utc) if auto_aprovado else None,
    )
    db.add(evento)
    db.commit()
    db.refresh(evento)
    if auto_aprovado:
        _notificar_membros_evento(db, evento)
    return evento


@router.patch("/{event_id}", response_model=EventoOut)
def update_event(
    event_id: UUID,
    payload: EventoUpdate,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    """Edita um evento. Restrito ao administrador ou ao usuário que criou
    o evento (organizador)."""
    evento = db.get(Evento, event_id)
    if evento is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Evento não encontrado")

    pode_editar = current_user.perfil_acesso == "admin" or current_user.id == evento.organizador_id
    if not pode_editar:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Somente o administrador ou quem criou o evento pode editá-lo",
        )

    dados = payload.model_dump(exclude_unset=True)

    if "organizador_id" in dados:
        responsavel = db.get(Usuario, dados["organizador_id"])
        if responsavel is None:
            raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Responsável inválido")

    for field, value in dados.items():
        setattr(evento, field, value)

    # Um evento rejeitado que é editado volta para a fila de aprovação —
    # trata a edição como um reenvio para nova análise do Venerável Mestre.
    if evento.status == "rejeitado":
        evento.status = "pendente"
        evento.aprovado_por_id = None
        evento.aprovado_em = None
        evento.motivo_rejeicao = None

    db.commit()
    db.refresh(evento)
    return evento


@router.post("/{event_id}/approve", response_model=EventoOut)
def approve_event(
    event_id: UUID,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(require_mestre_ou_admin),
):
    evento = db.get(Evento, event_id)
    if evento is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Evento não encontrado")
    if evento.status != "pendente":
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST, detail="Este evento já foi analisado"
        )

    evento.status = "aprovado"
    evento.aprovado_por_id = current_user.id
    evento.aprovado_em = datetime.now(timezone.utc)
    evento.motivo_rejeicao = None
    db.commit()
    db.refresh(evento)
    _notificar_membros_evento(db, evento)
    return evento


@router.post("/{event_id}/reject", response_model=EventoOut)
def reject_event(
    event_id: UUID,
    payload: EventoRejectIn,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(require_mestre_ou_admin),
):
    evento = db.get(Evento, event_id)
    if evento is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Evento não encontrado")
    if evento.status != "pendente":
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST, detail="Este evento já foi analisado"
        )

    evento.status = "rejeitado"
    evento.aprovado_por_id = current_user.id
    evento.aprovado_em = datetime.now(timezone.utc)
    evento.motivo_rejeicao = payload.motivo
    db.commit()
    db.refresh(evento)
    return evento


@router.post("/{event_id}/publish", response_model=SocialPostOut, status_code=status.HTTP_201_CREATED)
def publish_event_to_feed(
    event_id: UUID,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    """Cria uma publicação no Rolê Maçon vinculada ao evento, usada após o
    usuário confirmar 'Deseja publicar este evento no feed do Rolê Maçon?'.
    Só é permitido para eventos já aprovados pelo Venerável Mestre."""
    evento = db.get(Evento, event_id)
    if evento is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Evento não encontrado")
    if evento.status != "aprovado":
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Somente eventos aprovados pelo Venerável Mestre podem ser publicados no feed",
        )

    # O conteúdo do post é gerado a partir do evento, então publicar de novo
    # só produziria uma cópia idêntica poluindo o feed. Passou a importar
    # depois que a oferta de publicar passou a aparecer também na aprovação,
    # criando um segundo caminho até aqui.
    ja_publicado = (
        db.query(SocialPost).filter(SocialPost.evento_id == evento.id).first()
    )
    if ja_publicado is not None:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Este evento já foi publicado no feed",
        )

    conteudo = (
        f"📅 Novo evento: {evento.titulo}\n"
        f"🗓️ {evento.data.strftime('%d/%m/%Y')} às {evento.hora.strftime('%H:%M')}\n"
        f"📍 {evento.local}\n\n"
        f"{evento.descricao}"
    )
    post = SocialPost(
        usuario_id=current_user.id,
        conteudo=conteudo,
        evento_id=evento.id,
    )
    db.add(post)
    db.commit()
    db.refresh(post)
    return _to_post_out(post, current_user)


@router.get("/attendance/report")
def get_attendance_report_by_period(
    data_inicio: date,
    data_fim: date,
    loja_id: UUID | None = None,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user_from_header_or_query),
):
    """Gera, em PDF, um resumo de frequência por membro da loja,
    somando presenças/faltas em todos os eventos aprovados no período.
    Restrito a Venerável Mestre ou administradores."""
    if current_user.perfil_acesso not in ("admin", "veneravel_mestre"):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Apenas o Venerável Mestre ou administradores podem executar esta ação",
        )
    resolved_loja_id = _require_loja(current_user, loja_id)

    eventos = (
        db.query(Evento)
        .filter(
            Evento.loja_id == resolved_loja_id,
            Evento.status == "aprovado",
            Evento.data >= data_inicio,
            Evento.data <= data_fim,
        )
        .order_by(Evento.data)
        .all()
    )
    membros = (
        db.query(Usuario)
        .filter(Usuario.loja_id == resolved_loja_id)
        .order_by(Usuario.nome)
        .all()
    )

    presencas_por_evento = {
        evento.id: {p.usuario_id: p.status for p in evento.presencas} for evento in eventos
    }

    resumo = []
    for membro in membros:
        presentes = 0
        falta_justificada = 0
        falta_nao_justificada = 0
        for evento in eventos:
            status_membro = presencas_por_evento[evento.id].get(membro.id)
            if status_membro == "Presente":
                presentes += 1
            elif status_membro == "Falta Justificada":
                falta_justificada += 1
            elif status_membro == "Falta Não Justificada":
                falta_nao_justificada += 1
        resumo.append((membro, presentes, falta_justificada, falta_nao_justificada))

    pdf = FPDF()
    pdf.add_page()
    pdf.set_font("Helvetica", "B", 16)
    pdf.set_x(pdf.l_margin)
    pdf.cell(pdf.epw, 12, "Relatório de Frequência por Período - Conecta Maçon", align="C")
    pdf.ln(16)

    loja = membros[0].loja if membros else eventos[0].loja if eventos else None
    pdf.set_font("Helvetica", "", 12)
    if loja is not None:
        pdf.set_x(pdf.l_margin)
        pdf.multi_cell(pdf.epw, 8, f"Loja: {loja.nome} nº {loja.numero}")
    pdf.set_x(pdf.l_margin)
    pdf.multi_cell(
        pdf.epw,
        8,
        f"Período: {data_inicio.strftime('%d/%m/%Y')} a {data_fim.strftime('%d/%m/%Y')} "
        f"({len(eventos)} evento(s) aprovado(s))",
    )
    pdf.ln(6)

    col_nome = pdf.epw * 0.4
    col_num = pdf.epw * 0.2

    pdf.set_font("Helvetica", "B", 10)
    pdf.set_x(pdf.l_margin)
    pdf.cell(col_nome, 8, "Membro", border="B")
    pdf.cell(col_num, 8, "Presenças", border="B")
    pdf.cell(col_num, 8, "F. Justif.", border="B")
    pdf.cell(col_num, 8, "F. Não Justif.", border="B")
    pdf.ln(8)

    pdf.set_font("Helvetica", "", 10)
    for membro, presentes, falta_justificada, falta_nao_justificada in resumo:
        pdf.set_x(pdf.l_margin)
        pdf.cell(col_nome, 8, membro.nome)
        pdf.cell(col_num, 8, str(presentes))
        pdf.cell(col_num, 8, str(falta_justificada))
        pdf.cell(col_num, 8, str(falta_nao_justificada))
        pdf.ln(8)

    pdf_bytes = bytes(pdf.output())
    return Response(
        content=pdf_bytes,
        media_type="application/pdf",
        headers={"Content-Disposition": 'inline; filename="frequencia-periodo.pdf"'},
    )


def _get_event_or_404(db: Session, event_id: UUID) -> Evento:
    evento = db.get(Evento, event_id)
    if evento is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Evento não encontrado")
    return evento


def _pode_gerenciar_frequencia(current_user: Usuario, evento: Evento) -> bool:
    return current_user.perfil_acesso in ("admin", "veneravel_mestre") or current_user.id == evento.organizador_id


@router.post("/{event_id}/status-reuniao", response_model=EventoOut)
def alterar_status_reuniao(
    event_id: UUID,
    payload: StatusReuniaoIn,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    """Muda o status da reunião (agendada/cancelada/finalizada). Restrito
    ao organizador, Venerável Mestre ou admin. Uma vez "finalizada", o
    status não pode mais ser alterado."""
    evento = _get_event_or_404(db, event_id)
    if not _pode_gerenciar_frequencia(current_user, evento):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Você não tem permissão para alterar o status desta reunião",
        )
    if payload.status_reuniao not in STATUS_REUNIAO_VALIDOS:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"status_reuniao deve ser um de: {', '.join(STATUS_REUNIAO_VALIDOS)}",
        )
    if evento.status_reuniao == "finalizada":
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Esta reunião já foi finalizada e não pode mais mudar de status",
        )

    evento.status_reuniao = payload.status_reuniao
    if payload.status_reuniao == "finalizada":
        evento.finalizada_em = datetime.now(timezone.utc)
    db.commit()
    db.refresh(evento)
    return evento


@router.delete("/{event_id}", status_code=status.HTTP_204_NO_CONTENT)
def excluir_evento(
    event_id: UUID,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    """Apaga um evento criado por engano (data errada, duplicado).

    Excluir e cancelar servem a propósitos diferentes, e é por isso que a
    exclusão é recusada quando há histórico: uma reunião que aconteceu não
    deve sumir do registro da Loja — ela se **cancela**, preservando o que
    ficou vinculado a ela.

    Recusa quando existe ata, lançamento financeiro ou a reunião já foi
    finalizada. Nos demais casos remove junto o que é dado derivado
    (presenças e notificações) e apenas desvincula a publicação do feed,
    que é conteúdo autoral de alguém e pode ter curtidas e comentários.
    """
    evento = _get_event_or_404(db, event_id)
    if not _pode_gerenciar_frequencia(current_user, evento):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Apenas o organizador, o Venerável Mestre ou um administrador podem excluir o evento",
        )

    if evento.status_reuniao == "finalizada":
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Esta reunião foi finalizada e não pode ser excluída. Ela faz parte do histórico da Loja.",
        )

    impedimentos = []
    if db.query(AtaReuniao).filter(AtaReuniao.evento_id == evento.id).first() is not None:
        impedimentos.append("uma ata")
    total_lancamentos = (
        db.query(func.count(LancamentoFinanceiro.id))
        .filter(LancamentoFinanceiro.evento_id == evento.id)
        .scalar()
        or 0
    )
    if total_lancamentos:
        impedimentos.append(f"{total_lancamentos} lançamento(s) financeiro(s)")
    if impedimentos:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=(
                f"Este evento tem {' e '.join(impedimentos)} vinculado(s) e não pode ser "
                "excluído. Cancele a reunião para mantê-la no histórico."
            ),
        )

    # Presenças e notificações só existem por causa do evento — vão junto.
    db.query(Presenca).filter(Presenca.evento_id == evento.id).delete(synchronize_session=False)
    db.query(Notificacao).filter(Notificacao.evento_id == evento.id).delete(
        synchronize_session=False
    )
    # A publicação no feed é de autoria de alguém: perde o vínculo, não o texto.
    db.query(SocialPost).filter(SocialPost.evento_id == evento.id).update(
        {SocialPost.evento_id: None}, synchronize_session=False
    )

    db.delete(evento)
    db.commit()


@router.get("/{event_id}/attendance", response_model=list[PresencaOut])
def list_attendance(
    event_id: UUID,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    """Registro de frequência: todos os membros da loja do evento, com
    o status de presença já registrado (ou `null` se ainda não registrado).
    Visível para Venerável Mestre, admin ou quem organizou o evento."""
    evento = _get_event_or_404(db, event_id)
    if not _pode_gerenciar_frequencia(current_user, evento):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Você não tem permissão para ver a frequência deste evento",
        )

    membros = (
        db.query(Usuario)
        .filter(Usuario.loja_id == evento.loja_id)
        .order_by(Usuario.nome)
        .all()
    )
    presencas = {p.usuario_id: p.status for p in evento.presencas}
    return [PresencaOut(usuario=m, status=presencas.get(m.id)) for m in membros]


@router.get("/{event_id}/attendance/report")
def get_attendance_report(
    event_id: UUID,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user_from_header_or_query),
):
    """Gera o relatório de frequência do evento em PDF, com a lista de
    membros e o status de presença de cada um."""
    evento = _get_event_or_404(db, event_id)
    if not _pode_gerenciar_frequencia(current_user, evento):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Você não tem permissão para ver a frequência deste evento",
        )

    membros = (
        db.query(Usuario)
        .filter(Usuario.loja_id == evento.loja_id)
        .order_by(Usuario.nome)
        .all()
    )
    presencas = {p.usuario_id: p.status for p in evento.presencas}

    pdf = FPDF()
    pdf.add_page()
    pdf.set_font("Helvetica", "B", 16)
    pdf.set_x(pdf.l_margin)
    pdf.cell(pdf.epw, 12, "Relatório de Frequência - Conecta Maçon", align="C")
    pdf.ln(16)

    pdf.set_font("Helvetica", "", 12)
    pdf.set_x(pdf.l_margin)
    pdf.multi_cell(pdf.epw, 8, f"Loja: {evento.loja.nome} nº {evento.loja.numero}")
    pdf.set_x(pdf.l_margin)
    pdf.multi_cell(pdf.epw, 8, f"Evento: {evento.titulo}")
    pdf.set_x(pdf.l_margin)
    pdf.multi_cell(pdf.epw, 8, f"Data: {evento.data.strftime('%d/%m/%Y')} às {evento.hora.strftime('%H:%M')}")
    pdf.ln(6)

    registrados = sum(1 for m in membros if presencas.get(m.id) is not None)
    presentes = sum(1 for m in membros if presencas.get(m.id) == "Presente")
    pdf.set_font("Helvetica", "B", 12)
    pdf.set_x(pdf.l_margin)
    pdf.multi_cell(
        pdf.epw,
        8,
        f"{presentes} presentes de {len(membros)} membros ({registrados} com frequência registrada)",
    )
    pdf.ln(4)

    col_nome = pdf.epw * 0.65
    col_status = pdf.epw * 0.35

    pdf.set_font("Helvetica", "B", 11)
    pdf.set_x(pdf.l_margin)
    pdf.cell(col_nome, 8, "Membro", border="B")
    pdf.cell(col_status, 8, "Status", border="B")
    pdf.ln(8)

    pdf.set_font("Helvetica", "", 11)
    for membro in membros:
        status_membro = presencas.get(membro.id) or "Não registrado"
        pdf.set_x(pdf.l_margin)
        pdf.cell(col_nome, 8, membro.nome)
        pdf.cell(col_status, 8, status_membro)
        pdf.ln(8)

    pdf_bytes = bytes(pdf.output())
    return Response(
        content=pdf_bytes,
        media_type="application/pdf",
        headers={"Content-Disposition": f'inline; filename="frequencia-{evento.id}.pdf"'},
    )


@router.put("/{event_id}/attendance/{user_id}", response_model=PresencaOut)
def set_attendance(
    event_id: UUID,
    user_id: UUID,
    payload: PresencaUpdate,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    """Registra a frequência de um membro específico no evento (chamada de
    presença). Restrito a Venerável Mestre, admin ou organizador."""
    evento = _get_event_or_404(db, event_id)
    if not _pode_gerenciar_frequencia(current_user, evento):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Você não tem permissão para registrar a frequência deste evento",
        )
    if payload.status not in STATUS_PRESENCA_VALIDOS:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"status deve ser um de: {', '.join(STATUS_PRESENCA_VALIDOS)}",
        )

    membro = db.get(Usuario, user_id)
    if membro is None or membro.loja_id != evento.loja_id:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Membro inválido")

    presenca = (
        db.query(Presenca)
        .filter(Presenca.evento_id == event_id, Presenca.usuario_id == user_id)
        .first()
    )
    if presenca is None:
        presenca = Presenca(evento_id=event_id, usuario_id=user_id, status=payload.status)
        db.add(presenca)
    else:
        presenca.status = payload.status
    db.commit()
    return PresencaOut(usuario=membro, status=presenca.status)


# A Loja fica em Goiás e os eventos são gravados em hora local (data/hora
# sem fuso). O servidor roda em UTC, então comparar com `datetime.now()`
# puro marcaria uma reunião das 20h como "já começou" às 17h de Brasília.
# Offset fixo, e não zoneinfo, porque o Brasil não usa mais horário de
# verão desde 2019 e assim não dependemos do tzdata do sistema.
FUSO_LOJA = timezone(timedelta(hours=-3))


def _reuniao_ja_comecou(evento: Evento) -> bool:
    inicio = datetime.combine(evento.data, evento.hora)
    return datetime.now(FUSO_LOJA).replace(tzinfo=None) >= inicio


def _exigir_reuniao_aberta_para_presenca(evento: Evento) -> None:
    """Confirmar presença é um aviso prévio: só faz sentido antes de a
    reunião começar. Depois disso quem vale é a chamada de frequência, feita
    pelo organizador — deixar o RSVP aberto criaria dois registros
    concorrentes de quem esteve presente."""
    if evento.status_reuniao == "cancelada":
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Esta reunião foi cancelada",
        )
    if evento.status_reuniao == "finalizada":
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Esta reunião já foi finalizada",
        )
    if _reuniao_ja_comecou(evento):
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Esta reunião já começou. A presença agora é registrada na chamada.",
        )


@router.post("/{event_id}/attendance/me", response_model=PresencaOut)
def confirm_my_attendance(
    event_id: UUID,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    """Um membro confirma a própria presença no evento (RSVP)."""
    evento = _get_event_or_404(db, event_id)
    _exigir_reuniao_aberta_para_presenca(evento)

    presenca = (
        db.query(Presenca)
        .filter(Presenca.evento_id == event_id, Presenca.usuario_id == current_user.id)
        .first()
    )
    if presenca is None:
        presenca = Presenca(evento_id=event_id, usuario_id=current_user.id, status="Presente")
        db.add(presenca)
    else:
        presenca.status = "Presente"
    db.commit()
    return PresencaOut(usuario=current_user, status=presenca.status)


@router.delete("/{event_id}/attendance/me", status_code=status.HTTP_204_NO_CONTENT)
def cancel_my_attendance(
    event_id: UUID,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    """Um membro desfaz a própria confirmação de presença."""
    evento = _get_event_or_404(db, event_id)
    # Mesma janela da confirmação: começada a reunião, entrar ou sair da
    # lista deixa de ser decisão do membro e passa a ser a chamada.
    _exigir_reuniao_aberta_para_presenca(evento)
    presenca = (
        db.query(Presenca)
        .filter(Presenca.evento_id == event_id, Presenca.usuario_id == current_user.id)
        .first()
    )
    if presenca is not None:
        db.delete(presenca)
        db.commit()
