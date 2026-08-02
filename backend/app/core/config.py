import secrets
import warnings

from pydantic_settings import BaseSettings, SettingsConfigDict

_DEV_DEFAULT_SECRET = "macon-dev-secret-key-change-in-production"


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", env_file_encoding="utf-8")

    environment: str = "development"  # development | production

    # Se vazio, o app usa SQLite local (app/db/session.py). Para usar
    # Postgres, defina algo como:
    #   postgresql+psycopg://macon:macon@localhost:5432/macon
    database_url: str = ""

    # Em desenvolvimento cai num valor fixo para facilitar; em produção DEVE
    # ser definido via variável de ambiente SECRET_KEY (ex.: `openssl rand
    # -hex 32`), senão os tokens JWT emitidos ficam inválidos a cada restart
    # do servidor e, pior, previsíveis para quem ler o código-fonte.
    secret_key: str = _DEV_DEFAULT_SECRET
    algorithm: str = "HS256"
    access_token_expire_minutes: int = 60 * 24

    # Lista de origens (separadas por vírgula) autorizadas pelo CORS em
    # produção, ex.: "https://app.conectamacon.org,https://macon.org".
    # Em desenvolvimento, localhost/127.0.0.1 em qualquer porta já é aceito
    # automaticamente (ver app/main.py).
    allowed_origins: str = ""

    # Usado para armazenar fotos enviadas nas publicações do Rolê Maçon
    # (Supabase Storage). Se vazio, o upload de imagens fica desabilitado.
    supabase_url: str = ""
    supabase_service_key: str = ""
    supabase_storage_bucket: str = "post-images"

    # Assistente Inteligente de Atas. O Faster-Whisper (transcrição) e a API
    # da Groq (geração dos artefatos) rodam num serviço à parte (o
    # "AI worker"), que o backend chama por HTTP. Se `ai_worker_url` estiver
    # vazio, o módulo de atas por IA fica desabilitado (retorna 503), sem
    # afetar o resto do app — mesmo padrão do Supabase Storage acima.
    ai_worker_url: str = ""
    # Segredo opcional compartilhado com o AI worker (header Authorization),
    # para o worker não ficar aberto a qualquer um na internet.
    ai_worker_token: str = ""
    # Modelo da Groq e do Whisper repassados ao worker (ele decide o
    # default se vierem vazios).
    groq_model: str = "openai/gpt-oss-20b"
    whisper_model: str = "base"

    @property
    def allowed_origins_list(self) -> list[str]:
        return [o.strip() for o in self.allowed_origins.split(",") if o.strip()]

    @property
    def storage_configured(self) -> bool:
        return bool(self.supabase_url and self.supabase_service_key)

    @property
    def ai_configured(self) -> bool:
        return bool(self.ai_worker_url)


settings = Settings()

if settings.environment == "production" and settings.secret_key == _DEV_DEFAULT_SECRET:
    warnings.warn(
        "SECRET_KEY não foi configurado via variável de ambiente em produção! "
        "Defina SECRET_KEY com um valor aleatório forte (ex.: `openssl rand -hex 32`) "
        "antes de expor este servidor publicamente.",
        stacklevel=1,
    )
    # Gera um valor aleatório para esta execução em vez de usar o segredo
    # previsível do repositório — evita o pior cenário (tokens forjáveis),
    # mas o ideal é sempre configurar SECRET_KEY explicitamente.
    settings.secret_key = secrets.token_hex(32)
