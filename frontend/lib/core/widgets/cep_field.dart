import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/cep_lookup.dart';

class _CepInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final digits = newValue.text.replaceAll(RegExp(r'\D'), '').substring(
          0,
          newValue.text.replaceAll(RegExp(r'\D'), '').length > 8
              ? 8
              : newValue.text.replaceAll(RegExp(r'\D'), '').length,
        );
    final formatted = digits.length > 5 ? '${digits.substring(0, 5)}-${digits.substring(5)}' : digits;
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }
}

/// Campo de CEP com busca automática (ViaCEP) assim que os 8 dígitos são
/// preenchidos, preenchendo cidade/estado via [onEncontrado].
class CepField extends StatefulWidget {
  final TextEditingController controller;
  final void Function(String cidade, String estado) onEncontrado;

  const CepField({super.key, required this.controller, required this.onEncontrado});

  @override
  State<CepField> createState() => _CepFieldState();
}

class _CepFieldState extends State<CepField> {
  bool _buscando = false;
  String? _erro;
  String _ultimoBuscado = '';

  Future<void> _buscar() async {
    final digits = widget.controller.text.replaceAll(RegExp(r'\D'), '');
    if (digits.length != 8 || digits == _ultimoBuscado) return;
    _ultimoBuscado = digits;

    setState(() {
      _buscando = true;
      _erro = null;
    });
    try {
      final resultado = await buscarCep(digits);
      if (resultado == null) {
        setState(() => _erro = 'CEP não encontrado');
      } else {
        widget.onEncontrado(resultado.cidade, resultado.estado);
      }
    } catch (_) {
      setState(() => _erro = 'Não foi possível consultar o CEP');
    } finally {
      if (mounted) setState(() => _buscando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: widget.controller,
      decoration: InputDecoration(
        labelText: 'CEP',
        border: const OutlineInputBorder(),
        errorText: _erro,
        suffixIcon: _buscando
            ? const Padding(
                padding: EdgeInsets.all(12),
                child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
              )
            : IconButton(icon: const Icon(Icons.search), onPressed: _buscar),
      ),
      keyboardType: TextInputType.number,
      inputFormatters: [_CepInputFormatter()],
      onChanged: (v) {
        if (v.replaceAll(RegExp(r'\D'), '').length == 8) _buscar();
      },
    );
  }
}
