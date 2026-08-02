import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/session/auth_session.dart';
import '../../core/theme/spacing.dart';
import '../../core/widgets/content_width.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/error_state.dart';
import '../admin/create_loja_dialog.dart';
import '../home/home_screen.dart';

/// Tela exibida sempre logo após o login (e a qualquer momento, para o
/// admin sem loja fixa, pelo menu da conta em "Trocar loja"): quem
/// já tem uma loja fixa na conta (membro, mestre, admin vinculado) vê
/// apenas o própria loja, como uma confirmação de acesso; só o admin
/// sem loja fixa escolhe entre todas as lojas cadastrados. Ao
/// escolher, substitui toda a pilha de navegação por uma HomeScreen nova,
/// garantindo que todas as abas recarreguem com a loja selecionada.
class SelectLojaScreen extends StatefulWidget {
  const SelectLojaScreen({super.key});

  @override
  State<SelectLojaScreen> createState() => _SelectLojaScreenState();
}

class _SelectLojaScreenState extends State<SelectLojaScreen> {
  final ApiClient _api = ApiClient();
  late Future<List<Loja>> _future;

  bool get _temLojaFixo => AuthSession.instance.currentUser?.lojaId != null;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<List<Loja>> _load() async {
    final token = AuthSession.instance.token!;
    if (_temLojaFixo) {
      // Membros/mestres/admins já vinculados só têm o própria loja como
      // opção — o backend ignora qualquer outra escolha para esses perfis.
      final loja = await _api.getLoja(token);
      return [loja];
    }
    return _api.listLojas(token);
  }

  Future<void> _refresh() async {
    setState(() => _future = _load());
    await _future;
  }

  Future<void> _openCreateLoja() async {
    final loja = await showCreateLojaDialog(context);
    if (loja != null) await _refresh();
  }

  void _select(Loja loja) {
    AuthSession.instance.selectLoja(loja.id);
    // Substitui toda a pilha por uma HomeScreen nova para garantir que
    // todas as abas (Financeiro, Loja, Eventos) recarreguem com o
    // loja recém-selecionado, mesmo que essa tela tenha sido aberta
    // a partir do meio da navegação (ex.: "Trocar loja").
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const HomeScreen()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Selecione a loja')),
      floatingActionButton: _temLojaFixo
          ? null
          : FloatingActionButton(
              onPressed: _openCreateLoja,
              tooltip: 'Novo loja',
              child: const Icon(Icons.add),
            ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: FutureBuilder<List<Loja>>(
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
                icon: Icons.shield_outlined,
                message: 'Nenhuma loja cadastrado ainda. Toque no botão + para criar o primeiro.',
              );
            }
            return ContentWidth(
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  AppSpacing.md,
                  AppSpacing.md,
                  AppSpacing.fabClearance,
                ),
                itemCount: lojas.length,
                itemBuilder: (context, index) {
                  final loja = lojas[index];
                  return Card(
                    margin: const EdgeInsets.only(bottom: AppSpacing.listGap),
                    child: ListTile(
                      leading: const CircleAvatar(child: Icon(Icons.shield)),
                      title: Text('${loja.nome} nº ${loja.numero}'),
                      subtitle: Text('${loja.cidade} - ${loja.estado}'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => _select(loja),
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
