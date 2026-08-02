import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/session/auth_session.dart';
import '../../core/theme/spacing.dart';
import '../../core/widgets/content_width.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/error_state.dart';
import 'create_material_dialog.dart';

/// Aba Estudos e Aprendizagem: o acervo da Loja, cortado pelo grau do obreiro.
///
/// Grau 3 (Mestre) alcança 1, 2 e 3; grau 2 (Companheiro) alcança 1 e 2; grau
/// 1 (Aprendiz) só o 1. O corte é feito no backend — o que não é do grau do
/// obreiro não chega nem como título —, então esta tela não filtra nada por
/// conta própria: ela só reflete o que veio e trava os controles.
class EstudosScreen extends StatefulWidget {
  const EstudosScreen({super.key});

  @override
  State<EstudosScreen> createState() => _EstudosScreenState();
}

class _EstudosScreenState extends State<EstudosScreen> {
  final ApiClient _api = ApiClient();
  final _buscaController = TextEditingController();

  late Future<EstudoOpcoes> _opcoesFuture;
  Future<List<MaterialEstudo>>? _future;
  String? _grauFiltro;

  @override
  void initState() {
    super.initState();
    _opcoesFuture = _api.getEstudoOpcoes(AuthSession.instance.token!);
    _future = _load();
  }

  @override
  void dispose() {
    _buscaController.dispose();
    super.dispose();
  }

  Future<List<MaterialEstudo>> _load() {
    final termo = _buscaController.text.trim();
    return _api.getMateriaisEstudo(
      AuthSession.instance.token!,
      grau: _grauFiltro,
      q: termo.isEmpty ? null : termo,
      lojaId: AuthSession.instance.effectiveLojaId,
    );
  }

  Future<void> _refresh() async {
    setState(() => _future = _load());
    await _future;
  }

