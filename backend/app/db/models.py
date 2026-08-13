from sqlalchemy import Column, String, Integer, Text, Boolean, ForeignKey, DateTime, Date, Time, Float, UniqueConstraint
from sqlalchemy.orm import declarative_base, relationship
from sqlalchemy.dialects.postgresql import UUID
import uuid
from datetime import datetime

Base = declarative_base()

class Loja(Base):
    __tablename__ = "lojas"
    
    id = Column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    nome = Column(String, nullable=False)
    numero = Column(Integer, nullable=False, unique=True)
    cep = Column(String, nullable=True)
    cidade = Column(String, nullable=False)
    estado = Column(String, nullable=False)
    historia = Column(Text, nullable=True)
    contatos = Column(Text, nullable=True)
    logo_url = Column(String, nullable=True)
    criado_em = Column(DateTime, default=datetime.utcnow)

    usuarios = relationship("Usuario", back_populates="loja")
    eventos = relationship("Evento", back_populates="loja")

class Usuario(Base):
    __tablename__ = "usuarios"
    
    id = Column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    loja_id = Column(UUID(as_uuid=True), ForeignKey("lojas.id"), nullable=True)
    nome = Column(String, nullable=False)
    email = Column(String, nullable=False, unique=True, index=True)
    nickname = Column(String, nullable=True, unique=True, index=True)
    senha_hash = Column(String, nullable=False)
    cep = Column(String, nullable=True)
    cidade = Column(String, nullable=True)
    estado = Column(String, nullable=True)
    cargo = Column(String, nullable=True)
    foto_url = Column(String, nullable=True)
    perfil_acesso = Column(String, default="membro") # admin, veneravel_mestre, membro, visitante
    cid_macon = Column(String, nullable=True)
    # Grau simbólico do obreiro: Aprendiz, Companheiro ou Mestre. Governa o
    # que ele pode fazer no app — em especial, a quais sessões pode assistir
    # como visitante (ver validação em routers/visitas.py).
    grau = Column(String, default="Aprendiz")
    status = Column(String, default="Ativo")
    criado_em = Column(DateTime, default=datetime.utcnow)

    loja = relationship("Loja", back_populates="usuarios")
    presencas = relationship("Presenca", back_populates="usuario")
    mensalidades = relationship("Mensalidade", back_populates="usuario")
    posts = relationship("SocialPost", back_populates="autor")

class Evento(Base):
    __tablename__ = "eventos"
    
    id = Column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    loja_id = Column(UUID(as_uuid=True), ForeignKey("lojas.id"))
    organizador_id = Column(UUID(as_uuid=True), ForeignKey("usuarios.id"))
    titulo = Column(String, nullable=False)
    descricao = Column(Text, nullable=False)
    data = Column(Date, nullable=False)
    hora = Column(Time, nullable=False)
    local = Column(String, nullable=False)
    cep = Column(String, nullable=True)
    cidade = Column(String, nullable=True)
    estado = Column(String, nullable=True)
    limite_participantes = Column(Integer, nullable=True)
    tipo = Column(String, nullable=False) # reuniao_ordinaria, magna, etc.
    ata = Column(Text, nullable=True)
    criado_em = Column(DateTime, default=datetime.utcnow)

    status = Column(String, default="pendente")  # pendente, aprovado, rejeitado
    aprovado_por_id = Column(UUID(as_uuid=True), ForeignKey("usuarios.id"), nullable=True)
    aprovado_em = Column(DateTime, nullable=True)
    motivo_rejeicao = Column(Text, nullable=True)

    # Status do ciclo de vida da reunião em si (distinto do `status` acima,
    # que é sobre aprovação do Venerável Mestre). Uma vez "finalizada",
    # não pode mais mudar de status.
    status_reuniao = Column(String, default="agendada")  # agendada, cancelada, finalizada
    # Preenchido no momento exato em que a reunião é marcada como
    # finalizada — usado como "horário fim" na ata exportada em PDF.
    finalizada_em = Column(DateTime, nullable=True)

    loja = relationship("Loja", back_populates="eventos")
    organizador = relationship("Usuario", foreign_keys=[organizador_id])
    aprovado_por = relationship("Usuario", foreign_keys=[aprovado_por_id])
    presencas = relationship("Presenca", back_populates="evento")

class Presenca(Base):
    __tablename__ = "presencas"
    
    id = Column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    evento_id = Column(UUID(as_uuid=True), ForeignKey("eventos.id"))
    usuario_id = Column(UUID(as_uuid=True), ForeignKey("usuarios.id"))
    status = Column(String, nullable=False) # Presente, Falta Justificada, Falta Não Justificada
    
    evento = relationship("Evento", back_populates="presencas")
    usuario = relationship("Usuario", back_populates="presencas")

