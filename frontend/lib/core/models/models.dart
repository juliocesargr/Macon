/// Mapeia o valor bruto de `perfil_acesso` retornado pela API para um rótulo
/// legível em português, usado sempre que precisamos exibir o tipo de conta.
String tipoContaLabel(String perfilAcesso) {
  switch (perfilAcesso) {
    case 'admin':
      return 'Administrador';
    case 'veneravel_mestre':
      return 'Venerável Mestre';
    case 'membro':
      return 'Membro';
    case 'visitante':
      return 'Visitante';
    default:
      return perfilAcesso;
  }
}

class Usuario {
  final String id;
  final String nome;
  final String email;
  final String? nickname;
  final String? cep;
  final String? cidade;
  final String? estado;
  final String? cargo;
  final String? fotoUrl;
  final String perfilAcesso;
  final String? cidMacon;
  final String status;
  final String? lojaId;

  /// Grau simbólico: Aprendiz, Companheiro ou Mestre. Decide a quais
  /// sessões o obreiro pode registrar visita (ver [podeAssistirSessao]).
  final String? grau;

  Usuario({
    required this.id,
    required this.nome,
    required this.email,
    this.nickname,
    this.cep,
    this.cidade,
    this.estado,
    this.cargo,
    this.fotoUrl,
    required this.perfilAcesso,
    this.cidMacon,
    required this.status,
    this.lojaId,
    this.grau,
  });

  String get tipoContaDescricao => tipoContaLabel(perfilAcesso);

  factory Usuario.fromJson(Map<String, dynamic> json) {
    return Usuario(
      id: json['id'] as String,
      nome: json['nome'] as String,
      email: json['email'] as String,
      nickname: json['nickname'] as String?,
      cep: json['cep'] as String?,
      cidade: json['cidade'] as String?,
      estado: json['estado'] as String?,
      cargo: json['cargo'] as String?,
      fotoUrl: json['foto_url'] as String?,
      perfilAcesso: json['perfil_acesso'] as String,
      cidMacon: json['cid_macon'] as String?,
      status: json['status'] as String,
      lojaId: json['loja_id'] as String?,
      grau: json['grau'] as String?,
    );
  }
}

class Loja {
  final String id;
  final String nome;
  final int numero;
  final String? cep;
  final String cidade;
  final String estado;
  final String? historia;
  final String? contatos;
  final String? logoUrl;

  Loja({
    required this.id,
    required this.nome,
    required this.numero,
    this.cep,
    required this.cidade,
    required this.estado,
    this.historia,
    this.contatos,
    this.logoUrl,
  });

  factory Loja.fromJson(Map<String, dynamic> json) {
    return Loja(
      id: json['id'] as String,
      nome: json['nome'] as String,
      numero: json['numero'] as int,
      cep: json['cep'] as String?,
      cidade: json['cidade'] as String,
      estado: json['estado'] as String,
      historia: json['historia'] as String?,
      contatos: json['contatos'] as String?,
      logoUrl: json['logo_url'] as String?,
    );
  }
}

/// Mapeia o status de aprovação de um evento para um rótulo legível.
String statusEventoLabel(String status) {
  switch (status) {
    case 'aprovado':
      return 'Aprovado';
    case 'rejeitado':
      return 'Rejeitado';
    default:
      return 'Aguardando aprovação';
  }
}

class Evento {
  final String id;
  final String titulo;
  final String descricao;
  final DateTime data;
  final String hora;
  final String local;
  final String? cep;
  final String? cidade;
  final String? estado;
  final int? limiteParticipantes;
  final String tipo;
  final String organizadorId;
  final Usuario organizador;
  final String status; // pendente | aprovado | rejeitado
  final Usuario? aprovadoPor;
  final DateTime? aprovadoEm;
  final String? motivoRejeicao;
  final String? ata;
  final String statusReuniao; // agendada | cancelada | finalizada
  final String? minhaPresenca;

  Evento({
    required this.id,
    required this.titulo,
    required this.descricao,
    required this.data,
    required this.hora,
    required this.local,
    this.cep,
    this.cidade,
    this.estado,
    this.limiteParticipantes,
    required this.tipo,
    required this.organizadorId,
    required this.organizador,
    required this.status,
    this.aprovadoPor,
    this.aprovadoEm,
    this.motivoRejeicao,
    this.ata,
    this.statusReuniao = 'agendada',
    this.minhaPresenca,
  });

