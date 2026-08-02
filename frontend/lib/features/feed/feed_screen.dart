import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/session/auth_session.dart';
import '../../core/theme/spacing.dart';
import '../../core/widgets/content_width.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/error_state.dart';
import 'comments_sheet.dart';
import 'compose_post_sheet.dart';
import 'fullscreen_image_viewer.dart';
import 'mention_text_field.dart';

class FeedScreen extends StatefulWidget {
  const FeedScreen({super.key});

  @override
  State<FeedScreen> createState() => _FeedScreenState();
}

class _FeedData {
  final List<SocialPost> posts;
  final List<Aviso> avisos;

  _FeedData(this.posts, this.avisos);
}

class _FeedScreenState extends State<FeedScreen> {
  final ApiClient _api = ApiClient();
  late Future<_FeedData> _feedFuture;
  List<SocialPost>? _posts;

  @override
  void initState() {
    super.initState();
    _feedFuture = _loadFeed();
  }

  Future<_FeedData> _loadFeed() async {
    final token = AuthSession.instance.token!;
    final results = await Future.wait([
      _api.getSocialPosts(token),
      _api.getAnnouncements(token),
    ]);
    final data = _FeedData(results[0] as List<SocialPost>, results[1] as List<Aviso>);
    _posts = data.posts;
    return data;
  }

  Future<void> _refresh() async {
    setState(() => _feedFuture = _loadFeed());
    await _feedFuture;
  }

  Future<void> _openComposer() async {
    final created = await showComposePostSheet(context);
    if (created != null) {
      await _refresh();
    }
  }

