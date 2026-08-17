import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/session/auth_session.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/spacing.dart';
import '../../core/widgets/content_width.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/error_state.dart';
import '../atas/ata_inteligente_screen.dart';
import '../atas/buscar_atas_screen.dart';
import 'attendance_screen.dart';
import 'create_event_dialog.dart';
import 'edit_event_dialog.dart';
import 'attendance_period_report_dialog.dart';

class EventsScreen extends StatefulWidget {
  const EventsScreen({super.key});

  @override
  State<EventsScreen> createState() => _EventsScreenState();
}

class _EventsScreenState extends State<EventsScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final GlobalKey<_AgendaTabState> _agendaKey = GlobalKey<_AgendaTabState>();

  bool get _podeAprovar =>
      const {'admin', 'veneravel_mestre'}.contains(AuthSession.instance.currentUser?.perfilAcesso);

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: _podeAprovar ? 3 : 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _openCreateEvent() async {
    final api = ApiClient();
    List<Usuario> membros;
    try {
      membros = await api.getUsers(AuthSession.instance.token!);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Erro ao carregar membros: $e')));
      }
      return;
    }
    if (!mounted) return;

    final eventos = await showCreateEventDialog(context, membros);
    if (eventos == null || eventos.isEmpty) return;
    _agendaKey.currentState?.refresh();
    if (!mounted) return;

    final aprovados = eventos.where((e) => e.isAprovado).toList();
    final pendentes = eventos.length - aprovados.length;

    if (aprovados.isNotEmpty) {
      await _askToPublish(aprovados);
    }
    if (pendentes > 0 && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
          pendentes == 1
              ? '1 evento enviado para aprovação do Venerável Mestre.'
              : '$pendentes eventos enviados para aprovação do Venerável Mestre.',
        ),
      ));
    }
  }

  Future<void> _askToPublish(List<Evento> eventos) =>
      perguntarSePublicarNoFeed(context, eventos);

  Future<void> _showFabMenu() async {
    if (!_podeAprovar) {
      await _openCreateEvent();
      return;
    }
    final escolha = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.add),
              title: const Text('Novo evento'),
              onTap: () => Navigator.of(context).pop('evento'),
            ),
            ListTile(
              leading: const Icon(Icons.fact_check_outlined),
              title: const Text('Relatório de frequência por período'),
              onTap: () => Navigator.of(context).pop('relatorio'),
            ),
            ListTile(
              leading: const Icon(Icons.auto_awesome_outlined),
              title: const Text('Atas das reuniões (IA)'),
              onTap: () => Navigator.of(context).pop('atas'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || escolha == null) return;
    if (escolha == 'evento') {
      await _openCreateEvent();
    } else if (escolha == 'relatorio' && mounted) {
      await showAttendancePeriodReportDialog(context);
    } else if (escolha == 'atas' && mounted) {
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const BuscarAtasScreen()),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: FloatingActionButton(
        onPressed: _showFabMenu,
        tooltip: 'Novo',
        child: const Icon(Icons.add),
      ),
      body: Column(
        children: [
          Material(
            color: Theme.of(context).colorScheme.surface,
            elevation: 1,
            child: TabBar(
              controller: _tabController,
              tabs: [
                const Tab(text: 'Agenda'),
                const Tab(text: 'Minhas'),
                if (_podeAprovar) const Tab(text: 'Aprovações'),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _AgendaTab(key: _agendaKey),
                const _MyEventsTab(),
                if (_podeAprovar) const _PendingApprovalTab(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Widgets compartilhados
// ---------------------------------------------------------------------------

const Map<String, String> tiposEvento = {
  'reuniao_ordinaria': 'Reunião Ordinária',
  'beneficente': 'Ação Beneficente',
  'congresso': 'Congresso',
  'social': 'Evento Social',
};

IconData _iconeTipo(String tipo) {
  switch (tipo) {
    case 'reuniao_ordinaria':
      return Icons.gavel;
    case 'beneficente':
      return Icons.volunteer_activism;
    case 'congresso':
      return Icons.groups;
    default:
      return Icons.event;
  }
}

Color _corStatus(BuildContext context, String status) {
  final colors = context.statusColors;
  switch (status) {
    case 'aprovado':
      return colors.success;
    case 'rejeitado':
      return colors.danger;
    default:
      return colors.warning;
  }
}

/// Pergunta se os eventos devem ir para o feed e publica os confirmados.
///
/// Vive fora das telas porque a pergunta cabe em dois momentos distintos: ao
/// criar um evento que já nasce aprovado (autor é Venerável Mestre ou admin)
/// e logo após o Venerável Mestre aprovar o evento de outro irmão. Sem o
/// segundo, evento criado por membro comum nunca recebia a oferta — na
/// criação ainda estava pendente, e na aprovação ninguém perguntava.
///
/// [aposAprovacao] só muda o texto, para o Mestre entender que a pergunta é
/// consequência do que ele acabou de fazer.
Future<void> perguntarSePublicarNoFeed(
  BuildContext context,
  List<Evento> eventos, {
  bool aposAprovacao = false,
}) async {
  if (eventos.isEmpty) return;
  final varios = eventos.length > 1;

  final confirmar = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(
        aposAprovacao
            ? (varios ? 'Eventos aprovados!' : 'Evento aprovado!')
            : (varios ? 'Publicar eventos?' : 'Publicar evento?'),
      ),
      content: Text(
        varios
            ? 'Deseja publicar estes ${eventos.length} eventos no feed do Rolê Maçon?'
            : 'Deseja publicar este evento no feed do Rolê Maçon?',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Agora não')),
        FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Publicar')),
      ],
    ),
  );
  if (confirmar != true) return;

  var falhas = 0;
  for (final evento in eventos) {
    try {
      await ApiClient().publishEventToFeed(AuthSession.instance.token!, evento.id);
    } catch (_) {
      falhas++;
    }
  }
  if (!context.mounted) return;

  final sucesso = eventos.length - falhas;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(
      falhas == 0
          ? (sucesso > 1
              ? '$sucesso eventos publicados no Rolê Maçon!'
              : 'Evento publicado no Rolê Maçon!')
          : '$sucesso publicado(s), $falhas falharam ao publicar.',
    ),
  ));
}

Color _corStatusReuniao(BuildContext context, String statusReuniao) {
  final colors = context.statusColors;
  switch (statusReuniao) {
    case 'cancelada':
      return colors.danger;
    case 'finalizada':
      return colors.success;
    default:
      return Theme.of(context).colorScheme.primary;
  }
}

class _StatusReuniaoBadge extends StatelessWidget {
  final String statusReuniao;

  const _StatusReuniaoBadge({required this.statusReuniao});

  @override
  Widget build(BuildContext context) {
    final cor = _corStatusReuniao(context, statusReuniao);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: cor.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(20)),
      child: Text(
        statusReuniao.toUpperCase(),
        style: Theme.of(context).textTheme.labelSmall?.copyWith(color: cor, fontWeight: FontWeight.bold),
      ),
    );
  }
}

/// Somente o administrador ou quem criou o evento pode editá-lo (o backend
/// aplica a mesma regra, esta checagem é só para exibir/esconder o botão).
bool _podeEditarEvento(Evento evento) {
  final user = AuthSession.instance.currentUser;
  return user != null && (user.perfilAcesso == 'admin' || user.id == evento.organizadorId);
}

/// Admin, Venerável Mestre ou quem organizou o evento podem abrir a
/// chamada/registro de frequência (mesma regra do backend).
bool _podeGerenciarFrequencia(Evento evento) {
  final user = AuthSession.instance.currentUser;
  if (user == null) return false;
  return user.perfilAcesso == 'admin' ||
      user.perfilAcesso == 'veneravel_mestre' ||
      user.id == evento.organizadorId;
}

Future<void> _abrirEdicaoEvento(BuildContext context, Evento evento, VoidCallback onSaved) async {
  final api = ApiClient();
  List<Usuario> membros;
  try {
    membros = await api.getUsers(AuthSession.instance.token!);
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erro ao carregar membros: $e')));
    }
    return;
  }
  if (!context.mounted) return;
  final atualizado = await showEditEventDialog(context, evento, membros);
  if (atualizado != null) onSaved();
}

