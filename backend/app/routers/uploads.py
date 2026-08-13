from fastapi import APIRouter, Depends, File, HTTPException, UploadFile, status

from app.api_deps import get_current_user
from app.core.storage import upload_documento, upload_image
from app.db.models import Usuario

router = APIRouter()

PASTAS_PERMITIDAS = {"posts", "avatars", "lojas", "visitas"}
PASTAS_DOCUMENTO_PERMITIDAS = {"comprovantes"}


@router.post("/image")
async def upload_post_image(
    file: UploadFile = File(...),
    folder: str = "posts",
    current_user: Usuario = Depends(get_current_user),
):
    """Recebe uma foto (ex.: tirada pela câmera ao compor uma publicação,
    ou a nova foto de perfil) e devolve a URL pública permanente."""
    if folder not in PASTAS_PERMITIDAS:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Pasta de upload inválida")
    content = await file.read()
    url = await upload_image(content, file.content_type or "", folder=folder)
    return {"url": url}


@router.post("/document")
async def upload_document(
    file: UploadFile = File(...),
    folder: str = "comprovantes",
    current_user: Usuario = Depends(get_current_user),
):
    """Recebe um comprovante (imagem ou PDF) e devolve a URL pública
    permanente. Usado ao criar um lançamento financeiro (antes de o
    registro existir, então ainda não dá pra anexar direto nele)."""
    if folder not in PASTAS_DOCUMENTO_PERMITIDAS:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Pasta de upload inválida")
    content = await file.read()
    url = await upload_documento(content, file.content_type or "", folder=folder)
    return {"url": url}