  bool get isPendente => status == 'pendente';
  bool get isAprovado => status == 'aprovado';
  bool get reuniaoAgendada => statusReuniao == 'agendada';
  bool get reuniaoCancelada => statusReuniao == 'cancelada';
  bool get reuniaoFinalizada => statusReuniao == 'finalizada';

  /// Momento de início, combinando a data com o campo `hora` ("HH:mm").
  DateTime get inicio {
    final partes = hora.split(':');
    final h = partes.isNotEmpty ? int.tryParse(partes[0]) ?? 0 : 0;
    final m = partes.length > 1 ? int.tryParse(partes[1]) ?? 0 : 0;
    return DateTime(data.year, data.month, data.day, h, m);
  }

  bool get reuniaoJaComecou => DateTime.now().isAfter(inicio);

  /// Confirmar presença é aviso prévio: vale só antes de a reunião começar.
  /// Depois quem manda é a chamada de frequência, feita pelo organizador —
  /// os dois abertos criariam registros concorrentes de quem esteve lá.
  ///
  /// O backend aplica a mesma regra; aqui serve para desabilitar o botão em
  /// vez de deixar o irmão tomar um erro depois de tocar.
  bool get podeConfirmarPresenca => reuniaoAgendada && !reuniaoJaComecou;

  /// Por que o botão está desabilitado, para dizer ao usuário.
  String? get motivoNaoPodeConfirmar {
    if (reuniaoCancelada) return 'Reunião cancelada';
    if (reuniaoFinalizada) return 'Reunião finalizada';
    if (reuniaoJaComecou) return 'Reunião já iniciada';
    return null;
  }

  /// Combina a data (`AAAA-MM-DD`) e a hora (`HH:MM:SS`) retornadas pela API
  /// em um único DateTime para facilitar a formatação na UI.
  DateTime get dataHora {
    final partesHora = hora.split(':');
    return DateTime(
      data.year,
      data.month,
      data.day,
      int.parse(partesHora[0]),
      int.parse(partesHora[1]),
    );
  }

  factory Evento.fromJson(Map<String, dynamic> json) {
    return Evento(
      id: json['id'] as String,
      titulo: json['titulo'] as String,
      descricao: json['descricao'] as String,
      data: DateTime.parse(json['data'] as String),
      hora: json['hora'] as String,
      local: json['local'] as String,
      cep: json['cep'] as String?,
      cidade: json['cidade'] as String?,
      estado: json['estado'] as String?,
      limiteParticipantes: json['limite_participantes'] as int?,
      tipo: json['tipo'] as String,
      organizadorId: json['organizador_id'] as String,
      organizador: Usuario.fromJson(json['organizador'] as Map<String, dynamic>),
      status: json['status'] as String,
      aprovadoPor: json['aprovado_por'] != null
          ? Usuario.fromJson(json['aprovado_por'] as Map<String, dynamic>)
          : null,
      aprovadoEm:
          json['aprovado_em'] != null ? DateTime.parse(json['aprovado_em'] as String) : null,
      motivoRejeicao: json['motivo_rejeicao'] as String?,
      ata: json['ata'] as String?,
      statusReuniao: json['status_reuniao'] as String? ?? 'agendada',
      minhaPresenca: json['minha_presenca'] as String?,
    );
  }
}

class Aviso {
  final String id;
  final String titulo;
  final String conteudo;
  final String autorId;
  final DateTime dataPublicacao;

  Aviso({
    required this.id,
    required this.titulo,
    required this.conteudo,
    required this.autorId,
    required this.dataPublicacao,
  });

  factory Aviso.fromJson(Map<String, dynamic> json) {
    return Aviso(
      id: json['id'] as String,
      titulo: json['titulo'] as String,
      conteudo: json['conteudo'] as String,
      autorId: json['autor_id'] as String,
      dataPublicacao: DateTime.parse(json['data_publicacao'] as String),
    );
  }
}

class SocialPost {
  final String id;
  final String usuarioId;
  final String? eventoId;
  final String conteudo;
  final String? imagemUrl;
  final DateTime dataPublicacao;
  final Usuario autor;
  final int curtidasCount;
  final bool curtidoPorMim;
  final int comentariosCount;

  SocialPost({
    required this.id,
    required this.usuarioId,
    this.eventoId,
    required this.conteudo,
    this.imagemUrl,
    required this.dataPublicacao,
    required this.autor,
    required this.curtidasCount,
    required this.curtidoPorMim,
    required this.comentariosCount,
  });

