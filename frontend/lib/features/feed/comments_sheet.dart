import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/session/auth_session.dart';
import '../../core/theme/spacing.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/error_state.dart';
import 'mention_text_field.dart';

Future<void> showCommentsSheet(BuildContext context, SocialPost post, VoidCallback onCommentAdded) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (context) => CommentsSheet(post: post, onCommentAdded: onCommentAdded),
  );
}

class CommentsSheet extends StatefulWidget {
  final SocialPost post;
  final VoidCallback onCommentAdded;

  const CommentsSheet({super.key, required this.post, required this.onCommentAdded});

  @override
  State<CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends State<CommentsSheet> {
  final ApiClient _api = ApiClient();
  final TextEditingController _controller = TextEditingController();
  late Future<List<Comentario>> _commentsFuture;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _commentsFuture = _api.getComments(AuthSession.instance.token!, widget.post.id);
  }

  Future<void> _sendComment() async {
    final texto = _controller.text.trim();
    if (texto.isEmpty || _sending) return;

    setState(() => _sending = true);
    try {
      await _api.createComment(AuthSession.instance.token!, widget.post.id, texto);
      _controller.clear();
      widget.onCommentAdded();
      setState(() {
        _commentsFuture = _api.getComments(AuthSession.instance.token!, widget.post.id);
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erro ao comentar: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: FractionallySizedBox(
          heightFactor: 0.75,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Text('Comentários', style: textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
              ),
              Expanded(
                child: FutureBuilder<List<Comentario>>(
                  future: _commentsFuture,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (snapshot.hasError) {
                      return ErrorState(
                        error: snapshot.error!,
                        onRetry: () => setState(() {
                          _commentsFuture = _api.getComments(AuthSession.instance.token!, widget.post.id);
                        }),
                      );
                    }
                    final comments = snapshot.data ?? [];
                    if (comments.isEmpty) {
                      return const EmptyState(
                        icon: Icons.mode_comment_outlined,
                        message: 'Nenhum comentário ainda. Seja o primeiro a comentar!',
                      );
                    }
                    final formatter = DateFormat('dd/MM HH:mm');
                    return ListView.builder(
                      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                      itemCount: comments.length,
                      itemBuilder: (context, index) {
                        final comment = comments[index];
                        return Padding(
                          padding: const EdgeInsets.only(bottom: AppSpacing.listGap),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              CircleAvatar(
                                radius: 16,
                                backgroundImage: comment.autor.fotoUrl != null
                                    ? NetworkImage(comment.autor.fotoUrl!)
                                    : null,
                                child: comment.autor.fotoUrl == null
                                    ? const Icon(Icons.person, size: 16)
                                    : null,
                              ),
                              const SizedBox(width: AppSpacing.sm + 2),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            comment.autor.nome,
                                            style: textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.bold),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Text(formatter.format(comment.criadoEm), style: textTheme.labelSmall),
                                      ],
                                    ),
                                    MentionRichText(
                                      text: comment.conteudo,
                                      style: textTheme.bodyMedium,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: MentionTextField(
                        controller: _controller,
                        hintText: 'Escreva um comentário... use @ para mencionar',
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    IconButton(
                      icon: _sending
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.send),
                      onPressed: _sending ? null : _sendComment,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