class Mensalidade(Base):
    __tablename__ = "mensalidades"
    
    id = Column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    usuario_id = Column(UUID(as_uuid=True), ForeignKey("usuarios.id"))
    mes_referencia = Column(String, nullable=False) # "MM/YYYY"
    valor = Column(Float, nullable=False)
    status = Column(String, default="Pendente") # Pendente, Pago
    data_pagamento = Column(DateTime, nullable=True)
    
    usuario = relationship("Usuario", back_populates="mensalidades")

class Aviso(Base):
    __tablename__ = "avisos"
    
    id = Column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    titulo = Column(String, nullable=False)
    conteudo = Column(Text, nullable=False)
    autor_id = Column(UUID(as_uuid=True), ForeignKey("usuarios.id"))
    data_publicacao = Column(DateTime, default=datetime.utcnow)
    
    autor = relationship("Usuario")

class SocialPost(Base):
    __tablename__ = "social_posts"

    id = Column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    usuario_id = Column(UUID(as_uuid=True), ForeignKey("usuarios.id"))
    evento_id = Column(UUID(as_uuid=True), ForeignKey("eventos.id"), nullable=True)
    conteudo = Column(Text, nullable=False)
    imagem_url = Column(String, nullable=True)
    data_publicacao = Column(DateTime, default=datetime.utcnow)

    autor = relationship("Usuario", back_populates="posts")
    evento = relationship("Evento")
    curtidas = relationship(
        "PostLike", back_populates="post", cascade="all, delete-orphan"
    )
    comentarios = relationship(
        "Comentario",
        back_populates="post",
        cascade="all, delete-orphan",
        order_by="Comentario.criado_em",
    )


class PostLike(Base):
    __tablename__ = "post_likes"

    id = Column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    post_id = Column(UUID(as_uuid=True), ForeignKey("social_posts.id"))
    usuario_id = Column(UUID(as_uuid=True), ForeignKey("usuarios.id"))
    criado_em = Column(DateTime, default=datetime.utcnow)

    post = relationship("SocialPost", back_populates="curtidas")
    usuario = relationship("Usuario")


class Comentario(Base):
    __tablename__ = "comentarios"

    id = Column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    post_id = Column(UUID(as_uuid=True), ForeignKey("social_posts.id"))
    usuario_id = Column(UUID(as_uuid=True), ForeignKey("usuarios.id"))
    conteudo = Column(Text, nullable=False)
    criado_em = Column(DateTime, default=datetime.utcnow)

    post = relationship("SocialPost", back_populates="comentarios")
    autor = relationship("Usuario")


class Notificacao(Base):
    __tablename__ = "notificacoes"

    id = Column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    usuario_id = Column(UUID(as_uuid=True), ForeignKey("usuarios.id"))
    evento_id = Column(UUID(as_uuid=True), ForeignKey("eventos.id"), nullable=True)
    tipo = Column(String, nullable=False)  # confirmar_presenca, aviso, etc.
    mensagem = Column(Text, nullable=False)
    lida = Column(Boolean, default=False)
    criado_em = Column(DateTime, default=datetime.utcnow)

    usuario = relationship("Usuario")
    evento = relationship("Evento")


class AtaReuniao(Base):
    """Assistente Inteligente de Atas: guarda o áudio de uma reunião
    (evento), a transcrição gerada pelo Faster-Whisper e os artefatos
    gerados pela API da Groq. Fica vinculada 1-para-1 a um evento."""

    __tablename__ = "atas_reuniao"

    id = Column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    evento_id = Column(UUID(as_uuid=True), ForeignKey("eventos.id"), unique=True)
    loja_id = Column(UUID(as_uuid=True), ForeignKey("lojas.id"))
    criado_por_id = Column(UUID(as_uuid=True), ForeignKey("usuarios.id"))
    # Quem de fato clicou em "iniciar gravação" desta vez — pode ser
    # diferente do organizador do evento (ex.: Venerável Mestre ou admin
    # gravando no lugar dele). Atualizado a cada novo envio de áudio.
    iniciado_por_id = Column(UUID(as_uuid=True), ForeignKey("usuarios.id"), nullable=True)

    audio_url = Column(String, nullable=True)
    # pendente (áudio enviado, ainda não processado) | processando |
    # concluido | erro
    status = Column(String, default="pendente")
    erro_msg = Column(Text, nullable=True)

    # Artefatos: a transcrição bruta e os 6 documentos gerados pela IA.
    # Todos são texto editável (markdown/bullets), permitindo revisão manual.
    transcricao = Column(Text, nullable=True)
    ata = Column(Text, nullable=True)
    resumo_executivo = Column(Text, nullable=True)
    decisoes = Column(Text, nullable=True)
    pendencias = Column(Text, nullable=True)
    tarefas = Column(Text, nullable=True)  # tarefas com responsáveis
    proximos_eventos = Column(Text, nullable=True)

    aprovada = Column(Boolean, default=False)
    aprovada_por_id = Column(UUID(as_uuid=True), ForeignKey("usuarios.id"), nullable=True)
    aprovada_em = Column(DateTime, nullable=True)

    criado_em = Column(DateTime, default=datetime.utcnow)
    atualizado_em = Column(DateTime, default=datetime.utcnow)

    evento = relationship("Evento")
    loja = relationship("Loja")
    criado_por = relationship("Usuario", foreign_keys=[criado_por_id])
    iniciado_por = relationship("Usuario", foreign_keys=[iniciado_por_id])
    aprovada_por = relationship("Usuario", foreign_keys=[aprovada_por_id])


