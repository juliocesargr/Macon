import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/session/auth_session.dart';

/// Avatar do usuário logado com um botão de câmera sobreposto, que permite
/// trocar a própria foto de perfil (câmera ou galeria).
class AvatarPhotoPicker extends StatefulWidget {
  final Usuario user;
  final double radius;

  const AvatarPhotoPicker({super.key, required this.user, this.radius = 40});

  @override
  State<AvatarPhotoPicker> createState() => _AvatarPhotoPickerState();
}

class _AvatarPhotoPickerState extends State<AvatarPhotoPicker> {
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
      final picked = await _picker.pickImage(source: source, maxWidth: 800, imageQuality: 85);
      if (picked == null) return;

      setState(() => _enviando = true);
      final bytes = await picked.readAsBytes();
      final token = AuthSession.instance.token!;
      final url = await _api.uploadImage(
        token,
        bytes,
        picked.name,
        _guessMimeType(picked.name),
        folder: 'avatars',
      );
      final usuario = await _api.updateOwnPhoto(token, url);
      AuthSession.instance.updateCurrentUser(usuario);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Não foi possível atualizar a foto: $e')));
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
    return Stack(
      clipBehavior: Clip.none,
      children: [
        CircleAvatar(
          radius: widget.radius,
          backgroundImage: widget.user.fotoUrl != null ? NetworkImage(widget.user.fotoUrl!) : null,
          child: widget.user.fotoUrl == null ? Icon(Icons.person, size: widget.radius) : null,
        ),
        Positioned(
          right: -4,
          bottom: -4,
          child: GestureDetector(
            onTap: _enviando ? null : _openOptions,
            child: Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primary,
                shape: BoxShape.circle,
                border: Border.all(color: Theme.of(context).colorScheme.surface, width: 2),
              ),
              child: _enviando
                  ? SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Theme.of(context).colorScheme.onPrimary,
                      ),
                    )
                  : Icon(Icons.photo_camera, size: 16, color: Theme.of(context).colorScheme.onPrimary),
            ),
          ),
        ),
      ],
    );
  }
}