  SocialPost copyWith({int? curtidasCount, bool? curtidoPorMim, int? comentariosCount}) {
    return SocialPost(
      id: id,
      usuarioId: usuarioId,
      eventoId: eventoId,
      conteudo: conteudo,
      imagemUrl: imagemUrl,
      dataPublicacao: dataPublicacao,
      autor: autor,
      curtidasCount: curtidasCount ?? this.curtidasCount,
      curtidoPorMim: curtidoPorMim ?? this.curtidoPorMim,
      comentariosCount: comentariosCount ?? this.comentariosCount,
    );
  }

  factory SocialPost.fromJson(Map<String, dynamic> json) {
    return SocialPost(
      id: json['id'] as String,
      usuarioId: json['usuario_id'] as String,
      eventoId: json['evento_id'] as String?,
      conteudo: json['conteudo'] as String,
      imagemUrl: json['imagem_url'] as String?,
      dataPublicacao: DateTime.parse(json['data_publicacao'] as String),
      autor: Usuario.fromJson(json['autor'] as Map<String, dynamic>),
      curtidasCount: json['curtidas_count'] as int,
      curtidoPorMim: json['curtido_por_mim'] as bool,
      comentariosCount: json['comentarios_count'] as int,
    );
  }
}

class Comentario {
  final String id;
  final String postId;
  final String conteudo;
  final DateTime criadoEm;
  final Usuario autor;

  Comentario({
    required this.id,
    required this.postId,
    required this.conteudo,
    required this.criadoEm,
    required this.autor,
  });

  factory Comentario.fromJson(Map<String, dynamic> json) {
    return Comentario(
      id: json['id'] as String,
      postId: json['post_id'] as String,
      conteudo: json['conteudo'] as String,
      criadoEm: DateTime.parse(json['criado_em'] as String),
      autor: Usuario.fromJson(json['autor'] as Map<String, dynamic>),
    );
  }
}

/// Mapeia o valor bruto de `status` de um lançamento financeiro para um
/// rótulo legível em português.
String statusLancamentoLabel(String status) {
  switch (status) {
    case 'pago':
      return 'Pago';
    case 'recebido':
      return 'Recebido';
    case 'aguardando_aprovacao':
      return 'Aguardando aprovação';
    default:
      return 'Pendente';
  }
}

class LancamentoFinanceiro {
  final String id;
  final String lojaId;
  final String? eventoId;
  final String? usuarioId;
  final Usuario? usuario;
  final String criadoPorId;
  final String tipo; // receita | despesa
  final String categoria;
  final String descricao;
  final double valor;
  final String status; // pendente | aguardando_aprovacao | pago | recebido
  final DateTime dataVencimento;
  final DateTime? dataPagamento;
  final String? comprovanteUrl;
  final String? motivoRejeicao;
  final String? aprovadoPorId;
  final Usuario? aprovadoPor;
  final DateTime criadoEm;
  final String? parcelaGrupoId;
  final int? parcelaNumero;
  final int? parcelaTotal;

  LancamentoFinanceiro({
    required this.id,
    required this.lojaId,
    this.eventoId,
    this.usuarioId,
    this.usuario,
    required this.criadoPorId,
    required this.tipo,
    required this.categoria,
    required this.descricao,
    required this.valor,
    required this.status,
    required this.dataVencimento,
    this.dataPagamento,
    this.comprovanteUrl,
    this.motivoRejeicao,
    this.aprovadoPorId,
    this.aprovadoPor,
    required this.criadoEm,
    this.parcelaGrupoId,
    this.parcelaNumero,
    this.parcelaTotal,
  });

  bool get isReceita => tipo == 'receita';
  bool get isPendente => status == 'pendente';
  bool get isAguardandoAprovacao => status == 'aguardando_aprovacao';
  bool get isParcela => parcelaTotal != null;
  /// Mensalidade/receita vinculada a um membro específico: é o único tipo
  /// de lançamento em que o próprio Maçon anexa comprovante e passa pelo
  /// fluxo de aprovação do Mestre/Admin.
  bool get isMensalidadePessoal => tipo == 'receita' && usuarioId != null;

