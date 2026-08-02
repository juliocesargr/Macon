import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/session/auth_session.dart';
import '../../core/theme/spacing.dart';
import '../../core/widgets/content_width.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/error_state.dart';
import '../admin/users_screen.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  final ApiClient _api = ApiClient();
  late Future<List<Notificacao>> _future;
  List<Notificacao>? _notificacoes;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<List<Notificacao>> _load() async {
    final data = await _api.getNotifications(AuthSession.instance.token!);
    _notificacoes = data;
    return data;
  }

  Future<void> _refresh() async {
    setState(() => _future = _load());
    await _future;
  }

  void _removerDaLista(Notificacao notificacao) {
    setState(() => _notificacoes?.removeWhere((n) => n.id == notificacao.id));
  }

  Future<void> _marcarLida(Notificacao notificacao) async {
    if (notificacao.lida) return;
    try {
      await _api.markNotificationRead(AuthSession.instance.token!, notificacao.id);
      final index = _notificacoes?.indexWhere((n) => n.id == notificacao.id) ?? -1;
      if (index != -1) {
        setState(() {
          _notificacoes![index] = Notificacao(
            id: notificacao.id,
            eventoId: notificacao.eventoId,
            evento: notificacao.evento,
            tipo: notificacao.tipo,
            mensagem: notificacao.mensagem,
            lida: true,
            criadoEm: notificacao.criadoEm,
          );
        });
      }
    } catch (_) {
      // Falha silenciosa: não é crítico se a marcação de leitura falhar.
    }
  }

  Future<void> _confirmarPresenca(Notificacao notificacao, bool vai) async {
    if (notificacao.eventoId == null) return;
    final token = AuthSession.instance.token!;
    try {
      if (vai) {
        await _api.confirmMyAttendance(token, notificacao.eventoId!);
      } else {
        await _api.cancelMyAttendance(token, notificacao.eventoId!);
      }
      // A resposta resolve a notificação — ela some da lista em vez de só
      // ficar marcada como lida, já que não há mais ação pendente nela.
      try {
        await _api.markNotificationRead(token, notificacao.id);
      } catch (_) {
        // Não bloqueia a remoção visual se a marcação de leitura falhar.
      }
      _removerDaLista(notificacao);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(vai ? 'Presença confirmada!' : 'Presença cancelada.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erro: $e')));
      }
    }
  }

  void _verUsuariosPendentes() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const UsersScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notificações'),
        actions: [
          IconButton(
            icon: const Icon(Icons.done_all),
            tooltip: 'Marcar todas como lidas',
            onPressed: () async {
              await _api.markAllNotificationsRead(AuthSession.instance.token!);
              await _refresh();
            },
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: FutureBuilder<List<Notificacao>>(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return ErrorState(error: snapshot.error!, onRetry: _refresh);
            }
            final notificacoes = _notificacoes ?? snapshot.data ?? [];
            if (notificacoes.isEmpty) {
              return const EmptyState(
                icon: Icons.notifications_none,
                message: 'Nenhuma notificação por aqui.',
              );
            }
            final formatter = DateFormat('dd/MM/yyyy HH:mm');
            return ContentWidth(
              child: ListView.builder(
                padding: const EdgeInsets.all(AppSpacing.md),
                itemCount: notificacoes.length,
                itemBuilder: (context, index) {
                  final notificacao = notificacoes[index];
                  final evento = notificacao.evento;
                  final jaConfirmou = evento?.minhaPresenca == 'Presente';
                  return Card(
                    margin: const EdgeInsets.only(bottom: AppSpacing.listGap),
                    color: notificacao.lida ? null : Theme.of(context).colorScheme.primaryContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(_iconeNotificacao(notificacao.tipo)),
                              const SizedBox(width: AppSpacing.sm),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(notificacao.mensagem),
                                    const SizedBox(height: 4),
                                    Text(
                                      formatter.format(notificacao.criadoEm),
                                      style: Theme.of(context).textTheme.labelSmall,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          if (notificacao.tipo == 'confirmar_presenca' && notificacao.eventoId != null) ...[
                            const SizedBox(height: AppSpacing.sm),
                            Wrap(
                              alignment: WrapAlignment.end,
                              spacing: AppSpacing.sm,
                              children: [
                                OutlinedButton.icon(
                                  onPressed: () => _confirmarPresenca(notificacao, false),
                                  icon: const Icon(Icons.close, size: 18),
                                  label: const Text('Não vou'),
                                ),
                                FilledButton.icon(
                                  onPressed: jaConfirmou ? null : () => _confirmarPresenca(notificacao, true),
                                  icon: const Icon(Icons.check, size: 18),
                                  label: Text(jaConfirmou ? 'Confirmado' : 'Vou'),
                                ),
                              ],
                            ),
                          ],
                          if (notificacao.tipo == 'cadastro_pendente') ...[
                            const SizedBox(height: AppSpacing.sm),
                            Align(
                              alignment: Alignment.centerRight,
                              child: FilledButton.icon(
                                onPressed: () {
                                  _marcarLida(notificacao);
                                  _verUsuariosPendentes();
                                },
                                icon: const Icon(Icons.how_to_reg_outlined, size: 18),
                                label: const Text('Ver usuários'),
                              ),
                            ),
                          ],
                          if (!notificacao.lida) ...[
                            const SizedBox(height: AppSpacing.sm),
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton(
                                onPressed: () => _marcarLida(notificacao),
                                child: const Text('Marcar como lida'),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                },
              ),
            );
          },
        ),
      ),
    );
  }
}

IconData _iconeNotificacao(String tipo) {
  switch (tipo) {
    case 'confirmar_presenca':
      return Icons.event_available_outlined;
    case 'cadastro_pendente':
      return Icons.how_to_reg_outlined;
    case 'curtida':
      return Icons.thumb_up_alt_outlined;
    case 'comentario':
      return Icons.comment_outlined;
    default:
      return Icons.notifications_outlined;
  }
}
