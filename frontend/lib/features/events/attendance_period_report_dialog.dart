import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api/api_client.dart';
import '../../core/session/auth_session.dart';
import '../../core/widgets/responsive_dialog.dart';

/// Abre o formulário de geração do relatório de frequência por período
/// (data início/fim), gerando um PDF de resumo por membro.
Future<void> showAttendancePeriodReportDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (context) => const _AttendancePeriodReportDialog(),
  );
}

class _AttendancePeriodReportDialog extends StatefulWidget {
  const _AttendancePeriodReportDialog();

  @override
  State<_AttendancePeriodReportDialog> createState() => _AttendancePeriodReportDialogState();
}

class _AttendancePeriodReportDialogState extends State<_AttendancePeriodReportDialog> {
  final _api = ApiClient();
  DateTime _dataInicio = DateTime.now().subtract(const Duration(days: 30));
  DateTime _dataFim = DateTime.now();
  String? _erro;

  Future<void> _pickDate({required bool inicio}) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: inicio ? _dataInicio : _dataFim,
      firstDate: DateTime.now().subtract(const Duration(days: 365 * 3)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked != null) {
      setState(() => inicio ? _dataInicio = picked : _dataFim = picked);
    }
  }

  Future<void> _gerar() async {
    if (_dataFim.isBefore(_dataInicio)) {
      setState(() => _erro = 'A data final deve ser depois da inicial');
      return;
    }
    final url = _api.attendanceReportByPeriodUrl(
      AuthSession.instance.token!,
      dataInicio: _dataInicio,
      dataFim: _dataFim,
      lojaId: AuthSession.instance.effectiveLojaId,
    );
    final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    if (mounted) Navigator.of(context).pop();
    if (!ok && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Não foi possível abrir o relatório')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Relatório de frequência por período'),
      content: SizedBox(
        width: dialogContentWidth(context),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OutlinedButton.icon(
              onPressed: () => _pickDate(inicio: true),
              icon: const Icon(Icons.calendar_today, size: 18),
              label: Text(
                'Início: ${_dataInicio.day.toString().padLeft(2, '0')}/${_dataInicio.month.toString().padLeft(2, '0')}/${_dataInicio.year}',
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => _pickDate(inicio: false),
              icon: const Icon(Icons.calendar_today, size: 18),
              label: Text(
                'Fim: ${_dataFim.day.toString().padLeft(2, '0')}/${_dataFim.month.toString().padLeft(2, '0')}/${_dataFim.year}',
              ),
            ),
            if (_erro != null) ...[
              const SizedBox(height: 12),
              Text(_erro!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancelar')),
        FilledButton(onPressed: _gerar, child: const Text('Gerar PDF')),
      ],
    );
  }
}
