"""Utilitários compartilhados pelos PDFs do app (atas, relatórios, recibos).

Estavam duplicados dentro de `routers/atas.py`; foram extraídos aqui quando
o relatório de visita passou a precisar dos mesmos recursos — cabeçalho com
a logo da Loja e texto seguro para as fontes internas do FPDF.
"""
import io

import httpx
from PIL import Image

LOGO_MAX_MM = 22.0


def baixar_imagem(url: str, timeout: float = 10.0) -> bytes | None:
    """Baixa uma imagem para embutir no PDF. Se falhar por qualquer motivo,
    devolve None — o PDF é gerado sem ela, o que nunca é crítico."""
    try:
        with httpx.Client(timeout=timeout) as client:
            resp = client.get(url)
        if resp.status_code == 200:
            return resp.content
    except httpx.HTTPError:
        pass
    return None


def dimensionar(imagem_bytes: bytes, max_mm: float = LOGO_MAX_MM) -> tuple[float, float]:
    """Largura/altura em mm para a imagem caber num quadrado de `max_mm`
    sem distorcer a proporção original."""
    try:
        with Image.open(io.BytesIO(imagem_bytes)) as img:
            largura, altura = img.size
        if largura >= altura:
            return max_mm, max_mm * altura / largura
        return max_mm * largura / altura, max_mm
    except Exception:
        return max_mm, max_mm


def texto_seguro(texto: str | None) -> str:
    """As fontes internas do FPDF só suportam latin-1. Textos vindos da IA ou
    digitados pelo usuário podem trazer aspas curvas e emojis — troca o que
    não couber por '?' para não quebrar a geração do PDF."""
    if not texto:
        return ""
    return texto.encode("latin-1", "replace").decode("latin-1")