class _StatusBadge extends StatelessWidget {
  final String status;

  const _StatusBadge({required this.status});

  @override
  Widget build(BuildContext context) {
    final cor = _corStatus(context, status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: cor.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(20)),
      child: Text(
        statusEventoLabel(status),
        style: Theme.of(context).textTheme.labelSmall?.copyWith(color: cor, fontWeight: FontWeight.bold),
      ),
    );
  }
}

/// Padding de lista padrão usado em todas as abas desta tela.
const _listPadding = EdgeInsets.fromLTRB(
  AppSpacing.md,
  AppSpacing.md,
  AppSpacing.md,
  AppSpacing.fabClearance,
);

// ---------------------------------------------------------------------------
// Aba: Agenda (eventos aprovados)
// ---------------------------------------------------------------------------

class _AgendaTab extends StatefulWidget {
  const _AgendaTab({super.key});

  @override
  State<_AgendaTab> createState() => _AgendaTabState();
}

class _AgendaTabState extends State<_AgendaTab> {
  final ApiClient _api = ApiClient();
  late Future<List<Evento>> _eventsFuture;
  final Map<String, String?> _presencaOverride = {};

  @override
  void initState() {
    super.initState();
    _eventsFuture = _api.getEvents(AuthSession.instance.token!, lojaId: AuthSession.instance.effectiveLojaId);
  }

