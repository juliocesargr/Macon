from datetime import date, datetime, time
from uuid import UUID

from pydantic import BaseModel, ConfigDict, EmailStr, Field, field_validator, model_validator


class LoginRequest(BaseModel):
    # Aceita e-mail OU apelido (nickname) no mesmo campo — por isso não é
    # tipado como EmailStr, já que um apelido não segue formato de e-mail.
    login: str
    senha: str


class Token(BaseModel):
    access_token: str
    token_type: str = "bearer"
    usuario: "UsuarioOut"


class LojaOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    nome: str
    numero: int
    cep: str | None = None
    cidade: str
    estado: str
    historia: str | None = None
    contatos: str | None = None
    logo_url: str | None = None


class LojaIn(BaseModel):
    nome: str
    numero: int
    cep: str | None = None
    cidade: str
    estado: str
    historia: str | None = None
    contatos: str | None = None


class LojaLogoUpdate(BaseModel):
    logo_url: str


class UsuarioOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    nome: str
    email: str
    nickname: str | None = None
    cep: str | None = None
    cidade: str | None = None
    estado: str | None = None
    cargo: str | None = None
    foto_url: str | None = None
    perfil_acesso: str
    cid_macon: str | None = None
    status: str
    loja_id: UUID | None = None
    grau: str | None = None


PERFIS_VALIDOS = ("admin", "veneravel_mestre", "membro", "visitante")

SENHA_TAMANHO_MINIMO = 8


def validar_senha_forte(senha: str) -> str:
    """Exige mínimo de 8 caracteres, com maiúscula, minúscula, número e
    caractere especial.

    Vale para definição e troca de senha, mas deliberadamente NÃO para o
    login: quem tem uma senha antiga fora da política precisa conseguir
    entrar para poder trocá-la.

    A mensagem lista tudo que falta de uma vez, em vez de revelar um
    problema por tentativa.
    """
    faltando = []
    if len(senha) < SENHA_TAMANHO_MINIMO:
        faltando.append(f"{SENHA_TAMANHO_MINIMO} caracteres")
    if not any(c.isupper() for c in senha):
        faltando.append("1 letra maiúscula")
    if not any(c.islower() for c in senha):
        faltando.append("1 letra minúscula")
    if not any(c.isdigit() for c in senha):
        faltando.append("1 número")
    # Especial = qualquer coisa que não seja letra nem número. Espaço não
    # conta, senão "Senha 1" passaria sem nenhum símbolo de verdade.
    if not any((not c.isalnum()) and (not c.isspace()) for c in senha):
        faltando.append("1 caractere especial")

    if faltando:
        raise ValueError("A senha precisa ter no mínimo: " + ", ".join(faltando))
    return senha

# Graus simbólicos, do menor para o maior. A ordem importa: a comparação de
# índice nesta tupla é o que decide se um obreiro pode assistir a uma sessão
# (ver `pode_assistir_sessao`).
GRAUS_MACONICOS = ("Aprendiz", "Companheiro", "Mestre")

# Cargos da Loja (Administração). Texto livre não serve aqui porque o cargo
# aparece em relatórios e na prancha de visita.
CARGOS_MACONICOS = (
    "Venerável Mestre",
    "Primeiro Vigilante",
    "Segundo Vigilante",
    "Orador",
    "Secretário",
    "Tesoureiro",
    "Chanceler",
    "Mestre de Cerimônias",
    "Hospitaleiro",
    "Cobridor",
    "Sem cargo",
)


def numero_do_grau(grau: str | None) -> int:
    """Numeração dos graus simbólicos: 1 Aprendiz, 2 Companheiro, 3 Mestre.
    Grau desconhecido ou ausente vale 1 — o mais restritivo."""
    if grau not in GRAUS_MACONICOS:
        return 1
    return GRAUS_MACONICOS.index(grau) + 1


def pode_acessar_grau(grau_obreiro: str | None, grau_alvo: str) -> bool:
    """Regra única de acesso por grau em todo o app: o obreiro alcança tudo
    do seu grau para baixo. Um Mestre (3) acessa 1, 2 e 3; um Companheiro
    (2) acessa 1 e 2; um Aprendiz (1) só o 1.

    Vale tanto para a sessão que ele pode visitar quanto para o material de
    estudo que pode abrir — por isso mora aqui, e não em um dos routers."""
    return numero_do_grau(grau_obreiro) >= numero_do_grau(grau_alvo)


