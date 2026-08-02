import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api/api_client.dart';
import '../../core/session/auth_session.dart';
import '../../core/widgets/responsive_dialog.dart';

/// Gera um link de convite para a loja ativa e mostra opções de
/// compartilhar por e-mail ou WhatsApp (ou copiar o link).
Future<void> showSendInviteDialog(BuildContext context) {
  return showDialog<void>(context: context, builder: (context) => const SendInviteDialog());
}

class SendInviteDialog extends StatefulWidget {
  const SendInviteDialog({super.key});

  @override
  State<SendInviteDialog> createState() => _SendInviteDialogState();
}

class _SendInviteDialogState extends State<SendInviteDialog> {
  final _api = ApiClient();
  late Future<String> _linkFuture;

  @override
  void initState() {
    super.initState();
    _linkFuture = _gerarLink();
  }

  Future<String> _gerarLink() async {
    final convite = await _api.createInvite(
      AuthSession.instance.token!,
      lojaId: AuthSession.instance.effectiveLojaId,
    );
    return '${Uri.base.origin}/?convite=${convite.token}';
  }

  Future<void> _compartilharEmail(String link) async {
    final uri = Uri(
      scheme: 'mailto',
      queryParameters: {
        'subject': 'Convite para o Conecta Maçon',
        'body': 'Você foi convidado a se cadastrar no Conecta Maçon. Acesse o link para se cadastrar:\n\n$link',
      },
    );
    await launchUrl(uri);
  }

  Future<void> _compartilharWhatsapp(String link) async {
    final texto = Uri.encodeComponent(
      'Você foi convidado a se cadastrar no Conecta Maçon! Acesse o link para se cadastrar: $link',
    );
    await launchUrl(Uri.parse('https://wa.me/?text=$texto'), mode: LaunchMode.externalApplication);
  }

  Future<void> _copiarLink(String link) async {
    await Clipboard.setData(ClipboardData(text: link));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Link copiado!')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Enviar convite'),
      content: SizedBox(
        width: dialogContentWidth(context),
        child: FutureBuilder<String>(
          future: _linkFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            if (snapshot.hasError) {
              return Text(
                'Erro ao gerar convite: ${snapshot.error}',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              );
            }
            final link = snapshot.data!;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Compartilhe este link para que a pessoa se cadastre. O cadastro fica pendente até você aprovar.'),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: SelectableText(link, style: Theme.of(context).textTheme.bodySmall),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => _compartilharEmail(link),
                      icon: const Icon(Icons.email_outlined),
                      label: const Text('E-mail'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _compartilharWhatsapp(link),
                      icon: const Icon(Icons.chat_outlined),
                      label: const Text('WhatsApp'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _copiarLink(link),
                      icon: const Icon(Icons.copy),
                      label: const Text('Copiar link'),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Fechar')),
      ],
    );
  }
}