class LancamentoFinanceiro(Base):
    __tablename__ = "lancamentos_financeiros"

    id = Column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    loja_id = Column(UUID(as_uuid=True), ForeignKey("lojas.id"))
    evento_id = Column(UUID(as_uuid=True), ForeignKey("eventos.id"), nullable=True)
    usuario_id = Column(UUID(as_uuid=True), ForeignKey("usuarios.id"), nullable=True)
    criado_por_id = Column(UUID(as_uuid=True), ForeignKey("usuarios.id"))
    tipo = Column(String, nullable=False)  # receita, despesa
    categoria = Column(String, nullable=False)
    descricao = Column(Text, nullable=False)
    valor = Column(Float, nullable=False)
    status = Column(String, default="pendente")  # pendente, aguardando_aprovacao, pago, recebido
    data_vencimento = Column(Date, nullable=False)
    data_pagamento = Column(DateTime, nullable=True)
    comprovante_url = Column(String, nullable=True)
    # Preenchido quando o Mestre/Admin reprova o comprovante anexado pelo
    # Maçon — o lançamento volta para "pendente" para um novo envio.
    motivo_rejeicao = Column(Text, nullable=True)
    aprovado_por_id = Column(UUID(as_uuid=True), ForeignKey("usuarios.id"), nullable=True)
    criado_em = Column(DateTime, default=datetime.utcnow)

    # Quando a receita é gerada como um plano de mensalidades (várias
    # parcelas de uma vez), todas as parcelas compartilham o mesmo
    # `parcela_grupo_id`; `parcela_numero`/`parcela_total` guardam a posição
    # de cada uma (ex.: "3/12") só para exibição.
    parcela_grupo_id = Column(UUID(as_uuid=True), nullable=True)
    parcela_numero = Column(Integer, nullable=True)
    parcela_total = Column(Integer, nullable=True)

    loja = relationship("Loja")
    evento = relationship("Evento")
    usuario = relationship("Usuario", foreign_keys=[usuario_id])
    criado_por = relationship("Usuario", foreign_keys=[criado_por_id])
    aprovado_por = relationship("Usuario", foreign_keys=[aprovado_por_id])


class ServicoProfissional(Base):
    """Aba Network: serviços que um Maçon oferece (ex.: Engenharia
    Civil, Arquitetura, Odontologia) para outros membros da rede — visível
    a todas as lojas, não só ao próprio."""

    __tablename__ = "servicos_profissionais"

    id = Column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    usuario_id = Column(UUID(as_uuid=True), ForeignKey("usuarios.id"), nullable=False)
    categoria = Column(String, nullable=False)
    titulo = Column(String, nullable=False)
    descricao = Column(Text, nullable=False)
    contato = Column(String, nullable=False)
    ativo = Column(Boolean, default=True)
    criado_em = Column(DateTime, default=datetime.utcnow)

    usuario = relationship("Usuario")


class MaterialEstudo(Base):
    """Acervo de estudos da Loja, organizado por grau simbólico.

    O grau aqui é o *piso* de acesso, não um rótulo: um material de grau
    Aprendiz é visível a todos, e um de grau Mestre só a Mestres. Como o
    acervo é da Loja (e não global), `loja_id` nunca é nulo — quem publica
    precisa estar vinculado a uma Loja."""

    __tablename__ = "materiais_estudo"

    id = Column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    loja_id = Column(UUID(as_uuid=True), ForeignKey("lojas.id"), nullable=False)
    # Grau mínimo para ver o material: Aprendiz, Companheiro ou Mestre.
    grau = Column(String, nullable=False)
    tipo = Column(String, nullable=False)  # Prancha, Ritual, Livro, Vídeo...
    titulo = Column(String, nullable=False)
    descricao = Column(Text, nullable=True)
    # O material pode ser um texto escrito direto no app (`conteudo`), um
    # arquivo enviado ou um link externo (`arquivo_url`) — ou os dois.
    conteudo = Column(Text, nullable=True)
    arquivo_url = Column(String, nullable=True)
    ativo = Column(Boolean, default=True)
    criado_por_id = Column(UUID(as_uuid=True), ForeignKey("usuarios.id"))
    criado_em = Column(DateTime, default=datetime.utcnow)
    atualizado_em = Column(DateTime, default=datetime.utcnow)

    loja = relationship("Loja")
    criado_por = relationship("Usuario")