  void refresh() {
    setState(() => _eventsFuture = _api.getEvents(AuthSession.instance.token!, lojaId: AuthSession.instance.effectiveLojaId));
  }

  Future<void> _refresh() async {
    refresh();
    await _eventsFuture;
  }

  Future<void> _toggleAttendance(Evento event) async {
    final atual = _presencaOverride.containsKey(event.id) ? _presencaOverride[event.id] : event.minhaPresenca;
    final estavaConfirmado = atual == 'Presente';
    setState(() => _presencaOverride[event.id] = estavaConfirmado ? null : 'Presente');
    try {
      if (estavaConfirmado) {
        await _api.cancelMyAttendance(AuthSession.instance.token!, event.id);
      } else {
        await _api.confirmMyAttendance(AuthSession.instance.token!, event.id);
      }
    } catch (e) {
      setState(() => _presencaOverride[event.id] = atual);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erro: $e')));
    }
  }

  void _abrirFrequencia(Evento event) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => AttendanceScreen(evento: event)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: _refresh,
      child: FutureBuilder<List<Evento>>(
        future: _eventsFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return ErrorState(error: snapshot.error!, onRetry: _refresh);
          }
          final events = snapshot.data ?? [];
          if (events.isEmpty) {
            return const EmptyState(
              icon: Icons.event_busy,
              message: 'Nenhum evento agendado ainda.',
            );
          }
          return ContentWidth(
            child: ListView.builder(
              padding: _listPadding,
              itemCount: events.length,
              itemBuilder: (context, index) => _buildEventCard(context, events[index]),
            ),
          );
        },
      ),
    );
  }

  Future<void> _cancelarEvento(BuildContext context, Evento event) async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cancelar reunião?'),
        content: Text(
          'A reunião "${event.titulo}" ficará marcada como cancelada, mas continua '
          'no histórico da Loja. Esta ação não pode ser desfeita.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Voltar')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: context.statusColors.warning),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Cancelar reunião'),
          ),
        ],
      ),
    );
    if (confirmar != true) return;

    try {
      await _api.updateStatusReuniao(AuthSession.instance.token!, event.id, 'cancelada');
      await _refresh();
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Reunião cancelada.')));
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  Future<void> _excluirEvento(BuildContext context, Evento event) async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Excluir evento?'),
        content: Text(
          '"${event.titulo}" será apagado definitivamente, junto com as presenças '
          'confirmadas.\n\nSe a reunião aconteceu, prefira cancelá-la para mantê-la '
          'no histórico da Loja.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Voltar')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: context.statusColors.danger),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Excluir'),
          ),
        ],
      ),
    );
    if (confirmar != true) return;

    try {
      await _api.deleteEvent(AuthSession.instance.token!, event.id);
      await _refresh();
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Evento excluído.')));
      }
    } catch (e) {
      // O backend recusa quando há ata ou lançamento financeiro, explicando
      // o motivo — vale mostrar a mensagem dele, não uma genérica.
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  Widget _buildEventCard(BuildContext context, Evento event) {
    final DateFormat dateFormatter = DateFormat('dd/MM/yyyy');
    final DateFormat timeFormatter = DateFormat('HH:mm');
    final presencaAtual =
        _presencaOverride.containsKey(event.id) ? _presencaOverride[event.id] : event.minhaPresenca;
    final bool isConfirmed = presencaAtual == 'Presente';
    final textTheme = Theme.of(context).textTheme;

    final acoes = <PopupMenuEntry<VoidCallback>>[
      if (_podeGerenciarFrequencia(event))
        PopupMenuItem<VoidCallback>(
          value: () => _abrirFrequencia(event),
          child: const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.fact_check_outlined),
            title: Text('Frequência'),
          ),
        ),
      if (_podeGerenciarFrequencia(event))
        PopupMenuItem<VoidCallback>(
          value: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => AtaInteligenteScreen(evento: event)),
          ),
          child: const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.auto_awesome_outlined),
            title: Text('Assistente de Ata'),
          ),
        ),
      if (_podeEditarEvento(event))
        PopupMenuItem<VoidCallback>(
          value: () => _abrirEdicaoEvento(context, event, refresh),
          child: const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.edit_outlined),
            title: Text('Editar evento'),
          ),
        ),
      // Cancelar só faz sentido enquanto a reunião está agendada: já
      // cancelada não muda nada, e finalizada o backend recusa.
      if (_podeGerenciarFrequencia(event) && event.statusReuniao == 'agendada')
        PopupMenuItem<VoidCallback>(
          value: () => _cancelarEvento(context, event),
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.event_busy_outlined, color: context.statusColors.warning),
            title: const Text('Cancelar reunião'),
          ),
        ),
      if (_podeGerenciarFrequencia(event))
        PopupMenuItem<VoidCallback>(
          value: () => _excluirEvento(context, event),
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.delete_outline, color: context.statusColors.danger),
            title: const Text('Excluir evento'),
          ),
        ),
    ];

    return Card(
      margin: const EdgeInsets.only(bottom: AppSpacing.listGap),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            leading: CircleAvatar(
              backgroundColor: Theme.of(context).colorScheme.primaryContainer,
              child: Icon(_iconeTipo(event.tipo), color: Theme.of(context).colorScheme.primary),
            ),
            title: Text(
              event.titulo,
              style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${tiposEvento[event.tipo] ?? event.tipo} • Responsável: ${event.organizador.nome}',
                  style: textTheme.bodySmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (!event.reuniaoAgendada)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: _StatusReuniaoBadge(statusReuniao: event.statusReuniao),
                  ),
              ],
            ),
            trailing: acoes.isEmpty
                ? null
                : PopupMenuButton<VoidCallback>(
                    icon: const Icon(Icons.more_vert),
                    tooltip: 'Mais opções',
                    itemBuilder: (context) => acoes,
                    onSelected: (acao) => acao(),
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.md, AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.calendar_today, size: 16),
                    const SizedBox(width: AppSpacing.sm),
                    Text('${dateFormatter.format(event.data)} às ${timeFormatter.format(event.dataHora)}'),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                Row(
                  children: [
                    const Icon(Icons.location_on, size: 16),
                    const SizedBox(width: AppSpacing.sm),
                    Flexible(child: Text(event.local, overflow: TextOverflow.ellipsis)),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm + 4),
                Text(event.descricao),
                const SizedBox(height: AppSpacing.md),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (event.limiteParticipantes != null)
                      Text(
                        'Limite: ${event.limiteParticipantes} participantes',
                        style: textTheme.bodySmall?.copyWith(fontWeight: FontWeight.bold, color: Colors.grey),
                      ),
                    // Fora da janela de RSVP o botão vira um rótulo do
                    // motivo, em vez de um botão morto sem explicação.
                    if (!event.podeConfirmarPresenca)
                      Chip(
                        avatar: const Icon(Icons.lock_clock, size: 16),
                        label: Text(event.motivoNaoPodeConfirmar ?? 'Confirmação encerrada'),
                        visualDensity: VisualDensity.compact,
                      )
                    else
                      FilledButton.icon(
                        onPressed: () => _toggleAttendance(event),
                        style: FilledButton.styleFrom(
                          backgroundColor: isConfirmed
                              ? context.statusColors.success
                              : Theme.of(context).colorScheme.primary,
                        ),
                        icon: Icon(isConfirmed ? Icons.check : Icons.person_add),
                        label: Text(isConfirmed ? 'Confirmado' : 'Confirmar Presença'),
                      ),
                    // Quem já havia confirmado continua vendo que está na
                    // lista, mesmo depois de fechada a janela.
                    if (!event.podeConfirmarPresenca && isConfirmed)
                      Chip(
                        avatar: Icon(Icons.check, size: 16, color: context.statusColors.success),
                        label: const Text('Você confirmou'),
                        visualDensity: VisualDensity.compact,
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Aba: Meus eventos (qualquer status)
// ---------------------------------------------------------------------------

class _MyEventsTab extends StatefulWidget {
  const _MyEventsTab();

  @override
  State<_MyEventsTab> createState() => _MyEventsTabState();
}

class _MyEventsTabState extends State<_MyEventsTab> {
  final ApiClient _api = ApiClient();
  late Future<List<Evento>> _future;

  @override
  void initState() {
    super.initState();
    _future = _api.getMyEvents(AuthSession.instance.token!);
  }

  Future<void> _refresh() async {
    setState(() => _future = _api.getMyEvents(AuthSession.instance.token!));
    await _future;
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: _refresh,
      child: FutureBuilder<List<Evento>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return ErrorState(error: snapshot.error!, onRetry: _refresh);
          }
          final events = snapshot.data ?? [];
          if (events.isEmpty) {
            return const EmptyState(
              icon: Icons.event_note_outlined,
              message: 'Você ainda não criou nenhum evento.',
            );
          }
          final formatter = DateFormat('dd/MM/yyyy HH:mm');
          return ContentWidth(
            child: ListView.builder(
              padding: _listPadding,
              itemCount: events.length,
              itemBuilder: (context, index) {
                final event = events[index];
                return Card(
                  margin: const EdgeInsets.only(bottom: AppSpacing.listGap),
                  child: ListTile(
                    leading: Icon(_iconeTipo(event.tipo)),
                    title: Text(event.titulo, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(
                      '${formatter.format(event.dataHora)}${event.motivoRejeicao != null ? '\nMotivo: ${event.motivoRejeicao}' : ''}',
                    ),
                    isThreeLine: event.motivoRejeicao != null,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _StatusBadge(status: event.status),
                        if (_podeEditarEvento(event))
                          IconButton(
                            icon: const Icon(Icons.edit_outlined, size: 20),
                            tooltip: 'Editar evento',
                            onPressed: () => _abrirEdicaoEvento(context, event, _refresh),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Aba: Aprovações pendentes (Venerável Mestre / Admin)
// ---------------------------------------------------------------------------

class _PendingApprovalTab extends StatefulWidget {
  const _PendingApprovalTab();

  @override
  State<_PendingApprovalTab> createState() => _PendingApprovalTabState();
}

class _PendingApprovalTabState extends State<_PendingApprovalTab> {
  final ApiClient _api = ApiClient();
  late Future<List<Evento>> _future;

  @override
  void initState() {
    super.initState();
    _future = _api.getPendingEvents(AuthSession.instance.token!, lojaId: AuthSession.instance.effectiveLojaId);
  }

  Future<void> _refresh() async {
    setState(() => _future = _api.getPendingEvents(AuthSession.instance.token!, lojaId: AuthSession.instance.effectiveLojaId));
    await _future;
  }

  Future<void> _approve(Evento evento) async {
    try {
      await _api.approveEvent(AuthSession.instance.token!, evento.id);
      await _refresh();
      // Só agora o evento pode ir ao feed: o backend recusa publicar evento
      // não aprovado. Este é o único momento em que a oferta cabe para um
      // evento criado por outro irmão.
      if (mounted) await perguntarSePublicarNoFeed(context, [evento], aposAprovacao: true);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erro: $e')));
    }
  }

  Future<void> _reject(Evento evento) async {
    final motivoController = TextEditingController();
    final motivo = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rejeitar evento'),
        content: TextField(
          controller: motivoController,
          decoration: const InputDecoration(labelText: 'Motivo (opcional)', border: OutlineInputBorder()),
          maxLines: 3,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: context.statusColors.danger),
            onPressed: () => Navigator.of(context).pop(motivoController.text.trim()),
            child: const Text('Rejeitar'),
          ),
        ],
      ),
    );
    if (motivo == null) return;

    try {
      await _api.rejectEvent(AuthSession.instance.token!, evento.id, motivo: motivo.isEmpty ? null : motivo);
      await _refresh();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erro: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: _refresh,
      child: FutureBuilder<List<Evento>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return ErrorState(error: snapshot.error!, onRetry: _refresh);
          }
          final events = snapshot.data ?? [];
          if (events.isEmpty) {
            return const EmptyState(
              icon: Icons.task_alt,
              message: 'Nenhum evento aguardando aprovação.',
            );
          }
          final formatter = DateFormat('dd/MM/yyyy HH:mm');
          return ContentWidth(
            child: ListView.builder(
              padding: _listPadding,
              itemCount: events.length,
              itemBuilder: (context, index) {
                final event = events[index];
                return Card(
                  margin: const EdgeInsets.only(bottom: AppSpacing.listGap),
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          event.titulo,
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                        Text(
                          'Criado por ${event.organizador.nome} • ${formatter.format(event.dataHora)}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Text(event.descricao),
                        const SizedBox(height: AppSpacing.sm + 4),
                        Wrap(
                          alignment: WrapAlignment.end,
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.sm,
                          children: [
                            if (_podeEditarEvento(event))
                              OutlinedButton.icon(
                                onPressed: () => _abrirEdicaoEvento(context, event, _refresh),
                                icon: const Icon(Icons.edit_outlined, size: 18),
                                label: const Text('Editar'),
                              ),
                            OutlinedButton.icon(
                              onPressed: () => _reject(event),
                              icon: const Icon(Icons.close, size: 18),
                              label: const Text('Rejeitar'),
                            ),
                            FilledButton.icon(
                              onPressed: () => _approve(event),
                              icon: const Icon(Icons.check, size: 18),
                              label: const Text('Aprovar'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}
