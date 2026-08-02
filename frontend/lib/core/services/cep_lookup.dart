import 'dart:convert';

import 'package:http/http.dart' as http;

class CepResult {
  final String cidade;
  final String estado;

  CepResult({required this.cidade, required this.estado});
}

/// Consulta o ViaCEP (API pública, sem necessidade de chave) e retorna
/// cidade/estado do CEP informado, ou `null` se o CEP for inválido/não
/// encontrado.
Future<CepResult?> buscarCep(String cep) async {
  final digits = cep.replaceAll(RegExp(r'\D'), '');
  if (digits.length != 8) return null;

  final response = await http.get(Uri.parse('https://viacep.com.br/ws/$digits/json/'));
  if (response.statusCode != 200) return null;

  final data = jsonDecode(response.body) as Map<String, dynamic>;
  if (data['erro'] == true) return null;

  final cidade = data['localidade'] as String?;
  final estado = data['uf'] as String?;
  if (cidade == null || estado == null) return null;
  return CepResult(cidade: cidade, estado: estado);
}
