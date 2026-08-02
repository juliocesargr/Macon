import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/session/auth_session.dart';
import '../../core/widgets/responsive_dialog.dart';

/// Abre o editor da ata do evento. Retorna o evento atualizado, ou `null`
/// se cancelado.
Future<Evento?> showEditAtaDialog(BuildContext context, Evento evento) {
  return showDialog<Evento>(
    context: context,
    builder: (context) => EditAtaDialog(evento: evento),
  );
}

class EditAtaDialog extends StatefulWidget {
  final Evento evento;

  const EditAtaDialog({super.key, required this.evento});

  @override
  State<EditAtaDialog> createState() => _EditAtaDialogState();
}

class _EditAtaDialogState extends State<EditAtaDialog> {
  final _api = ApiClient();
  late final _ataController = TextEditingController(text: widget.evento.ata ?? '');

  bool _salvando = false;
  String? _erro;

  Future<void> _save() async {
    setState(() {
      _salvando = true;
      _erro = null;
    });

    try {
      final evento = await _api.updateEvent(
        AuthSession.instance.token!,
        widget.evento.id,
        ata: _ataController.text.trim(),
      );
      if (mounted) Navigator.of(context).pop(evento);
    } catch (e) {
      setState(() => _erro = 'Erro ao salvar ata: $e');
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Ata — ${widget.evento.titulo}'),
      content: SizedBox(
        width: dialogContentWidth(context),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _ataController,
                decoration: const InputDecoration(
                  labelText: 'Ata da reunião',
                  border: OutlineInputBorder(),
                  alignLabelWithHint: true,
                ),
                maxLines: 12,
                minLines: 6,
              ),
              if (_erro != null) ...[
                const SizedBox(height: 12),
                Text(_erro!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancelar')),
        FilledButton(
          onPressed: _salvando ? null : _save,
          child: _salvando
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Salvar'),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _ataController.dispose();
    super.dispose();
  }
}
