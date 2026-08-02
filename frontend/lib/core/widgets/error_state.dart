import 'package:flutter/material.dart';

import '../api/api_exception.dart';

/// Estado de erro padrão de todas as telas. É rolável por padrão (mesmo
/// quando o conteúdo cabe na tela) para que o gesto de "puxar para
/// atualizar" (`RefreshIndicator`) continue funcionando mesmo na tela de
/// erro — sem isso, o pull-to-refresh fica travado sempre que a última
/// tentativa de carregar os dados falhou.
class ErrorState extends StatelessWidget {
  final Object error;
  final VoidCallback onRetry;

  const ErrorState({super.key, required this.error, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final message =
        error is ApiException ? (error as ApiException).message : 'Erro ao carregar dados';
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 40),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.error_outline, size: 48, color: Colors.grey),
                    const SizedBox(height: 8),
                    Text(message, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton(onPressed: onRetry, child: const Text('Tentar novamente')),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
