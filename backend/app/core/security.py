from datetime import datetime, timedelta, timezone

import bcrypt
from jose import JWTError, jwt

from app.core.config import settings


def hash_password(password: str) -> str:
    return bcrypt.hashpw(password.encode("utf-8"), bcrypt.gensalt()).decode("utf-8")


def verify_password(password: str, password_hash: str) -> bool:
    return bcrypt.checkpw(password.encode("utf-8"), password_hash.encode("utf-8"))


def create_access_token(subject: str) -> str:
    expire = datetime.now(timezone.utc) + timedelta(
        minutes=settings.access_token_expire_minutes
    )
    payload = {"sub": subject, "exp": expire}
    return jwt.encode(payload, settings.secret_key, algorithm=settings.algorithm)


def decode_access_token(token: str) -> str | None:
    try:
        payload = jwt.decode(
            token, settings.secret_key, algorithms=[settings.algorithm]
        )
        return payload.get("sub")
    except JWTError:
        return None


def create_invite_token(loja_id: str) -> str:
    """Gera um link de convite reutilizável para uma loja, sem precisar
    de uma tabela própria no banco: o próprio JWT carrega a loja e uma
    validade de 30 dias, assinado com o mesmo segredo dos tokens de login."""
    expire = datetime.now(timezone.utc) + timedelta(days=30)
    payload = {"tipo": "convite", "loja_id": loja_id, "exp": expire}
    return jwt.encode(payload, settings.secret_key, algorithm=settings.algorithm)


def decode_invite_token(token: str) -> str | None:
    """Retorna o `loja_id` do convite se o token for válido, ou `None`
    se estiver expirado, malformado, ou não for um token de convite."""
    try:
        payload = jwt.decode(token, settings.secret_key, algorithms=[settings.algorithm])
    except JWTError:
        return None
    if payload.get("tipo") != "convite":
        return None
    return payload.get("loja_id")
