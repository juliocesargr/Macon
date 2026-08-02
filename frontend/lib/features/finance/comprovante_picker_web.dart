import 'dart:async';
import 'dart:html' as html;
import 'dart:typed_data';

import 'comprovante_picker.dart';

String _mimeTypeFor(String filename) {
  final lower = filename.toLowerCase();
  if (lower.endsWith('.png')) return 'image/png';
  if (lower.endsWith('.pdf')) return 'application/pdf';
  return 'image/jpeg';
}

/// Abre o seletor de arquivos nativo do navegador (via `dart:html`, sem
/// depender de um plugin registrado) restrito a imagem (JPG/PNG) ou PDF.
/// Implementado diretamente para evitar o `LateInitializationError` visto
/// em produção com o plugin `file_picker` no perfil Membro.
Future<ComprovanteArquivo?> pickComprovante() {
  final completer = Completer<ComprovanteArquivo?>();
  var resolvido = false;

  void resolve(ComprovanteArquivo? arquivo) {
    if (resolvido) return;
    resolvido = true;
    completer.complete(arquivo);
  }

  final input = html.FileUploadInputElement()..accept = '.jpg,.jpeg,.png,.pdf';

  input.onChange.listen((_) {
    final files = input.files;
    if (files == null || files.isEmpty) {
      resolve(null);
      return;
    }
    final file = files.first;
    final reader = html.FileReader();
    reader.onLoadEnd.listen((_) {
      final result = reader.result;
      final bytes = result is Uint8List ? result : Uint8List.fromList((result as List).cast<int>());
      resolve(ComprovanteArquivo(bytes: bytes, nome: file.name, mimeType: _mimeTypeFor(file.name)));
    });
    reader.onError.listen((_) => resolve(null));
    reader.readAsArrayBuffer(file);
  });

  // Navegadores não disparam um evento confiável quando o usuário cancela
  // o seletor — usamos o retorno do foco à janela como sinal indireto,
  // aguardando um instante para dar tempo do evento "change" chegar antes.
  late final void Function(html.Event) onFocus;
  onFocus = (_) {
    html.window.removeEventListener('focus', onFocus);
    Future.delayed(const Duration(seconds: 1), () => resolve(null));
  };
  html.window.addEventListener('focus', onFocus);

  input.click();
  return completer.future;
}
