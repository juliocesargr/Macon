import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/session/auth_session.dart';
import '../../core/widgets/responsive_dialog.dart';

/// Abre o formulário de novo serviço (ou edição, se [servico] for
/// informado). Retorna o serviço criado/atualizado, ou `null` se cancelado.
Future<ServicoProfissional?> showCreateServiceDialog(
  BuildContext context,
  List<String> categorias, {
  ServicoProfissional? servico,
}) {
  return showDialog<ServicoProfissional>(
    context: context,
    builder: (context) => CreateServiceDialog(categorias: categorias, servico: servico),
  );
}

class CreateServiceDialog extends StatefulWidget {
  final List<String> categorias;
  final ServicoProfissional? servico;

  const CreateServiceDialog({super.key, required this.categorias, this.servico});

  @override
  State<CreateServiceDialog> createState() => _CreateServiceDialogState();
}

class _CreateServiceDialogState extends State<CreateServiceDialog> {
  final _formKey = GlobalKey<FormState>();
  final _api = ApiClient();

  late final _tituloController = TextEditingController(text: widget.servico?.titulo ?? '');
  late final _descricaoController = TextEditingController(text: widget.servico?.descricao ?? '');
  late final _contatoController = TextEditingController(text: widget.servico?.contato ?? '');
  late String _categoria = widget.servico?.categoria ?? widget.categorias.first;

  bool _salvando = false;
  String? _erro;

  bool get _editando => widget.servico != null;

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _salvando = true;
      _erro = null;
    });

    try {
      final token = AuthSession.instance.token!;
      final servico = _editando
          ? await _api.updateService(
              token,
              widget.servico!.id,
              categoria: _categoria,
              titulo: _tituloController.text.trim(),
              descricao: _descricaoController.text.trim(),
              contato: _contatoController.text.trim(),
            )
          : await _api.createService(
              token,
              categoria: _categoria,
              titulo: _tituloController.text.trim(),
              descricao: _descricaoController.text.trim(),
              contato: _contatoController.text.trim(),
            );
      if (mounted) Navigator.of(context).pop(servico);
    } catch (e) {
      setState(() => _erro = 'Erro ao salvar: $e');
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(_editando ? 'Editar serviço' : 'Oferecer um serviço'),
      content: SizedBox(
        width: dialogContentWidth(context),
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: _categoria,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Categoria', border: OutlineInputBorder()),
                  items: widget.categorias.map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(),
                  onChanged: (v) => setState(() => _categoria = v ?? _categoria),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _tituloController,
                  decoration: const InputDecoration(
                    labelText: 'Título',
                    hintText: 'Ex.: Projetos residenciais e comerciais',
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty) ? 'Informe um título' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _descricaoController,
                  decoration: const InputDecoration(
                    labelText: 'Descrição',
                    hintText: 'Descreva o serviço que você oferece',
                    border: OutlineInputBorder(),
                  ),
                  minLines: 3,
                  maxLines: 6,
                  validator: (v) => (v == null || v.trim().isEmpty) ? 'Informe a descrição' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _contatoController,
                  decoration: const InputDecoration(
                    labelText: 'Contato',
                    hintText: 'Telefone, WhatsApp ou e-mail',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.contact_phone_outlined),
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty) ? 'Informe um contato' : null,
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
    _tituloController.dispose();
    _descricaoController.dispose();
    _contatoController.dispose();
    super.dispose();
  }
}
