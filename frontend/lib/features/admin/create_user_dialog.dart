import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/session/auth_session.dart';
import '../../core/widgets/cep_field.dart';
import '../../core/widgets/responsive_dialog.dart';

const Map<String, String> perfisAcesso = {
  'admin': 'Administrador',
  'veneravel_mestre': 'Venerável Mestre',
  'membro': 'Membro',
  'visitante': 'Visitante',
};

/// Formulário de cadastro de novo usuário, acessível apenas a quem tem
/// perfil_acesso 'admin'. É aqui que o administrador atribui o perfil de
/// acesso de cada novo membro.
Future<Usuario?> showCreateUserDialog(BuildContext context, List<Loja> lojas) {
  return showDialog<Usuario>(
    context: context,
    builder: (context) => CreateUserDialog(lojas: lojas),
  );
}

class CreateUserDialog extends StatefulWidget {
  final List<Loja> lojas;

  const CreateUserDialog({super.key, required this.lojas});

  @override
  State<CreateUserDialog> createState() => _CreateUserDialogState();
}

class _CreateUserDialogState extends State<CreateUserDialog> {
  final _formKey = GlobalKey<FormState>();
  final _api = ApiClient();

  final _nomeController = TextEditingController();
  final _emailController = TextEditingController();
  final _nicknameController = TextEditingController();
  final _senhaController = TextEditingController();
  final _cepController = TextEditingController();
  final _cidadeController = TextEditingController();
  final _estadoController = TextEditingController();

  String _perfil = 'membro';
  String _cargo = 'Sem cargo';
  String _grau = 'Aprendiz';
  String? _lojaId;
  bool _salvando = false;
  String? _erro;

  @override
  void initState() {
    super.initState();
    if (widget.lojas.isNotEmpty) {
      _lojaId = widget.lojas.first.id;
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _salvando = true;
      _erro = null;
    });

    try {
      final usuario = await _api.createUser(
        AuthSession.instance.token!,
        nome: _nomeController.text.trim(),
        email: _emailController.text.trim(),
        nickname: _nicknameController.text.trim().isEmpty ? null : _nicknameController.text.trim(),
        senha: _senhaController.text,
        perfilAcesso: _perfil,
        lojaId: _lojaId,
        cargo: _cargo,
        grau: _grau,
        cep: _cepController.text.trim().isEmpty ? null : _cepController.text.trim(),
        cidade: _cidadeController.text.trim().isEmpty ? null : _cidadeController.text.trim(),
        estado: _estadoController.text.trim().isEmpty ? null : _estadoController.text.trim(),
      );
      if (mounted) Navigator.of(context).pop(usuario);
    } catch (e) {
      setState(() => _erro = 'Erro ao criar usuário: $e');
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Novo usuário'),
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
                  controller: _emailController,
                  decoration: const InputDecoration(labelText: 'E-mail', border: OutlineInputBorder()),
                  keyboardType: TextInputType.emailAddress,
                  validator: (v) => (v == null || v.isEmpty) ? 'Informe o e-mail' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _nicknameController,
                  decoration: const InputDecoration(
                    labelText: 'Apelido (opcional, para login)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _senhaController,
                  decoration:
                      const InputDecoration(labelText: 'Senha provisória', border: OutlineInputBorder()),
                  obscureText: true,
                  validator: (v) =>
                      (v == null || v.length < 6) ? 'Mínimo de 6 caracteres' : null,
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _cargo,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Cargo na Loja',
                    border: OutlineInputBorder(),
                  ),
                  items: cargosMaconicos
                      .map((c) => DropdownMenuItem(
                          value: c, child: Text(c, overflow: TextOverflow.ellipsis)))
                      .toList(),
                  onChanged: (v) => setState(() => _cargo = v ?? _cargo),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _grau,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Grau simbólico',
                    helperText: 'Define a quais sessões pode registrar visita',
                    border: OutlineInputBorder(),
                  ),
                  items: grausMaconicos
                      .map((g) => DropdownMenuItem(value: g, child: Text(g)))
                      .toList(),
                  onChanged: (v) => setState(() => _grau = v ?? _grau),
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
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _cidadeController,
                        decoration:
                            const InputDecoration(labelText: 'Cidade', border: OutlineInputBorder()),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _estadoController,
                        decoration: const InputDecoration(labelText: 'UF', border: OutlineInputBorder()),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _perfil,
                  isExpanded: true,
                  decoration:
                      const InputDecoration(labelText: 'Perfil de acesso', border: OutlineInputBorder()),
                  items: perfisAcesso.entries
                      .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
                      .toList(),
                  onChanged: (v) => setState(() => _perfil = v ?? _perfil),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String?>(
                  initialValue: _lojaId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Loja', border: OutlineInputBorder()),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('Nenhum (administrador sem loja fixa)'),
                    ),
                    ...widget.lojas.map((c) => DropdownMenuItem<String?>(
                        value: c.id,
                        child: Text('${c.nome} nº ${c.numero}', overflow: TextOverflow.ellipsis))),
                  ],
                  onChanged: (v) => setState(() => _lojaId = v),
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
              : const Text('Criar usuário'),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _nomeController.dispose();
    _emailController.dispose();
    _nicknameController.dispose();
    _senhaController.dispose();
    _cepController.dispose();
    _cidadeController.dispose();
    _estadoController.dispose();
    super.dispose();
  }
}
