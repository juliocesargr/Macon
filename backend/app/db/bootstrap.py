"""Bootstrap de produção: cria apenas a conta administradora principal.

Diferente de `seed.py` (que povoa o banco com dados fictícios para
desenvolvimento/demonstração), este script é seguro para rodar em produção:
ele não cria loja, membros, eventos ou publicações de exemplo — apenas o
usuário administrador@administrador.com (apelido "admin"), que é quem poderá
cadastrar todos os demais usuários e lojas pelo próprio app depois do
primeiro login. O login aceita e-mail ou apelido, sem diferenciar
maiúsculas/minúsculas.

Uso:
    python -m app.db.bootstrap
"""
import secrets

from app.core.security import hash_password
from app.db.models import Usuario
from app.db.session import SessionLocal, init_db

ADMIN_EMAIL = "administrador@administrador.com"
ADMIN_NICKNAME = "admin"


def bootstrap() -> None:
    init_db()
    db = SessionLocal()
    try:
        existing = db.query(Usuario).filter(Usuario.email == ADMIN_EMAIL).first()
        if existing is not None:
            print(f"Usuário administrador já existe ({ADMIN_EMAIL}). Nada a fazer.")
            return

        senha_gerada = secrets.token_urlsafe(12)
        admin = Usuario(
            nome="Administrador",
            email=ADMIN_EMAIL,
            nickname=ADMIN_NICKNAME,
            senha_hash=hash_password(senha_gerada),
            perfil_acesso="admin",
            loja_id=None,
            # Sem isto o admin nasceria Aprendiz (o default da coluna) e o
            # acervo de estudos ficaria cego para ele: a regra de grau vale
            # para todos, inclusive admin, então ele não veria nem publicaria
            # material de Companheiro/Mestre.
            grau="Mestre",
            status="Ativo",
        )
        db.add(admin)
        db.commit()

        print("=" * 60)
        print("Conta administradora criada com sucesso.")
        print(f"  E-mail:   {ADMIN_EMAIL}")
        print(f"  Apelido:  {ADMIN_NICKNAME}")
        print(f"  Senha:    {senha_gerada}")
        print("Guarde esta senha agora — ela não será exibida novamente.")
        print("Troque-a assim que possível após o primeiro login.")
        print("=" * 60)
    finally:
        db.close()


if __name__ == "__main__":
    bootstrap()