  factory LancamentoFinanceiro.fromJson(Map<String, dynamic> json) {
    return LancamentoFinanceiro(
      id: json['id'] as String,
      lojaId: json['loja_id'] as String,
      eventoId: json['evento_id'] as String?,
      usuarioId: json['usuario_id'] as String?,
      usuario: json['usuario'] != null
          ? Usuario.fromJson(json['usuario'] as Map<String, dynamic>)
          : null,
      criadoPorId: json['criado_por_id'] as String,
      tipo: json['tipo'] as String,
      categoria: json['categoria'] as String,
      descricao: json['descricao'] as String,
      valor: (json['valor'] as num).toDouble(),
      status: json['status'] as String,
      dataVencimento: DateTime.parse(json['data_vencimento'] as String),
      dataPagamento: json['data_pagamento'] != null
          ? DateTime.parse(json['data_pagamento'] as String)
          : null,
      comprovanteUrl: json['comprovante_url'] as String?,
      motivoRejeicao: json['motivo_rejeicao'] as String?,
      aprovadoPorId: json['aprovado_por_id'] as String?,
      aprovadoPor: json['aprovado_por'] != null
          ? Usuario.fromJson(json['aprovado_por'] as Map<String, dynamic>)
          : null,
      criadoEm: DateTime.parse(json['criado_em'] as String),
      parcelaGrupoId: json['parcela_grupo_id'] as String?,
      parcelaNumero: json['parcela_numero'] as int?,
      parcelaTotal: json['parcela_total'] as int?,
    );
  }
}

class CategoriaSummary {
  final String tipo;
  final String categoria;
  final double total;

  CategoriaSummary({required this.tipo, required this.categoria, required this.total});

  factory CategoriaSummary.fromJson(Map<String, dynamic> json) {
    return CategoriaSummary(
      tipo: json['tipo'] as String,
      categoria: json['categoria'] as String,
      total: (json['total'] as num).toDouble(),
    );
  }
}

class FinanceDashboard {
  final double totalReceitas;
  final double totalDespesas;
  final double saldo;
  final double totalAPagar;
  final double totalAReceber;
  final List<CategoriaSummary> porCategoria;

  FinanceDashboard({
    required this.totalReceitas,
    required this.totalDespesas,
    required this.saldo,
    required this.totalAPagar,
    required this.totalAReceber,
    required this.porCategoria,
  });

