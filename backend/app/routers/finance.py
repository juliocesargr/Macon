import uuid
from datetime import date, datetime, timezone
from uuid import UUID

from fastapi import APIRouter, Depends, File, HTTPException, Response, UploadFile, status
from fpdf import FPDF
from sqlalchemy.orm import Session

from app.api_deps import get_current_user, get_current_user_from_header_or_query
from app.core.storage import upload_documento
from app.db.models import LancamentoFinanceiro, Usuario
from app.db.session import get_db
from app.schemas import (
    CATEGORIA_MENSALIDADE,
    CategoriaSummaryOut,
    FinanceDashboardOut,
    FinanceSummaryOut,
    LancamentoFinanceiroIn,
    LancamentoFinanceiroOut,
    LancamentoFinanceiroUpdate,
    ParcelasMensalidadeIn,
    ReprovarComprovanteIn,
)

router = APIRouter()


def _require_admin(current_user: Usuario) -> None:
    """Todo o módulo financeiro (lançamentos, dashboard, recibos) é restrito
    a administradores — membros/mestres continuam vendo suas próprias
    mensalidades pelo endpoint separado `/dues`, que não passa por aqui."""
    if current_user.perfil_acesso != "admin":
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Apenas administradores podem acessar o financeiro",
        )


def _resolve_loja(current_user: Usuario, loja_id: UUID | None) -> UUID | None:
    """Resolve qual loja usar nas consultas financeiras.

    Membros/Mestres sempre usam o própria loja. Administradores sem
    loja fixa (ex.: a conta principal) podem escolher qual loja
    consultar via `?loja_id=`; se não escolherem, não há loja
    resolvido (`None`) e cabe ao endpoint decidir se isso é um erro ou uma
    lista vazia.
    """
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


