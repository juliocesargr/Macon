import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/session/auth_session.dart';
import '../../core/theme/spacing.dart';
import '../../core/widgets/content_width.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/error_state.dart';
import 'create_service_dialog.dart';

/// Aba Network: um diretório de serviços que os próprios Maçons oferecem
/// uns aos outros (ex.: Engenharia Civil, Odontologia, Elétrica).
class NetworkScreen extends StatefulWidget {
  const NetworkScreen({super.key});

  @override
  State<NetworkScreen> createState() => _NetworkScreenState();
}

class _NetworkScreenState extends State<NetworkScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Material(
          color: Theme.of(context).colorScheme.surface,
          elevation: 1,
          child: TabBar(
            controller: _tabController,
            tabs: const [
              Tab(text: 'Buscar'),
              Tab(text: 'Meus Serviços'),
            ],
          ),
        ),
        Expanded(
          child: TabBarView(
            controller: _tabController,
            children: const [_BuscarTab(), _MeusServicosTab()],
          ),
        ),
      ],
    );
  }
}

const _listPadding = EdgeInsets.fromLTRB(
  AppSpacing.md,
  AppSpacing.md,
  AppSpacing.md,
  AppSpacing.fabClearance,
);

// ---------------------------------------------------------------------------
// Aba de busca (todos os serviços ativos, de qualquer loja)
// ---------------------------------------------------------------------------

class _BuscarTab extends StatefulWidget {
  const _BuscarTab();

  @override
  State<_BuscarTab> createState() => _BuscarTabState();
}