  void _erro(Object e) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
  }

  Future<void> _novoMaterial(EstudoOpcoes opcoes) async {
    final criado = await showCreateMaterialDialog(context, opcoes);
    if (criado != null) await _refresh();
  }

  Future<void> _editarMaterial(EstudoOpcoes opcoes, MaterialEstudo material) async {
    final atualizado = await showCreateMaterialDialog(context, opcoes, material: material);
    if (atualizado != null) await _refresh();
  }

  Future<void> _arquivarMaterial(MaterialEstudo material) async {
    try {
      await _api.updateMaterialEstudo(
        AuthSession.instance.token!,
        material.id,
        ativo: !material.ativo,
      );
      await _refresh();
    } catch (e) {
      _erro(e);
    }
  }

  Future<void> _excluirMaterial(MaterialEstudo material) async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Excluir material?'),
        content: Text('Tem certeza que deseja excluir "${material.titulo}"?'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Excluir'),
          ),
        ],
      ),
    );
    if (confirmar != true) return;
    try {
      await _api.deleteMaterialEstudo(AuthSession.instance.token!, material.id);
      await _refresh();
    } catch (e) {
      _erro(e);
    }
  }

  void _abrirMaterial(MaterialEstudo material) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(material.titulo),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: AppSpacing.sm,
                  children: [
                    Chip(
                      label: Text('Grau ${material.grauNumero} — ${material.grau}'),
                      visualDensity: VisualDensity.compact,
                    ),
                    Chip(label: Text(material.tipo), visualDensity: VisualDensity.compact),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                if (material.descricao != null && material.descricao!.isNotEmpty) ...[
                  Text(material.descricao!,
                      style: Theme.of(context).textTheme.bodySmall),
                  const SizedBox(height: AppSpacing.md),
                ],
                if (material.conteudo != null && material.conteudo!.isNotEmpty)
                  Text(material.conteudo!),
                if (material.arquivoUrl != null && material.arquivoUrl!.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.md),
                  SelectableText(
                    material.arquivoUrl!,
                    style: TextStyle(color: Theme.of(context).colorScheme.primary),
                  ),
                ],
                if (material.criadoPor != null) ...[
                  const SizedBox(height: AppSpacing.md),
                  Text('Publicado por ${material.criadoPor!.nome}',
                      style: Theme.of(context).textTheme.bodySmall),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Fechar')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<EstudoOpcoes>(
      future: _opcoesFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return ErrorState(
            error: snapshot.error!,
            onRetry: () => setState(
              () => _opcoesFuture = _api.getEstudoOpcoes(AuthSession.instance.token!),
            ),
          );
        }
        final opcoes = snapshot.data!;
        return Scaffold(
          floatingActionButton: opcoes.podePublicar
              ? FloatingActionButton(
                  onPressed: () => _novoMaterial(opcoes),
                  tooltip: 'Publicar material',
                  child: const Icon(Icons.add),
                )
              : null,
          body: RefreshIndicator(
            onRefresh: _refresh,
            child: ContentWidth(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                        AppSpacing.md, AppSpacing.md, AppSpacing.md, AppSpacing.sm),
                    child: TextField(
                      controller: _buscaController,
                      decoration: InputDecoration(
                        hintText: 'Buscar no acervo...',
                        prefixIcon: const Icon(Icons.search),
                        border: const OutlineInputBorder(),
                        isDense: true,
                        suffixIcon: _buscaController.text.isEmpty
                            ? null
                            : IconButton(
                                icon: const Icon(Icons.clear),
                                onPressed: () {
                                  _buscaController.clear();
                                  _refresh();
                                },
                              ),
                      ),
                      onSubmitted: (_) => _refresh(),
                    ),
                  ),
                  // Graus acima do do obreiro aparecem desabilitados, com
                  // cadeado: ele vê que existe um degrau adiante, mas não o
                  // conteúdo.
                  SizedBox(
                    height: 40,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(right: AppSpacing.sm),
                          child: ChoiceChip(
                            label: const Text('Todos'),
                            selected: _grauFiltro == null,
                            onSelected: (_) => setState(() {
                              _grauFiltro = null;
                              _future = _load();
                            }),
                          ),
                        ),
                        for (final g in opcoes.graus)
                          Padding(
                            padding: const EdgeInsets.only(right: AppSpacing.sm),
                            child: ChoiceChip(
                              label: Text('Grau ${g.numero} — ${g.nome}'),
                              avatar: g.liberado ? null : const Icon(Icons.lock, size: 16),
                              selected: _grauFiltro == g.nome,
                              onSelected: g.liberado
                                  ? (_) => setState(() {
                                        _grauFiltro = g.nome;
                                        _future = _load();
                                      })
                                  : null,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Expanded(
                    child: FutureBuilder<List<MaterialEstudo>>(
                      future: _future,
                      builder: (context, snap) {
                        if (snap.connectionState == ConnectionState.waiting) {
                          return const Center(child: CircularProgressIndicator());
                        }
                        if (snap.hasError) {
                          return ErrorState(error: snap.error!, onRetry: _refresh);
                        }
                        final materiais = snap.data ?? [];
                        if (materiais.isEmpty) {
                          return EmptyState(
                            icon: Icons.menu_book_outlined,
                            message: opcoes.podePublicar
                                ? 'Nenhum material no acervo. Toque em + para publicar.'
                                : 'Nenhum material disponível para o seu grau ainda.',
                          );
                        }
                        return ListView.builder(
                          padding: const EdgeInsets.fromLTRB(
                            AppSpacing.md,
                            AppSpacing.md,
                            AppSpacing.md,
                            AppSpacing.fabClearance,
                          ),
                          itemCount: materiais.length,
                          itemBuilder: (context, index) {
                            final material = materiais[index];
                            return Card(
                              margin: const EdgeInsets.only(bottom: AppSpacing.listGap),
                              child: ListTile(
                                onTap: () => _abrirMaterial(material),
                                leading: CircleAvatar(
                                  backgroundColor:
                                      Theme.of(context).colorScheme.primaryContainer,
                                  child: Text(
                                    '${material.grauNumero}',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: Theme.of(context).colorScheme.primary,
                                    ),
                                  ),
                                ),
                                title: Text(
                                  material.titulo,
                                  style: const TextStyle(fontWeight: FontWeight.bold),
                                ),
                                subtitle: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${material.tipo} • Grau ${material.grauNumero} — ${material.grau}'
                                      '${material.ativo ? '' : ' • Arquivado'}',
                                      style: Theme.of(context).textTheme.bodySmall,
                                    ),
                                    if (material.descricao != null &&
                                        material.descricao!.isNotEmpty)
                                      Text(material.descricao!,
                                          maxLines: 2, overflow: TextOverflow.ellipsis),
                                  ],
                                ),
                                trailing: opcoes.podePublicar
                                    ? PopupMenuButton<String>(
                                        onSelected: (acao) {
                                          switch (acao) {
                                            case 'editar':
                                              _editarMaterial(opcoes, material);
                                              break;
                                            case 'arquivar':
                                              _arquivarMaterial(material);
                                              break;
                                            case 'excluir':
                                              _excluirMaterial(material);
                                              break;
                                          }
                                        },
                                        itemBuilder: (context) => [
                                          const PopupMenuItem(
                                              value: 'editar', child: Text('Editar')),
                                          PopupMenuItem(
                                            value: 'arquivar',
                                            child: Text(
                                                material.ativo ? 'Arquivar' : 'Reativar'),
                                          ),
                                          const PopupMenuItem(
                                              value: 'excluir', child: Text('Excluir')),
                                        ],
                                      )
                                    : null,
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
          ),
        );
      },
    );
  }
}
