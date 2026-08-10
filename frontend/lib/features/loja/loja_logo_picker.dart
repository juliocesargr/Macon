import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/session/auth_session.dart';

/// Banner do topo da tela da loja: mostra a logo (ou um ícone padrão)
/// e, para quem pode editar a loja, um botão de câmera para trocá-la.
class LojaLogoPicker extends StatefulWidget {
  final Loja loja;
  final bool podeEditar;
  final ValueChanged<Loja> onUpdated;

  const LojaLogoPicker({
    super.key,
    required this.loja,
    required this.podeEditar,
    required this.onUpdated,
  });

  @override
  State<LojaLogoPicker> createState() => _LojaLogoPickerState();
}

class _LojaLogoPickerState extends State<LojaLogoPicker> {
  final ApiClient _api = ApiClient();
  final ImagePicker _picker = ImagePicker();
  bool _enviando = false;

  String _guessMimeType(String filename) {
    final lower = filename.toLowerCase();
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.gif')) return 'image/gif';
    return 'image/jpeg';
  }

  Future<void> _pickAndUpload(ImageSource source) async {
    Navigator.of(context).pop();
    try {
      final picked = await _picker.pickImage(source: source, maxWidth: 1200, imageQuality: 85);
      if (picked == null) return;

      setState(() => _enviando = true);
      final bytes = await picked.readAsBytes();
      final token = AuthSession.instance.token!;
      final url = await _api.uploadImage(
        token,
        bytes,
        picked.name,
        _guessMimeType(picked.name),
        folder: 'lojas',
      );
      final loja = await _api.updateLojaLogo(token, widget.loja.id, url);
      widget.onUpdated(loja);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Não foi possível atualizar a logo: $e')));
      }
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  void _openOptions() {
    showModalBottomSheet(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Câmera'),
              onTap: () => _pickAndUpload(ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Galeria'),
              onTap: () => _pickAndUpload(ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final logoUrl = widget.loja.logoUrl;
    return Stack(
      children: [
        Container(
          height: 150,
          width: double.infinity,
          // Com logo, o fundo é claro: brasões maçônicos costumam ser
          // escuros e sumiriam contra a cor primária. Sem logo, mantém o
          // primário com o escudo branco.
          color: logoUrl != null
              ? Theme.of(context).colorScheme.surfaceContainerHighest
              : Theme.of(context).colorScheme.primary,
          child: logoUrl != null
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Image.network(
                    logoUrl,
                    // `contain`, não `cover`: um brasão é circular e o
                    // recorte do `cover` comeria as laterais, justamente
                    // onde fica o anel com o nome da Loja.
                    fit: BoxFit.contain,
                    errorBuilder: (context, error, stackTrace) => Center(
                      child: Icon(Icons.shield,
                          size: 80, color: Theme.of(context).colorScheme.primary),
                    ),
                  ),
                )
              : const Center(child: Icon(Icons.shield, size: 80, color: Colors.white)),
        ),
        if (_enviando)
          const Positioned.fill(
            child: ColoredBox(
              color: Colors.black38,
              child: Center(child: CircularProgressIndicator()),
            ),
          ),
        if (widget.podeEditar)
          Positioned(
            right: 12,
            bottom: 12,
            child: GestureDetector(
              onTap: _enviando ? null : _openOptions,
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.photo_camera, color: Theme.of(context).colorScheme.primary),
              ),
            ),
          ),
      ],
    );
  }
}
