import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/session/auth_session.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/spacing.dart';
import '../../core/widgets/content_width.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/error_state.dart';
import '../home/home_screen.dart';
import 'create_loja_dialog.dart';
import 'create_user_dialog.dart';
import 'edit_user_dialog.dart';
import 'send_invite_dialog.dart';

class UsersScreen extends StatefulWidget {
  const UsersScreen({super.key});

  @override
  State<UsersScreen> createState() => _UsersScreenState();
}

class _UsersData {
  final List<Usuario> usuarios;
  final List<Loja> lojas;

  _UsersData(this.usuarios, this.lojas);
}

void _goHome(BuildContext context) {
  Navigator.of(context).pushAndRemoveUntil(
    MaterialPageRoute(builder: (_) => const HomeScreen()),
    (route) => false,
  );
}

class _UsersScreenState extends State<UsersScreen> {
  final ApiClient _api = ApiClient();
  late Future<_UsersData> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<_UsersData> _load() async {
    final token = AuthSession.instance.token!;
    final results = await Future.wait([_api.getUsers(token), _api.listLojas(token)]);
    return _UsersData(results[0] as List<Usuario>, results[1] as List<Loja>);
  }

  Future<void> _refresh() async {
    setState(() => _future = _load());
    await _future;
  }

  Future<void> _openCreateUser(List<Loja> lojas) async {
    final usuario = await showCreateUserDialog(context, lojas);
    if (usuario != null) await _refresh();
  }

  Future<void> _openCreateLoja() async {
    final loja = await showCreateLojaDialog(context);
    if (loja != null) await _refresh();
  }

  Future<void> _openEditUser(Usuario usuario, List<Loja> lojas) async {
    final atualizado = await showEditUserDialog(context, usuario, lojas);
    if (atualizado != null) await _refresh();
  }

  Future<void> _aprovarUsuario(Usuario usuario) async {
    try {
      // `loja_id` precisa ser sempre reenviado no updateUser (ver
      // comentário no ApiClient): sem isso, aprovar um cadastro pendente
      // apagava silenciosamente a loja que a pessoa escolheu no
      // cadastro externo.
      await _api.updateUser(
        AuthSession.instance.token!,
        usuario.id,
        status: 'Ativo',
        lojaId: usuario.lojaId,
      );
      await _refresh();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('${usuario.nome} aprovado(a)!')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erro: $e')));
      }
    }
  }

  Future<void> _recusarUsuario(Usuario usuario) async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Recusar cadastro?'),
        content: Text('O cadastro de "${usuario.nome}" será excluído. Essa ação não pode ser desfeita.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Recusar'),
          ),
        ],
      ),
    );
    if (confirmar != true) return;

    try {
      await _api.deleteUser(AuthSession.instance.token!, usuario.id);
      await _refresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erro: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    // Só o administrador pode gerenciar usuários. Essa tela só é alcançável
    // pelo botão "Gerenciar usuários" (visível apenas para admin), mas a
    // verificação também fica aqui como segunda barreira de segurança.
    if (AuthSession.instance.currentUser?.perfilAcesso != 'admin') {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Gerenciar usuários'),
          actions: [
            IconButton(
              icon: const Icon(Icons.home_outlined),
              tooltip: 'Início',
              onPressed: () => _goHome(context),
            ),
          ],
        ),
        body: const EmptyState(
          icon: Icons.lock_outline,
          message: 'Apenas o administrador pode gerenciar usuários.',
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Gerenciar usuários'),
        actions: [
          IconButton(
            icon: const Icon(Icons.person_add_alt_outlined),
            tooltip: 'Enviar convite',
            onPressed: () => showSendInviteDialog(context),
          ),
          IconButton(
            icon: const Icon(Icons.add_business_outlined),
            tooltip: 'Novo loja',
            onPressed: _openCreateLoja,
          ),
          IconButton(
            icon: const Icon(Icons.home_outlined),
            tooltip: 'Início',
            onPressed: () => _goHome(context),
          ),
        ],
      ),
      floatingActionButton: FutureBuilder<_UsersData>(
        future: _future,
        builder: (context, snapshot) {
          return FloatingActionButton(
            onPressed: () => _openCreateUser(snapshot.data?.lojas ?? []),
            tooltip: 'Novo usuário',
            child: const Icon(Icons.person_add),
          );
        },
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: FutureBuilder<_UsersData>(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return ErrorState(error: snapshot.error!, onRetry: _refresh);
            }
            final usuarios = snapshot.data!.usuarios;
            final lojas = snapshot.data!.lojas;
            if (usuarios.isEmpty) {
              return const EmptyState(
                icon: Icons.people_outline,
                message: 'Nenhum usuário cadastrado ainda. Toque em + para criar o primeiro.',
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
                itemCount: usuarios.length,
                itemBuilder: (context, index) {
                  final usuario = usuarios[index];
                  final pendente = usuario.status == 'Pendente';
                  final ativo = usuario.status == 'Ativo';
                  final corStatus = ativo
                      ? context.statusColors.success
                      : pendente
                          ? context.statusColors.warning
                          : context.statusColors.danger;
                  return Card(
                    margin: const EdgeInsets.only(bottom: AppSpacing.listGap),
                    color: pendente ? corStatus.withValues(alpha: 0.08) : null,
                    child: ListTile(
                      onTap: () => _openEditUser(usuario, lojas),
                      leading: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          CircleAvatar(
                            backgroundImage:
                                usuario.fotoUrl != null ? NetworkImage(usuario.fotoUrl!) : null,
                            child: usuario.fotoUrl == null ? const Icon(Icons.person) : null,
                          ),
                          Positioned(
                            right: -2,
                            bottom: -2,
                            child: Container(
                              width: 14,
                              height: 14,
                              decoration: BoxDecoration(
                                color: corStatus,
                                shape: BoxShape.circle,
                                border: Border.all(color: Theme.of(context).colorScheme.surface, width: 2),
                              ),
                            ),
                          ),
                        ],
                      ),
                      title: Text(
                        usuario.nome,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ativo ? null : const TextStyle(color: Colors.grey),
                      ),
                      subtitle: Text(
                        ativo ? usuario.email : '${usuario.email} • ${usuario.status}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ativo ? null : TextStyle(color: corStatus),
                      ),
                      trailing: pendente
                          ? Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.check_circle_outline, size: 22),
                                  tooltip: 'Aprovar',
                                  color: context.statusColors.success,
                                  onPressed: () => _aprovarUsuario(usuario),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.cancel_outlined, size: 22),
                                  tooltip: 'Recusar',
                                  color: context.statusColors.danger,
                                  onPressed: () => _recusarUsuario(usuario),
                                ),
                              ],
                            )
                          : Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Chip(
                                  label: Text(
                                    usuario.tipoContaDescricao,
                                    style: Theme.of(context).textTheme.labelSmall,
                                  ),
                                  visualDensity: VisualDensity.compact,
                                ),
                                IconButton(
                                  icon: const Icon(Icons.edit_outlined, size: 20),
                                  tooltip: 'Editar usuário',
                                  onPressed: () => _openEditUser(usuario, lojas),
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
