# Deploy — Conecta Maçon

Arquitetura: **Firebase Hosting** (frontend Flutter Web) + **Render** (backend FastAPI) + **Supabase** (Postgres).

Este guia tem passos que só você pode fazer (login/criação de recursos nos
dashboards) e passos que eu faço por aqui. Sigo a ordem abaixo.

## 1. Supabase (banco Postgres)

Faça no dashboard do Supabase:
1. Crie um novo projeto (ou use um existente).
2. Vá em **Project Settings → Database → Connection string**.
3. Copie a **Connection pooling** string (modo *Transaction*, porta `6543`)
   — é a recomendada para um backend com poucas conexões simultâneas como o
   nosso, e evita estourar o limite de conexões do plano free.
4. Me envie essa string (ou cole no `.env` local — ver passo 3) trocando
   `postgresql://` por `postgresql+psycopg://` no início.

Formato esperado:
```
postgresql+psycopg://postgres.xxxxxxxx:SUA_SENHA@aws-0-xx-xxxx.pooler.supabase.com:6543/postgres
```

## 2. Repositório Git

Preciso da URL do seu repositório remoto (GitHub/GitLab) para configurar o
`git remote` e fazer o primeiro push. Assim que você me passar, eu:
- termino o `git init` já feito localmente,
- crio o primeiro commit,
- configuro o remote e envio (`git push`).

## 3. Render (backend)

Já deixei pronto o `render.yaml` na raiz do repositório (Blueprint).

No dashboard do Render, depois do push:
1. **New → Blueprint**, selecione o repositório.
2. O Render vai ler `render.yaml` e propor o serviço `conecta-macon-api`.
3. Antes de confirmar, preencha as variáveis de ambiente marcadas como
   "a definir": `DATABASE_URL` (a connection string do Supabase, passo 1) e
   `ALLOWED_ORIGINS` (a URL do Firebase Hosting — só saberemos depois do
   passo 4, dá pra editar depois em Environment).
4. Deploy. O `SECRET_KEY` é gerado automaticamente pelo Render
   (`generateValue: true`), e o `preDeployCommand` roda o
   `python -m app.db.bootstrap` automaticamente a cada deploy — a senha do
   admin aparecerá nos **logs de deploy** na primeira vez.
5. Guarde a URL pública que o Render gerar, ex.:
   `https://conecta-macon-api.onrender.com` — vamos precisar dela no
   passo 4.

> Nota: o plano free do Render "dorme" após ~15 min sem tráfego e demora
> uns 30-50s para acordar na primeira requisição seguinte. É esperado.

## 4. Firebase Hosting (frontend)

Farei isto por aqui via CLI, mas preciso que você rode uma vez, interativamente,
o login (não consigo autenticar por você):

```
firebase login
```

Depois disso, com o **Project ID** do Firebase que você já tem, eu:
1. Atualizo `frontend/.firebaserc` com o project ID real.
2. Buildo o Flutter Web apontando pro backend do Render:
   ```
   flutter build web --dart-define=API_BASE_URL=https://conecta-macon-api.onrender.com/api/v1
   ```
3. Rodo `firebase deploy --only hosting` dentro de `frontend/`.
4. Você me passa a URL final (`https://SEU_PROJECT_ID.web.app`) para eu
   voltar no Render e preencher `ALLOWED_ORIGINS` com ela.

## 5. Checklist final

- [ ] `DATABASE_URL` do Supabase configurada no Render
- [ ] Deploy do Render concluído e senha do admin guardada (logs do
      `preDeployCommand`)
- [ ] `ALLOWED_ORIGINS` no Render atualizado com a URL do Firebase Hosting
- [ ] Build do Flutter Web apontando para a URL certa do Render
- [ ] Login testado em produção com a conta admin
- [ ] Trocar a senha do admin gerada automaticamente

---

**O que preciso de você agora, para eu continuar:**
1. Connection string do Supabase (passo 1)
2. URL do repositório Git remoto (passo 2)
3. Project ID do Firebase (passo 4) + confirmação de que rodou `firebase login`