def pode_assistir_sessao(grau_obreiro: str | None, grau_sessao: str) -> bool:
    """Um obreiro só entra em sessão de grau igual ou inferior ao seu: um
    Aprendiz não assiste a sessão de Companheiro nem de Mestre."""
    return pode_acessar_grau(grau_obreiro, grau_sessao)


class UsuarioIn(BaseModel):
    nome: str
    email: EmailStr
    nickname: str | None = None
    senha: str
    perfil_acesso: str  # admin | veneravel_mestre | membro | visitante
    loja_id: UUID | None = None
    cargo: str | None = None
    cep: str | None = None
    cidade: str | None = None
    estado: str | None = None
    cid_macon: str | None = None
    foto_url: str | None = None
    grau: str | None = None

    @field_validator("senha")
    @classmethod
    def _senha_forte(cls, v: str) -> str:
        return validar_senha_forte(v)


class UsuarioPhotoUpdate(BaseModel):
    foto_url: str


class UsuarioUpdate(BaseModel):
    """Todos os campos são opcionais: só os enviados são alterados."""

    nome: str | None = None
    email: EmailStr | None = None
    nickname: str | None = None
    nova_senha: str | None = None
    perfil_acesso: str | None = None
    loja_id: UUID | None = None
    cargo: str | None = None
    cep: str | None = None
    cidade: str | None = None
    estado: str | None = None
    cid_macon: str | None = None
    foto_url: str | None = None
    grau: str | None = None
    status: str | None = None

    @field_validator("nova_senha")
    @classmethod
    def _senha_forte(cls, v: str | None) -> str | None:
        # Campo opcional: só valida quando o admin de fato está trocando a
        # senha. Vazio significa "manter a atual".
        return v if v is None else validar_senha_forte(v)


class EventoOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    titulo: str
    descricao: str
    data: date
    hora: time
    local: str
    cep: str | None = None
    cidade: str | None = None
    estado: str | None = None
    limite_participantes: int | None = None
    tipo: str
    organizador_id: UUID
    organizador: UsuarioOut
    status: str
    aprovado_por_id: UUID | None = None
    aprovado_por: UsuarioOut | None = None
    aprovado_em: datetime | None = None
    motivo_rejeicao: str | None = None
    ata: str | None = None
    # Status do ciclo de vida da reunião (agendada/cancelada/finalizada),
    # distinto do `status` acima (que é sobre aprovação).
    status_reuniao: str = "agendada"
    finalizada_em: datetime | None = None
    # Presença do próprio usuário logado neste evento (RSVP), não persistida
    # no modelo — calculada na hora de montar a resposta.
    minha_presenca: str | None = None


STATUS_REUNIAO_VALIDOS = ("agendada", "cancelada", "finalizada")


class StatusReuniaoIn(BaseModel):
    status_reuniao: str  # agendada | cancelada | finalizada


class EventoIn(BaseModel):
    titulo: str
    descricao: str
    data: date
    hora: time
    local: str
    cep: str | None = None
    cidade: str | None = None
    estado: str | None = None
    limite_participantes: int | None = None
    tipo: str = "reuniao_ordinaria"
    organizador_id: UUID


class EventoUpdate(BaseModel):
    """Todos os campos são opcionais: só os enviados são alterados."""

    titulo: str | None = None
    descricao: str | None = None
    data: date | None = None
    hora: time | None = None
    local: str | None = None
    cep: str | None = None
    cidade: str | None = None
    estado: str | None = None
    limite_participantes: int | None = None
    tipo: str | None = None
    organizador_id: UUID | None = None
    ata: str | None = None


class EventoRejectIn(BaseModel):
    motivo: str | None = None


STATUS_PRESENCA_VALIDOS = ("Presente", "Falta Justificada", "Falta Não Justificada")


class PresencaOut(BaseModel):
    usuario: UsuarioOut
    status: str | None = None  # None = ainda não registrado


class PresencaUpdate(BaseModel):
    status: str  # Presente | Falta Justificada | Falta Não Justificada


class NotificacaoOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    evento_id: UUID | None = None
    evento: EventoOut | None = None
    tipo: str
    mensagem: str
    lida: bool
    criado_em: datetime


class MensalidadeOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    usuario_id: UUID
    mes_referencia: str
    valor: float
    status: str
    data_pagamento: datetime | None = None


class AvisoOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    titulo: str
    conteudo: str
    autor_id: UUID
    data_publicacao: datetime


class ComentarioOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    post_id: UUID
    conteudo: str
    criado_em: datetime
    autor: UsuarioOut


class ComentarioIn(BaseModel):
    conteudo: str


class SocialPostIn(BaseModel):
    conteudo: str
    imagem_url: str | None = None
    evento_id: UUID | None = None


class SocialPostUpdate(BaseModel):
    """Todos os campos são opcionais: só os enviados são alterados."""

    conteudo: str | None = None
    imagem_url: str | None = None


class SocialPostOut(BaseModel):
    id: UUID
    usuario_id: UUID
    evento_id: UUID | None = None
    conteudo: str
    imagem_url: str | None = None
    data_publicacao: datetime
    autor: UsuarioOut
    curtidas_count: int
    curtido_por_mim: bool
    comentarios_count: int


class LikeToggleOut(BaseModel):
    curtidas_count: int
    curtido_por_mim: bool


class LancamentoFinanceiroOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    loja_id: UUID
    evento_id: UUID | None = None
    usuario_id: UUID | None = None
    usuario: UsuarioOut | None = None
    criado_por_id: UUID
    tipo: str
    categoria: str
    descricao: str
    valor: float
    status: str
    data_vencimento: date
    data_pagamento: datetime | None = None
    comprovante_url: str | None = None
    motivo_rejeicao: str | None = None
    aprovado_por_id: UUID | None = None
    aprovado_por: UsuarioOut | None = None
    criado_em: datetime
    parcela_grupo_id: UUID | None = None
    parcela_numero: int | None = None
    parcela_total: int | None = None


# Categoria que, quando é uma receita, exige vínculo com um usuário
# cadastrado (a mensalidade é sempre de alguém específico).
CATEGORIA_MENSALIDADE = "Mensalidades"


class LancamentoFinanceiroIn(BaseModel):
    tipo: str  # receita | despesa
    categoria: str
    descricao: str
    valor: float
    data_vencimento: date
    evento_id: UUID | None = None
    usuario_id: UUID | None = None
    comprovante_url: str | None = None


class LancamentoFinanceiroUpdate(BaseModel):
    status: str  # pago | recebido | pendente


class ReprovarComprovanteIn(BaseModel):
    motivo: str | None = None


class ParcelasMensalidadeIn(BaseModel):
    usuario_id: UUID
    descricao: str
    valor: float
    quantidade_parcelas: int
    mes_inicio: date  # vencimento da 1ª parcela; as seguintes somam 1 mês
    categoria: str = CATEGORIA_MENSALIDADE
    evento_id: UUID | None = None


class FinanceSummaryOut(BaseModel):
    total_receitas: float
    total_despesas: float
    saldo: float
    total_a_pagar: float
    total_a_receber: float


class CategoriaSummaryOut(BaseModel):
    tipo: str
    categoria: str
    total: float


class FinanceDashboardOut(BaseModel):
    total_receitas: float
    total_despesas: float
    saldo: float
    total_a_pagar: float
    total_a_receber: float
    por_categoria: list[CategoriaSummaryOut]


class ConviteOut(BaseModel):
    token: str
    loja_id: UUID
    loja_nome: str


class ConviteInfoOut(BaseModel):
    loja_id: UUID
    loja_nome: str


class LojaPublicOut(BaseModel):
    """Versão enxuta de LojaOut usada no seletor de loja do
    cadastro externo (endpoint público, sem autenticação)."""

    model_config = ConfigDict(from_attributes=True)

    id: UUID
    nome: str
    numero: int


class ConviteRegisterIn(BaseModel):
    nome: str
    email: EmailStr
    nickname: str | None = None
    senha: str
    cep: str | None = None
    cidade: str | None = None
    estado: str | None = None
    # Permite trocar a loja sugerido pelo convite por outro qualquer,
    # já que a tela de cadastro externo agora mostra um seletor.
    loja_id: UUID | None = None

    @field_validator("senha")
    @classmethod
    def _senha_forte(cls, v: str) -> str:
        return validar_senha_forte(v)


class AtaReuniaoOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    evento_id: UUID
    loja_id: UUID
    audio_url: str | None = None
    status: str  # pendente | processando | concluido | erro
    erro_msg: str | None = None
    iniciado_por_id: UUID | None = None
    iniciado_por: UsuarioOut | None = None
    transcricao: str | None = None
    ata: str | None = None
    resumo_executivo: str | None = None
    decisoes: str | None = None
    pendencias: str | None = None
    tarefas: str | None = None
    proximos_eventos: str | None = None
    aprovada: bool
    aprovada_por_id: UUID | None = None
    aprovada_por: UsuarioOut | None = None
    aprovada_em: datetime | None = None
    criado_em: datetime
    atualizado_em: datetime
    # Dados do evento, para exibir na busca sem uma chamada extra.
    evento_titulo: str | None = None
    evento_data: date | None = None


