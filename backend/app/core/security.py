import secrets
from datetime import datetime, timedelta, timezone

import bcrypt
from jose import JWTError, jwt

from app.core.config import settings


def hash_password(password: str) -> str:
    return bcrypt.hashpw(password.encode("utf-8"), bcrypt.gensalt()).decode("utf-8")


# Sem caracteres ambíguos (O/0, l/1/I): esta senha é lida dos logs de deploy
# e digitada à mão.
_ALFABETO_SENHA = "ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789"
_ESPECIAIS_SENHA = "!@#$%&*?-_+="


def gerar_senha_forte(tamanho: int = 16) -> str:
    """Gera uma senha que cumpre a política do app por construção: garante
    um caractere de cada categoria exigida e embaralha o resto.

    Sortear caracteres soltos não serviria — daria para sair sem número ou
    sem símbolo por azar, criando uma senha que o próprio app recusaria na
    hora de trocá-la."""
    obrigatorios = [
        secrets.choice("ABCDEFGHJKLMNPQRSTUVWXYZ"),
        secrets.choice("abcdefghijkmnopqrstuvwxyz"),
        secrets.choice("23456789"),
        secrets.choice(_ESPECIAIS_SENHA),
    ]
    restante = [
        secrets.choice(_ALFABETO_SENHA + _ESPECIAIS_SENHA)
        for _ in range(max(0, tamanho - len(obrigatorios)))
    ]
    senha = obrigatorios + restante
    # Embaralha para os obrigatórios não ficarem sempre nas 4 primeiras
    # posições, o que reduziria a entropia real da senha.
    secrets.SystemRandom().shuffle(senha)
    return "".join(senha)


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