class _BuscarTabState extends State<_BuscarTab> {
  final ApiClient _api = ApiClient();
  late Future<List<String>> _categoriasFuture;
  late Future<List<ServicoProfissional>> _servicosFuture;
  String? _categoria;
  final _buscaController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _categoriasFuture = _api.getServiceCategories(AuthSession.instance.token!);
    _servicosFuture = _load();
  }

  Future<List<ServicoProfissional>> _load() {
    return _api.getServices(
      AuthSession.instance.token!,
      categoria: _categoria,
      q: _buscaController.text.trim().isEmpty ? null : _buscaController.text.trim(),
    );
  }

  Future<void> _refresh() async {
    setState(() => _servicosFuture = _load());
    await _servicosFuture;
  }

  Future<void> _abrirContato(ServicoProfissional servico) async {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(servico.titulo),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Oferecido por: ${servico.usuario.nome}'),
            if (servico.lojaNome != null)
              Text('Loja: ${servico.lojaNome}', style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: AppSpacing.sm),
            Text(servico.descricao),
            const SizedBox(height: AppSpacing.sm),
            Text('Contato: ${servico.contato}', style: const TextStyle(fontWeight: FontWeight.bold)),
            Text('E-mail: ${servico.usuario.email}', style: const TextStyle(fontWeight: FontWeight.bold)),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Fechar')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ContentWidth(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.md, AppSpacing.md, AppSpacing.sm),
              child: TextField(
                controller: _buscaController,
                decoration: InputDecoration(
                  hintText: 'Buscar por título ou descrição...',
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
            FutureBuilder<List<String>>(
              future: _categoriasFuture,
              builder: (context, snapshot) {
                final categorias = snapshot.data ?? const [];
                if (categorias.isEmpty) return const SizedBox.shrink();
                return SizedBox(
                  height: 40,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: AppSpacing.sm),
                        child: ChoiceChip(
                          label: const Text('Todas'),
                          selected: _categoria == null,
                          onSelected: (_) => setState(() {
                            _categoria = null;
                            _servicosFuture = _load();
                          }),
                        ),
                      ),
                      for (final c in categorias)
                        Padding(
                          padding: const EdgeInsets.only(right: AppSpacing.sm),
                          child: ChoiceChip(
                            label: Text(c),
                            selected: _categoria == c,
                            onSelected: (_) => setState(() {
                              _categoria = c;
                              _servicosFuture = _load();
                            }),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: AppSpacing.sm),
            Expanded(
              child: FutureBuilder<List<ServicoProfissional>>(
                future: _servicosFuture,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snapshot.hasError) {
                    return ErrorState(error: snapshot.error!, onRetry: _refresh);
                  }
                  final servicos = snapshot.data ?? [];
                  if (servicos.isEmpty) {
                    return const EmptyState(
                      icon: Icons.handshake_outlined,
                      message: 'Nenhum serviço encontrado.',
                    );
                  }
                  return ListView.builder(
                    padding: _listPadding,
                    itemCount: servicos.length,
                    itemBuilder: (context, index) {
                      final servico = servicos[index];
                      return Card(
                        margin: const EdgeInsets.only(bottom: AppSpacing.listGap),
                        child: ListTile(
                          leading: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              CircleAvatar(
                                backgroundColor: Theme.of(context).colorScheme.primaryContainer,
                                backgroundImage: servico.usuario.fotoUrl != null
                                    ? NetworkImage(servico.usuario.fotoUrl!)
                                    : null,
                                child: servico.usuario.fotoUrl == null
                                    ? Icon(Icons.person, color: Theme.of(context).colorScheme.primary)
                                    : null,
                              ),
                              if (servico.lojaLogoUrl != null)
                                Positioned(
                                  right: -4,
                                  bottom: -4,
                                  child: CircleAvatar(
                                    radius: 9,
                                    backgroundColor: Theme.of(context).colorScheme.surface,
                                    backgroundImage: NetworkImage(servico.lojaLogoUrl!),
                                  ),
                                ),
                            ],
                          ),
                          title: Text(servico.titulo, style: const TextStyle(fontWeight: FontWeight.bold)),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('${servico.categoria} • ${servico.usuario.nome}',
                                  style: textTheme.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                              Text(servico.descricao, maxLines: 2, overflow: TextOverflow.ellipsis),
                            ],
                          ),
                          isThreeLine: true,
                          onTap: () => _abrirContato(servico),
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

  @override
  void dispose() {
    _buscaController.dispose();
    super.dispose();
  }
}

// ---------------------------------------------------------------------------
// Aba "Meus Serviços" (gerenciar os próprios)
// ---------------------------------------------------------------------------

class _MeusServicosTab extends StatefulWidget {
  const _MeusServicosTab();

  @override
  State<_MeusServicosTab> createState() => _MeusServicosTabState();
}

class _MeusServicosTabState extends State<_MeusServicosTab> {
  final ApiClient _api = ApiClient();
  late Future<List<ServicoProfissional>> _future;
  late Future<List<String>> _categoriasFuture;

  @override
  void initState() {
    super.initState();
    _categoriasFuture = _api.getServiceCategories(AuthSession.instance.token!);
    _future = _api.getMyServices(AuthSession.instance.token!);
  }

  Future<void> _refresh() async {
    setState(() => _future = _api.getMyServices(AuthSession.instance.token!));
    await _future;
  }

  Future<void> _novoServico() async {
    final categorias = await _categoriasFuture;
    if (!mounted) return;
    final criado = await showCreateServiceDialog(context, categorias);
    if (criado != null) await _refresh();
  }

  Future<void> _editarServico(ServicoProfissional servico) async {
    final categorias = await _categoriasFuture;
    if (!mounted) return;
    final atualizado = await showCreateServiceDialog(context, categorias, servico: servico);
    if (atualizado != null) await _refresh();
  }

  Future<void> _alternarAtivo(ServicoProfissional servico) async {
    try {
      await _api.updateService(AuthSession.instance.token!, servico.id, ativo: !servico.ativo);
      await _refresh();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erro: $e')));
    }
  }

  Future<void> _excluirServico(ServicoProfissional servico) async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Excluir serviço?'),
        content: Text('Tem certeza que deseja excluir "${servico.titulo}"?'),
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
      await _api.deleteService(AuthSession.instance.token!, servico.id);
      await _refresh();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erro: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: FloatingActionButton(
        onPressed: _novoServico,
        tooltip: 'Oferecer um serviço',
        child: const Icon(Icons.add),
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ContentWidth(
          child: FutureBuilder<List<ServicoProfissional>>(
            future: _future,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return ErrorState(error: snapshot.error!, onRetry: _refresh);
              }
              final servicos = snapshot.data ?? [];
              if (servicos.isEmpty) {
                return const EmptyState(
                  icon: Icons.handshake_outlined,
                  message: 'Você ainda não oferece nenhum serviço. Toque em + para adicionar.',
                );
              }
              return ListView.builder(
                padding: _listPadding,
                itemCount: servicos.length,
                itemBuilder: (context, index) {
                  final servico = servicos[index];
                  return Card(
                    margin: const EdgeInsets.only(bottom: AppSpacing.listGap),
                    child: ListTile(
                      title: Text(servico.titulo, style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Text('${servico.categoria} • ${servico.ativo ? "Ativo" : "Inativo"}'),
                      trailing: PopupMenuButton<String>(
                        onSelected: (acao) {
                          switch (acao) {
                            case 'editar':
                              _editarServico(servico);
                              break;
                            case 'alternar':
                              _alternarAtivo(servico);
                              break;
                            case 'excluir':
                              _excluirServico(servico);
                              break;
                          }
                        },
                        itemBuilder: (context) => [
                          const PopupMenuItem(value: 'editar', child: Text('Editar')),
                          PopupMenuItem(value: 'alternar', child: Text(servico.ativo ? 'Desativar' : 'Ativar')),
                          const PopupMenuItem(value: 'excluir', child: Text('Excluir')),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}