  factory FinanceDashboard.fromJson(Map<String, dynamic> json) {
    return FinanceDashboard(
      totalReceitas: (json['total_receitas'] as num).toDouble(),
      totalDespesas: (json['total_despesas'] as num).toDouble(),
      saldo: (json['saldo'] as num).toDouble(),
      totalAPagar: (json['total_a_pagar'] as num).toDouble(),
      totalAReceber: (json['total_a_receber'] as num).toDouble(),
      porCategoria: (json['por_categoria'] as List)
          .map((e) => CategoriaSummary.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

class FinanceSummary {
  final double totalReceitas;
  final double totalDespesas;
  final double saldo;
  final double totalAPagar;
  final double totalAReceber;

  FinanceSummary({
    required this.totalReceitas,
    required this.totalDespesas,
    required this.saldo,
    required this.totalAPagar,
    required this.totalAReceber,
  });

  factory FinanceSummary.fromJson(Map<String, dynamic> json) {
    return FinanceSummary(
      totalReceitas: (json['total_receitas'] as num).toDouble(),
      totalDespesas: (json['total_despesas'] as num).toDouble(),
      saldo: (json['saldo'] as num).toDouble(),
      totalAPagar: (json['total_a_pagar'] as num).toDouble(),
      totalAReceber: (json['total_a_receber'] as num).toDouble(),
    );
  }
}

const List<String> statusFrequenciaOpcoes = ['Presente', 'Falta Justificada', 'Falta Não Justificada'];

/// Registro de frequência de um membro em um evento. [status] é `null`
/// quando o membro ainda não teve a presença registrada.
class PresencaEntry {
  final Usuario usuario;
  final String? status;

  PresencaEntry({required this.usuario, this.status});

  factory PresencaEntry.fromJson(Map<String, dynamic> json) {
    return PresencaEntry(
      usuario: Usuario.fromJson(json['usuario'] as Map<String, dynamic>),
      status: json['status'] as String?,
    );
  }
}

class Notificacao {
  final String id;
  final String? eventoId;
  final Evento? evento;
  final String tipo;
  final String mensagem;
  final bool lida;
  final DateTime criadoEm;

  Notificacao({
    required this.id,
    this.eventoId,
    this.evento,
    required this.tipo,
    required this.mensagem,
    required this.lida,
    required this.criadoEm,
  });

  factory Notificacao.fromJson(Map<String, dynamic> json) {
    return Notificacao(
      id: json['id'] as String,
      eventoId: json['evento_id'] as String?,
      evento: json['evento'] != null ? Evento.fromJson(json['evento'] as Map<String, dynamic>) : null,
      tipo: json['tipo'] as String,
      mensagem: json['mensagem'] as String,
      lida: json['lida'] as bool,
      criadoEm: DateTime.parse(json['criado_em'] as String),
    );
  }
}

/// Convite de cadastro: o token é um JWT auto-contido (sem tabela própria
/// no banco), então tudo que precisamos guardar no app é o próprio token e
/// o nome da loja para exibir na tela de compartilhamento.
class Convite {
  final String token;
  final String lojaId;
  final String lojaNome;

  Convite({required this.token, required this.lojaId, required this.lojaNome});

  factory Convite.fromJson(Map<String, dynamic> json) {
    return Convite(
      token: json['token'] as String,
      lojaId: json['loja_id'] as String,
      lojaNome: json['loja_nome'] as String,
    );
  }
}

class ConviteInfo {
  final String lojaId;
  final String lojaNome;

  ConviteInfo({required this.lojaId, required this.lojaNome});

  factory ConviteInfo.fromJson(Map<String, dynamic> json) {
    return ConviteInfo(
      lojaId: json['loja_id'] as String,
      lojaNome: json['loja_nome'] as String,
    );
  }
}

/// Ata inteligente de uma reunião: áudio, transcrição e os artefatos
/// gerados pela IA (todos editáveis). `status` controla o fluxo:
/// pendente | processando | concluido | erro.
class AtaReuniao {
  final String id;
  final String eventoId;
  final String lojaId;
  final String? audioUrl;
  final String status;
  final String? erroMsg;
  final Usuario? iniciadoPor;
  final String? transcricao;
  final String? ata;
  final String? resumoExecutivo;
  final String? decisoes;
  final String? pendencias;
  final String? tarefas;
  final String? proximosEventos;
  final bool aprovada;
  final Usuario? aprovadaPor;
  final DateTime? aprovadaEm;
  final DateTime criadoEm;
  final String? eventoTitulo;
  final DateTime? eventoData;

  AtaReuniao({
    required this.id,
    required this.eventoId,
    required this.lojaId,
    this.audioUrl,
    required this.status,
    this.erroMsg,
    this.iniciadoPor,
    this.transcricao,
    this.ata,
    this.resumoExecutivo,
    this.decisoes,
    this.pendencias,
    this.tarefas,
    this.proximosEventos,
    required this.aprovada,
    this.aprovadaPor,
    this.aprovadaEm,
    required this.criadoEm,
    this.eventoTitulo,
    this.eventoData,
  });

  bool get isProcessando => status == 'processando';
  bool get isConcluido => status == 'concluido';
  bool get isErro => status == 'erro';

  factory AtaReuniao.fromJson(Map<String, dynamic> json) {
    return AtaReuniao(
      id: json['id'] as String,
      eventoId: json['evento_id'] as String,
      lojaId: json['loja_id'] as String,
      audioUrl: json['audio_url'] as String?,
      status: json['status'] as String,
      erroMsg: json['erro_msg'] as String?,
      iniciadoPor: json['iniciado_por'] != null
          ? Usuario.fromJson(json['iniciado_por'] as Map<String, dynamic>)
          : null,
      transcricao: json['transcricao'] as String?,
      ata: json['ata'] as String?,
      resumoExecutivo: json['resumo_executivo'] as String?,
      decisoes: json['decisoes'] as String?,
      pendencias: json['pendencias'] as String?,
      tarefas: json['tarefas'] as String?,
      proximosEventos: json['proximos_eventos'] as String?,
      aprovada: json['aprovada'] as bool? ?? false,
      aprovadaPor: json['aprovada_por'] != null
          ? Usuario.fromJson(json['aprovada_por'] as Map<String, dynamic>)
          : null,
      aprovadaEm: json['aprovada_em'] != null ? DateTime.parse(json['aprovada_em'] as String) : null,
      criadoEm: DateTime.parse(json['criado_em'] as String),
      eventoTitulo: json['evento_titulo'] as String?,
      eventoData: json['evento_data'] != null ? DateTime.parse(json['evento_data'] as String) : null,
    );
  }
}

/// Versão enxuta de [Loja] usada no seletor de loja da tela de
/// cadastro externo (endpoint público, não expõe história/contatos/logo).
class LojaOption {
  final String id;
  final String nome;
  final int numero;

  LojaOption({required this.id, required this.nome, required this.numero});

  factory LojaOption.fromJson(Map<String, dynamic> json) {
    return LojaOption(
      id: json['id'] as String,
      nome: json['nome'] as String,
      numero: json['numero'] as int,
    );
  }
}

/// Aba Network: um serviço que um Maçon oferece a outros membros da rede
/// (ex.: Engenharia Civil, Odontologia). Visível entre lojas.
class ServicoProfissional {
  final String id;
  final String usuarioId;
  final Usuario usuario;
  final String categoria;
  final String titulo;
  final String descricao;
  final String contato;
  final bool ativo;
  final DateTime criadoEm;
  final String? lojaNome;
  final String? lojaLogoUrl;

  ServicoProfissional({
    required this.id,
    required this.usuarioId,
    required this.usuario,
    required this.categoria,
    required this.titulo,
    required this.descricao,
    required this.contato,
    required this.ativo,
    required this.criadoEm,
    this.lojaNome,
    this.lojaLogoUrl,
  });

  factory ServicoProfissional.fromJson(Map<String, dynamic> json) {
    return ServicoProfissional(
      id: json['id'] as String,
      usuarioId: json['usuario_id'] as String,
      usuario: Usuario.fromJson(json['usuario'] as Map<String, dynamic>),
      categoria: json['categoria'] as String,
      titulo: json['titulo'] as String,
      descricao: json['descricao'] as String,
      contato: json['contato'] as String,
      ativo: json['ativo'] as bool,
      criadoEm: DateTime.parse(json['criado_em'] as String),
      lojaNome: json['loja_nome'] as String?,
      lojaLogoUrl: json['loja_logo_url'] as String?,
    );
  }
}

// ---------------------------------------------------------------------------
// Aba Visita
// ---------------------------------------------------------------------------

/// Graus simbólicos, do menor para o maior — a ordem é o que define a regra
/// de acesso às sessões, então precisa bater com `GRAUS_MACONICOS` no backend.
const List<String> grausMaconicos = ['Aprendiz', 'Companheiro', 'Mestre'];

/// Cargos da Administração da Loja. Espelha `CARGOS_MACONICOS` no backend,
/// que rejeita qualquer valor fora desta lista.
const List<String> cargosMaconicos = [
  'Venerável Mestre',
  'Primeiro Vigilante',
  'Segundo Vigilante',
  'Orador',
  'Secretário',
  'Tesoureiro',
  'Chanceler',
  'Mestre de Cerimônias',
  'Hospitaleiro',
  'Cobridor',
  'Sem cargo',
];

/// Sessões abertas a profanos: não trabalham em grau, então o formulário
/// trava o grau em Aprendiz — mesma regra aplicada pelo backend.
const List<String> tiposSessaoSemGrau = ['Pública', 'Branca', 'Branca Fechada'];

/// Numeração dos graus: 1 Aprendiz, 2 Companheiro, 3 Mestre. Grau ausente ou
/// desconhecido vale 1 — o mais restritivo.
int numeroDoGrau(String? grau) {
  final i = grausMaconicos.indexOf(grau ?? '');
  return i < 0 ? 1 : i + 1;
}

/// Regra única de acesso por grau: o obreiro alcança tudo do seu grau para
/// baixo. Mestre (3) acessa 1, 2 e 3; Companheiro (2) acessa 1 e 2; Aprendiz
/// (1) só o 1. Vale para a sessão que ele pode visitar e para o material de
/// estudo que pode abrir.
///
/// O backend valida de novo — aqui serve para desabilitar as opções na tela
/// em vez de deixar o usuário tomar um 403.
bool podeAcessarGrau(String? grauObreiro, String grauAlvo) =>
    numeroDoGrau(grauObreiro) >= numeroDoGrau(grauAlvo);

/// Um obreiro só assiste a sessão de grau igual ou inferior ao seu.
bool podeAssistirSessao(String? grauObreiro, String grauSessao) =>
    podeAcessarGrau(grauObreiro, grauSessao);

/// Loja que não usa o app, cadastrada à mão para servir de destino de uma
/// visita. Distinta de [Loja], que é a Loja do próprio obreiro.
class LojaExterna {
  final String id;
  final String nome;
  final int numero;

  /// Oriente = cidade onde a Loja trabalha, no vocabulário maçônico.
  final String oriente;
  final String estado;
  final String pais;
  final String rito;
  final String potencia;
  final String? endereco;
  final String? funcionamento;
  final String? observacoes;
  final DateTime criadoEm;

  /// Quantas visitas o usuário logado já fez a esta Loja.
  final int totalVisitas;

  LojaExterna({
    required this.id,
    required this.nome,
    required this.numero,
    required this.oriente,
    required this.estado,
    required this.pais,
    required this.rito,
    required this.potencia,
    this.endereco,
    this.funcionamento,
    this.observacoes,
    required this.criadoEm,
    this.totalVisitas = 0,
  });

  String get descricaoCurta => '$nome nº $numero — Or∴ de $oriente/$estado';

  factory LojaExterna.fromJson(Map<String, dynamic> json) {
    return LojaExterna(
      id: json['id'] as String,
      nome: json['nome'] as String,
      numero: json['numero'] as int,
      oriente: json['oriente'] as String,
      estado: json['estado'] as String,
      pais: json['pais'] as String,
      rito: json['rito'] as String,
      potencia: json['potencia'] as String,
      endereco: json['endereco'] as String?,
      funcionamento: json['funcionamento'] as String?,
      observacoes: json['observacoes'] as String?,
      criadoEm: DateTime.parse(json['criado_em'] as String),
      totalVisitas: json['total_visitas'] as int? ?? 0,
    );
  }
}

/// Teto de fotos por relatório. Espelha `MAX_FOTOS_POR_VISITA` no backend,
/// que recusa a partir da sexta.
const int maxFotosPorVisita = 5;

/// Uma foto anexada ao relatório da visita.
class VisitaFoto {
  final String id;
  final String url;
  final String? legenda;
  final DateTime criadoEm;

  VisitaFoto({
    required this.id,
    required this.url,
    this.legenda,
    required this.criadoEm,
  });

  factory VisitaFoto.fromJson(Map<String, dynamic> json) {
    return VisitaFoto(
      id: json['id'] as String,
      url: json['url'] as String,
      legenda: json['legenda'] as String?,
      criadoEm: DateTime.parse(json['criado_em'] as String),
    );
  }
}

/// Uma visita do obreiro logado a outra Loja.
///
/// Enquanto `status` é "aberta", é rascunho pessoal — só o autor vê. Ao ser
/// finalizada com anfitrião, relato e fotos, vira um relatório visível aos
/// irmãos da própria Loja e libera o PDF.
class Visita {
  final String id;
  final String usuarioId;
  final Usuario usuario;
  final String lojaExternaId;
  final LojaExterna lojaExterna;
  final DateTime data;
  final String grauSessao;
  final String tipoSessao;
  final String? comprovanteUrl;
  final String? observacoes;
  final DateTime criadoEm;
  final String status;
  final DateTime? finalizadaEm;
  final String? anfitriao;
  final String? anfitriaoCargo;
  final String? relato;
  final List<VisitaFoto> fotos;

  Visita({
    required this.id,
    required this.usuarioId,
    required this.usuario,
    required this.lojaExternaId,
    required this.lojaExterna,
    required this.data,
    required this.grauSessao,
    required this.tipoSessao,
    this.comprovanteUrl,
    this.observacoes,
    required this.criadoEm,
    this.status = 'aberta',
    this.finalizadaEm,
    this.anfitriao,
    this.anfitriaoCargo,
    this.relato,
    this.fotos = const [],
  });

  bool get finalizada => status == 'finalizada';

  /// Anfitrião com o cargo entre parênteses, quando houver.
  String get anfitriaoDescricao {
    if (anfitriao == null || anfitriao!.isEmpty) return '—';
    return anfitriaoCargo == null || anfitriaoCargo!.isEmpty
        ? anfitriao!
        : '$anfitriao ($anfitriaoCargo)';
  }

  factory Visita.fromJson(Map<String, dynamic> json) {
    return Visita(
      id: json['id'] as String,
      usuarioId: json['usuario_id'] as String,
      usuario: Usuario.fromJson(json['usuario'] as Map<String, dynamic>),
      lojaExternaId: json['loja_externa_id'] as String,
      lojaExterna: LojaExterna.fromJson(json['loja_externa'] as Map<String, dynamic>),
      data: DateTime.parse(json['data'] as String),
      grauSessao: json['grau_sessao'] as String,
      tipoSessao: json['tipo_sessao'] as String,
      comprovanteUrl: json['comprovante_url'] as String?,
      observacoes: json['observacoes'] as String?,
      criadoEm: DateTime.parse(json['criado_em'] as String),
      status: json['status'] as String? ?? 'aberta',
      finalizadaEm: json['finalizada_em'] == null
          ? null
          : DateTime.parse(json['finalizada_em'] as String),
      anfitriao: json['anfitriao'] as String?,
      anfitriaoCargo: json['anfitriao_cargo'] as String?,
      relato: json['relato'] as String?,
      fotos: ((json['fotos'] as List?) ?? const [])
          .map((e) => VisitaFoto.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

// ---------------------------------------------------------------------------
// Estudos e Aprendizagem
// ---------------------------------------------------------------------------

/// Um material do acervo de estudos da Loja. O campo [grau] é o *piso* de
/// acesso: material de grau Aprendiz é visível a todos, o de Mestre só a
/// Mestres.
class MaterialEstudo {
  final String id;
  final String lojaId;
  final String grau;
  final int grauNumero;
  final String tipo;
  final String titulo;
  final String? descricao;
  final String? conteudo;
  final String? arquivoUrl;
  final bool ativo;
  final Usuario? criadoPor;
  final DateTime criadoEm;
  final DateTime atualizadoEm;

  MaterialEstudo({
    required this.id,
    required this.lojaId,
    required this.grau,
    required this.grauNumero,
    required this.tipo,
    required this.titulo,
    this.descricao,
    this.conteudo,
    this.arquivoUrl,
    required this.ativo,
    this.criadoPor,
    required this.criadoEm,
    required this.atualizadoEm,
  });

  factory MaterialEstudo.fromJson(Map<String, dynamic> json) {
    return MaterialEstudo(
      id: json['id'] as String,
      lojaId: json['loja_id'] as String,
      grau: json['grau'] as String,
      grauNumero: json['grau_numero'] as int? ?? numeroDoGrau(json['grau'] as String?),
      tipo: json['tipo'] as String,
      titulo: json['titulo'] as String,
      descricao: json['descricao'] as String?,
      conteudo: json['conteudo'] as String?,
      arquivoUrl: json['arquivo_url'] as String?,
      ativo: json['ativo'] as bool? ?? true,
      criadoPor: json['criado_por'] == null
          ? null
          : Usuario.fromJson(json['criado_por'] as Map<String, dynamic>),
      criadoEm: DateTime.parse(json['criado_em'] as String),
      atualizadoEm: DateTime.parse(json['atualizado_em'] as String),
    );
  }
}

/// Um grau com seu número e se o usuário logado o alcança.
class GrauInfo {
  final int numero;
  final String nome;
  final bool liberado;

  GrauInfo({required this.numero, required this.nome, required this.liberado});

  factory GrauInfo.fromJson(Map<String, dynamic> json) {
    return GrauInfo(
      numero: json['numero'] as int,
      nome: json['nome'] as String,
      liberado: json['liberado'] as bool,
    );
  }
}

/// Opções do módulo de Estudos, com os graus já marcados conforme o grau do
/// usuário logado e se ele pode publicar.
class EstudoOpcoes {
  final List<String> tipos;
  final List<GrauInfo> graus;
  final String meuGrau;
  final int meuGrauNumero;
  final bool podePublicar;

  EstudoOpcoes({
    required this.tipos,
    required this.graus,
    required this.meuGrau,
    required this.meuGrauNumero,
    required this.podePublicar,
  });

  factory EstudoOpcoes.fromJson(Map<String, dynamic> json) {
    return EstudoOpcoes(
      tipos: (json['tipos'] as List).cast<String>(),
      graus: (json['graus'] as List)
          .map((e) => GrauInfo.fromJson(e as Map<String, dynamic>))
          .toList(),
      meuGrau: json['meu_grau'] as String,
      meuGrauNumero: json['meu_grau_numero'] as int,
      podePublicar: json['pode_publicar'] as bool,
    );
  }
}

/// Listas que alimentam os selects do formulário de visita, servidas de uma
/// vez pelo backend para não precisar de quatro chamadas.
class VisitaOpcoes {
  final List<String> ritos;
  final List<String> potencias;
  final List<String> tiposSessao;
  final List<String> graus;

  VisitaOpcoes({
    required this.ritos,
    required this.potencias,
    required this.tiposSessao,
    required this.graus,
  });

  factory VisitaOpcoes.fromJson(Map<String, dynamic> json) {
    return VisitaOpcoes(
      ritos: (json['ritos'] as List).cast<String>(),
      potencias: (json['potencias'] as List).cast<String>(),
      tiposSessao: (json['tipos_sessao'] as List).cast<String>(),
      graus: (json['graus'] as List).cast<String>(),
    );
  }
}
