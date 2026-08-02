import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/session/auth_session.dart';
import '../../core/widgets/cep_field.dart';
import '../../core/widgets/responsive_dialog.dart';

Future<Loja?> showEditLojaDialog(BuildContext context, Loja loja) {
  return showDialog<Loja>(context: context, builder: (context) => EditLojaDialog(loja: loja));
}

class EditLojaDialog extends StatefulWidget {
  final Loja loja;

  const EditLojaDialog({super.key, required this.loja});

  @override
  State<EditLojaDialog> createState() => _EditLojaDialogState();
}

class _EditLojaDialogState extends State<EditLojaDialog> {
  final _formKey = GlobalKey<FormState>();
  final _api = ApiClient();

  late final _nomeController = TextEditingController(text: widget.loja.nome);
  late final _numeroController = TextEditingController(text: widget.loja.numero.toString());
  late final _cepController = TextEditingController(text: widget.loja.cep ?? '');
  late final _cidadeController = TextEditingController(text: widget.loja.cidade);
  late final _estadoController = TextEditingController(text: widget.loja.estado);
  late final _historiaController = TextEditingController(text: widget.loja.historia ?? '');
  late final _contatosController = TextEditingController(text: widget.loja.contatos ?? '');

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
      final loja = await _api.updateLoja(
        AuthSession.instance.token!,
        widget.loja.id,
        nome: _nomeController.text.trim(),
        numero: numero,
        cidade: _cidadeController.text.trim(),
        estado: _estadoController.text.trim(),
        cep: _cepController.text.trim().isEmpty ? null : _cepController.text.trim(),
        historia: _historiaController.text.trim(),
        contatos: _contatosController.text.trim(),
      );
      if (mounted) Navigator.of(context).pop(loja);
    } catch (e) {
      setState(() => _erro = 'Erro ao salvar loja: $e');
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Editar loja'),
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
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _numeroController,
                        decoration:
                            const InputDecoration(labelText: 'Número', border: OutlineInputBorder()),
                        keyboardType: TextInputType.number,
                        validator: (v) => (v == null || v.isEmpty) ? 'Obrigatório' : null,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _estadoController,
                        decoration: const InputDecoration(labelText: 'UF', border: OutlineInputBorder()),
                        validator: (v) => (v == null || v.isEmpty) ? 'Obrigatório' : null,
                      ),
                    ),
                  ],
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
                  controller: _historiaController,
                  decoration: const InputDecoration(labelText: 'História', border: OutlineInputBorder()),
                  minLines: 3,
                  maxLines: 6,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _contatosController,
                  decoration: const InputDecoration(labelText: 'Contatos', border: OutlineInputBorder()),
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
              : const Text('Salvar'),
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
    _historiaController.dispose();
    _contatosController.dispose();
    super.dispose();
  }
}
