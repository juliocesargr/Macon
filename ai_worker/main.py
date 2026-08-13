"""AI worker do Assistente Inteligente de Atas — Conecta Maçon.

Serviço à parte (open source, gratuito) que faz o trabalho pesado de IA
para o backend: recebe a URL de um áudio, transcreve com Faster-Whisper e
gera os artefatos da ata com a API da Groq (camada gratuita, sem precisar
de GPU/RAM própria para o modelo de texto). O backend do Conecta Maçon
chama o endpoint POST /process deste serviço.

Sem o Ollama para carregar, este worker fica leve o bastante para rodar
até no plano gratuito do Render — veja o README.md para o passo a passo.

Variáveis de ambiente:
  AI_WORKER_TOKEN   - se definido, exige "Authorization: Bearer <token>"
  GROQ_API_KEY       - obrigatória (https://console.groq.com/keys)
  GROQ_MODEL         - default llama-3.3-70b-versatile (pode vir no corpo da requisição)
  WHISPER_MODEL      - default base   (pode vir no corpo da requisição)
  WHISPER_DEVICE     - default cpu      (use "cuda" se tiver GPU)
  WHISPER_COMPUTE    - default int8     (use "float16" em GPU)
"""
import asyncio
import json
import os
import tempfile

import httpx
from fastapi import FastAPI, Header, HTTPException
from faster_whisper import WhisperModel
from pydantic import BaseModel

AI_WORKER_TOKEN = os.getenv("AI_WORKER_TOKEN", "")
GROQ_API_KEY = os.getenv("GROQ_API_KEY", "")
GROQ_URL = "https://api.groq.com/openai/v1/chat/completions"
# gpt-oss é o único modelo com suporte a JSON Schema em modo "strict" na
# Groq — garante que o modelo sempre preencha as 6 chaves esperadas, em vez
# de arriscar deixar alguma de fora (o que já aconteceu com o modo
# "json_object" solto, deixando resumo_executivo vazio).
DEFAULT_GROQ_MODEL = os.getenv("GROQ_MODEL", "openai/gpt-oss-20b")
DEFAULT_WHISPER_MODEL = os.getenv("WHISPER_MODEL", "base")
WHISPER_DEVICE = os.getenv("WHISPER_DEVICE", "cpu")
WHISPER_COMPUTE = os.getenv("WHISPER_COMPUTE", "int8")

# Limite de caracteres da transcrição enviada ao LLM, para não estourar o
# contexto em reuniões muito longas.
MAX_TRANSCRICAO_CHARS = 24000

app = FastAPI(title="Conecta Maçon - AI Worker de Atas")

# Cache do modelo Whisper por tamanho (carregar é lento; reusa entre chamadas).
_whisper_cache: dict[str, WhisperModel] = {}


def _get_whisper(model_size: str) -> WhisperModel:
    if model_size not in _whisper_cache:
        _whisper_cache[model_size] = WhisperModel(
            model_size, device=WHISPER_DEVICE, compute_type=WHISPER_COMPUTE
        )
    return _whisper_cache[model_size]


class ProcessIn(BaseModel):
    audio_url: str
    groq_model: str | None = None
    whisper_model: str | None = None


PROMPT_SISTEMA = (
    "Você é um secretário de atas experiente. A partir da transcrição de uma "
    "reunião, você redige documentos claros e objetivos em português do Brasil. "
    "Responda SEMPRE somente com um objeto JSON válido, sem nenhum texto fora dele."
)

PROMPT_USUARIO = """A seguir está a transcrição de uma reunião. Gere um objeto JSON com EXATAMENTE estas chaves (todas com valor em texto, usando listas com "- " quando fizer sentido):

- "ata": a ata da reunião, em parágrafos, cobrindo o que foi dito na transcrição. "ata" e "resumo_executivo" NUNCA podem ficar vazios: mesmo que a transcrição seja curta, informal ou pareça só um teste de gravação (sem pauta ou decisões formais), descreva objetivamente o que foi falado nela.
- "resumo_executivo": um resumo curto (1 a 6 linhas) do conteúdo da transcrição. Se não houver pontos de reunião formais, resuma o que foi efetivamente dito (ex.: "Gravação de teste, sem pauta discutida; o áudio contém apenas [...]").
- "decisoes": as decisões tomadas, uma por linha começando com "- ". Deixe como string vazia "" se realmente não houve nenhuma decisão.
- "pendencias": assuntos que ficaram em aberto/pendentes, uma por linha com "- ". Deixe vazia "" se não houver.
- "tarefas": as tarefas atribuídas com o responsável e prazo quando houver, no formato "- [Responsável] Tarefa (prazo)". Deixe vazia "" se não houver.
- "proximos_eventos": eventos, reuniões ou datas mencionadas para o futuro, uma por linha com "- ". Deixe vazia "" se não houver.

Não invente informações que não estejam na transcrição — mas "ata" e "resumo_executivo" sempre devem refletir, com suas próprias palavras, o que de fato consta nela, por mais simples que seja.

Transcrição:
\"\"\"
{transcricao}
\"\"\"
"""

