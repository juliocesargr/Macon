import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/session/auth_session.dart';
import '../../core/widgets/responsive_dialog.dart';

/// Abre o formulário de material de estudo. Passe [material] para editar em
/// vez de criar. Retorna o material salvo, ou `null` se cancelou.
///
/// Restrito ao Venerável Mestre e administradores — a tela só oferece o botão
/// quando `opcoes.podePublicar`, e o backend recusa de novo.
Future<MaterialEstudo?> showCreateMaterialDialog(
  BuildContext context,
  EstudoOpcoes opcoes, {
  MaterialEstudo? material,
}) {
  return showDialog<MaterialEstudo>(
    context: context,
    builder: (context) => CreateMaterialDialog(opcoes: opcoes, material: material),
  );
}

class CreateMaterialDialog extends StatefulWidget {
  final EstudoOpcoes opcoes;
  final MaterialEstudo? material;

  const CreateMaterialDialog({super.key, required this.opcoes, this.material});

  @override
  State<CreateMaterialDialog> createState() => _CreateMaterialDialogState();
}

class _CreateMaterialDialogState extends State<CreateMaterialDialog> {
  final _formKey = GlobalKey<FormState>();
  final _api = ApiClient();

  late final _tituloController = TextEditingController(text: widget.material?.titulo ?? '');
  late final _descricaoController =
      TextEditingController(text: widget.material?.descricao ?? '');
  late final _conteudoController = TextEditingController(text: widget.material?.conteudo ?? '');
  late final _arquivoController =
      TextEditingController(text: widget.material?.arquivoUrl ?? '');

  late String _grau = widget.material?.grau ?? 'Aprendiz';
  late String _tipo = widget.material?.tipo ?? widget.opcoes.tipos.first;

  bool _salvando = false;
  String? _erro;

  bool get _editando => widget.material != null;

  @override
  void initState() {
    super.initState();
    // Ninguém publica material acima do próprio grau: se o material veio com
    // um grau que este publicador não alcança, cai para o maior que alcança.
    if (!podeAcessarGrau(widget.opcoes.meuGrau, _grau)) {
      _grau = widget.opcoes.graus.lastWhere((g) => g.liberado).nome;
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _salvando = true;
      _erro = null;
    });

    final token = AuthSession.instance.token!;
    final descricao =
        _descricaoController.text.trim().isEmpty ? null : _descricaoController.text.trim();
    final conteudo =
        _conteudoController.text.trim().isEmpty ? null : _conteudoController.text.trim();
    final arquivo =
        _arquivoController.text.trim().isEmpty ? null : _arquivoController.text.trim();
    try {
      final material = _editando
          ? await _api.updateMaterialEstudo(
              token,
              widget.material!.id,
              grau: _grau,
              tipo: _tipo,
              titulo: _tituloController.text.trim(),
              descricao: descricao ?? '',
              conteudo: conteudo ?? '',
              arquivoUrl: arquivo ?? '',
            )
          : await _api.createMaterialEstudo(
              token,
              grau: _grau,
              tipo: _tipo,
              titulo: _tituloController.text.trim(),
              descricao: descricao,
              conteudo: conteudo,
              arquivoUrl: arquivo,
              lojaId: AuthSession.instance.effectiveLojaId,
            );
      if (mounted) Navigator.of(context).pop(material);
    } catch (e) {
      setState(() => _erro = '$e');
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(_editando ? 'Editar material' : 'Novo material de estudo'),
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
                  controller: _tituloController,
                  decoration: const InputDecoration(
                    labelText: 'Título',
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) {
                    final t = v?.trim() ?? '';
                    if (t.isEmpty) return 'Informe o título';
                    if (t.length < 3) return 'Mínimo de 3 caracteres';
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _grau,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Grau exigido',
                    helperText: 'Quem tiver este grau ou acima verá o material',
                    border: OutlineInputBorder(),
                  ),
                  items: widget.opcoes.graus
                      .map((g) => DropdownMenuItem(
                            value: g.nome,
                            enabled: g.liberado,
                            child: Text(
                              'Grau ${g.numero} — ${g.nome}',
                              style: g.liberado ? null : TextStyle(color: theme.disabledColor),
                            ),
                          ))
                      .toList(),
                  onChanged: (v) {
                    if (v != null && podeAcessarGrau(widget.opcoes.meuGrau, v)) {
                      setState(() => _grau = v);
                    }
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _tipo,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Tipo',
                    border: OutlineInputBorder(),
                  ),
                  items: widget.opcoes.tipos
                      .map((t) => DropdownMenuItem(
                          value: t, child: Text(t, overflow: TextOverflow.ellipsis)))
                      .toList(),
                  onChanged: (v) => setState(() => _tipo = v ?? _tipo),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _descricaoController,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Descrição (opcional)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _conteudoController,
                  maxLines: 6,
                  decoration: const InputDecoration(
                    labelText: 'Conteúdo',
                    hintText: 'Texto do estudo, instrução ou prancha',
                    alignLabelWithHint: true,
                    border: OutlineInputBorder(),
                  ),
                  // O par conteúdo/arquivo é validado em conjunto: o material
                  // precisa de pelo menos um dos dois, senão vira uma casca
                  // com título e nada para estudar.
                  validator: (_) => _validarConteudoOuArquivo(),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _arquivoController,
                  decoration: const InputDecoration(
                    labelText: 'Arquivo ou link (opcional)',
                    hintText: 'https://...',
                    border: OutlineInputBorder(),
                  ),
                  validator: (_) => _validarConteudoOuArquivo(),
                ),
                if (_erro != null) ...[
                  const SizedBox(height: 12),
                  Text(_erro!, style: TextStyle(color: theme.colorScheme.error)),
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
              : Text(_editando ? 'Salvar' : 'Publicar'),
        ),
      ],
    );
  }

  String? _validarConteudoOuArquivo() {
    if (_conteudoController.text.trim().isEmpty && _arquivoController.text.trim().isEmpty) {
      return 'Preencha o conteúdo ou informe um arquivo/link';
    }
    return null;
  }

  @override
  void dispose() {
    _tituloController.dispose();
    _descricaoController.dispose();
    _conteudoController.dispose();
    _arquivoController.dispose();
    super.dispose();
  }
}
