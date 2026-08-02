import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/session/auth_session.dart';
import '../../core/widgets/cep_field.dart';
import '../../core/widgets/responsive_dialog.dart';

const Map<String, String> tiposEvento = {
  'reuniao_ordinaria': 'Reunião Ordinária',
  'beneficente': 'Ação Beneficente',
  'congresso': 'Congresso',
  'social': 'Evento Social',
};

/// Abre o formulário de cadastro de evento. Permite selecionar mais de uma
/// data no calendário para criar o mesmo evento em várias ocasiões de uma
/// vez (ex.: uma reunião que se repete em datas específicas). Retorna a
/// lista de eventos criados, ou `null` se o usuário cancelou sem criar
/// nenhum.
Future<List<Evento>?> showCreateEventDialog(BuildContext context, List<Usuario> membros) {
  return showDialog<List<Evento>>(
    context: context,
    builder: (context) => CreateEventDialog(membros: membros),
  );
}

class CreateEventDialog extends StatefulWidget {
  final List<Usuario> membros;

  const CreateEventDialog({super.key, required this.membros});

  @override
  State<CreateEventDialog> createState() => _CreateEventDialogState();
}

class _CreateEventDialogState extends State<CreateEventDialog> {
  final _formKey = GlobalKey<FormState>();
  final _api = ApiClient();

  final _tituloController = TextEditingController();
  final _localController = TextEditingController();
  final _descricaoController = TextEditingController();
  final _cepController = TextEditingController();
  final _cidadeController = TextEditingController();
  final _estadoController = TextEditingController();

  final List<DateTime> _datas = [];
  final List<Evento> _criados = [];
  TimeOfDay? _hora;
  String _tipo = 'reuniao_ordinaria';
  String? _responsavelId;
  bool _salvando = false;
  String? _erro;

  @override
  void initState() {
    super.initState();
    if (widget.membros.isNotEmpty) {
      _responsavelId = AuthSession.instance.currentUser?.id ?? widget.membros.first.id;
    }
  }

  Future<void> _addDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.now().add(const Duration(days: 1)),
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 365 * 2)),
    );
    if (picked == null) return;
    final jaExiste = _datas.any((d) => d.year == picked.year && d.month == picked.month && d.day == picked.day);
    if (jaExiste) return;
    setState(() {
      _datas.add(picked);
      _datas.sort();
    });
  }

  void _removeDate(DateTime data) {
    setState(() => _datas.remove(data));
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 20, minute: 0));
    if (picked != null) setState(() => _hora = picked);
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_datas.isEmpty || _hora == null || _responsavelId == null) {
      setState(() => _erro = 'Preencha ao menos uma data, o horário e o responsável');
      return;
    }

    setState(() {
      _salvando = true;
      _erro = null;
    });

    final hora = '${_hora!.hour.toString().padLeft(2, '0')}:${_hora!.minute.toString().padLeft(2, '0')}:00';

    // Cria um evento por data selecionada. As datas já criadas com sucesso
    // saem da lista a cada iteração, então se algo falhar no meio do
    // caminho, tentar salvar de novo só reenvia o que ainda falta — sem
    // risco de duplicar os eventos já criados.
    while (_datas.isNotEmpty) {
      final data = _datas.first;
      try {
        final evento = await _api.createEvent(
          AuthSession.instance.token!,
          titulo: _tituloController.text.trim(),
          descricao: _descricaoController.text.trim(),
          data: data,
          hora: hora,
          local: _localController.text.trim(),
          tipo: _tipo,
          organizadorId: _responsavelId!,
          lojaId: AuthSession.instance.effectiveLojaId,
          cep: _cepController.text.trim().isEmpty ? null : _cepController.text.trim(),
          cidade: _cidadeController.text.trim().isEmpty ? null : _cidadeController.text.trim(),
          estado: _estadoController.text.trim().isEmpty ? null : _estadoController.text.trim(),
        );
        _criados.add(evento);
        setState(() => _datas.removeAt(0));
      } catch (e) {
        setState(() {
          _erro =
              'Erro ao criar evento de ${DateFormat('dd/MM/yyyy').format(data)}: $e. As datas restantes não foram enviadas — toque em Salvar para tentar de novo.';
          _salvando = false;
        });
        return;
      }
    }

    if (mounted) Navigator.of(context).pop(_criados);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Novo evento'),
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
                  decoration: const InputDecoration(labelText: 'Título', border: OutlineInputBorder()),
                  validator: (v) => (v == null || v.isEmpty) ? 'Informe o título' : null,
                ),
                const SizedBox(height: 12),
                Text('Datas', style: Theme.of(context).textTheme.labelLarge),
                const SizedBox(height: 4),
                Text(
                  'Selecione uma ou mais datas — o mesmo evento será criado em cada uma.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final data in _datas)
                      Chip(
                        label: Text(DateFormat('dd/MM/yyyy').format(data)),
                        onDeleted: () => _removeDate(data),
                      ),
                    ActionChip(
                      avatar: const Icon(Icons.add, size: 18),
                      label: const Text('Adicionar data'),
                      onPressed: _addDate,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _pickTime,
                  icon: const Icon(Icons.access_time, size: 18),
                  label: Text(
                    _hora == null ? 'Horário' : _hora!.format(context),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _localController,
                  decoration: const InputDecoration(labelText: 'Local', border: OutlineInputBorder()),
                  validator: (v) => (v == null || v.isEmpty) ? 'Informe o local' : null,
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
                            const InputDecoration(labelText: 'Cidade (opcional)', border: OutlineInputBorder()),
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
                  controller: _descricaoController,
                  decoration: const InputDecoration(labelText: 'Descrição', border: OutlineInputBorder()),
                  minLines: 2,
                  maxLines: 4,
                  validator: (v) => (v == null || v.isEmpty) ? 'Informe a descrição' : null,
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _tipo,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Tipo', border: OutlineInputBorder()),
                  items: tiposEvento.entries
                      .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
                      .toList(),
                  onChanged: (v) => setState(() => _tipo = v ?? _tipo),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _responsavelId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Responsável', border: OutlineInputBorder()),
                  items: widget.membros
                      .map((u) => DropdownMenuItem(
                          value: u.id, child: Text(u.nome, overflow: TextOverflow.ellipsis)))
                      .toList(),
                  onChanged: (v) => setState(() => _responsavelId = v),
                  validator: (v) => v == null ? 'Selecione o responsável' : null,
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
        TextButton(
          onPressed: () => Navigator.of(context).pop(_criados.isEmpty ? null : _criados),
          child: Text(_criados.isEmpty ? 'Cancelar' : 'Concluir'),
        ),
        FilledButton(
          onPressed: _salvando ? null : _save,
          child: _salvando
              ? const SizedBox(
                  width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : Text(_datas.length > 1 ? 'Salvar ${_datas.length} eventos' : 'Salvar'),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _tituloController.dispose();
    _localController.dispose();
    _descricaoController.dispose();
    _cepController.dispose();
    _cidadeController.dispose();
    _estadoController.dispose();
    super.dispose();
  }
}
