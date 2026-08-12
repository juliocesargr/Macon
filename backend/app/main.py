from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from app.core.config import settings

app = FastAPI(
    title="Conecta Maçon API",
    description="API REST para a plataforma Conecta Maçon",
    version="1.0.0",
)

# CORS configurations
if settings.environment == "production":
    # Em produção, só as origens explicitamente configuradas em
    # ALLOWED_ORIGINS (variável de ambiente, separadas por vírgula) podem
    # chamar a API.
    app.add_middleware(
        CORSMiddleware,
        allow_origins=settings.allowed_origins_list,
        allow_credentials=True,
        allow_methods=["*"],
        allow_headers=["*"],
    )
else:
    # Em desenvolvimento o `flutter run -d chrome` usa uma porta aleatória a
    # cada execução, então liberamos qualquer origem local em vez de fixar
    # uma lista.
    app.add_middleware(
        CORSMiddleware,
        allow_origin_regex=r"http://(localhost|127\.0\.0\.1)(:\d+)?",
        allow_credentials=True,
        allow_methods=["*"],
        allow_headers=["*"],
    )

@app.get("/")
def read_root():
    return {"message": "Bem-vindo à API do Conecta Maçon"}


@app.get("/api/v1/health")
def health():
    """Diagnóstico dos módulos opcionais, que dependem de variáveis de
    ambiente e só falhavam na hora do uso (ex.: gravar uma ata para
    descobrir que o AI worker não estava configurado).

    Devolve apenas booleanos — nunca URL, chave ou token."""
    return {
        "status": "ok",
        "environment": settings.environment,
        "storage_configured": settings.storage_configured,
        "ai_configured": settings.ai_configured,
    }

from app.db.session import init_db
from app.routers.api import router as api_router
from app.routers.auth import router as auth_router
from app.routers.estudos import router as estudos_router
from app.routers.events import router as events_router
from app.routers.atas import router as atas_router
from app.routers.finance import router as finance_router
from app.routers.invites import router as invites_router
from app.routers.network import router as network_router
from app.routers.notifications import router as notifications_router
from app.routers.social import router as social_router
from app.routers.uploads import router as uploads_router
from app.routers.visitas import router as visitas_router


@app.on_event("startup")
def on_startup():
    init_db()


app.include_router(auth_router, prefix="/api/v1/auth", tags=["auth"])
app.include_router(api_router, prefix="/api/v1", tags=["api"])
app.include_router(social_router, prefix="/api/v1/social", tags=["social"])
app.include_router(events_router, prefix="/api/v1/events", tags=["events"])
app.include_router(finance_router, prefix="/api/v1/finance", tags=["finance"])
app.include_router(uploads_router, prefix="/api/v1/uploads", tags=["uploads"])
app.include_router(notifications_router, prefix="/api/v1/notifications", tags=["notifications"])
app.include_router(invites_router, prefix="/api/v1/invites", tags=["invites"])
app.include_router(atas_router, prefix="/api/v1", tags=["atas"])
app.include_router(network_router, prefix="/api/v1/network", tags=["network"])
app.include_router(visitas_router, prefix="/api/v1/visitas", tags=["visitas"])
app.include_router(estudos_router, prefix="/api/v1/estudos", tags=["estudos"])
