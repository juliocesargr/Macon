import 'comprovante_picker_stub.dart' if (dart.library.html) 'comprovante_picker_web.dart' as impl;

/// Um arquivo de comprovante escolhido pelo usuário, pronto para upload.
class ComprovanteArquivo {
  final List<int> bytes;
  final String nome;
  final String mimeType;

  ComprovanteArquivo({required this.bytes, required this.nome, required this.mimeType});
}

/// Abre o seletor de arquivos do sistema restrito a imagem (JPG/PNG) ou
/// PDF — formato aceito como comprovante de pagamento. Devolve `null` se o
/// usuário cancelar.
Future<ComprovanteArquivo?> pickComprovante() => impl.pickComprovante();