class AtaReuniaoUpdate(BaseModel):
    """Edição manual dos artefatos gerados pela IA. Todos opcionais."""

    ata: str | None = None
    resumo_executivo: str | None = None
    decisoes: str | None = None
    pendencias: str | None = None
    tarefas: str | None = None
    proximos_eventos: str | None = None
    transcricao: str | None = None


CATEGORIAS_SERVICO = (
    "Advocacia",
    "Arquitetura",
    "Contabilidade",
    "Design",
    "Educação/Aulas particulares",
    "Elétrica",
    "Encanamento/Hidráulica",
    "Engenharia Civil",
    "Estética/Beleza",
    "Fotografia",
    "Marketing/Publicidade",
    "Mecânica automotiva",
    "Medicina",
    "Odontologia",
    "Pintura/Reformas",
    "Programação/TI",
    "Saúde/Terapias",
    "Outros",
)


class ServicoOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    usuario_id: UUID
    usuario: UsuarioOut
    categoria: str
    titulo: str
    descricao: str
    contato: str
    ativo: bool
    criado_em: datetime
    # Calculados na resposta (não persistidos no modelo), para dar contexto
    # de qual loja o Maçon pertence sem uma chamada extra no cliente.
    loja_nome: str | None = None
    loja_logo_url: str | None = None


class ServicoIn(BaseModel):
    categoria: str
    titulo: str
    descricao: str
    contato: str


class ServicoUpdate(BaseModel):
    """Todos os campos são opcionais: só os enviados são alterados."""

    categoria: str | None = None
    titulo: str | None = None
    descricao: str | None = None
    contato: str | None = None
    ativo: bool | None = None


## Aba Visita ##################################################################

RITOS_MACONICOS = (
    "Rito Escocês Antigo e Aceito",
    "Rito de York",
    "Rito Brasileiro",
    "Rito Moderno / Francês",
    "Rito Escocês Retificado",
    "Rito Adonhiramita",
    "Rito de Schröder",
    "Outro",
)

POTENCIAS_MACONICAS = (
    "GOB - Grande Oriente do Brasil",
    "GLMEB - Grande Loja Maçônica",
    "COMAB - Confederação da Maçonaria Simbólica do Brasil",
    "Grande Oriente Independente",
    "Potência estrangeira",
    "Outra",
)

TIPOS_SESSAO = (
    "Ordinária",
    "Magna",
    "Magna de Iniciação",
    "Magna de Elevação",
    "Magna de Exaltação",
    "Magna de Posse",
    "Branca",
    "Branca Fechada",
    "Pública",
    "Fúnebre",
)

# Siglas das 27 unidades federativas — o oriente de uma Loja brasileira tem
# de cair em uma delas. Lojas fora do Brasil usam `pais` != "Brasil" e ficam
# livres desta checagem.
UFS_BRASIL = (
    "AC", "AL", "AP", "AM", "BA", "CE", "DF", "ES", "GO", "MA", "MT", "MS",
    "MG", "PA", "PB", "PR", "PE", "PI", "RJ", "RN", "RS", "RO", "RR", "SC",
    "SP", "SE", "TO",
)


class LojaExternaOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    nome: str
    numero: int
    oriente: str
    estado: str
    pais: str
    rito: str
    potencia: str
    endereco: str | None = None
    funcionamento: str | None = None
    observacoes: str | None = None
    criado_em: datetime
    # Calculado na resposta: quantas visitas o usuário logado já fez a esta
    # Loja, para a lista poder mostrar "já visitada" sem uma chamada extra.
    total_visitas: int = 0


