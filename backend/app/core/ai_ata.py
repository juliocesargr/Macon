"""Cliente do Assistente Inteligente de Atas.

Faster-Whisper (transcrição) e a API da Groq (geração dos artefatos) rodam
num serviço à parte — o "AI worker" (ver a pasta `ai_worker/` na raiz do
projeto). Este módulo só faz a chamada HTTP para esse worker; assim o
backend continua leve e o worker pode rodar onde houver recurso (um
segundo Web Service no Render, Oracle Cloud Always Free, um PC local,
etc.), bastando apontar `AI_WORKER_URL`.
"""
import asyncio

import httpx
from fastapi import HTTPException, status

from app.core.config import settings

# Transcrever + gerar 7 documentos numa reunião longa pode levar vários
# minutos, ainda mais em CPU — por isso o timeout é generoso.
TIMEOUT_SEGUNDOS = 60 * 30

# O worker hiberna após ~15 min ociosos no plano free do Render e leva
# dezenas de segundos para voltar. Nesse intervalo o proxy do Render corta a
# requisição com 502 antes de o serviço responder.
TENTATIVAS_ACORDAR = 6
TIMEOUT_ACORDAR_SEGUNDOS = 30
ESPERA_ENTRE_TENTATIVAS_SEGUNDOS = 10

CAMPOS_ARTEFATOS = (
    "transcricao",
    "ata",
    "resumo_executivo",
    "decisoes",
    "pendencias",
    "tarefas",
    "proximos_eventos",
)


async def _acordar_worker(client: httpx.AsyncClient, base_url: str) -> None:
    """Bate no /health até o worker responder, antes de mandar o áudio.

    Sem isto, o primeiro processamento depois de um período ocioso falha com
    um 502 do proxy do Render — um erro que "se cura sozinho" um minuto
    depois, mas que grava status de erro na ata e faz o usuário achar que a
    configuração está quebrada.

    Se o worker não subir dentro das tentativas, não levantamos exceção: o
    /process a seguir é quem produz a mensagem de erro apropriada.
    """
    for tentativa in range(TENTATIVAS_ACORDAR):
        try:
            resposta = await client.get(
                f"{base_url}/health", timeout=TIMEOUT_ACORDAR_SEGUNDOS
            )
            if resposta.status_code == 200:
                return
        except httpx.HTTPError:
            pass
        if tentativa < TENTATIVAS_ACORDAR - 1:
            await asyncio.sleep(ESPERA_ENTRE_TENTATIVAS_SEGUNDOS)


def _mensagem_de_erro(response: httpx.Response) -> str:
    """Traduz a falha do worker numa frase que ajude quem está olhando a tela.

    Quando o worker morre (falta de memória em áudio longo) ou reinicia no
    meio do processamento, quem responde é o proxy do Render, com uma página
    HTML de erro. Jogar esse HTML cru na tela — que era o que acontecia —
    não diz nada ao usuário e ainda esconde a causa real.
    """
    corpo = (response.text or "").strip()

    if corpo.lstrip().lower().startswith(("<!doctype", "<html")):
        if response.status_code in (502, 503, 504):
            return (
                "O serviço de IA não respondeu (erro "
                f"{response.status_code}). Isso costuma acontecer quando a "
                "gravação é longa demais para a memória do servidor de "
                "transcrição, ou quando ele reiniciou durante o "
                "processamento. Tente novamente; se repetir, grave trechos "
                "mais curtos."
            )
        return f"O serviço de IA respondeu com erro {response.status_code}."

    # Erro estruturado do próprio worker: aproveita a mensagem dele.
    try:
        dados = response.json()
        detalhe = dados.get("detail") or dados.get("error") or ""
    except ValueError:
        detalhe = corpo[:300]
    detalhe = str(detalhe)[:300].strip()
    return (
        f"O serviço de IA retornou erro {response.status_code}: {detalhe}"
        if detalhe
        else f"O serviço de IA retornou erro {response.status_code}."
    )


async def processar_audio(audio_url: str) -> dict:
    """Envia a URL do áudio ao AI worker e devolve os artefatos gerados.

    Lança HTTPException se a IA não estiver configurada ou se o worker
    falhar/estiver fora do ar — o chamador registra isso no status da ata."""
    if not settings.ai_configured:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="O Assistente de Atas (IA) não está configurado no servidor",
        )

    headers = {}
    if settings.ai_worker_token:
        headers["Authorization"] = f"Bearer {settings.ai_worker_token}"

    payload = {
        "audio_url": audio_url,
        "groq_model": settings.groq_model,
        "whisper_model": settings.whisper_model,
    }

    base_url = settings.ai_worker_url.rstrip("/")
    try:
        async with httpx.AsyncClient(timeout=TIMEOUT_SEGUNDOS) as client:
            await _acordar_worker(client, base_url)
            response = await client.post(f"{base_url}/process", json=payload, headers=headers)
    except httpx.HTTPError as e:
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail=f"Não foi possível contatar o serviço de IA: {e}",
        )

    if response.status_code != 200:
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail=_mensagem_de_erro(response),
        )

    dados = response.json()
    # Normaliza: garante que todos os campos existam (o worker pode omitir
    # algum se o modelo não gerar aquela seção).
    return {campo: (dados.get(campo) or "") for campo in CAMPOS_ARTEFATOS}
