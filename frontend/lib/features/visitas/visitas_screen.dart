import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/session/auth_session.dart';
import '../../core/theme/spacing.dart';
import '../../core/widgets/content_width.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/error_state.dart';
import 'create_loja_externa_dialog.dart';
import 'create_visita_dialog.dart';
import 'finalizar_visita_dialog.dart';

/// Aba Visita: o registro das visitas do obreiro a outras Lojas, e o cadastro
/// das Lojas que servem de destino a essas visitas.
///
/// As duas sub-abas têm donos diferentes: "Minhas Visitas" é pessoal (cada um
/// só vê as próprias), enquanto "Lojas" é coletivo — a Loja cadastrada por um
/// irmão fica disponível para todos, para não duplicar o mesmo registro.
class VisitasScreen extends StatefulWidget {
  const VisitasScreen({super.key});

  @override
  State<VisitasScreen> createState() => _VisitasScreenState();
}

class _VisitasScreenState extends State<VisitasScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final ApiClient _api = ApiClient();

  late Future<VisitaOpcoes> _opcoesFuture;

  /// Contador incrementado sempre que uma Loja é criada/editada/excluída,
  /// para a aba de visitas recarregar a lista do select.
  int _lojasVersao = 0;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _opcoesFuture = _api.getVisitaOpcoes(AuthSession.instance.token!);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<VisitaOpcoes>(
      future: _opcoesFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return ErrorState(
            error: snapshot.error!,
            onRetry: () => setState(
              () => _opcoesFuture = _api.getVisitaOpcoes(AuthSession.instance.token!),
            ),
          );
        }
        final opcoes = snapshot.data!;
        return Column(
          children: [
            Material(
              color: Theme.of(context).colorScheme.surface,
              elevation: 1,
              child: TabBar(
                controller: _tabController,
                isScrollable: true,
                tabAlignment: TabAlignment.center,
                tabs: const [
                  Tab(text: 'Minhas Visitas'),
                  Tab(text: 'Da Loja'),
                  Tab(text: 'Lojas'),
                ],
              ),
            ),
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [
                  _MinhasVisitasTab(opcoes: opcoes, lojasVersao: _lojasVersao),
                  const _RelatoriosDaLojaTab(),
                  _LojasTab(
                    opcoes: opcoes,
                    onLojasAlteradas: () => setState(() => _lojasVersao++),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

const _listPadding = EdgeInsets.fromLTRB(
  AppSpacing.md,
  AppSpacing.md,
  AppSpacing.md,
  AppSpacing.fabClearance,
);

final _dateFormat = DateFormat('dd/MM/yyyy');

// ---------------------------------------------------------------------------
// Minhas Visitas (histórico pessoal do obreiro)
// ---------------------------------------------------------------------------

class _MinhasVisitasTab extends StatefulWidget {
  final VisitaOpcoes opcoes;
  final int lojasVersao;

  const _MinhasVisitasTab({required this.opcoes, required this.lojasVersao});

  @override
  State<_MinhasVisitasTab> createState() => _MinhasVisitasTabState();
}

class _MinhasVisitasTabState extends State<_MinhasVisitasTab> {
  final ApiClient _api = ApiClient();
  late Future<List<Visita>> _future;

  @override
  void initState() {
    super.initState();
    _future = _api.getVisitas(AuthSession.instance.token!);
  }

  Future<void> _refresh() async {
    setState(() => _future = _api.getVisitas(AuthSession.instance.token!));
    await _future;
  }

  void _erro(Object e) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
  }

  Future<void> _novaVisita() async {
    final List<LojaExterna> lojas;
    try {
      lojas = await _api.getLojasExternas(AuthSession.instance.token!);
    } catch (e) {
      _erro(e);
      return;
    }
    if (!mounted) return;
    if (lojas.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Cadastre uma Loja na aba "Lojas" antes de registrar a visita.')),
      );
      return;
    }
    final criada = await showCreateVisitaDialog(context, widget.opcoes, lojas);
    if (criada != null) await _refresh();
  }

  Future<void> _editarVisita(Visita visita) async {
    final atualizada =
        await showCreateVisitaDialog(context, widget.opcoes, const [], visita: visita);
    if (atualizada != null) await _refresh();
  }

  Future<void> _finalizarVisita(Visita visita) async {
    // O diálogo devolve a visita mesmo se o usuário cancelar depois de mexer
    // nas fotos, porque elas já foram gravadas e a lista precisa recarregar.
    final resultado = await showFinalizarVisitaDialog(context, visita);
    if (resultado != null) await _refresh();
  }

  Future<void> _reabrirVisita(Visita visita) async {
    try {
      await _api.reabrirVisita(AuthSession.instance.token!, visita.id);
      await _refresh();
    } catch (e) {
      _erro(e);
    }
  }

  Future<void> _excluirVisita(Visita visita) async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Excluir visita?'),
        content: Text(
          'Tem certeza que deseja excluir a visita à Loja ${visita.lojaExterna.nome} '
          'em ${_dateFormat.format(visita.data)}?',
        ),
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
      await _api.deleteVisita(AuthSession.instance.token!, visita.id);
      await _refresh();
    } catch (e) {
      _erro(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      floatingActionButton: FloatingActionButton(
        onPressed: _novaVisita,
        tooltip: 'Registrar visita',
        child: const Icon(Icons.add),
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ContentWidth(
          child: FutureBuilder<List<Visita>>(
            future: _future,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return ErrorState(error: snapshot.error!, onRetry: _refresh);
              }
              final visitas = snapshot.data ?? [];
              if (visitas.isEmpty) {
                return const EmptyState(
                  icon: Icons.travel_explore_outlined,
                  message: 'Você ainda não registrou nenhuma visita. Toque em + para começar.',
                );
              }
              return ListView.builder(
                padding: _listPadding,
                itemCount: visitas.length,
                itemBuilder: (context, index) {
                  final visita = visitas[index];
                  final loja = visita.lojaExterna;
                  return Card(
                    margin: const EdgeInsets.only(bottom: AppSpacing.listGap),
                    child: ListTile(
                      isThreeLine: true,
                      leading: CircleAvatar(
                        backgroundColor: Theme.of(context).colorScheme.primaryContainer,
                        child: Icon(Icons.account_balance,
                            color: Theme.of(context).colorScheme.primary),
                      ),
                      title: Text('${loja.nome} nº ${loja.numero}',
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Or∴ de ${loja.oriente}/${loja.estado} • ${loja.rito}',
                              style: textTheme.bodySmall,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis),
                          Text(
                            '${_dateFormat.format(visita.data)} • Sessão ${visita.tipoSessao}'
                            ' • Grau ${visita.grauSessao}',
                            style: textTheme.bodySmall,
                          ),
                          if (visita.observacoes != null && visita.observacoes!.isNotEmpty)
                            Text(visita.observacoes!,
                                maxLines: 2, overflow: TextOverflow.ellipsis),
                          Padding(
                            padding: const EdgeInsets.only(top: AppSpacing.xs),
                            child: visita.finalizada
                                ? _EtiquetaRelatorio(
                                    icone: Icons.task_alt,
                                    texto: 'Relatório finalizado',
                                    cor: Theme.of(context).colorScheme.primary,
                                  )
                                : _EtiquetaRelatorio(
                                    icone: Icons.edit_note,
                                    texto: 'Relatório pendente',
                                    cor: Theme.of(context).colorScheme.outline,
                                  ),
                          ),
                        ],
                      ),
                      trailing: PopupMenuButton<String>(
                        onSelected: (acao) {
                          switch (acao) {
                            case 'finalizar':
                              _finalizarVisita(visita);
                            case 'reabrir':
                              _reabrirVisita(visita);
                            case 'relatorio':
                              abrirRelatorio(context, visita);
                            case 'editar':
                              _editarVisita(visita);
                            case 'excluir':
                              _excluirVisita(visita);
                          }
                        },
                        itemBuilder: (context) => [
                          if (!visita.finalizada)
                            const PopupMenuItem(
                                value: 'finalizar', child: Text('Finalizar visita')),
                          if (visita.finalizada) ...[
                            const PopupMenuItem(
                                value: 'relatorio', child: Text('Ver relatório (PDF)')),
                            const PopupMenuItem(value: 'reabrir', child: Text('Reabrir')),
                          ],
                          // Editar e excluir só enquanto o relatório está
                          // aberto: finalizado, ele é o registro oficial.
                          if (!visita.finalizada) ...[
                            const PopupMenuItem(value: 'editar', child: Text('Editar')),
                            const PopupMenuItem(value: 'excluir', child: Text('Excluir')),
                          ],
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

// ---------------------------------------------------------------------------
// Lojas (cadastro compartilhado das Lojas visitáveis)
// ---------------------------------------------------------------------------

class _LojasTab extends StatefulWidget {
  final VisitaOpcoes opcoes;
  final VoidCallback onLojasAlteradas;

  const _LojasTab({required this.opcoes, required this.onLojasAlteradas});

  @override
  State<_LojasTab> createState() => _LojasTabState();
}

class _LojasTabState extends State<_LojasTab> {
  final ApiClient _api = ApiClient();
  final _buscaController = TextEditingController();
  late Future<List<LojaExterna>> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  @override
  void dispose() {
    _buscaController.dispose();
    super.dispose();
  }

  Future<List<LojaExterna>> _load() {
    final termo = _buscaController.text.trim();
    return _api.getLojasExternas(AuthSession.instance.token!, q: termo.isEmpty ? null : termo);
  }

  Future<void> _refresh() async {
    setState(() => _future = _load());
    await _future;
    widget.onLojasAlteradas();
  }

  void _erro(Object e) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
  }

  Future<void> _novaLoja() async {
    final criada = await showCreateLojaExternaDialog(context, widget.opcoes);
    if (criada != null) await _refresh();
  }

  Future<void> _editarLoja(LojaExterna loja) async {
    final atualizada = await showCreateLojaExternaDialog(context, widget.opcoes, loja: loja);
    if (atualizada != null) await _refresh();
  }

  Future<void> _excluirLoja(LojaExterna loja) async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Excluir Loja?'),
        content: Text('Tem certeza que deseja excluir "${loja.nome} nº ${loja.numero}"?'),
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
      await _api.deleteLojaExterna(AuthSession.instance.token!, loja.id);
      await _refresh();
    } catch (e) {
      _erro(e);
    }
  }

  void _verDetalhes(LojaExterna loja) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('${loja.nome} nº ${loja.numero}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Linha('Oriente', '${loja.oriente}/${loja.estado} — ${loja.pais}'),
            _Linha('Rito', loja.rito),
            _Linha('Potência', loja.potencia),
            if (loja.endereco != null && loja.endereco!.isNotEmpty)
              _Linha('Endereço', loja.endereco!),
            if (loja.funcionamento != null && loja.funcionamento!.isNotEmpty)
              _Linha('Sessões', loja.funcionamento!),
            if (loja.observacoes != null && loja.observacoes!.isNotEmpty)
              _Linha('Observações', loja.observacoes!),
            _Linha('Suas visitas', '${loja.totalVisitas}'),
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
    return Scaffold(
      floatingActionButton: FloatingActionButton(
        onPressed: _novaLoja,
        tooltip: 'Cadastrar Loja',
        child: const Icon(Icons.add),
      ),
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
                    hintText: 'Buscar por nome ou Oriente...',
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
              Expanded(
                child: FutureBuilder<List<LojaExterna>>(
                  future: _future,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (snapshot.hasError) {
                      return ErrorState(error: snapshot.error!, onRetry: _refresh);
                    }
                    final lojas = snapshot.data ?? [];
                    if (lojas.isEmpty) {
                      return const EmptyState(
                        icon: Icons.account_balance_outlined,
                        message: 'Nenhuma Loja cadastrada. Toque em + para adicionar.',
                      );
                    }
                    return ListView.builder(
                      padding: _listPadding,
                      itemCount: lojas.length,
                      itemBuilder: (context, index) {
                        final loja = lojas[index];
                        return Card(
                          margin: const EdgeInsets.only(bottom: AppSpacing.listGap),
                          child: ListTile(
                            onTap: () => _verDetalhes(loja),
                            leading: CircleAvatar(
                              backgroundColor: Theme.of(context).colorScheme.secondaryContainer,
                              child: Icon(Icons.account_balance,
                                  color: Theme.of(context).colorScheme.secondary),
                            ),
                            title: Text('${loja.nome} nº ${loja.numero}',
                                style: const TextStyle(fontWeight: FontWeight.bold)),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Or∴ de ${loja.oriente}/${loja.estado}',
                                    style: textTheme.bodySmall),
                                Text(loja.rito,
                                    style: textTheme.bodySmall,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis),
                                if (loja.totalVisitas > 0)
                                  Padding(
                                    padding: const EdgeInsets.only(top: AppSpacing.xs),
                                    child: Text(
                                      loja.totalVisitas == 1
                                          ? 'Você já visitou 1 vez'
                                          : 'Você já visitou ${loja.totalVisitas} vezes',
                                      style: textTheme.bodySmall?.copyWith(
                                        color: Theme.of(context).colorScheme.primary,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            trailing: PopupMenuButton<String>(
                              onSelected: (acao) {
                                if (acao == 'editar') _editarLoja(loja);
                                if (acao == 'excluir') _excluirLoja(loja);
                              },
                              itemBuilder: (context) => const [
                                PopupMenuItem(value: 'editar', child: Text('Editar')),
                                PopupMenuItem(value: 'excluir', child: Text('Excluir')),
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
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Relatórios da Loja (finalizados, de todos os irmãos)
// ---------------------------------------------------------------------------

/// Abre o relatório em PDF no navegador. O token vai na query porque o PDF é
/// carregado como link direto, sem header Authorization.
Future<void> abrirRelatorio(BuildContext context, Visita visita) async {
  final url = ApiClient().visitaRelatorioUrl(AuthSession.instance.token!, visita.id);
  final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Não foi possível abrir o relatório.')));
  }
}

class _EtiquetaRelatorio extends StatelessWidget {
  final IconData icone;
  final String texto;
  final Color cor;

  const _EtiquetaRelatorio({required this.icone, required this.texto, required this.cor});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icone, size: 14, color: cor),
        const SizedBox(width: AppSpacing.xs),
        Text(texto, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: cor)),
      ],
    );
  }
}

class _RelatoriosDaLojaTab extends StatefulWidget {
  const _RelatoriosDaLojaTab();

  @override
  State<_RelatoriosDaLojaTab> createState() => _RelatoriosDaLojaTabState();
}

class _RelatoriosDaLojaTabState extends State<_RelatoriosDaLojaTab> {
  final ApiClient _api = ApiClient();
  late Future<List<Visita>> _future;

  @override
  void initState() {
    super.initState();
    _future = _api.getVisitasDaLoja(AuthSession.instance.token!);
  }

  Future<void> _refresh() async {
    setState(() => _future = _api.getVisitasDaLoja(AuthSession.instance.token!));
    await _future;
  }

  void _verRelatorio(Visita visita) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('${visita.lojaExterna.nome} nº ${visita.lojaExterna.numero}'),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Linha('Visitante', visita.usuario.nome),
                _Linha('Data', _dateFormat.format(visita.data)),
                _Linha('Sessão', '${visita.tipoSessao} — grau de ${visita.grauSessao}'),
                _Linha('Anfitrião', visita.anfitriaoDescricao),
                _Linha('Oriente', '${visita.lojaExterna.oriente}/${visita.lojaExterna.estado}'),
                if (visita.relato != null && visita.relato!.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Text('Relato', style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: AppSpacing.xs),
                  Text(visita.relato!),
                ],
                if (visita.fotos.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.md),
                  Text('Fotos (${visita.fotos.length})',
                      style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: AppSpacing.sm),
                  SizedBox(
                    height: 90,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: visita.fotos.length,
                      separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.sm),
                      itemBuilder: (context, i) => ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.network(visita.fotos[i].url,
                            width: 90, height: 90, fit: BoxFit.cover),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Fechar')),
          FilledButton.icon(
            onPressed: () => abrirRelatorio(context, visita),
            icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
            label: const Text('PDF'),
          ),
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
        child: FutureBuilder<List<Visita>>(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return ErrorState(error: snapshot.error!, onRetry: _refresh);
            }
            final visitas = snapshot.data ?? [];
            if (visitas.isEmpty) {
              return const EmptyState(
                icon: Icons.fact_check_outlined,
                message: 'Nenhum relatório de visita finalizado na Loja ainda.',
              );
            }
            return ListView.builder(
              padding: _listPadding,
              itemCount: visitas.length,
              itemBuilder: (context, index) {
                final visita = visitas[index];
                return Card(
                  margin: const EdgeInsets.only(bottom: AppSpacing.listGap),
                  child: ListTile(
                    isThreeLine: true,
                    onTap: () => _verRelatorio(visita),
                    leading: CircleAvatar(
                      backgroundColor: Theme.of(context).colorScheme.primaryContainer,
                      backgroundImage: visita.usuario.fotoUrl != null
                          ? NetworkImage(visita.usuario.fotoUrl!)
                          : null,
                      child: visita.usuario.fotoUrl == null
                          ? Icon(Icons.person, color: Theme.of(context).colorScheme.primary)
                          : null,
                    ),
                    title: Text('${visita.lojaExterna.nome} nº ${visita.lojaExterna.numero}',
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${visita.usuario.nome} • ${_dateFormat.format(visita.data)}',
                            style: textTheme.bodySmall),
                        Text('Anfitrião: ${visita.anfitriaoDescricao}',
                            style: textTheme.bodySmall,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis),
                        if (visita.relato != null && visita.relato!.isNotEmpty)
                          Text(visita.relato!, maxLines: 2, overflow: TextOverflow.ellipsis),
                        if (visita.fotos.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: AppSpacing.xs),
                            child: _EtiquetaRelatorio(
                              icone: Icons.photo_library_outlined,
                              texto: visita.fotos.length == 1
                                  ? '1 foto'
                                  : '${visita.fotos.length} fotos',
                              cor: Theme.of(context).colorScheme.outline,
                            ),
                          ),
                      ],
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.picture_as_pdf_outlined),
                      tooltip: 'Abrir relatório em PDF',
                      onPressed: () => abrirRelatorio(context, visita),
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class _Linha extends StatelessWidget {
  final String rotulo;
  final String valor;

  const _Linha(this.rotulo, this.valor);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: RichText(
        text: TextSpan(
          style: Theme.of(context).textTheme.bodyMedium,
          children: [
            TextSpan(text: '$rotulo: ', style: const TextStyle(fontWeight: FontWeight.bold)),
            TextSpan(text: valor),
          ],
        ),
      ),
    );
  }
}
