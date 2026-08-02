import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/session/auth_session.dart';
import '../../core/widgets/responsive_dialog.dart';

/// Abre o formulário de registro de visita. Passe [visita] para editar em vez
/// de criar (a Loja não muda na edição — para corrigir a Loja, exclua e
/// registre de novo). Retorna a visita salva, ou `null` se cancelou.
Future<Visita?> showCreateVisitaDialog(
  BuildContext context,
  VisitaOpcoes opcoes,
  List<LojaExterna> lojas, {
  Visita? visita,
}) {
  return showDialog<Visita>(
    context: context,
    builder: (context) => CreateVisitaDialog(opcoes: opcoes, lojas: lojas, visita: visita),
  );
}

class CreateVisitaDialog extends StatefulWidget {
  final VisitaOpcoes opcoes;
  final List<LojaExterna> lojas;
  final Visita? visita;

  const CreateVisitaDialog({
    super.key,
    required this.opcoes,
    required this.lojas,
    this.visita,
  });

  @override
  State<CreateVisitaDialog> createState() => _CreateVisitaDialogState();
}

class _CreateVisitaDialogState extends State<CreateVisitaDialog> {
  final _formKey = GlobalKey<FormState>();
  final _api = ApiClient();
  final _dateFormat = DateFormat('dd/MM/yyyy');

  late final _observacoesController =
      TextEditingController(text: widget.visita?.observacoes ?? '');

  late String? _lojaId = widget.visita?.lojaExternaId ??
      (widget.lojas.isNotEmpty ? widget.lojas.first.id : null);
  late DateTime _data = widget.visita?.data ?? DateTime.now();
  late String _tipoSessao = widget.visita?.tipoSessao ?? widget.opcoes.tiposSessao.first;
  late String _grauSessao = widget.visita?.grauSessao ?? 'Aprendiz';

  bool _salvando = false;
  String? _erro;

  bool get _editando => widget.visita != null;

  String? get _grauObreiro => AuthSession.instance.currentUser?.grau;

  /// Sessão Pública/Branca não trabalha em grau — o backend exige Aprendiz
  /// nesses casos, então o select fica travado.
  bool get _semGrau => tiposSessaoSemGrau.contains(_tipoSessao);

  @override
  void initState() {
    super.initState();
    _ajustarGrauAoTipo();
  }

  void _ajustarGrauAoTipo() {
    if (_semGrau) {
      _grauSessao = 'Aprendiz';
    } else if (!podeAssistirSessao(_grauObreiro, _grauSessao)) {
      // Ao trocar para um tipo com grau, começa no maior grau que o obreiro
      // pode assistir, em vez de deixar uma opção inválida selecionada.
      _grauSessao = grausMaconicos
          .lastWhere((g) => podeAssistirSessao(_grauObreiro, g), orElse: () => 'Aprendiz');
    }
  }

  Future<void> _escolherData() async {
    final escolhida = await showDatePicker(
      context: context,
      initialDate: _data,
      // Visita é registro do que já aconteceu: o backend recusa data futura.
      firstDate: DateTime(1900),
      lastDate: DateTime.now(),
      helpText: 'Data da visita',
    );
    if (escolhida != null) setState(() => _data = escolhida);
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_lojaId == null) {
      setState(() => _erro = 'Cadastre uma Loja antes de registrar a visita.');
      return;
    }

    setState(() {
      _salvando = true;
      _erro = null;
    });

    final token = AuthSession.instance.token!;
    final observacoes =
        _observacoesController.text.trim().isEmpty ? null : _observacoesController.text.trim();
    try {
      final visita = _editando
          ? await _api.updateVisita(
              token,
              widget.visita!.id,
              data: _data,
              grauSessao: _grauSessao,
              tipoSessao: _tipoSessao,
              observacoes: observacoes,
            )
          : await _api.createVisita(
              token,
              lojaExternaId: _lojaId!,
              data: _data,
              grauSessao: _grauSessao,
              tipoSessao: _tipoSessao,
              observacoes: observacoes,
            );
      if (mounted) Navigator.of(context).pop(visita);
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
      title: Text(_editando ? 'Editar visita' : 'Registrar visita'),
      content: SizedBox(
        width: dialogContentWidth(context),
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_editando)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.account_balance),
                    title: Text(widget.visita!.lojaExterna.nome),
                    subtitle: Text(widget.visita!.lojaExterna.descricaoCurta),
                  )
                else
                  DropdownButtonFormField<String>(
                    initialValue: _lojaId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Loja visitada',
                      border: OutlineInputBorder(),
                    ),
                    items: widget.lojas
                        .map((l) => DropdownMenuItem(
                              value: l.id,
                              child: Text(l.descricaoCurta, overflow: TextOverflow.ellipsis),
                            ))
                        .toList(),
                    onChanged: (v) => setState(() => _lojaId = v),
                    validator: (v) => v == null ? 'Selecione a Loja visitada' : null,
                  ),
                const SizedBox(height: 12),
                InkWell(
                  onTap: _escolherData,
                  child: InputDecorator(
                    decoration: const InputDecoration(
                      labelText: 'Data da visita',
                      border: OutlineInputBorder(),
                      suffixIcon: Icon(Icons.calendar_today),
                    ),
                    child: Text(_dateFormat.format(_data)),
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _tipoSessao,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Tipo de sessão',
                    border: OutlineInputBorder(),
                  ),
                  items: widget.opcoes.tiposSessao
                      .map((t) => DropdownMenuItem(
                          value: t, child: Text(t, overflow: TextOverflow.ellipsis)))
                      .toList(),
                  onChanged: (v) => setState(() {
                    _tipoSessao = v ?? _tipoSessao;
                    _ajustarGrauAoTipo();
                  }),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _grauSessao,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: 'Grau da sessão',
                    border: const OutlineInputBorder(),
                    helperText: _semGrau
                        ? 'Sessão $_tipoSessao não trabalha em grau'
                        : 'Você é ${_grauObreiro ?? "Aprendiz"}',
                  ),
                  // Um obreiro não pode registrar visita a sessão de grau
                  // superior ao seu — as opções acima do dele ficam
                  // desabilitadas em vez de gerar um erro depois do envio.
                  items: widget.opcoes.graus
                      .map((g) => DropdownMenuItem(
                            value: g,
                            enabled: podeAssistirSessao(_grauObreiro, g),
                            child: Text(
                              g,
                              style: podeAssistirSessao(_grauObreiro, g)
                                  ? null
                                  : TextStyle(color: theme.disabledColor),
                            ),
                          ))
                      .toList(),
                  onChanged: _semGrau
                      ? null
                      : (v) {
                          if (v != null && podeAssistirSessao(_grauObreiro, v)) {
                            setState(() => _grauSessao = v);
                          }
                        },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _observacoesController,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Observações (opcional)',
                    hintText: 'Ex.: recebido pelo Chanceler, prancha assinada',
                    border: OutlineInputBorder(),
                  ),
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
              : Text(_editando ? 'Salvar' : 'Registrar'),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _observacoesController.dispose();
    super.dispose();
  }
}
