import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/session/auth_session.dart';
import '../../core/theme/spacing.dart';
import '../../core/widgets/content_width.dart';
import '../../core/widgets/error_state.dart';
import '../../core/widgets/section_title.dart';
import 'loja_logo_picker.dart';
import 'edit_loja_dialog.dart';

class LojaScreen extends StatelessWidget {
  const LojaScreen({super.key});

  @override
  Widget build(BuildContext context) {
    // Membros/mestres sempre usam o própria loja; administradores sem
    // loja fixa usam a loja escolhida na tela inicial de sessão
    // (ver AuthSession.effectiveLojaId / SelectLojaScreen).
    final lojaId = AuthSession.instance.effectiveLojaId;
    if (lojaId == null) {
      return const Center(child: Text('Nenhuma loja selecionada.'));
    }
    return LojaDetailView(lojaId: lojaId);
  }
}

class LojaDetailView extends StatefulWidget {
  final String lojaId;

  const LojaDetailView({super.key, required this.lojaId});

  @override
  State<LojaDetailView> createState() => _LojaDetailViewState();
}

class _LojaData {
  final Loja loja;
  final List<Usuario> membros;

  _LojaData(this.loja, this.membros);
}

class _LojaDetailViewState extends State<LojaDetailView> {
  final ApiClient _api = ApiClient();
  late Future<_LojaData> _lojaFuture;

  bool get _podeEditar {
    final user = AuthSession.instance.currentUser;
    return user != null &&
        (user.perfilAcesso == 'admin' ||
            (user.perfilAcesso == 'veneravel_mestre' && user.lojaId == widget.lojaId));
  }

  @override
  void initState() {
    super.initState();
    _lojaFuture = _loadLoja();
  }

  Future<_LojaData> _loadLoja() async {
    final token = AuthSession.instance.token!;
    final isOwnLoja = AuthSession.instance.currentUser?.lojaId == widget.lojaId;
    final results = await Future.wait([
      _api.getLoja(token, lojaId: isOwnLoja ? null : widget.lojaId),
      _api.getUsers(token, lojaId: isOwnLoja ? null : widget.lojaId),
    ]);
    return _LojaData(results[0] as Loja, results[1] as List<Usuario>);
  }

  Future<void> _refresh() async {
    setState(() => _lojaFuture = _loadLoja());
    await _lojaFuture;
  }

  Future<void> _openEdit(Loja loja) async {
    final updated = await showEditLojaDialog(context, loja);
    if (updated != null) await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: _podeEditar
          ? FutureBuilder<_LojaData>(
              future: _lojaFuture,
              builder: (context, snapshot) {
                if (!snapshot.hasData) return const SizedBox.shrink();
                return FloatingActionButton(
                  onPressed: () => _openEdit(snapshot.data!.loja),
                  tooltip: 'Editar loja',
                  child: const Icon(Icons.edit),
                );
              },
            )
          : null,
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: FutureBuilder<_LojaData>(
          future: _lojaFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return ErrorState(error: snapshot.error!, onRetry: _refresh);
            }
            final loja = snapshot.data!.loja;
            final membros = snapshot.data!.membros;

            return SingleChildScrollView(
              child: ContentWidth(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    LojaLogoPicker(
                      loja: loja,
                      podeEditar: _podeEditar,
                      onUpdated: (_) => _refresh(),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.md,
                        AppSpacing.md,
                        AppSpacing.md,
                        AppSpacing.fabClearance,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${loja.nome} nº ${loja.numero}',
                            style: Theme.of(context)
                                .textTheme
                                .headlineMedium
                                ?.copyWith(fontWeight: FontWeight.bold),
                          ),
                          Row(
                            children: [
                              const Icon(Icons.location_city, size: 16, color: Colors.grey),
                              const SizedBox(width: AppSpacing.sm),
                              Flexible(
                                child: Text(
                                  '${loja.cidade} - ${loja.estado}',
                                  style: const TextStyle(color: Colors.grey),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.md),
                          const SectionTitle('História'),
                          const SizedBox(height: AppSpacing.sm),
                          Text(loja.historia ?? 'Sem histórico cadastrado.'),
                          if (loja.contatos != null) ...[
                            const SizedBox(height: AppSpacing.md),
                            const SectionTitle('Contatos'),
                            const SizedBox(height: AppSpacing.sm),
                            Text(loja.contatos!),
                          ],
                          const SizedBox(height: AppSpacing.md),
                          const SectionTitle('Diretoria e Membros'),
                          const SizedBox(height: AppSpacing.sm),
                          if (membros.isEmpty)
                            const Text('Nenhum membro cadastrado neste loja ainda.')
                          else
                            ListView.builder(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              itemCount: membros.length,
                              itemBuilder: (context, index) {
                                final member = membros[index];
                                return ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: CircleAvatar(
                                    backgroundImage:
                                        member.fotoUrl != null ? NetworkImage(member.fotoUrl!) : null,
                                    child: member.fotoUrl == null ? const Icon(Icons.person) : null,
                                  ),
                                  title: Text(member.nome, maxLines: 1, overflow: TextOverflow.ellipsis),
                                  subtitle: Text(member.cargo ?? member.tipoContaDescricao,
                                      maxLines: 1, overflow: TextOverflow.ellipsis),
                                );
                              },
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
