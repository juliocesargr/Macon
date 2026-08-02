# AI Worker — Assistente Inteligente de Atas

Serviço open source que faz a parte de IA do módulo de Atas do Conecta Maçon:
transcreve o áudio da reunião com **Faster-Whisper** (local, neste worker) e
gera os artefatos da ata (ata, resumo executivo, decisões, pendências,
tarefas, próximos eventos) com a **API da Groq** (camada gratuita de LLM na
nuvem — sem precisar de GPU/RAM própria para o modelo de texto).

O backend do Conecta Maçon chama o endpoint `POST /process` deste serviço.
Como não carrega mais um modelo de linguagem local (Ollama), ele é leve o
bastante para rodar até no plano gratuito do Render — veja "Onde hospedar"
abaixo. Aponte o backend para ele com a variável `AI_WORKER_URL`.

## O que ele expõe

- `GET /health` — status.
- `POST /process` — corpo `{"audio_url": "...", "groq_model": "llama-3.3-70b-versatile", "whisper_model": "base"}`.
  Retorna `{transcricao, ata, resumo_executivo, decisoes, pendencias, tarefas, proximos_eventos}`.
  Se `AI_WORKER_TOKEN` estiver definido, exige o header `Authorization: Bearer <token>`.

## Pré-requisitos

1. Uma chave da API da Groq (grátis, sem cartão de crédito):
   https://console.groq.com/keys
2. Python 3.10+ e as dependências:
   ```bash
   pip install -r requirements.txt
   ```
   > No primeiro uso, o Faster-Whisper baixa o modelo de transcrição (`base` ≈ 145 MB) automaticamente.

## Rodar localmente

```bash
export GROQ_API_KEY="sua-chave-da-groq"
# opcional: proteger o serviço com um token
export AI_WORKER_TOKEN="um-segredo-forte"
uvicorn main:app --host 0.0.0.0 --port 8080
```

Teste:
```bash
curl http://localhost:8080/health
```

## Ligar ao backend

No backend (Render, ou local), defina as variáveis de ambiente:

| Variável | Valor |
|---|---|
| `AI_WORKER_URL` | URL pública deste worker |
| `AI_WORKER_TOKEN` | o mesmo `AI_WORKER_TOKEN` do worker (se usou) |
| `GROQ_MODEL` | `llama-3.3-70b-versatile` (opcional) |
| `WHISPER_MODEL` | `base` (opcional) |

Sem `AI_WORKER_URL`, o módulo de Atas por IA fica desabilitado (retorna 503),
sem afetar o resto do app.

## Onde hospedar de graça (online)

### Render — segundo Web Service (usado neste projeto)

O mesmo Render que já hospeda o backend principal (`conecta-macon-api`)
serve para este worker também, como um **segundo** Web Service gratuito no
mesmo repositório:

1. No dashboard do Render: **New → Web Service** → selecione o mesmo
   repositório Git.
2. **Root Directory**: `ai_worker`.
3. **Runtime**: Python 3.
4. **Build Command**: `pip install -r requirements.txt`.
5. **Start Command**: `uvicorn main:app --host 0.0.0.0 --port $PORT`.
6. **Plan**: Free.
7. Em **Environment**, adicione:
   - `GROQ_API_KEY` — sua chave da Groq (passo 1 acima).
   - `AI_WORKER_TOKEN` — um valor forte à sua escolha (ex.: gerado com
     `openssl rand -hex 32`) para proteger o endpoint.
8. Deploy. Guarde a URL pública gerada, ex.:
   `https://conecta-macon-ai-worker.onrender.com`.
9. No serviço do **backend** (`conecta-macon-api`), em Environment,
   configure `AI_WORKER_URL` com essa URL e `AI_WORKER_TOKEN` com o mesmo
   valor do passo 7.

> Assim como o backend, o plano free do Render "dorme" após ~15 min sem
> tráfego e demora uns 30-50s para acordar na primeira requisição seguinte —
> normal, e sem custo enquanto dormindo.

### Outras opções

- **Oracle Cloud Always Free**: VM ARM Ampere com 4 vCPU + 24 GB RAM,
  gratuita para sempre e sem hibernação — mais rápida, mas exige criar conta
  e configurar a VM manualmente.
- **Seu PC**: para desenvolvimento/demonstração, rode localmente e exponha com
  um túnel (ex.: `cloudflared tunnel --url http://localhost:8080`) se precisar
  que o backend online alcance sua máquina.

## Desempenho

- Whisper `base` transcreve ~1 min de áudio em poucos segundos em CPU; a
  geração da ata pela Groq costuma levar poucos segundos (é bem mais rápida
  que um LLM local).
- GPU (se disponível): defina `WHISPER_DEVICE=cuda` e
  `WHISPER_COMPUTE=float16` para acelerar a transcrição.
