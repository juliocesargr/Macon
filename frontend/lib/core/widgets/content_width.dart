import 'package:flutter/material.dart';

/// Centraliza o conteúdo com uma largura máxima em telas largas (desktop),
/// evitando que listas e formulários se estiquem de ponta a ponta em
/// janelas grandes. Em telas estreitas (mobile) ocupa a largura toda.
///
/// Aplique isso no nível mais alto do corpo de cada tela de conteúdo
/// principal (listas, formulários de tela cheia), não dentro de bottom
/// sheets/diálogos — esses já têm seu próprio controle de largura via
/// `dialogContentWidth`.
class ContentWidth extends StatelessWidget {
  final Widget child;
  final double maxWidth;

  const ContentWidth({super.key, required this.child, this.maxWidth = 840});

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}
