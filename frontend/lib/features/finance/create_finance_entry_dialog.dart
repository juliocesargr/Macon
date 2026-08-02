import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/session/auth_session.dart';
import '../../core/widgets/responsive_dialog.dart';
import 'comprovante_picker.dart';

const List<String> categoriasReceita = ['Mensalidades', 'Doações', 'Eventos', 'Outros'];
const List<String> categoriasDespesa = ['Eventos', 'Manutenção', 'Material', 'Taxas', 'Outros'];

/// Abre o formulário de novo lançamento financeiro. Retorna o lançamento
/// criado, ou `null` se cancelado.
Future<LancamentoFinanceiro?> showCreateFinanceEntryDialog(
  BuildContext context,
  List<Evento> eventos, {
  String? lojaId,
  List<Usuario> membros = const [],
}) {
  return showDialog<LancamentoFinanceiro>(
    context: context,
    builder: (context) => CreateFinanceEntryDialog(eventos: eventos, lojaId: lojaId, membros: membros),
  );
}

class CreateFinanceEntryDialog extends StatefulWidget {
  final List<Evento> eventos;
  final String? lojaId;
  final List<Usuario> membros;

  const CreateFinanceEntryDialog({
    super.key,
    required this.eventos,
    this.lojaId,
    this.membros = const [],
  });

  @override
  State<CreateFinanceEntryDialog> createState() => _CreateFinanceEntryDialogState();
}

class _CreateFinanceEntryDialogState extends State<CreateFinanceEntryDialog> {
  final _formKey = GlobalKey<FormState>();
  final _api = ApiClient();

  final _descricaoController = TextEditingController();
  final _valorController = TextEditingController();

  String _tipo = 'despesa';
  String _categoria = categoriasDespesa.first;
  DateTime _dataVencimento = DateTime.now();
  String? _eventoId;
  String? _usuarioId;
  bool _salvando = false;
  bool _anexando = false;
  String? _erro;
  ComprovanteArquivo? _comprovante;
  String? _comprovanteUrl;

  List<String> get _categorias => _tipo == 'receita' ? categoriasReceita : categoriasDespesa;

  bool get _exigeUsuario => _tipo == 'receita' && _categoria == 'Mensalidades';

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _dataVencimento,
      firstDate: DateTime.now().subtract(const Duration(days: 365)),
      lastDate: DateTime.now().add(const Duration(days: 365 * 2)),
    );
    if (picked != null) setState(() => _dataVencimento = picked);
  }

  Future<void> _anexarComprovante() async {
    try {
      final arquivo = await pickComprovante();
      if (arquivo == null) return;

      setState(() => _anexando = true);
      final url = await _api.uploadDocument(
        AuthSession.instance.token!,
        arquivo.bytes,
        arquivo.nome,
        arquivo.mimeType,
      );
      setState(() {
        _comprovante = arquivo;
        _comprovanteUrl = url;
      });
    } catch (e) {
      if (mounted) setState(() => _erro = 'Erro ao anexar comprovante: $e');
    } finally {
      if (mounted) setState(() => _anexando = false);
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    final valor = double.tryParse(_valorController.text.replaceAll(',', '.'));
    if (valor == null || valor <= 0) {
      setState(() => _erro = 'Informe um valor válido');
      return;
    }

    if (_exigeUsuario && _usuarioId == null) {
      setState(() => _erro = 'Receitas de mensalidade precisam estar vinculadas a um usuário cadastrado');
      return;
    }

    setState(() {
      _salvando = true;
      _erro = null;
    });

    try {
      final entry = await _api.createFinanceEntry(
        AuthSession.instance.token!,
        tipo: _tipo,
        categoria: _categoria,
        descricao: _descricaoController.text.trim(),
        valor: valor,
        dataVencimento: _dataVencimento,
        lojaId: widget.lojaId,
        eventoId: _eventoId,
        usuarioId: _usuarioId,
        comprovanteUrl: _comprovanteUrl,
      );
      if (mounted) Navigator.of(context).pop(entry);
    } catch (e) {
      setState(() => _erro = 'Erro ao salvar lançamento: $e');
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Novo lançamento'),
      content: SizedBox(
        width: dialogContentWidth(context),
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'despesa', label: Text('Despesa'), icon: Icon(Icons.arrow_upward)),
                    ButtonSegment(value: 'receita', label: Text('Receita'), icon: Icon(Icons.arrow_downward)),
                  ],
                  selected: {_tipo},
                  onSelectionChanged: (selection) => setState(() {
                    _tipo = selection.first;
                    _categoria = _categorias.first;
                    _usuarioId = null;
                  }),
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
                    labelText: 'Valor (R\$)',
                    border: OutlineInputBorder(),
                  ),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  validator: (v) => (v == null || v.isEmpty) ? 'Informe o valor' : null,
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _categoria,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Categoria', border: OutlineInputBorder()),
                  items: _categorias.map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(),
                  onChanged: (v) => setState(() {
                    _categoria = v ?? _categoria;
                    if (!_exigeUsuario) _usuarioId = null;
                  }),
                ),
                if (_exigeUsuario) ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: _usuarioId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Usuário (obrigatório para mensalidade)',
                      border: OutlineInputBorder(),
                    ),
                    items: widget.membros
                        .map((u) => DropdownMenuItem(value: u.id, child: Text(u.nome, overflow: TextOverflow.ellipsis)))
                        .toList(),
                    validator: (v) => v == null ? 'Selecione o usuário' : null,
                    onChanged: (v) => setState(() => _usuarioId = v),
                  ),
                ],
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _pickDate,
                  icon: const Icon(Icons.calendar_today, size: 18),
                  label: Text(
                    'Vencimento: ${_dataVencimento.day.toString().padLeft(2, '0')}/${_dataVencimento.month.toString().padLeft(2, '0')}/${_dataVencimento.year}',
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String?>(
                  initialValue: _eventoId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Vincular a evento (opcional)',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    const DropdownMenuItem<String?>(value: null, child: Text('Nenhum')),
                    ...widget.eventos.map((e) => DropdownMenuItem<String?>(
                        value: e.id, child: Text(e.titulo, overflow: TextOverflow.ellipsis))),
                  ],
                  onChanged: (v) => setState(() => _eventoId = v),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _anexando ? null : _anexarComprovante,
                  icon: _anexando
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.attach_file),
                  label: Text(
                    _comprovante != null
                        ? 'Comprovante: ${_comprovante!.nome}'
                        : 'Anexar comprovante/nota fiscal (opcional)',
                    overflow: TextOverflow.ellipsis,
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
              : const Text('Salvar'),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _descricaoController.dispose();
    _valorController.dispose();
    super.dispose();
  }
}
