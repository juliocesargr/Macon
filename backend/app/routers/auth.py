from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy import func, or_
from sqlalchemy.orm import Session

from app.api_deps import get_current_user
from app.core.security import create_access_token, verify_password
from app.db.models import Usuario
from app.db.session import get_db
from app.schemas import LoginRequest, Token, UsuarioOut

router = APIRouter()


@router.post("/login", response_model=Token)
def login(credentials: LoginRequest, db: Session = Depends(get_db)):
    # Login aceita e-mail OU apelido (nickname), sem diferenciar
    # maiúsculas/minúsculas — assim "ADMINISTRADOR@..." e
    # "administrador@..." acessam a mesma conta.
    identificador = credentials.login.strip().lower()
    user = (
        db.query(Usuario)
        .filter(
            or_(
                func.lower(Usuario.email) == identificador,
                func.lower(Usuario.nickname) == identificador,
            )
        )
        .first()
    )
    if user is None or not verify_password(credentials.senha, user.senha_hash):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="E-mail/apelido ou senha inválidos",
        )

    if user.status != "Ativo":
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Esta conta está inativa. Fale com o administrador do sua loja.",
        )

    access_token = create_access_token(subject=str(user.id))
    return Token(access_token=access_token, usuario=UsuarioOut.model_validate(user))


@router.get("/me", response_model=UsuarioOut)
def read_me(current_user: Usuario = Depends(get_current_user)):
    return current_user
