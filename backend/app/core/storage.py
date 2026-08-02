"""Upload de arquivos para o Supabase Storage.

Usado para as fotos anexadas às publicações do Rolê Maçon. O Supabase
Storage é acessado via sua API REST diretamente (sem SDK), autenticando
com a Service Role Key — que tem permissão de escrita mesmo em buckets com
Row Level Security habilitado.
"""
import uuid

import httpx
from fastapi import HTTPException, status

from app.core.config import settings

CONTENT_TYPES_PERMITIDOS = {"image/jpeg", "image/png", "image/webp", "image/gif"}
TAMANHO_MAXIMO_BYTES = 8 * 1024 * 1024  # 8 MB

# Extensões conhecidas de áudio, para nomear o arquivo enviado ao Storage.
_EXTENSAO_AUDIO = {
    "audio/webm": "webm",
    "audio/ogg": "ogg",
    "audio/mpeg": "mp3",
    "audio/mp3": "mp3",
    "audio/mp4": "m4a",
    "audio/m4a": "m4a",
    "audio/x-m4a": "m4a",
    "audio/wav": "wav",
    "audio/x-wav": "wav",
    "audio/wave": "wav",
}
TAMANHO_MAXIMO_AUDIO_BYTES = 100 * 1024 * 1024  # 100 MB (reunião longa)

# Comprovantes de pagamento (mensalidades/despesas): imagem ou PDF.
_EXTENSAO_DOCUMENTO = {
    "image/jpeg": "jpg",
    "image/png": "png",
    "application/pdf": "pdf",
}


async def _enviar_ao_storage(content: bytes, content_type: str, caminho: str) -> str:
    """Envia bytes ao Supabase Storage e devolve a URL pública. Fatorado
    para reuso entre upload de imagem e de áudio."""
    bucket = settings.supabase_storage_bucket
    upload_url = f"{settings.supabase_url}/storage/v1/object/{bucket}/{caminho}"
    headers = {
        "Authorization": f"Bearer {settings.supabase_service_key}",
        "apikey": settings.supabase_service_key,
        "Content-Type": content_type,
    }

    try:
        async with httpx.AsyncClient(timeout=60.0) as client:
            response = await client.post(upload_url, headers=headers, content=content)
    except httpx.HTTPError as e:
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail=f"Não foi possível conectar ao armazenamento: {e}",
        )

    if response.status_code not in (200, 201):
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail=f"Falha ao enviar arquivo para o armazenamento: {response.text}",
        )

    return f"{settings.supabase_url}/storage/v1/object/public/{bucket}/{caminho}"


async def upload_image(content: bytes, content_type: str, *, folder: str) -> str:
    if not settings.storage_configured:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Upload de imagens não está configurado no servidor",
        )

    if content_type not in CONTENT_TYPES_PERMITIDOS:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Formato de imagem não suportado. Use JPEG, PNG, WEBP ou GIF.",
        )

    if len(content) > TAMANHO_MAXIMO_BYTES:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Imagem muito grande (máximo 8 MB).",
        )

    extensao = content_type.split("/")[-1]
    caminho = f"{folder}/{uuid.uuid4()}.{extensao}"
    return await _enviar_ao_storage(content, content_type, caminho)


async def upload_audio(content: bytes, content_type: str, *, folder: str = "atas") -> str:
    """Envia o áudio de uma reunião ao Storage (usado pelo Assistente de
    Atas). Aceita os formatos comuns de gravação de navegador/celular."""
    if not settings.storage_configured:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Armazenamento de áudio não está configurado no servidor",
        )

    base_type = (content_type or "").split(";")[0].strip().lower()
    extensao = _EXTENSAO_AUDIO.get(base_type)
    if extensao is None:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Formato de áudio não suportado. Use WEBM, OGG, MP3, M4A ou WAV.",
        )

    if len(content) > TAMANHO_MAXIMO_AUDIO_BYTES:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Áudio muito grande (máximo 100 MB).",
        )

    caminho = f"{folder}/{uuid.uuid4()}.{extensao}"
    return await _enviar_ao_storage(content, base_type, caminho)


async def upload_documento(content: bytes, content_type: str, *, folder: str) -> str:
    """Envia um comprovante de pagamento (imagem ou PDF) ao Storage — usado
    tanto pelo Maçon anexando o comprovante da mensalidade quanto pelo
    admin anexando nota fiscal de uma despesa."""
    if not settings.storage_configured:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Upload de comprovantes não está configurado no servidor",
        )

    base_type = (content_type or "").split(";")[0].strip().lower()
    extensao = _EXTENSAO_DOCUMENTO.get(base_type)
    if extensao is None:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Formato não suportado. Use JPG, PNG ou PDF.",
        )

    if len(content) > TAMANHO_MAXIMO_BYTES:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Arquivo muito grande (máximo 8 MB).",
        )

    caminho = f"{folder}/{uuid.uuid4()}.{extensao}"
    return await _enviar_ao_storage(content, base_type, caminho)
