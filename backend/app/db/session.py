from sqlalchemy import create_engine, inspect, text
from sqlalchemy.orm import sessionmaker

from app.core.config import settings
from app.db.models import Base

# Por padrão usa SQLite localmente (zero configuração). Para usar Postgres
# (recomendado em produção), defina DATABASE_URL no `.env`, por exemplo:
#   DATABASE_URL=postgresql+psycopg://macon:macon@localhost:5432/macon
# Um `docker-compose.yml` com um Postgres já configurado para esse exemplo
# está disponível na raiz do backend.
SQLALCHEMY_DATABASE_URL = settings.database_url or "sqlite:///./macon.db"

if SQLALCHEMY_DATABASE_URL.startswith("sqlite"):
    connect_args = {"check_same_thread": False}
else:
    # O Supabase (assim como outros Postgres gerenciados) recomenda usar o
    # connection pooler em modo *transaction* (PgBouncer). Nesse modo, cada
    # transação pode ser servida por uma conexão física diferente, o que
    # quebra prepared statements do lado do servidor — por isso desligamos
    # esse cache do psycopg aqui.
    connect_args = {"prepare_threshold": None}

engine = create_engine(SQLALCHEMY_DATABASE_URL, connect_args=connect_args)
SessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=engine)


def init_db() -> None:
    Base.metadata.create_all(bind=engine)
    _run_light_migrations()