@router.get("/entries", response_model=list[LancamentoFinanceiroOut])
def list_entries(
    loja_id: UUID | None = None,
    tipo: str | None = None,
    categoria: str | None = None,
    evento_id: UUID | None = None,
    status_: str | None = None,
    data_inicio: date | None = None,
    data_fim: date | None = None,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    _require_admin(current_user)
    resolved_loja_id = _resolve_loja(current_user, loja_id)
    if resolved_loja_id is None:
        return []

    query = db.query(LancamentoFinanceiro).filter(
        LancamentoFinanceiro.loja_id == resolved_loja_id
    )
    if tipo:
        query = query.filter(LancamentoFinanceiro.tipo == tipo)
    if categoria:
        query = query.filter(LancamentoFinanceiro.categoria == categoria)
    if evento_id:
        query = query.filter(LancamentoFinanceiro.evento_id == evento_id)
    if status_:
        query = query.filter(LancamentoFinanceiro.status == status_)
    if data_inicio:
        query = query.filter(LancamentoFinanceiro.data_vencimento >= data_inicio)
    if data_fim:
        query = query.filter(LancamentoFinanceiro.data_vencimento <= data_fim)
    return query.order_by(LancamentoFinanceiro.data_vencimento.desc()).all()


@router.get("/summary", response_model=FinanceSummaryOut)
def get_summary(
    loja_id: UUID | None = None,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    _require_admin(current_user)
    resolved_loja_id = _resolve_loja(current_user, loja_id)
    if resolved_loja_id is None:
        return FinanceSummaryOut(
            total_receitas=0, total_despesas=0, saldo=0, total_a_pagar=0, total_a_receber=0
        )

    entries = (
        db.query(LancamentoFinanceiro)
        .filter(LancamentoFinanceiro.loja_id == resolved_loja_id)
        .all()
    )

    total_receitas = sum(e.valor for e in entries if e.tipo == "receita" and e.status == "recebido")
    total_despesas = sum(e.valor for e in entries if e.tipo == "despesa" and e.status == "pago")
    total_a_receber = sum(e.valor for e in entries if e.tipo == "receita" and e.status == "pendente")
    total_a_pagar = sum(e.valor for e in entries if e.tipo == "despesa" and e.status == "pendente")

    return FinanceSummaryOut(
        total_receitas=total_receitas,
        total_despesas=total_despesas,
        saldo=total_receitas - total_despesas,
        total_a_pagar=total_a_pagar,
        total_a_receber=total_a_receber,
    )


@router.get("/dashboard", response_model=FinanceDashboardOut)
def get_dashboard(
    loja_id: UUID | None = None,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    _require_admin(current_user)
    resolved_loja_id = _resolve_loja(current_user, loja_id)
    if resolved_loja_id is None:
        return FinanceDashboardOut(
            total_receitas=0,
            total_despesas=0,
            saldo=0,
            total_a_pagar=0,
            total_a_receber=0,
            por_categoria=[],
        )

    entries = (
        db.query(LancamentoFinanceiro)
        .filter(LancamentoFinanceiro.loja_id == resolved_loja_id)
        .all()
    )

    total_receitas = sum(e.valor for e in entries if e.tipo == "receita" and e.status == "recebido")
    total_despesas = sum(e.valor for e in entries if e.tipo == "despesa" and e.status == "pago")
    total_a_receber = sum(e.valor for e in entries if e.tipo == "receita" and e.status == "pendente")
    total_a_pagar = sum(e.valor for e in entries if e.tipo == "despesa" and e.status == "pendente")

    totais_por_categoria: dict[tuple[str, str], float] = {}
    for e in entries:
        chave = (e.tipo, e.categoria)
        totais_por_categoria[chave] = totais_por_categoria.get(chave, 0) + e.valor

    por_categoria = [
        CategoriaSummaryOut(tipo=tipo, categoria=categoria, total=total)
        for (tipo, categoria), total in sorted(totais_por_categoria.items(), key=lambda kv: -kv[1])
    ]

    return FinanceDashboardOut(
        total_receitas=total_receitas,
        total_despesas=total_despesas,
        saldo=total_receitas - total_despesas,
        total_a_pagar=total_a_pagar,
        total_a_receber=total_a_receber,
        por_categoria=por_categoria,
    )


@router.get("/entries/report")
def get_entries_report(
    categoria: str,
    tipo: str | None = None,
    data_inicio: date | None = None,
    data_fim: date | None = None,
    loja_id: UUID | None = None,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user_from_header_or_query),
):
    """Gera, em PDF, a lista de lançamentos financeiros de uma categoria
    (opcionalmente filtrada por tipo/período), com o total somado."""
    _require_admin(current_user)
    resolved_loja_id = _require_loja(current_user, loja_id)

    query = db.query(LancamentoFinanceiro).filter(
        LancamentoFinanceiro.loja_id == resolved_loja_id,
        LancamentoFinanceiro.categoria == categoria,
    )
    if tipo:
        query = query.filter(LancamentoFinanceiro.tipo == tipo)
    if data_inicio:
        query = query.filter(LancamentoFinanceiro.data_vencimento >= data_inicio)
    if data_fim:
        query = query.filter(LancamentoFinanceiro.data_vencimento <= data_fim)
    entries = query.order_by(LancamentoFinanceiro.data_vencimento).all()

    pdf = FPDF()
    pdf.add_page()
    pdf.set_font("Helvetica", "B", 16)
    pdf.set_x(pdf.l_margin)
    pdf.cell(pdf.epw, 12, "Relatório Financeiro - Conecta Maçon", align="C")
    pdf.ln(16)

    pdf.set_font("Helvetica", "", 12)
    pdf.set_x(pdf.l_margin)
    pdf.multi_cell(pdf.epw, 8, f"Categoria: {categoria}{f' ({tipo})' if tipo else ''}")
    if data_inicio or data_fim:
        pdf.set_x(pdf.l_margin)
        inicio_str = data_inicio.strftime("%d/%m/%Y") if data_inicio else "-"
        fim_str = data_fim.strftime("%d/%m/%Y") if data_fim else "-"
        pdf.multi_cell(pdf.epw, 8, f"Período: {inicio_str} a {fim_str}")
    pdf.ln(4)

    total = sum(e.valor for e in entries)
    pdf.set_font("Helvetica", "B", 12)
    pdf.set_x(pdf.l_margin)
    pdf.multi_cell(pdf.epw, 8, f"{len(entries)} lançamento(s) - total: R$ {total:.2f}")
    pdf.ln(4)

    col_data = pdf.epw * 0.15
    col_desc = pdf.epw * 0.35
    col_status = pdf.epw * 0.2
    col_valor = pdf.epw * 0.3

    pdf.set_font("Helvetica", "B", 10)
    pdf.set_x(pdf.l_margin)
    pdf.cell(col_data, 8, "Vencimento", border="B")
    pdf.cell(col_desc, 8, "Descrição", border="B")
    pdf.cell(col_status, 8, "Status", border="B")
    pdf.cell(col_valor, 8, "Valor", border="B", align="R")
    pdf.ln(8)

    pdf.set_font("Helvetica", "", 10)
    for entry in entries:
        pdf.set_x(pdf.l_margin)
        pdf.cell(col_data, 8, entry.data_vencimento.strftime("%d/%m/%Y"))
        pdf.cell(col_desc, 8, entry.descricao[:40])
        pdf.cell(col_status, 8, entry.status)
        pdf.cell(col_valor, 8, f"R$ {entry.valor:.2f}", align="R")
        pdf.ln(8)

    pdf_bytes = bytes(pdf.output())
    return Response(
        content=pdf_bytes,
        media_type="application/pdf",
        headers={"Content-Disposition": 'inline; filename="relatorio-financeiro.pdf"'},
    )


def _add_month(d: date) -> date:
    """Soma 1 mês a `d`, ajustando o dia se o mês seguinte for mais curto
    (ex.: 31/01 -> 28 ou 29/02)."""
    import calendar

    ano = d.year + (d.month // 12)
    mes = d.month % 12 + 1
    ultimo_dia = calendar.monthrange(ano, mes)[1]
    return date(ano, mes, min(d.day, ultimo_dia))


@router.post(
    "/entries/parcelas",
    response_model=list[LancamentoFinanceiroOut],
    status_code=status.HTTP_201_CREATED,
)
def create_parcelas_mensalidade(
    payload: ParcelasMensalidadeIn,
    loja_id: UUID | None = None,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    """Gera um plano de mensalidades: N receitas mensais, uma por mês a
    partir de `mes_inicio`, todas vinculadas ao mesmo usuário e agrupadas
    por `parcela_grupo_id` (cada parcela é dada baixa individualmente pelo
    endpoint de atualização de status já existente)."""
    _require_admin(current_user)
    resolved_loja_id = _require_loja(current_user, loja_id)

    if payload.quantidade_parcelas < 1:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Quantidade de parcelas deve ser pelo menos 1",
        )

    membro = db.get(Usuario, payload.usuario_id)
    if membro is None or membro.loja_id != resolved_loja_id:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Usuário inválido para esta loja",
        )

    grupo_id = uuid.uuid4()
    vencimento = payload.mes_inicio
    parcelas = []
    for numero in range(1, payload.quantidade_parcelas + 1):
        parcelas.append(
            LancamentoFinanceiro(
                loja_id=resolved_loja_id,
                evento_id=payload.evento_id,
                usuario_id=payload.usuario_id,
                criado_por_id=current_user.id,
                tipo="receita",
                categoria=payload.categoria,
                descricao=payload.descricao,
                valor=payload.valor,
                data_vencimento=vencimento,
                status="pendente",
                parcela_grupo_id=grupo_id,
                parcela_numero=numero,
                parcela_total=payload.quantidade_parcelas,
            )
        )
        vencimento = _add_month(vencimento)

    db.add_all(parcelas)
    db.commit()
    for p in parcelas:
        db.refresh(p)
    return parcelas


@router.post("/entries", response_model=LancamentoFinanceiroOut, status_code=status.HTTP_201_CREATED)
def create_entry(
    payload: LancamentoFinanceiroIn,
    loja_id: UUID | None = None,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    _require_admin(current_user)
    resolved_loja_id = _require_loja(current_user, loja_id)
    if payload.tipo not in ("receita", "despesa"):
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Tipo deve ser 'receita' ou 'despesa'",
        )

    # Receita de mensalidade é sempre referente a um membro específico —
    # sem vincular a um usuário cadastrado, não faz sentido registrar o
    # lançamento (não daria pra saber de quem é a mensalidade).
    if payload.tipo == "receita" and payload.categoria == CATEGORIA_MENSALIDADE:
        if payload.usuario_id is None:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Receitas de mensalidade precisam estar vinculadas a um usuário cadastrado",
            )

    if payload.usuario_id is not None:
        membro = db.get(Usuario, payload.usuario_id)
        if membro is None or membro.loja_id != resolved_loja_id:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Usuário inválido para esta loja",
            )

    entry = LancamentoFinanceiro(
        loja_id=resolved_loja_id,
        evento_id=payload.evento_id,
        usuario_id=payload.usuario_id,
        criado_por_id=current_user.id,
        tipo=payload.tipo,
        categoria=payload.categoria,
        descricao=payload.descricao,
        valor=payload.valor,
        data_vencimento=payload.data_vencimento,
        comprovante_url=payload.comprovante_url,
        status="pendente",
    )
    db.add(entry)
    db.commit()
    db.refresh(entry)
    return entry