class LojaExternaIn(BaseModel):
    nome: str = Field(min_length=3, max_length=120)
    numero: int = Field(gt=0, le=99999)
    oriente: str = Field(min_length=2, max_length=80)
    estado: str = Field(min_length=2, max_length=2)
    pais: str = "Brasil"
    rito: str
    potencia: str
    endereco: str | None = Field(default=None, max_length=200)
    funcionamento: str | None = Field(default=None, max_length=120)
    observacoes: str | None = None

    @field_validator("nome", "oriente")
    @classmethod
    def _sem_espacos_sobrando(cls, v: str) -> str:
        return " ".join(v.split())

    @field_validator("estado")
    @classmethod
    def _uf_maiuscula(cls, v: str) -> str:
        return v.strip().upper()

    @field_validator("rito")
    @classmethod
    def _rito_valido(cls, v: str) -> str:
        if v not in RITOS_MACONICOS:
            raise ValueError(f"Rito deve ser um de: {', '.join(RITOS_MACONICOS)}")
        return v

    @field_validator("potencia")
    @classmethod
    def _potencia_valida(cls, v: str) -> str:
        if v not in POTENCIAS_MACONICAS:
            raise ValueError(f"Potência deve ser uma de: {', '.join(POTENCIAS_MACONICAS)}")
        return v

    @model_validator(mode="after")
    def _uf_coerente_com_pais(self):
        """Só exigimos UF brasileira quando a Loja é do Brasil — para uma
        Loja estrangeira o campo guarda a província/estado local."""
        if self.pais.strip().lower() == "brasil" and self.estado not in UFS_BRASIL:
            raise ValueError(f"UF inválida: {self.estado}")
        return self


class LojaExternaUpdate(BaseModel):
    """Todos os campos são opcionais: só os enviados são alterados."""

    nome: str | None = Field(default=None, min_length=3, max_length=120)
    numero: int | None = Field(default=None, gt=0, le=99999)
    oriente: str | None = Field(default=None, min_length=2, max_length=80)
    estado: str | None = Field(default=None, min_length=2, max_length=2)
    pais: str | None = None
    rito: str | None = None
    potencia: str | None = None
    endereco: str | None = Field(default=None, max_length=200)
    funcionamento: str | None = Field(default=None, max_length=120)
    observacoes: str | None = None


# Teto de fotos por relatório: segura o tamanho do PDF e a cota do Storage.
MAX_FOTOS_POR_VISITA = 5


class VisitaFotoOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    url: str
    legenda: str | None = None
    criado_em: datetime


class VisitaFotoIn(BaseModel):
    url: str = Field(max_length=500)
    legenda: str | None = Field(default=None, max_length=140)


class VisitaFinalizarIn(BaseModel):
    """Dados exigidos para encerrar o relatório. Anfitrião e relato são
    obrigatórios aqui — sem eles o relatório não teria o que contar."""

    anfitriao: str = Field(min_length=3, max_length=120)
    anfitriao_cargo: str | None = Field(default=None, max_length=60)
    relato: str = Field(min_length=20)

    @field_validator("anfitriao", "relato")
    @classmethod
    def _sem_espacos_sobrando(cls, v: str) -> str:
        return " ".join(v.split())

    @field_validator("anfitriao_cargo")
    @classmethod
    def _cargo_valido(cls, v: str | None) -> str | None:
        """O anfitrião é da Loja visitada, mas o cargo segue o mesmo
        vocabulário maçônico usado no resto do app."""
        if v and v not in CARGOS_MACONICOS:
            raise ValueError(f"Cargo deve ser um de: {', '.join(CARGOS_MACONICOS)}")
        return v


class VisitaOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    usuario_id: UUID
    usuario: UsuarioOut
    loja_externa_id: UUID
    loja_externa: LojaExternaOut
    data: date
    grau_sessao: str
    tipo_sessao: str
    comprovante_url: str | None = None
    observacoes: str | None = None
    criado_em: datetime
    status: str = "aberta"
    finalizada_em: datetime | None = None
    anfitriao: str | None = None
    anfitriao_cargo: str | None = None
    relato: str | None = None
    fotos: list[VisitaFotoOut] = []


