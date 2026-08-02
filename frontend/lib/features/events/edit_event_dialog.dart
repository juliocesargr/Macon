import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/session/auth_session.dart';
import '../../core/widgets/cep_field.dart';
import '../../core/widgets/responsive_dialog.dart';
import 'create_event_dialog.dart' show tiposEvento;

/// Abre o formulário de edição de um evento já cadastrado. Retorna o
/// evento atualizado, ou `null` se o usuário cancelou. Restrito ao admin
/// ou a quem criou o evento (checagem também é feita no backend).
Future<Evento?> showEditEventDialog(BuildContext context, Evento evento, List<Usuario> membros) {
  return showDialog<Evento>(
    context: context,
    builder: (context) => EditEventDialog(evento: evento, membros: membros),
  );
}

class EditEventDialog extends StatefulWidget {
  final Evento evento;
  final List<Usuario> membros;

  const EditEventDialog({super.key, required this.evento, required this.membros});

  @override
  State<EditEventDialog> createState() => _EditEventDialogState();
}

class _EditEventDialogState extends State<EditEventDialog> {
  final _formKey = GlobalKey<FormState>();
  final _api = ApiClient();

  late final _tituloController = TextEditingController(text: widget.evento.titulo);
  late final _localController = TextEditingController(text: widget.evento.local);
  late final _descricaoController = TextEditingController(text: widget.evento.descricao);
  late final _cepController = TextEditingController(text: widget.evento.cep ?? '');
  late final _cidadeController = TextEditingController(text: widget.evento.cidade ?? '');
  late final _estadoController = TextEditingController(text: widget.evento.estado ?? '');

  late DateTime? _data = widget.evento.data;
  late TimeOfDay? _hora = _parseHora(widget.evento.hora);
  late String _tipo = widget.evento.tipo;
  late String? _responsavelId = widget.evento.organizadorId;
  bool _salvando = false;
  String? _erro;

  TimeOfDay _parseHora(String hora) {
    final partes = hora.split(':');
    return TimeOfDay(hour: int.parse(partes[0]), minute: int.parse(partes[1]));
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _data ?? DateTime.now().add(const Duration(days: 1)),
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 365 * 2)),
    );
    if (picked != null) setState(() => _data = picked);
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(context: context, initialTime: _hora ?? const TimeOfDay(hour: 20, minute: 0));
    if (picked != null) setState(() => _hora = picked);
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_data == null || _hora == null || _responsavelId == null) {
      setState(() => _erro = 'Preencha data, horário e responsável');
      return;
    }

    setState(() {
      _salvando = true;
      _erro = null;
    });

    try {
      final hora =
          '${_hora!.hour.toString().padLeft(2, '0')}:${_hora!.minute.toString().padLeft(2, '0')}:00';
      final evento = await _api.updateEvent(
        AuthSession.instance.token!,
        widget.evento.id,
        titulo: _tituloController.text.trim(),
        descricao: _descricaoController.text.trim(),
        data: _data!,
        hora: hora,
        local: _localController.text.trim(),
        tipo: _tipo,
        organizadorId: _responsavelId!,
        cep: _cepController.text.trim(),
        cidade: _cidadeController.text.trim(),
        estado: _estadoController.text.trim(),
      );
      if (mounted) Navigator.of(context).pop(evento);
    } catch (e) {
      setState(() => _erro = 'Erro ao salvar evento: $e');
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Editar evento'),
      content: SizedBox(
        width: dialogContentWidth(context),
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.evento.status == 'rejeitado')
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      'Este evento foi rejeitado. Ao salvar, ele volta para a fila de aprovação do Venerável Mestre.',
                      style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 12),
                    ),
                  ),
                TextFormField(
                  controller: _tituloController,
                  decoration: const InputDecoration(labelText: 'Título', border: OutlineInputBorder()),
                  validator: (v) => (v == null || v.isEmpty) ? 'Informe o título' : null,
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _pickDate,
                        icon: const Icon(Icons.calendar_today, size: 18),
                        label: Text(
                          _data == null
                              ? 'Data'
                              : '${_data!.day.toString().padLeft(2, '0')}/${_data!.month.toString().padLeft(2, '0')}/${_data!.year}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _pickTime,
                        icon: const Icon(Icons.access_time, size: 18),
                        label: Text(
                          _hora == null ? 'Horário' : _hora!.format(context),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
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
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancelar')),
        FilledButton(
          onPressed: _salvando ? null : _save,
          child: _salvando
              ? const SizedBox(
                  width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Salvar'),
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