@router.get("/entries/mine", response_model=list[LancamentoFinanceiroOut])
def list_my_entries(
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    """Lançamentos (mensalidades/parcelas) vinculados ao próprio usuário
    logado — acessível a qualquer membro, sem passar por `_require_admin`."""
    return (
        db.query(LancamentoFinanceiro)
        .filter(LancamentoFinanceiro.usuario_id == current_user.id)
        .order_by(LancamentoFinanceiro.data_vencimento.desc())
        .all()
    )


def _e_mensalidade_pessoal(entry: LancamentoFinanceiro) -> bool:
    """Receita vinculada a um usuário específico (ex.: mensalidade) — é a
    única categoria de lançamento em que o próprio Maçon participa do
    fluxo, anexando comprovante para aprovação do Mestre/Admin."""
    return entry.tipo == "receita" and entry.usuario_id is not None


def _pode_anexar_comprovante(current_user: Usuario, entry: LancamentoFinanceiro) -> bool:
    if _e_mensalidade_pessoal(entry):
        return current_user.id == entry.usuario_id or current_user.perfil_acesso in (
            "admin",
            "veneravel_mestre",
        )
    # Despesas (e receitas não vinculadas a um membro) só o admin anexa.
    return current_user.perfil_acesso == "admin"


def _pode_aprovar_comprovante(current_user: Usuario) -> bool:
    return current_user.perfil_acesso in ("admin", "veneravel_mestre")


@router.post("/entries/{entry_id}/comprovante", response_model=LancamentoFinanceiroOut)
async def anexar_comprovante(
    entry_id: UUID,
    file: UploadFile = File(...),
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    """Anexa o comprovante de pagamento (imagem ou PDF) a um lançamento.

    Para mensalidades (receita vinculada a um usuário), anexar o
    comprovante é obrigatório antes da aprovação: o próprio Maçon envia
    e o lançamento muda para "aguardando_aprovacao", travado até o
    Mestre/Admin aprovar ou reprovar. Para despesas, é só um anexo
    opcional (nota fiscal) que o admin pode adicionar a qualquer momento,
    sem mudar o status."""
    entry = db.get(LancamentoFinanceiro, entry_id)
    if entry is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Lançamento não encontrado")
    if not _pode_anexar_comprovante(current_user, entry):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Você não tem permissão para anexar comprovante a este lançamento",
        )

    if _e_mensalidade_pessoal(entry):
        if entry.status == "aguardando_aprovacao":
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Já existe um comprovante aguardando aprovação para este lançamento",
            )
        if entry.status in ("pago", "recebido"):
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Este lançamento já foi confirmado e não aceita novo comprovante",
            )

    content = await file.read()
    url = await upload_documento(content, file.content_type or "", folder="comprovantes")

    entry.comprovante_url = url
    if _e_mensalidade_pessoal(entry):
        entry.status = "aguardando_aprovacao"
        entry.motivo_rejeicao = None
        entry.aprovado_por_id = None
    db.commit()
    db.refresh(entry)
    return entry


