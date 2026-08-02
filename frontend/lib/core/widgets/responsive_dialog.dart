import 'package:flutter/material.dart';

/// Largura ideal para o conteúdo de um [AlertDialog]: até 420px em telas
/// largas, mas nunca maior que a tela menos uma margem — evita estourar a
/// largura em celulares. 80 = o `insetPadding` horizontal padrão do
/// [AlertDialog] no Material 3 (40px de cada lado).
double dialogContentWidth(BuildContext context, {double maxWidth = 420}) {
  final screenWidth = MediaQuery.of(context).size.width;
  return screenWidth < maxWidth + 80 ? screenWidth - 80 : maxWidth;
}
