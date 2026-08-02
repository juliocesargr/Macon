import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/session/auth_session.dart';
import '../../core/widgets/responsive_dialog.dart';

/// Siglas das 27 unidades federativas. O backend recusa qualquer outra
/// quando o país é o Brasil, então o campo é um select em vez de texto.
const List<String> ufsBrasil = [
  'AC', 'AL', 'AP', 'AM', 'BA', 'CE', 'DF', 'ES', 'GO', 'MA', 'MT', 'MS',
  'MG', 'PA', 'PB', 'PR', 'PE', 'PI', 'RJ', 'RN', 'RS', 'RO', 'RR', 'SC',
  'SP', 'SE', 'TO',
];

/// Abre o formulário de cadastro de uma Loja externa (uma Loja que não usa o
/// app). Passe [loja] para editar em vez de criar. Retorna a Loja salva, ou
/// `null` se o usuário cancelou.
Future<LojaExterna?> showCreateLojaExternaDialog(
  BuildContext context,
  VisitaOpcoes opcoes, {
  LojaExterna? loja,
}) {
  return showDialog<LojaExterna>(
    context: context,
    builder: (context) => CreateLojaExternaDialog(opcoes: opcoes, loja: loja),
  );
}

class CreateLojaExternaDialog extends StatefulWidget {
  final VisitaOpcoes opcoes;
  final LojaExterna? loja;

  const CreateLojaExternaDialog({super.key, required this.opcoes, this.loja});

  @override
  State<CreateLojaExternaDialog> createState() => _CreateLojaExternaDialogState();
}

class _CreateLojaExternaDialogState extends State<CreateLojaExternaDialog> {
  final _formKey = GlobalKey<FormState>();
  final _api = ApiClient();

  late final _nomeController = TextEditingController(text: widget.loja?.nome ?? '');
  late final _numeroController =
      TextEditingController(text: widget.loja?.numero.toString() ?? '');
  late final _orienteController = TextEditingController(text: widget.loja?.oriente ?? '');
  late final _paisController = TextEditingController(text: widget.loja?.pais ?? 'Brasil');
  late final _enderecoController = TextEditingController(text: widget.loja?.endereco ?? '');
  late final _funcionamentoController =
      TextEditingController(text: widget.loja?.funcionamento ?? '');
  late final _observacoesController =
      TextEditingController(text: widget.loja?.observacoes ?? '');

  late String? _estado = widget.loja?.estado;
  late String _rito = widget.loja?.rito ?? widget.opcoes.ritos.first;
  late String _potencia = widget.loja?.potencia ?? widget.opcoes.potencias.first;

  bool _salvando = false;
  String? _erro;

  bool get _editando => widget.loja != null;

