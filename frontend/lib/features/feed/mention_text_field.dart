import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/session/auth_session.dart';

/// Campo de texto que sugere usuários cadastrados quando o autor digita `@`,
/// usado para mencionar membros nas publicações e comentários do Rolê
/// Maçon.
class MentionTextField extends StatefulWidget {
  final TextEditingController controller;
  final String hintText;
  final int minLines;
  final int maxLines;

  const MentionTextField({
    super.key,
    required this.controller,
    required this.hintText,
    this.minLines = 1,
    this.maxLines = 4,
  });

  @override
  State<MentionTextField> createState() => _MentionTextFieldState();
}

class _MentionTextFieldState extends State<MentionTextField> {
  final ApiClient _api = ApiClient();
  List<Usuario> _suggestions = [];
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onChanged);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onChanged);
    _debounce?.cancel();
    super.dispose();
  }

  void _onChanged() {
    final text = widget.controller.text;
    final cursor = widget.controller.selection.baseOffset;
    if (cursor < 0) {
      _clearSuggestions();
      return;
    }

    final beforeCursor = text.substring(0, cursor);
    final match = RegExp(r'@([\wÀ-ÿ]*)$').firstMatch(beforeCursor);
    if (match == null) {
      _clearSuggestions();
      return;
    }

    final query = match.group(1) ?? '';
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 200), () => _search(query));
  }

  Future<void> _search(String query) async {
    final token = AuthSession.instance.token;
    if (token == null) return;
    try {
      final results = await _api.searchUsers(token, query);
      if (mounted) setState(() => _suggestions = results);
    } catch (_) {
      // Sugestão de menção é um recurso auxiliar; falhas são ignoradas
      // silenciosamente para não atrapalhar a digitação do usuário.
    }
  }

  void _clearSuggestions() {
    if (_suggestions.isNotEmpty) setState(() => _suggestions = []);
  }

  void _applyMention(Usuario usuario) {
    final text = widget.controller.text;
    final cursor = widget.controller.selection.baseOffset;
    final beforeCursor = text.substring(0, cursor);
    final match = RegExp(r'@([\wÀ-ÿ]*)$').firstMatch(beforeCursor);
    if (match == null) return;

    final start = match.start;
    final newText = '${text.substring(0, start)}@${usuario.nome} ${text.substring(cursor)}';
    widget.controller.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: start + usuario.nome.length + 2),
    );
    _clearSuggestions();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: widget.controller,
          minLines: widget.minLines,
          maxLines: widget.maxLines,
          decoration: InputDecoration(
            hintText: widget.hintText,
            border: const OutlineInputBorder(),
          ),
        ),
        if (_suggestions.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(top: 4.0),
            constraints: const BoxConstraints(maxHeight: 160),
            decoration: BoxDecoration(
              border: Border.all(color: Theme.of(context).dividerColor),
              borderRadius: BorderRadius.circular(8.0),
            ),
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: _suggestions.length,
              itemBuilder: (context, index) {
                final usuario = _suggestions[index];
                return ListTile(
                  dense: true,
                  leading: CircleAvatar(
                    radius: 14,
                    backgroundImage:
                        usuario.fotoUrl != null ? NetworkImage(usuario.fotoUrl!) : null,
                    child: usuario.fotoUrl == null ? const Icon(Icons.person, size: 14) : null,
                  ),
                  title: Text(usuario.nome, style: Theme.of(context).textTheme.bodyMedium),
                  subtitle: Text(usuario.tipoContaDescricao, style: Theme.of(context).textTheme.labelSmall),
                  onTap: () => _applyMention(usuario),
                );
              },
            ),
          ),
      ],
    );
  }
}

/// Renderiza texto destacando trechos que começam com `@Nome`, usado para
/// exibir publicações e comentários com menções já formatadas.
class MentionRichText extends StatelessWidget {
  final String text;
  final TextStyle? style;

  const MentionRichText({super.key, required this.text, this.style});

  @override
  Widget build(BuildContext context) {
    final baseStyle = style ?? DefaultTextStyle.of(context).style;
    final mentionStyle = baseStyle.copyWith(
      color: Theme.of(context).colorScheme.primary,
      fontWeight: FontWeight.bold,
    );

    final spans = <TextSpan>[];
    final pattern = RegExp(r'@[\wÀ-ÿ]+(?:\s[A-ZÀ-Ý][\wÀ-ÿ]*)?');
    int last = 0;
    for (final match in pattern.allMatches(text)) {
      if (match.start > last) {
        spans.add(TextSpan(text: text.substring(last, match.start), style: baseStyle));
      }
      spans.add(TextSpan(text: match.group(0), style: mentionStyle));
      last = match.end;
    }
    if (last < text.length) {
      spans.add(TextSpan(text: text.substring(last), style: baseStyle));
    }

    return RichText(text: TextSpan(children: spans, style: baseStyle));
  }
}