class VisitaIn(BaseModel):
    loja_externa_id: UUID
    data: date
    grau_sessao: str
    tipo_sessao: str
    comprovante_url: str | None = None
    observacoes: str | None = None

    @field_validator("data")
    @classmethod
    def _nao_pode_ser_futura(cls, v: date) -> date:
        """Visita é registro do que já aconteceu — agendamento de visita
        futura é papel da agenda, não desta aba."""
        if v > date.today():
            raise ValueError("A data da visita não pode estar no futuro")
        return v

    @field_validator("grau_sessao")
    @classmethod
    def _grau_valido(cls, v: str) -> str:
        if v not in GRAUS_MACONICOS:
            raise ValueError(f"Grau da sessão deve ser um de: {', '.join(GRAUS_MACONICOS)}")
        return v

    @field_validator("tipo_sessao")
    @classmethod
    def _tipo_valido(cls, v: str) -> str:
        if v not in TIPOS_SESSAO:
            raise ValueError(f"Tipo de sessão deve ser um de: {', '.join(TIPOS_SESSAO)}")
        return v

    @model_validator(mode="after")
    def _sessao_coerente_com_grau(self):
        """Sessão Pública e Branca são abertas a profanos, então não têm
        grau de trabalho — o app grava "Aprendiz" nelas para manter o campo
        preenchido, e qualquer outro grau seria contraditório."""
        if self.tipo_sessao in ("Pública", "Branca", "Branca Fechada") and self.grau_sessao != "Aprendiz":
            raise ValueError(
                f"Sessão {self.tipo_sessao} não trabalha em grau — registre como Aprendiz"
            )
        return self


class VisitaUpdate(BaseModel):
    """Todos os campos são opcionais: só os enviados são alterados."""

    data: date | None = None
    grau_sessao: str | None = None
    tipo_sessao: str | None = None
    comprovante_url: str | None = None
    observacoes: str | None = None


class VisitaOpcoes(BaseModel):
    """Listas que alimentam os selects do formulário de visita, servidas de
    uma vez só para o app não precisar de quatro chamadas."""

    ritos: list[str]
    potencias: list[str]
    tipos_sessao: list[str]
    graus: list[str]


## Estudos e Aprendizagem ######################################################

TIPOS_MATERIAL = (
    "Prancha",
    "Ritual",
    "Instrução",
    "Livro",
    "Apostila",
    "Vídeo",
    "Áudio",
    "Link",
    "Outro",
)


class GrauInfo(BaseModel):
    """Um grau simbólico com seu número (1, 2, 3) e se o usuário logado o
    alcança — o app usa isso para montar o filtro e travar o que não pode."""

    numero: int
    nome: str
    liberado: bool


class MaterialEstudoOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    loja_id: UUID
    grau: str
    tipo: str
    titulo: str
    descricao: str | None = None
    conteudo: str | None = None
    arquivo_url: str | None = None
    ativo: bool
    criado_por_id: UUID | None = None
    criado_por: UsuarioOut | None = None
    criado_em: datetime
    atualizado_em: datetime
    # Calculado na resposta a partir de `grau`, para a lista poder agrupar
    # por "Grau 1/2/3" sem reimplementar a numeração no cliente.
    grau_numero: int = 1


class MaterialEstudoIn(BaseModel):
    grau: str
    tipo: str
    titulo: str = Field(min_length=3, max_length=160)
    descricao: str | None = None
    conteudo: str | None = None
    arquivo_url: str | None = Field(default=None, max_length=500)

    @field_validator("titulo")
    @classmethod
    def _sem_espacos_sobrando(cls, v: str) -> str:
        return " ".join(v.split())

    @field_validator("grau")
    @classmethod
    def _grau_valido(cls, v: str) -> str:
        if v not in GRAUS_MACONICOS:
            raise ValueError(f"Grau deve ser um de: {', '.join(GRAUS_MACONICOS)}")
        return v

    @field_validator("tipo")
    @classmethod
    def _tipo_valido(cls, v: str) -> str:
        if v not in TIPOS_MATERIAL:
            raise ValueError(f"Tipo deve ser um de: {', '.join(TIPOS_MATERIAL)}")
        return v

    @model_validator(mode="after")
    def _precisa_de_algum_conteudo(self):
        """Um material sem texto nem arquivo/link é uma casca vazia: só o
        título apareceria na lista, sem nada para o obreiro estudar."""
        if not (self.conteudo or "").strip() and not (self.arquivo_url or "").strip():
            raise ValueError("Informe o conteúdo do material ou um arquivo/link")
        return self


class MaterialEstudoUpdate(BaseModel):
    """Todos os campos são opcionais: só os enviados são alterados."""

    grau: str | None = None
    tipo: str | None = None
    titulo: str | None = Field(default=None, min_length=3, max_length=160)
    descricao: str | None = None
    conteudo: str | None = None
    arquivo_url: str | None = Field(default=None, max_length=500)
    ativo: bool | None = None


class EstudoOpcoes(BaseModel):
    """Listas do formulário de material, mais os graus já marcados com o que
    o usuário logado alcança."""

    tipos: list[str]
    graus: list[GrauInfo]
    meu_grau: str
    meu_grau_numero: int
    pode_publicar: bool


Token.model_rebuild()