def _run_light_migrations() -> None:
    """`create_all` só cria tabelas que ainda não existem — não adiciona
    colunas novas em tabelas já existentes. Para não precisar de um sistema
    de migração completo (Alembic) só por causa de colunas pontuais, cada
    coluna nova adicionada depois do lançamento inicial é registrada aqui,
    de forma idempotente (segura rodar em todo startup)."""
    inspector = inspect(engine)
    tabelas = inspector.get_table_names()
    is_pg = engine.dialect.name == "postgresql"

    if "lancamentos_financeiros" in tabelas:
        colunas = {c["name"] for c in inspector.get_columns("lancamentos_financeiros")}

        with engine.begin() as conn:
            if "usuario_id" not in colunas:
                if is_pg:
                    conn.execute(
                        text(
                            "ALTER TABLE lancamentos_financeiros "
                            "ADD COLUMN IF NOT EXISTS usuario_id UUID REFERENCES usuarios(id)"
                        )
                    )
                else:
                    conn.execute(text("ALTER TABLE lancamentos_financeiros ADD COLUMN usuario_id CHAR(32)"))

            if "parcela_grupo_id" not in colunas:
                if is_pg:
                    conn.execute(
                        text(
                            "ALTER TABLE lancamentos_financeiros "
                            "ADD COLUMN IF NOT EXISTS parcela_grupo_id UUID"
                        )
                    )
                    conn.execute(
                        text(
                            "ALTER TABLE lancamentos_financeiros "
                            "ADD COLUMN IF NOT EXISTS parcela_numero INTEGER"
                        )
                    )
                    conn.execute(
                        text(
                            "ALTER TABLE lancamentos_financeiros "
                            "ADD COLUMN IF NOT EXISTS parcela_total INTEGER"
                        )
                    )
                else:
                    conn.execute(text("ALTER TABLE lancamentos_financeiros ADD COLUMN parcela_grupo_id CHAR(32)"))
                    conn.execute(text("ALTER TABLE lancamentos_financeiros ADD COLUMN parcela_numero INTEGER"))
                    conn.execute(text("ALTER TABLE lancamentos_financeiros ADD COLUMN parcela_total INTEGER"))

    def _add_coluna_texto_se_faltando(tabela: str, coluna: str) -> None:
        if tabela not in tabelas:
            return
        colunas = {c["name"] for c in inspector.get_columns(tabela)}
        if coluna in colunas:
            return
        with engine.begin() as conn:
            if is_pg:
                conn.execute(text(f"ALTER TABLE {tabela} ADD COLUMN IF NOT EXISTS {coluna} VARCHAR"))
            else:
                conn.execute(text(f"ALTER TABLE {tabela} ADD COLUMN {coluna} VARCHAR"))

    _add_coluna_texto_se_faltando("lojas", "logo_url")
    _add_coluna_texto_se_faltando("lojas", "cep")
    _add_coluna_texto_se_faltando("usuarios", "cep")
    _add_coluna_texto_se_faltando("usuarios", "grau")
    # Relatório de visita: colunas acrescentadas depois que `visitas` já
    # existia em produção.
    _add_coluna_texto_se_faltando("visitas", "status")
    _add_coluna_texto_se_faltando("visitas", "anfitriao")
    _add_coluna_texto_se_faltando("visitas", "anfitriao_cargo")

    if "visitas" in tabelas:
        colunas_visita = {c["name"] for c in inspector.get_columns("visitas")}
        with engine.begin() as conn:
            if "relato" not in colunas_visita:
                if is_pg:
                    conn.execute(text("ALTER TABLE visitas ADD COLUMN IF NOT EXISTS relato TEXT"))
                else:
                    conn.execute(text("ALTER TABLE visitas ADD COLUMN relato TEXT"))
            if "finalizada_em" not in colunas_visita:
                if is_pg:
                    conn.execute(
                        text("ALTER TABLE visitas ADD COLUMN IF NOT EXISTS finalizada_em TIMESTAMP")
                    )
                else:
                    conn.execute(text("ALTER TABLE visitas ADD COLUMN finalizada_em TIMESTAMP"))
            # Visitas registradas antes do relatório existir nascem "aberta".
            conn.execute(text("UPDATE visitas SET status = 'aberta' WHERE status IS NULL"))
    _add_coluna_texto_se_faltando("eventos", "cep")
    _add_coluna_texto_se_faltando("eventos", "cidade")
    _add_coluna_texto_se_faltando("eventos", "estado")

    if "eventos" in tabelas:
        colunas_evento = {c["name"] for c in inspector.get_columns("eventos")}
        if "status_reuniao" not in colunas_evento:
            with engine.begin() as conn:
                if is_pg:
                    conn.execute(text("ALTER TABLE eventos ADD COLUMN IF NOT EXISTS status_reuniao VARCHAR"))
                else:
                    conn.execute(text("ALTER TABLE eventos ADD COLUMN status_reuniao VARCHAR"))
                conn.execute(text("UPDATE eventos SET status_reuniao = 'agendada' WHERE status_reuniao IS NULL"))
        if "finalizada_em" not in colunas_evento:
            with engine.begin() as conn:
                if is_pg:
                    conn.execute(text("ALTER TABLE eventos ADD COLUMN IF NOT EXISTS finalizada_em TIMESTAMP"))
                else:
                    conn.execute(text("ALTER TABLE eventos ADD COLUMN finalizada_em TIMESTAMP"))

    if "atas_reuniao" in tabelas:
        colunas_ata = {c["name"] for c in inspector.get_columns("atas_reuniao")}
        if "iniciado_por_id" not in colunas_ata:
            with engine.begin() as conn:
                if is_pg:
                    conn.execute(
                        text(
                            "ALTER TABLE atas_reuniao "
                            "ADD COLUMN IF NOT EXISTS iniciado_por_id UUID REFERENCES usuarios(id)"
                        )
                    )
                else:
                    conn.execute(text("ALTER TABLE atas_reuniao ADD COLUMN iniciado_por_id CHAR(32)"))

    if "lancamentos_financeiros" in tabelas:
        colunas_lancamento = {c["name"] for c in inspector.get_columns("lancamentos_financeiros")}
        with engine.begin() as conn:
            if "motivo_rejeicao" not in colunas_lancamento:
                if is_pg:
                    conn.execute(
                        text("ALTER TABLE lancamentos_financeiros ADD COLUMN IF NOT EXISTS motivo_rejeicao TEXT")
                    )
                else:
                    conn.execute(text("ALTER TABLE lancamentos_financeiros ADD COLUMN motivo_rejeicao TEXT"))
            if "aprovado_por_id" not in colunas_lancamento:
                if is_pg:
                    conn.execute(
                        text(
                            "ALTER TABLE lancamentos_financeiros "
                            "ADD COLUMN IF NOT EXISTS aprovado_por_id UUID REFERENCES usuarios(id)"
                        )
                    )
                else:
                    conn.execute(text("ALTER TABLE lancamentos_financeiros ADD COLUMN aprovado_por_id CHAR(32)"))


def get_db():
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()