CHAVES = ("ata", "resumo_executivo", "decisoes", "pendencias", "tarefas", "proximos_eventos")

JSON_SCHEMA = {
    "type": "object",
    "properties": {chave: {"type": "string"} for chave in CHAVES},
    "required": list(CHAVES),
    "additionalProperties": False,
}


def _conferir_token(authorization: str | None) -> None:
    if not AI_WORKER_TOKEN:
        return
    esperado = f"Bearer {AI_WORKER_TOKEN}"
    if authorization != esperado:
        raise HTTPException(status_code=401, detail="Token inválido")


async def _baixar_audio(url: str) -> str:
    async with httpx.AsyncClient(timeout=120.0) as client:
        resp = await client.get(url)
    if resp.status_code != 200:
        raise HTTPException(status_code=400, detail=f"Não foi possível baixar o áudio ({resp.status_code})")
    sufixo = os.path.splitext(url.split("?")[0])[1] or ".webm"
    fd, caminho = tempfile.mkstemp(suffix=sufixo)
    with os.fdopen(fd, "wb") as f:
        f.write(resp.content)
    return caminho


def _transcrever(caminho: str, model_size: str) -> str:
    modelo = _get_whisper(model_size)
    segments, _info = modelo.transcribe(caminho, language="pt", vad_filter=True)
    return " ".join(seg.text.strip() for seg in segments).strip()


async def _gerar_artefatos(transcricao: str, groq_model: str) -> dict:
    if not GROQ_API_KEY:
        raise HTTPException(status_code=500, detail="GROQ_API_KEY não configurada no worker")

    prompt = PROMPT_USUARIO.format(transcricao=transcricao[:MAX_TRANSCRICAO_CHARS])
    body = {
        "model": groq_model,
        "messages": [
            {"role": "system", "content": PROMPT_SISTEMA},
            {"role": "user", "content": prompt},
        ],
        "response_format": {
            "type": "json_schema",
            "json_schema": {"name": "ata_reuniao", "strict": True, "schema": JSON_SCHEMA},
        },
        "temperature": 0.2,
    }
    headers = {"Authorization": f"Bearer {GROQ_API_KEY}"}
    async with httpx.AsyncClient(timeout=60 * 5) as client:
        resp = await client.post(GROQ_URL, json=body, headers=headers)
    if resp.status_code != 200:
        raise HTTPException(status_code=502, detail=f"Groq retornou erro: {resp.text[:500]}")

    conteudo = resp.json()["choices"][0]["message"]["content"]
    try:
        dados = json.loads(conteudo)
    except json.JSONDecodeError:
        # Se o modelo devolver algo fora do JSON, joga tudo na ata para não perder.
        dados = {"ata": conteudo}
    return {chave: str(dados.get(chave) or "") for chave in CHAVES}


@app.get("/health")
def health():
    return {"ok": True, "groq_configured": bool(GROQ_API_KEY), "default_model": DEFAULT_GROQ_MODEL}


@app.post("/process")
async def process(payload: ProcessIn, authorization: str | None = Header(default=None)):
    _conferir_token(authorization)

    caminho = await _baixar_audio(payload.audio_url)
    try:
        # Em uma thread, e não direto: `_transcrever` é síncrona e roda por
        # minutos. Chamada aqui dentro do endpoint async, ela travava o event
        # loop inteiro — o /health parava de responder, o Render concluía que
        # o serviço tinha travado e reiniciava a instância no meio do
        # trabalho. O resultado chegava ao app como um 502 de corpo vazio.
        transcricao = await asyncio.to_thread(
            _transcrever, caminho, payload.whisper_model or DEFAULT_WHISPER_MODEL
        )
    finally:
        try:
            os.remove(caminho)
        except OSError:
            pass

    if not transcricao:
        raise HTTPException(status_code=422, detail="A transcrição ficou vazia (áudio sem fala reconhecível)")

    artefatos = await _gerar_artefatos(transcricao, payload.groq_model or DEFAULT_GROQ_MODEL)
    return {"transcricao": transcricao, **artefatos}