@router.post("/entries/{entry_id}/aprovar", response_model=LancamentoFinanceiroOut)
def aprovar_comprovante(
    entry_id: UUID,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    """Aprova o comprovante de uma mensalidade: confirma o recebimento.
    Restrito ao Venerável Mestre ou admin."""
    entry = db.get(LancamentoFinanceiro, entry_id)
    if entry is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Lançamento não encontrado")
    if not _pode_aprovar_comprovante(current_user):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Apenas o Venerável Mestre ou administrador podem aprovar pagamentos",
        )
    if entry.status != "aguardando_aprovacao":
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Este lançamento não está aguardando aprovação",
        )

    entry.status = "recebido"
    entry.data_pagamento = datetime.now(timezone.utc)
    entry.aprovado_por_id = current_user.id
    entry.motivo_rejeicao = None
    db.commit()
    db.refresh(entry)
    return entry


@router.post("/entries/{entry_id}/reprovar", response_model=LancamentoFinanceiroOut)
def reprovar_comprovante(
    entry_id: UUID,
    payload: ReprovarComprovanteIn,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    """Reprova o comprovante de uma mensalidade: volta para "pendente" para
    que o Maçon envie um novo comprovante. Restrito ao Mestre
    Conselheiro ou admin."""
    entry = db.get(LancamentoFinanceiro, entry_id)
    if entry is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Lançamento não encontrado")
    if not _pode_aprovar_comprovante(current_user):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Apenas o Venerável Mestre ou administrador podem reprovar pagamentos",
        )
    if entry.status != "aguardando_aprovacao":
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Este lançamento não está aguardando aprovação",
        )

    entry.status = "pendente"
    entry.motivo_rejeicao = payload.motivo
    entry.aprovado_por_id = None
    entry.data_pagamento = None
    db.commit()
    db.refresh(entry)
    return entry