  Future<void> _toggleLike(SocialPost post) async {
    final index = _posts?.indexWhere((p) => p.id == post.id) ?? -1;
    if (index == -1 || _posts == null) return;

    // Atualização otimista para resposta instantânea na UI.
    final previous = _posts![index];
    setState(() {
      _posts![index] = previous.copyWith(
        curtidoPorMim: !previous.curtidoPorMim,
        curtidasCount: previous.curtidasCount + (previous.curtidoPorMim ? -1 : 1),
      );
    });

    try {
      final result = await _api.toggleLike(AuthSession.instance.token!, post.id);
      setState(() {
        _posts![index] = _posts![index].copyWith(
          curtidasCount: result.curtidasCount,
          curtidoPorMim: result.curtidoPorMim,
        );
      });
    } catch (e) {
      setState(() => _posts![index] = previous);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erro ao curtir: $e')));
      }
    }
  }

  void _openComments(SocialPost post) {
    showCommentsSheet(context, post, () {
      final index = _posts?.indexWhere((p) => p.id == post.id) ?? -1;
      if (index == -1 || _posts == null) return;
      setState(() {
        _posts![index] = _posts![index].copyWith(
          comentariosCount: _posts![index].comentariosCount + 1,
        );
      });
    });
  }

  bool _podeEditarPost(SocialPost post) {
    final user = AuthSession.instance.currentUser;
    return user != null && (user.perfilAcesso == 'admin' || user.id == post.autor.id);
  }

  Future<void> _editarPost(SocialPost post) async {
    final controller = TextEditingController(text: post.conteudo);
    final novoConteudo = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Editar publicação'),
        content: TextField(
          controller: controller,
          maxLines: 6,
          minLines: 3,
          decoration: const InputDecoration(border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancelar')),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
    if (novoConteudo == null || novoConteudo.isEmpty) return;

    try {
      final atualizado = await _api.updatePost(AuthSession.instance.token!, post.id, conteudo: novoConteudo);
      final index = _posts?.indexWhere((p) => p.id == post.id) ?? -1;
      if (index != -1 && _posts != null) {
        setState(() => _posts![index] = atualizado);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erro ao editar: $e')));
      }
    }
  }

  Future<void> _excluirPost(SocialPost post) async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Excluir publicação?'),
        content: const Text('Tem certeza que deseja excluir esta publicação?'),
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
      await _api.deletePost(AuthSession.instance.token!, post.id);
      setState(() => _posts?.removeWhere((p) => p.id == post.id));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erro ao excluir: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: FloatingActionButton(
        onPressed: _openComposer,
        tooltip: 'Nova publicação',
        child: const Icon(Icons.add),
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: FutureBuilder<_FeedData>(
          future: _feedFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return ErrorState(error: snapshot.error!, onRetry: _refresh);
            }
            final posts = _posts ?? snapshot.data!.posts;
            final avisos = snapshot.data!.avisos;

            if (posts.isEmpty && avisos.isEmpty) {
              return EmptyState(
                icon: Icons.groups_outlined,
                message: 'Nenhuma publicação ainda. Toque em + para começar o Rolê Maçon.',
              );
            }

            return ContentWidth(
              child: CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(
                    child: _buildNoticesCarousel(context, avisos),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.md,
                      0,
                      AppSpacing.md,
                      AppSpacing.fabClearance,
                    ),
                    sliver: SliverList(
                      delegate: SliverChildBuilderDelegate(
                        (context, index) => _buildPostCard(context, posts[index]),
                        childCount: posts.length,
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildNoticesCarousel(BuildContext context, List<Aviso> avisos) {
    if (avisos.isEmpty) return const SizedBox.shrink();
    return Container(
      height: 120,
      margin: const EdgeInsets.only(top: AppSpacing.sm, bottom: AppSpacing.sm),
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        itemCount: avisos.length,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
        itemBuilder: (context, index) {
          final aviso = avisos[index];
          return Container(
            width: 280,
            margin: const EdgeInsets.only(right: AppSpacing.sm + 4),
            padding: const EdgeInsets.all(AppSpacing.sm + 4),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(12.0),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.campaign, color: Theme.of(context).colorScheme.primary, size: 20),
                    const SizedBox(width: AppSpacing.sm),
                    Text(
                      'Aviso',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  aviso.titulo,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 4),
                Text(
                  aviso.conteudo,
                  style: Theme.of(context).textTheme.bodySmall,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildPostCard(BuildContext context, SocialPost post) {
    final DateFormat formatter = DateFormat('dd/MM/yyyy HH:mm');

    return Card(
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      elevation: 1,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundImage:
                      post.autor.fotoUrl != null ? NetworkImage(post.autor.fotoUrl!) : null,
                  child: post.autor.fotoUrl == null ? const Icon(Icons.person) : null,
                ),
                const SizedBox(width: AppSpacing.sm + 4),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        post.autor.nome,
                        style: Theme.of(context).textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.bold),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        '${post.autor.cargo ?? post.autor.tipoContaDescricao} • ${formatter.format(post.dataPublicacao)}',
                        style: Theme.of(context).textTheme.bodySmall,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                if (post.eventoId != null)
                  Icon(Icons.event, size: 18, color: Theme.of(context).colorScheme.primary),
                if (_podeEditarPost(post))
                  PopupMenuButton<String>(
                    icon: const Icon(Icons.more_vert),
                    onSelected: (opcao) {
                      if (opcao == 'editar') {
                        _editarPost(post);
                      } else if (opcao == 'excluir') {
                        _excluirPost(post);
                      }
                    },
                    itemBuilder: (context) => const [
                      PopupMenuItem(value: 'editar', child: Text('Editar')),
                      PopupMenuItem(value: 'excluir', child: Text('Excluir')),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm + 4),
            MentionRichText(text: post.conteudo),
            if (post.imagemUrl != null) ...[
              const SizedBox(height: AppSpacing.sm + 4),
              GestureDetector(
                onTap: () => showFullscreenImage(context, post.imagemUrl!),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8.0),
                  child: AspectRatio(
                    aspectRatio: 16 / 9,
                    child: Image.network(
                      post.imagemUrl!,
                      width: double.infinity,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) => Container(
                        color: Colors.grey[300],
                        child: const Icon(Icons.image_not_supported, size: 50),
                      ),
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.sm + 4),
            const Divider(height: 1),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                TextButton.icon(
                  onPressed: () => _toggleLike(post),
                  style: TextButton.styleFrom(
                    foregroundColor:
                        post.curtidoPorMim ? Theme.of(context).colorScheme.primary : null,
                  ),
                  icon: Icon(post.curtidoPorMim ? Icons.thumb_up_alt : Icons.thumb_up_alt_outlined),
                  label: Text('${post.curtidasCount}'),
                ),
                TextButton.icon(
                  onPressed: () => _openComments(post),
                  icon: const Icon(Icons.comment_outlined),
                  label: Text('${post.comentariosCount}'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
