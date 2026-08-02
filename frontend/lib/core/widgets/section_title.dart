import 'package:flutter/material.dart';

/// Título de seção padrão (ex.: "História", "Diretoria e Membros",
/// "Comentários"), usando a escala tipográfica do tema em vez de
/// tamanhos/pesos de fonte soltos pelo código.
class SectionTitle extends StatelessWidget {
  final String text;

  const SectionTitle(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
    );
  }
}