@router.patch("/entries/{entry_id}", response_model=LancamentoFinanceiroOut)
def update_entry_status(
    entry_id: UUID,
    payload: LancamentoFinanceiroUpdate,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    _require_admin(current_user)
    entry = db.get(LancamentoFinanceiro, entry_id)
    if entry is None or not _pode_acessar_lancamento(current_user, entry):
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Lançamento não encontrado")

    if payload.status not in ("pendente", "pago", "recebido"):
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Status inválido")

    entry.status = payload.status
    entry.data_pagamento = datetime.now(timezone.utc) if payload.status in ("pago", "recebido") else None
    db.commit()
    db.refresh(entry)
    return entry


@router.delete("/entries/{entry_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_entry(
    entry_id: UUID,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    _require_admin(current_user)
    entry = db.get(LancamentoFinanceiro, entry_id)
    if entry is None or not _pode_acessar_lancamento(current_user, entry):
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Lançamento não encontrado")
    db.delete(entry)
    db.commit()


@router.get("/entries/{entry_id}/receipt")
def get_receipt(
    entry_id: UUID,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user_from_header_or_query),
):
    _require_admin(current_user)
    entry = db.get(LancamentoFinanceiro, entry_id)
    if entry is None or not _pode_acessar_lancamento(current_user, entry):
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Lançamento não encontrado")
    if entry.status not in ("pago", "recebido"):
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Recibo só pode ser emitido para lançamentos pagos/recebidos",
        )

    pdf = FPDF()
    pdf.add_page()
    pdf.set_font("Helvetica", "B", 16)
    pdf.set_x(pdf.l_margin)
    pdf.cell(pdf.epw, 12, "Recibo - Conecta Maçon", align="C")
    pdf.ln(16)
    pdf.set_font("Helvetica", "", 12)

    tipo_label = "Recebimento" if entry.tipo == "receita" else "Pagamento"
    linhas = [
        f"Loja: {entry.loja.nome} nº {entry.loja.numero}",
        f"Tipo: {tipo_label}",
        f"Categoria: {entry.categoria}",
        f"Descrição: {entry.descricao}",
        f"Valor: R$ {entry.valor:.2f}",
        f"Vencimento: {entry.data_vencimento.strftime('%d/%m/%Y')}",
        f"Data de {tipo_label.lower()}: {entry.data_pagamento.strftime('%d/%m/%Y %H:%M') if entry.data_pagamento else '-'}",
        f"Lançado por: {entry.criado_por.nome}",
    ]
    for linha in linhas:
        pdf.set_x(pdf.l_margin)
        pdf.multi_cell(pdf.epw, 8, linha)

    pdf_bytes = bytes(pdf.output())
    return Response(
        content=pdf_bytes,
        media_type="application/pdf",
        headers={"Content-Disposition": f'inline; filename="recibo-{entry.id}.pdf"'},
    )


def _pode_acessar_lancamento(current_user: Usuario, entry: LancamentoFinanceiro) -> bool:
    if current_user.perfil_acesso == "admin":
        return True
    return current_user.loja_id == entry.loja_id
