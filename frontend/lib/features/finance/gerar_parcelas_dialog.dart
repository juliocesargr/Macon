import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/session/auth_session.dart';
import '../../core/widgets/responsive_dialog.dart';

/// Abre o formulário de geração de parcelas de mensalidade. Retorna a lista
/// de lançamentos criados, ou `null` se cancelado.
Future<List<LancamentoFinanceiro>?> showGerarParcelasDialog(
  BuildContext context,
  List<Usuario> membros, {
  String? lojaId,
}) {
  return showDialog<List<LancamentoFinanceiro>>(
    context: context,
    builder: (context) => GerarParcelasDialog(membros: membros, lojaId: lojaId),
  );
}

class GerarParcelasDialog extends StatefulWidget {
  final List<Usuario> membros;
  final String? lojaId;

  const GerarParcelasDialog({super.key, required this.membros, this.lojaId});

  @override
  State<GerarParcelasDialog> createState() => _GerarParcelasDialogState();
}

class _GerarParcelasDialogState extends State<GerarParcelasDialog> {
  final _formKey = GlobalKey<FormState>();
  final _api = ApiClient();

  final _descricaoController = TextEditingController(text: 'Mensalidade');
  final _valorController = TextEditingController();
  final _quantidadeController = TextEditingController(text: '12');

  String? _usuarioId;
  DateTime _mesInicio = DateTime(DateTime.now().year, DateTime.now().month, 5);
  bool _salvando = false;
  String? _erro;

  Future<void> _pickMesInicio() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _mesInicio,
      firstDate: DateTime.now().subtract(const Duration(days: 365)),
      lastDate: DateTime.now().add(const Duration(days: 365 * 3)),
    );
    if (picked != null) setState(() => _mesInicio = picked);
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    final valor = double.tryParse(_valorController.text.replaceAll(',', '.'));
    if (valor == null || valor <= 0) {
      setState(() => _erro = 'Informe um valor válido');
      return;
    }
    final quantidade = int.tryParse(_quantidadeController.text);
    if (quantidade == null || quantidade < 1) {
      setState(() => _erro = 'Informe uma quantidade de parcelas válida');
      return;
    }
    if (_usuarioId == null) {
      setState(() => _erro = 'Selecione o membro');
      return;
    }

    setState(() {
      _salvando = true;
      _erro = null;
    });

    try {
      final parcelas = await _api.gerarParcelasMensalidade(
        AuthSession.instance.token!,
        usuarioId: _usuarioId!,
        descricao: _descricaoController.text.trim(),
        valor: valor,
        quantidadeParcelas: quantidade,
        mesInicio: _mesInicio,
        lojaId: widget.lojaId,
      );
      if (mounted) Navigator.of(context).pop(parcelas);
    } catch (e) {
      setState(() => _erro = 'Erro ao gerar parcelas: $e');
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Gerar mensalidades'),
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
                  initialValue: _usuarioId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Membro', border: OutlineInputBorder()),
                  items: widget.membros
                      .map((u) => DropdownMenuItem(value: u.id, child: Text(u.nome, overflow: TextOverflow.ellipsis)))
                      .toList(),
                  validator: (v) => v == null ? 'Selecione o membro' : null,
                  onChanged: (v) => setState(() => _usuarioId = v),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _descricaoController,
                  decoration: const InputDecoration(labelText: 'Descrição', border: OutlineInputBorder()),
                  validator: (v) => (v == null || v.isEmpty) ? 'Informe a descrição' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _valorController,
                  decoration: const InputDecoration(
                    labelText: 'Valor mensal (R\$)',
                    border: OutlineInputBorder(),
                  ),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  validator: (v) => (v == null || v.isEmpty) ? 'Informe o valor' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _quantidadeController,
                  decoration: const InputDecoration(
                    labelText: 'Quantidade de parcelas',
                    border: OutlineInputBorder(),
                  ),
                  keyboardType: TextInputType.number,
                  validator: (v) => (v == null || v.isEmpty) ? 'Informe a quantidade' : null,
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _pickMesInicio,
                  icon: const Icon(Icons.calendar_today, size: 18),
                  label: Text(
                    '1ª parcela: ${_mesInicio.day.toString().padLeft(2, '0')}/${_mesInicio.month.toString().padLeft(2, '0')}/${_mesInicio.year}',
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
              : const Text('Gerar'),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _descricaoController.dispose();
    _valorController.dispose();
    _quantidadeController.dispose();
    super.dispose();
  }
}