class LojaExterna(Base):
    """Aba Visita: Loja que NÃO usa o app, cadastrada à mão para servir de
    destino de uma visita. É deliberadamente separada de `Loja` (a Loja do
    próprio obreiro, que é o tenant do sistema): aqui não há usuários,
    eventos nem financeiro — é só um registro de identificação.

    A chave natural de uma Loja é o par (número, potência): duas Lojas
    podem ter o mesmo nome em orientes diferentes, mas a potência não
    repete o número entre suas jurisdicionadas."""

    __tablename__ = "lojas_externas"

    id = Column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    nome = Column(String, nullable=False)
    numero = Column(Integer, nullable=False)
    # Oriente = cidade onde a Loja trabalha, no vocabulário maçônico.
    oriente = Column(String, nullable=False)
    estado = Column(String, nullable=False)
    pais = Column(String, nullable=False, default="Brasil")
    rito = Column(String, nullable=False)
    potencia = Column(String, nullable=False)
    endereco = Column(String, nullable=True)
    # Dia da semana e horário habituais das sessões, texto livre porque
    # varia muito entre Lojas (ex.: "2ª e 4ª quinta-feira, 20h").
    funcionamento = Column(String, nullable=True)
    observacoes = Column(Text, nullable=True)
    criado_por_id = Column(UUID(as_uuid=True), ForeignKey("usuarios.id"))
    criado_em = Column(DateTime, default=datetime.utcnow)

    criado_por = relationship("Usuario")
    visitas = relationship("Visita", back_populates="loja_externa")

    __table_args__ = (
        UniqueConstraint("numero", "potencia", name="uq_loja_externa_numero_potencia"),
    )


class Visita(Base):
    """Registro de uma visita de um obreiro a outra Loja. O histórico de
    visitas é do próprio maçom (ele leva consigo se mudar de Loja), por isso
    a visita se prende ao usuário e não à Loja de origem."""

    __tablename__ = "visitas"

    id = Column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    usuario_id = Column(UUID(as_uuid=True), ForeignKey("usuarios.id"), nullable=False)
    loja_externa_id = Column(
        UUID(as_uuid=True), ForeignKey("lojas_externas.id"), nullable=False
    )
    data = Column(Date, nullable=False)
    # Grau em que a sessão foi aberta: Aprendiz, Companheiro ou Mestre.
    # Um obreiro só pode assistir a sessão de grau igual ou inferior ao seu.
    grau_sessao = Column(String, nullable=False)
    tipo_sessao = Column(String, nullable=False)  # Ordinária, Magna, Branca...
    # Prancha de visita / cartão assinado pelo Chanceler da Loja visitada.
    comprovante_url = Column(String, nullable=True)
    observacoes = Column(Text, nullable=True)
    criado_em = Column(DateTime, default=datetime.utcnow)

    # --- Relatório da visita ---
    # "aberta" enquanto o obreiro ainda monta o relato; "finalizada" quando
    # ele o encerra, o que trava a edição, libera o PDF e torna o relatório
    # visível aos irmãos da própria Loja.
    status = Column(String, default="aberta")  # aberta | finalizada
    finalizada_em = Column(DateTime, nullable=True)
    # Quem recebeu o visitante na Loja visitada. Texto livre porque essa
    # pessoa não é usuária do app — a Loja visitada é externa.
    anfitriao = Column(String, nullable=True)
    anfitriao_cargo = Column(String, nullable=True)
    # O relato escrito de como foi a visita.
    relato = Column(Text, nullable=True)

    usuario = relationship("Usuario")
    loja_externa = relationship("LojaExterna", back_populates="visitas")
    fotos = relationship(
        "VisitaFoto",
        back_populates="visita",
        cascade="all, delete-orphan",
        order_by="VisitaFoto.criado_em",
    )

    __table_args__ = (
        UniqueConstraint(
            "usuario_id", "loja_externa_id", "data", name="uq_visita_usuario_loja_data"
        ),
    )


class VisitaFoto(Base):
    """Foto anexada ao relatório de uma visita (templo, mesa, irmãos).

    Tabela própria, e não uma coluna com lista de URLs, porque cada foto tem
    legenda e ordem próprias e precisa ser removida individualmente enquanto
    o relatório ainda está aberto."""

    __tablename__ = "visita_fotos"

    id = Column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    visita_id = Column(UUID(as_uuid=True), ForeignKey("visitas.id"), nullable=False)
    url = Column(String, nullable=False)
    legenda = Column(String, nullable=True)
    criado_em = Column(DateTime, default=datetime.utcnow)

    visita = relationship("Visita", back_populates="fotos")
