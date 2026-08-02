import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/session/auth_session.dart';
import '../../core/widgets/cep_field.dart';
import '../../core/widgets/responsive_dialog.dart';
import 'create_user_dialog.dart' show perfisAcesso;

const List<String> statusUsuario = ['Ativo', 'Inativo'];

/// Formulário de edição de um usuário já cadastrado, acessível apenas a
/// quem tem perfil_acesso 'admin'.
Future<Usuario?> showEditUserDialog(
  BuildContext context,
  Usuario usuario,
  List<Loja> lojas,
) {
  return showDialog<Usuario>(
    context: context,
    builder: (context) => EditUserDialog(usuario: usuario, lojas: lojas),
  );
}

class EditUserDialog extends StatefulWidget {
  final Usuario usuario;
  final List<Loja> lojas;

  const EditUserDialog({super.key, required this.usuario, required this.lojas});

  @override
  State<EditUserDialog> createState() => _EditUserDialogState();
}

class _EditUserDialogState extends State<EditUserDialog> {
  final _formKey = GlobalKey<FormState>();
  final _api = ApiClient();

  late final _nomeController = TextEditingController(text: widget.usuario.nome);
  late final _emailController = TextEditingController(text: widget.usuario.email);
  late final _nicknameController = TextEditingController(text: widget.usuario.nickname ?? '');
  late final _cepController = TextEditingController(text: widget.usuario.cep ?? '');
  late final _cidadeController = TextEditingController(text: widget.usuario.cidade ?? '');
  late final _estadoController = TextEditingController(text: widget.usuario.estado ?? '');
  late final _cidMaconController = TextEditingController(text: widget.usuario.cidMacon ?? '');
  final _novaSenhaController = TextEditingController();

  late String _perfil = widget.usuario.perfilAcesso;
  // Usuários criados antes da lista fechada de cargos podem ter um valor
  // fora dela — cai em "Sem cargo" para o dropdown não estourar.
  late String _cargo =
      cargosMaconicos.contains(widget.usuario.cargo) ? widget.usuario.cargo! : 'Sem cargo';
  late String _grau =
      grausMaconicos.contains(widget.usuario.grau) ? widget.usuario.grau! : 'Aprendiz';
  late String? _lojaId = widget.usuario.lojaId;
  late String _status =
      statusUsuario.contains(widget.usuario.status) ? widget.usuario.status : statusUsuario.first;
  bool _salvando = false;
  String? _erro;

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _salvando = true;
      _erro = null;
    });

    try {
      final usuario = await _api.updateUser(
        AuthSession.instance.token!,
        widget.usuario.id,
        nome: _nomeController.text.trim(),
        email: _emailController.text.trim(),
        nickname: _nicknameController.text.trim().isEmpty ? null : _nicknameController.text.trim(),
        novaSenha: _novaSenhaController.text.isEmpty ? null : _novaSenhaController.text,
        perfilAcesso: _perfil,
        lojaId: _lojaId,
        cargo: _cargo,
        grau: _grau,
        cep: _cepController.text.trim(),
        cidade: _cidadeController.text.trim(),
        estado: _estadoController.text.trim(),
        cidMacon: _cidMaconController.text.trim(),
        status: _status,
      );
      if (mounted) Navigator.of(context).pop(usuario);
    } catch (e) {
      setState(() => _erro = 'Erro ao salvar usuário: $e');
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Editar usuário'),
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
                  controller: _novaSenhaController,
                  decoration: const InputDecoration(
                    labelText: 'Nova senha (deixe em branco para manter)',
                    border: OutlineInputBorder(),
                  ),
                  obscureText: true,
                  validator: (v) =>
                      (v != null && v.isNotEmpty && v.length < 6) ? 'Mínimo de 6 caracteres' : null,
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
                TextFormField(
                  controller: _cidMaconController,
                  decoration: const InputDecoration(
                    labelText: 'CID Maçon (opcional)',
                    border: OutlineInputBorder(),
                  ),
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
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _status,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Status', border: OutlineInputBorder()),
                  items: statusUsuario.map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(),
                  onChanged: (v) => setState(() => _status = v ?? _status),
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
    _emailController.dispose();
    _nicknameController.dispose();
    _novaSenhaController.dispose();
    _cepController.dispose();
    _cidadeController.dispose();
    _estadoController.dispose();
    _cidMaconController.dispose();
    super.dispose();
  }
}
