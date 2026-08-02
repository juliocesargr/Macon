from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.orm import Session

from app.api_deps import get_current_user
from app.db.models import Notificacao, Usuario
from app.db.session import get_db
from app.schemas import NotificacaoOut

router = APIRouter()


@router.get("", response_model=list[NotificacaoOut])
def list_notifications(
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    return (
        db.query(Notificacao)
        .filter(Notificacao.usuario_id == current_user.id)
        .order_by(Notificacao.criado_em.desc())
        .limit(100)
        .all()
    )


@router.get("/unread-count")
def get_unread_count(
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    total = (
        db.query(Notificacao)
        .filter(Notificacao.usuario_id == current_user.id, Notificacao.lida.is_(False))
        .count()
    )
    return {"total": total}


@router.post("/{notificacao_id}/read", response_model=NotificacaoOut)
def mark_as_read(
    notificacao_id: UUID,
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    notificacao = db.get(Notificacao, notificacao_id)
    if notificacao is None or notificacao.usuario_id != current_user.id:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Notificação não encontrada")
    notificacao.lida = True
    db.commit()
    db.refresh(notificacao)
    return notificacao


@router.post("/read-all")
def mark_all_as_read(
    db: Session = Depends(get_db),
    current_user: Usuario = Depends(get_current_user),
):
    (
        db.query(Notificacao)
        .filter(Notificacao.usuario_id == current_user.id, Notificacao.lida.is_(False))
        .update({"lida": True})
    )
    db.commit()
    return {"ok": True}