  /// Fora do Brasil o campo "estado" guarda a província local, que não cabe
  /// na lista de UFs — vira texto livre.
  bool get _noBrasil => _paisController.text.trim().toLowerCase() == 'brasil';

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _salvando = true;
      _erro = null;
    });

    final token = AuthSession.instance.token!;
    try {
      final loja = _editando
          ? await _api.updateLojaExterna(
              token,
              widget.loja!.id,
              nome: _nomeController.text.trim(),
              numero: int.parse(_numeroController.text.trim()),
              oriente: _orienteController.text.trim(),
              estado: _estado!.toUpperCase(),
              pais: _paisController.text.trim(),
              rito: _rito,
              potencia: _potencia,
              endereco: _enderecoController.text.trim(),
              funcionamento: _funcionamentoController.text.trim(),
              observacoes: _observacoesController.text.trim(),
            )
          : await _api.createLojaExterna(
              token,
              nome: _nomeController.text.trim(),
              numero: int.parse(_numeroController.text.trim()),
              oriente: _orienteController.text.trim(),
              estado: _estado!.toUpperCase(),
              pais: _paisController.text.trim(),
              rito: _rito,
              potencia: _potencia,
              endereco: _enderecoController.text.trim().isEmpty
                  ? null
                  : _enderecoController.text.trim(),
              funcionamento: _funcionamentoController.text.trim().isEmpty
                  ? null
                  : _funcionamentoController.text.trim(),
              observacoes: _observacoesController.text.trim().isEmpty
                  ? null
                  : _observacoesController.text.trim(),
            );
      if (mounted) Navigator.of(context).pop(loja);
    } catch (e) {
      setState(() => _erro = '$e');
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(_editando ? 'Editar Loja' : 'Cadastrar Loja'),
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
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Nome da Loja',
                    hintText: 'Ex.: Luz e Verdade',
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) {
                    final nome = v?.trim() ?? '';
                    if (nome.isEmpty) return 'Informe o nome da Loja';
                    if (nome.length < 3) return 'Mínimo de 3 caracteres';
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _numeroController,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Número',
                    hintText: 'Ex.: 45',
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) {
                    final numero = int.tryParse(v?.trim() ?? '');
                    if (numero == null) return 'Informe o número da Loja';
                    if (numero <= 0) return 'O número deve ser maior que zero';
                    if (numero > 99999) return 'Número inválido';
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _orienteController,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Oriente (cidade)',
                    hintText: 'Ex.: Campinas',
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) =>
                      (v == null || v.trim().length < 2) ? 'Informe o Oriente' : null,
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _paisController,
                        decoration: const InputDecoration(
                          labelText: 'País',
                          border: OutlineInputBorder(),
                        ),
                        onChanged: (_) => setState(() {}),
                        validator: (v) =>
                            (v == null || v.trim().isEmpty) ? 'Informe o país' : null,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _noBrasil
                          ? DropdownButtonFormField<String>(
                              initialValue: ufsBrasil.contains(_estado) ? _estado : null,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'UF',
                                border: OutlineInputBorder(),
                              ),
                              items: ufsBrasil
                                  .map((uf) => DropdownMenuItem(value: uf, child: Text(uf)))
                                  .toList(),
                              onChanged: (v) => setState(() => _estado = v),
                              validator: (v) => v == null ? 'Selecione a UF' : null,
                            )
                          : TextFormField(
                              initialValue: _estado,
                              maxLength: 2,
                              textCapitalization: TextCapitalization.characters,
                              decoration: const InputDecoration(
                                labelText: 'Estado',
                                counterText: '',
                                border: OutlineInputBorder(),
                              ),
                              onChanged: (v) => _estado = v,
                              validator: (v) => (v == null || v.trim().length != 2)
                                  ? 'Use 2 letras'
                                  : null,
                            ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _rito,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Rito', border: OutlineInputBorder()),
                  items: widget.opcoes.ritos
                      .map((r) => DropdownMenuItem(
                          value: r, child: Text(r, overflow: TextOverflow.ellipsis)))
                      .toList(),
                  onChanged: (v) => setState(() => _rito = v ?? _rito),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _potencia,
                  isExpanded: true,
                  decoration:
                      const InputDecoration(labelText: 'Potência', border: OutlineInputBorder()),
                  items: widget.opcoes.potencias
                      .map((p) => DropdownMenuItem(
                          value: p, child: Text(p, overflow: TextOverflow.ellipsis)))
                      .toList(),
                  onChanged: (v) => setState(() => _potencia = v ?? _potencia),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _enderecoController,
                  decoration: const InputDecoration(
                    labelText: 'Endereço do Templo (opcional)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _funcionamentoController,
                  decoration: const InputDecoration(
                    labelText: 'Dia e horário das sessões (opcional)',
                    hintText: 'Ex.: 2ª e 4ª quinta-feira, 20h',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _observacoesController,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Observações (opcional)',
                    border: OutlineInputBorder(),
                  ),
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
              : Text(_editando ? 'Salvar' : 'Cadastrar'),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _nomeController.dispose();
    _numeroController.dispose();
    _orienteController.dispose();
    _paisController.dispose();
    _enderecoController.dispose();
    _funcionamentoController.dispose();
    _observacoesController.dispose();
    super.dispose();
  }
}
