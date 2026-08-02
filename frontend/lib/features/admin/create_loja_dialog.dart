import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/session/auth_session.dart';
import '../../core/widgets/cep_field.dart';
import '../../core/widgets/responsive_dialog.dart';

Future<Loja?> showCreateLojaDialog(BuildContext context) {
  return showDialog<Loja>(context: context, builder: (context) => const CreateLojaDialog());
}

class CreateLojaDialog extends StatefulWidget {
  const CreateLojaDialog({super.key});

  @override
  State<CreateLojaDialog> createState() => _CreateLojaDialogState();
}

class _CreateLojaDialogState extends State<CreateLojaDialog> {
  final _formKey = GlobalKey<FormState>();
  final _api = ApiClient();

  final _nomeController = TextEditingController();
  final _numeroController = TextEditingController();
  final _cepController = TextEditingController();
  final _cidadeController = TextEditingController();
  final _estadoController = TextEditingController();

  bool _salvando = false;
  String? _erro;

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    final numero = int.tryParse(_numeroController.text);
    if (numero == null) {
      setState(() => _erro = 'Número inválido');
      return;
    }

    setState(() {
      _salvando = true;
      _erro = null;
    });

    try {
      final loja = await _api.createLoja(
        AuthSession.instance.token!,
        nome: _nomeController.text.trim(),
        numero: numero,
        cidade: _cidadeController.text.trim(),
        estado: _estadoController.text.trim(),
        cep: _cepController.text.trim().isEmpty ? null : _cepController.text.trim(),
      );
      if (mounted) Navigator.of(context).pop(loja);
    } catch (e) {
      setState(() => _erro = 'Erro ao criar loja: $e');
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Novo loja'),
      content: SizedBox(
        width: dialogContentWidth(context),
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: _nomeController,
                  decoration: const InputDecoration(labelText: 'Nome', border: OutlineInputBorder()),
                  validator: (v) => (v == null || v.isEmpty) ? 'Informe o nome' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _numeroController,
                  decoration: const InputDecoration(labelText: 'Número', border: OutlineInputBorder()),
                  keyboardType: TextInputType.number,
                  validator: (v) => (v == null || v.isEmpty) ? 'Informe o número' : null,
                ),
                const SizedBox(height: 12),
                CepField(
                  controller: _cepController,
                  onEncontrado: (cidade, estado) {
                    _cidadeController.text = cidade;
                    _estadoController.text = estado;
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _cidadeController,
                  decoration: const InputDecoration(labelText: 'Cidade', border: OutlineInputBorder()),
                  validator: (v) => (v == null || v.isEmpty) ? 'Informe a cidade' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _estadoController,
                  decoration: const InputDecoration(labelText: 'UF', border: OutlineInputBorder()),
                  validator: (v) => (v == null || v.isEmpty) ? 'Informe a UF' : null,
                ),
                if (_erro != null) ...[
                  const SizedBox(height: 12),
                  Text(_erro!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancelar')),
        FilledButton(
          onPressed: _salvando ? null : _save,
          child: _salvando
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Criar'),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _nomeController.dispose();
    _numeroController.dispose();
    _cepController.dispose();
    _cidadeController.dispose();
    _estadoController.dispose();
    super.dispose();
  }
}
