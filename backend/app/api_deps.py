import uuid

from fastapi import Depends, HTTPException, status
from fastapi.security import OAuth2PasswordBearer
from sqlalchemy.orm import Session

from app.core.security import decode_access_token
from app.db.models import Usuario
from app.db.session import get_db

oauth2_scheme = OAuth2PasswordBearer(tokenUrl="/api/v1/auth/login", auto_error=False)


def _resolve_user(token: str | None, db: Session) -> Usuario:
    credentials_exception = HTTPException(
        status_code=status.HTTP_401_UNAUTHORIZED,
        detail="Não foi possível validar as credenciais",
        headers={"WWW-Authenticate": "Bearer"},
    )
    if token is None:
        raise credentials_exception

    user_id = decode_access_token(token)
    if user_id is None:
        raise credentials_exception

    try:
        user = db.get(Usuario, uuid.UUID(user_id))
    except ValueError:
        raise credentials_exception
    if user is None:
        raise credentials_exception
    if user.status != "Ativo":
        # Se a conta foi desativada depois que o token foi emitido, corta o
        # acesso imediatamente em vez de esperar o token expirar.
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Esta conta está inativa. Fale com o administrador do sua loja.",
        )
    return user


def get_current_user(
    token: str | None = Depends(oauth2_scheme), db: Session = Depends(get_db)
) -> Usuario:
    return _resolve_user(token, db)


def get_current_user_from_header_or_query(
    token: str | None = Depends(oauth2_scheme),
    access_token: str | None = None,
    db: Session = Depends(get_db),
) -> Usuario:
    """Como o `get_current_user`, mas também aceita `?access_token=` na URL.

    Usado apenas por endpoints que precisam ser abertos como link direto
    (ex.: PDF de recibo), onde não é possível anexar um header Authorization.
    """
    return _resolve_user(token or access_token, db)


def require_admin(current_user: Usuario = Depends(get_current_user)) -> Usuario:
    """Restringe o endpoint a usuários com perfil_acesso == 'admin' (o
    perfil "master"/administrador principal da plataforma)."""
    if current_user.perfil_acesso != "admin":
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Apenas administradores podem executar esta ação",
        )
    return current_user


def require_mestre_ou_admin(current_user: Usuario = Depends(get_current_user)) -> Usuario:
    """Restringe o endpoint a Veneráveis Mestres ou administradores,
    usado no fluxo de aprovação de eventos."""
    if current_user.perfil_acesso not in ("admin", "veneravel_mestre"):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Apenas o Venerável Mestre ou administradores podem executar esta ação",
        )
    return current_user
