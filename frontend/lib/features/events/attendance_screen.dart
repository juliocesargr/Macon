import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/session/auth_session.dart';
import '../../core/theme/spacing.dart';
import '../../core/widgets/content_width.dart';
import '../../core/widgets/error_state.dart';

/// Tela de chamada/registro de frequência de um evento: lista todos os
/// membros da loja e permite marcar a presença de cada um. Restrita a
/// admin, Venerável Mestre ou a quem organizou o evento (o backend
/// também garante essa regra).
class AttendanceScreen extends StatefulWidget {
  final Evento evento;

  const AttendanceScreen({super.key, required this.evento});

  @override
  State<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends State<AttendanceScreen> {
  final ApiClient _api = ApiClient();
  late Future<List<PresencaEntry>> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<List<PresencaEntry>> _load() {
    return _api.getAttendance(AuthSession.instance.token!, widget.evento.id);
  }

  Future<void> _refresh() async {
    setState(() => _future = _load());
    await _future;
  }

  Future<void> _setStatus(Usuario usuario, String status) async {
    try {
      await _api.setAttendance(AuthSession.instance.token!, widget.evento.id, usuario.id, status);
      await _refresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erro: $e')));
      }
    }
  }

  Future<void> _abrirRelatorio() async {
    final url = _api.attendanceReportUrl(AuthSession.instance.token!, widget.evento.id);
    final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Não foi possível abrir o relatório')));
    }
  }

  Color _corStatus(BuildContext context, String? status) {
    switch (status) {
      case 'Presente':
        return Colors.green;
      case 'Falta Justificada':
        return Colors.orange;
      case 'Falta Não Justificada':
        return Colors.red;
      default:
        return Colors.grey;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Frequência — ${widget.evento.titulo}'),
        actions: [
          IconButton(
            onPressed: _abrirRelatorio,
            icon: const Icon(Icons.picture_as_pdf_outlined),
            tooltip: 'Gerar relatório PDF',
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: FutureBuilder<List<PresencaEntry>>(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return ErrorState(error: snapshot.error!, onRetry: _refresh);
            }
            final entradas = snapshot.data ?? [];
            final registrados = entradas.where((e) => e.status != null).length;
            return ContentWidth(
              child: ListView.builder(
                padding: const EdgeInsets.all(AppSpacing.md),
                itemCount: entradas.length + 1,
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.md),
                      child: Text(
                        '$registrados de ${entradas.length} membros com frequência registrada',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Colors.grey),
                      ),
                    );
                  }
                  final entrada = entradas[index - 1];
                  final cor = _corStatus(context, entrada.status);
                  return Card(
                    margin: const EdgeInsets.only(bottom: AppSpacing.sm),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
                      child: Row(
                        children: [
                          CircleAvatar(
                            backgroundColor: cor.withValues(alpha: 0.15),
                            backgroundImage: entrada.usuario.fotoUrl != null
                                ? NetworkImage(entrada.usuario.fotoUrl!)
                                : null,
                            child: entrada.usuario.fotoUrl == null
                                ? Icon(Icons.person, color: cor)
                                : null,
                          ),
                          const SizedBox(width: AppSpacing.sm + 4),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  entrada.usuario.nome,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontWeight: FontWeight.w600),
                                ),
                                Text(
                                  entrada.status ?? 'Não registrado',
                                  style: TextStyle(color: cor, fontSize: 12, fontWeight: FontWeight.bold),
                                ),
                              ],
                            ),
                          ),
                          PopupMenuButton<String>(
                            tooltip: 'Registrar frequência',
                            icon: const Icon(Icons.edit_calendar_outlined),
                            onSelected: (status) => _setStatus(entrada.usuario, status),
                            itemBuilder: (context) => statusFrequenciaOpcoes
                                .map((s) => PopupMenuItem(value: s, child: Text(s)))
                                .toList(),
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
      ),
    );
  }
}
