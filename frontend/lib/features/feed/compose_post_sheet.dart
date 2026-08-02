import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/session/auth_session.dart';
import '../../core/theme/spacing.dart';
import 'mention_text_field.dart';

/// Abre o compositor de publicação do Rolê Maçon. Retorna o post criado,
/// ou `null` se o usuário cancelou.
Future<SocialPost?> showComposePostSheet(BuildContext context) {
  return showModalBottomSheet<SocialPost>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (context) => const ComposePostSheet(),
  );
}

class ComposePostSheet extends StatefulWidget {
  const ComposePostSheet({super.key});

  @override
  State<ComposePostSheet> createState() => _ComposePostSheetState();
}

class _ComposePostSheetState extends State<ComposePostSheet> {
  final ApiClient _api = ApiClient();
  final ImagePicker _picker = ImagePicker();
  final TextEditingController _contentController = TextEditingController();

  XFile? _imageFile;
  Uint8List? _imageBytes;
  bool _sending = false;
  bool _pickingImage = false;
  String? _error;

  Future<void> _pickImage(ImageSource source) async {
    setState(() => _pickingImage = true);
    try {
      final picked = await _picker.pickImage(source: source, maxWidth: 1920, imageQuality: 85);
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      setState(() {
        _imageFile = picked;
        _imageBytes = bytes;
      });
    } catch (e) {
      setState(() => _error = 'Não foi possível acessar ${source == ImageSource.camera ? 'a câmera' : 'a galeria'}: $e');
    } finally {
      if (mounted) setState(() => _pickingImage = false);
    }
  }

  void _removeImage() {
    setState(() {
      _imageFile = null;
      _imageBytes = null;
    });
  }

  String _guessMimeType(String filename) {
    final lower = filename.toLowerCase();
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.gif')) return 'image/gif';
    return 'image/jpeg';
  }

  Future<void> _publish() async {
    final texto = _contentController.text.trim();
    if (texto.isEmpty) {
      setState(() => _error = 'Escreva algo para publicar');
      return;
    }

    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      String? imagemUrl;
      if (_imageBytes != null && _imageFile != null) {
        final mimeType = _imageFile!.mimeType ?? _guessMimeType(_imageFile!.name);
        try {
          imagemUrl = await _api.uploadImage(
            AuthSession.instance.token!,
            _imageBytes!,
            _imageFile!.name,
            mimeType,
          );
        } catch (e) {
          setState(() => _error = 'Erro ao enviar a foto: $e');
          return;
        }
      }

      final post = await _api.createPost(
        AuthSession.instance.token!,
        texto,
        imagemUrl: imagemUrl,
      );
      if (mounted) Navigator.of(context).pop(post);
    } catch (e) {
      setState(() => _error = 'Erro ao publicar: $e');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = AuthSession.instance.currentUser;
    final busy = _sending || _pickingImage;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    backgroundImage: user?.fotoUrl != null ? NetworkImage(user!.fotoUrl!) : null,
                    child: user?.fotoUrl == null ? const Icon(Icons.person) : null,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      user?.nome ?? '',
                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.bold),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.of(context).pop()),
                ],
              ),
              const SizedBox(height: AppSpacing.sm + 4),
              MentionTextField(
                controller: _contentController,
                hintText: 'Compartilhe algo com a loja... use @ para mencionar',
                minLines: 3,
                maxLines: 6,
              ),
              const SizedBox(height: AppSpacing.sm + 4),
              if (_imageBytes != null)
                Stack(
                  alignment: Alignment.topRight,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.memory(
                        _imageBytes!,
                        width: double.infinity,
                        height: 180,
                        fit: BoxFit.cover,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(6.0),
                      child: CircleAvatar(
                        radius: 16,
                        backgroundColor: Colors.black54,
                        child: IconButton(
                          icon: const Icon(Icons.close, size: 18, color: Colors.white),
                          onPressed: busy ? null : _removeImage,
                          tooltip: 'Remover foto',
                        ),
                      ),
                    ),
                  ],
                )
              else
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: busy ? null : () => _pickImage(ImageSource.camera),
                        icon: const Icon(Icons.photo_camera_outlined),
                        label: const Text('Câmera'),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: busy ? null : () => _pickImage(ImageSource.gallery),
                        icon: const Icon(Icons.photo_library_outlined),
                        label: const Text('Galeria'),
                      ),
                    ),
                  ],
                ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
              const SizedBox(height: AppSpacing.sm + 4),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  onPressed: busy ? null : _publish,
                  icon: _sending
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.send),
                  label: const Text('Publicar'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _contentController.dispose();
    super.dispose();
  }
}
