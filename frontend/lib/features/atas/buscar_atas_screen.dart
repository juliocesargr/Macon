import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/session/auth_session.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/spacing.dart';
import '../../core/widgets/content_width.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/error_state.dart';

/// Busca de atas da loja (por título do evento, ata ou resumo), com
/// exportação em PDF. Restrita a Venerável Mestre / administradores.
class BuscarAtasScreen extends StatefulWidget {
  const BuscarAtasScreen({super.key});

  @override
  State<BuscarAtasScreen> createState() => _BuscarAtasScreenState();
}

class _BuscarAtasScreenState extends State<BuscarAtasScreen> {
  final ApiClient _api = ApiClient();
  final _buscaCtrl = TextEditingController();
  late Future<List<AtaReuniao>> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  @override
  void dispose() {
    _buscaCtrl.dispose();
    super.dispose();
  }

  Future<List<AtaReuniao>> _load() {
    return _api.searchAtas(
      AuthSession.instance.token!,
      lojaId: AuthSession.instance.effectiveLojaId,
      q: _buscaCtrl.text.trim().isEmpty ? null : _buscaCtrl.text.trim(),
    );
  }

  void _buscar() => setState(() => _future = _load());

  Future<void> _exportarPdf(AtaReuniao ata) async {
    final url = _api.ataPdfUrl(AuthSession.instance.token!, ata.id);
    final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Não foi possível abrir o PDF')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Atas das reuniões')),
      body: ContentWidth(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: TextField(
                controller: _buscaCtrl,
                decoration: InputDecoration(
                  hintText: 'Buscar por reunião, ata ou resumo...',
                  border: const OutlineInputBorder(),
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: IconButton(icon: const Icon(Icons.arrow_forward), onPressed: _buscar),
                ),
                onSubmitted: (_) => _buscar(),
              ),
            ),
            Expanded(
              child: FutureBuilder<List<AtaReuniao>>(
                future: _future,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snapshot.hasError) {
                    return ErrorState(error: snapshot.error!, onRetry: _buscar);
                  }
                  final atas = snapshot.data ?? [];
                  if (atas.isEmpty) {
                    return const EmptyState(
                      icon: Icons.description_outlined,
                      message: 'Nenhuma ata encontrada.',
                    );
                  }
                  final f = DateFormat('dd/MM/yyyy');
                  return ListView.builder(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.md, 0, AppSpacing.md, AppSpacing.md),
                    itemCount: atas.length,
                    itemBuilder: (context, index) {
                      final ata = atas[index];
                      return Card(
                        margin: const EdgeInsets.only(bottom: AppSpacing.listGap),
                        child: Padding(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      ata.eventoTitulo ?? 'Reunião',
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium
                                          ?.copyWith(fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                  if (ata.aprovada)
                                    Icon(Icons.verified, size: 18, color: context.statusColors.success),
                                ],
                              ),
                              if (ata.eventoData != null)
                                Text(f.format(ata.eventoData!),
                                    style: Theme.of(context).textTheme.bodySmall),
                              if ((ata.resumoExecutivo ?? '').isNotEmpty) ...[
                                const SizedBox(height: AppSpacing.sm),
                                Text(
                                  ata.resumoExecutivo!,
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                              const SizedBox(height: AppSpacing.sm),
                              Align(
                                alignment: Alignment.centerRight,
                                child: OutlinedButton.icon(
                                  onPressed: () => _exportarPdf(ata),
                                  icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                                  label: const Text('Exportar PDF'),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
