import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/session/auth_session.dart';
import '../../core/theme/spacing.dart';
import '../../core/widgets/responsive_dialog.dart';

/// Formulário de encerramento do relatório de visita: anfitrião, relato e
/// fotos. Retorna a visita finalizada, ou `null` se o usuário saiu.
///
/// As fotos são enviadas na hora em que são escolhidas (não ao salvar), para
/// o obreiro poder montar o relatório aos poucos sem perder o que anexou.
Future<Visita?> showFinalizarVisitaDialog(BuildContext context, Visita visita) {
  return showDialog<Visita>(
    context: context,
    barrierDismissible: false,
    builder: (context) => FinalizarVisitaDialog(visita: visita),
  );
}

class FinalizarVisitaDialog extends StatefulWidget {
  final Visita visita;

  const FinalizarVisitaDialog({super.key, required this.visita});

  @override
  State<FinalizarVisitaDialog> createState() => _FinalizarVisitaDialogState();
}

class _FinalizarVisitaDialogState extends State<FinalizarVisitaDialog> {
  final _formKey = GlobalKey<FormState>();
  final _api = ApiClient();
  final _picker = ImagePicker();

  late final _anfitriaoController = TextEditingController(text: widget.visita.anfitriao ?? '');
  late final _relatoController = TextEditingController(text: widget.visita.relato ?? '');

  late String? _cargo = cargosMaconicos.contains(widget.visita.anfitriaoCargo)
      ? widget.visita.anfitriaoCargo
      : null;
  late final List<VisitaFoto> _fotos = List.of(widget.visita.fotos);

  bool _enviandoFoto = false;
  bool _salvando = false;
  String? _erro;

  /// Sinaliza que as fotos mudaram mesmo se o usuário cancelar a finalização
  /// — elas já foram gravadas no servidor e a lista precisa recarregar.
  bool _fotosAlteradas = false;

  String _mimeDe(String nome) {
    final n = nome.toLowerCase();
    if (n.endsWith('.png')) return 'image/png';
    if (n.endsWith('.webp')) return 'image/webp';
    if (n.endsWith('.gif')) return 'image/gif';
    return 'image/jpeg';
  }

  Future<void> _anexarFoto(ImageSource origem) async {
    Navigator.of(context).pop();
    try {
      final escolhida = await _picker.pickImage(
        source: origem,
        maxWidth: 1600,
        imageQuality: 85,
      );
      if (escolhida == null) return;

      setState(() => _enviandoFoto = true);
      final token = AuthSession.instance.token!;
      final bytes = await escolhida.readAsBytes();
      final url = await _api.uploadImage(
        token,
        bytes,
        escolhida.name,
        _mimeDe(escolhida.name),
        folder: 'visitas',
      );
      final foto = await _api.addVisitaFoto(token, widget.visita.id, url: url);
      if (mounted) {
        setState(() {
          _fotos.add(foto);
          _fotosAlteradas = true;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _erro = 'Não foi possível anexar a foto: $e');
    } finally {
      if (mounted) setState(() => _enviandoFoto = false);
    }
  }

  void _escolherOrigem() {
    showModalBottomSheet<void>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Câmera'),
              onTap: () => _anexarFoto(ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Galeria'),
              onTap: () => _anexarFoto(ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _removerFoto(VisitaFoto foto) async {
    try {
      await _api.deleteVisitaFoto(AuthSession.instance.token!, widget.visita.id, foto.id);
      if (mounted) {
        setState(() {
          _fotos.removeWhere((f) => f.id == foto.id);
          _fotosAlteradas = true;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _erro = 'Não foi possível remover a foto: $e');
    }
  }

  Future<void> _finalizar() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _salvando = true;
      _erro = null;
    });
    try {
      final visita = await _api.finalizarVisita(
        AuthSession.instance.token!,
        widget.visita.id,
        anfitriao: _anfitriaoController.text.trim(),
        anfitriaoCargo: _cargo,
        relato: _relatoController.text.trim(),
      );
      if (mounted) Navigator.of(context).pop(visita);
    } catch (e) {
      setState(() => _erro = '$e');
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final podeAnexar = _fotos.length < maxFotosPorVisita;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_fotosAlteradas ? widget.visita : null);
      },
      child: AlertDialog(
        title: const Text('Finalizar visita'),
        content: SizedBox(
          width: dialogContentWidth(context, maxWidth: 520),
          child: Form(
            key: _formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '${widget.visita.lojaExterna.nome} nº ${widget.visita.lojaExterna.numero}',
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  TextFormField(
                    controller: _anfitriaoController,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Anfitrião',
                      hintText: 'Quem recebeu você na Loja',
                      border: OutlineInputBorder(),
                    ),
                    validator: (v) => (v == null || v.trim().length < 3)
                        ? 'Informe quem recebeu você'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String?>(
                    initialValue: _cargo,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Cargo do anfitrião (opcional)',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      const DropdownMenuItem<String?>(value: null, child: Text('Não informar')),
                      ...cargosMaconicos.map((c) => DropdownMenuItem<String?>(
                          value: c, child: Text(c, overflow: TextOverflow.ellipsis))),
                    ],
                    onChanged: (v) => setState(() => _cargo = v),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _relatoController,
                    maxLines: 6,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      labelText: 'Relato da visita',
                      hintText: 'Como foi a recepção, a sessão, o ágape...',
                      alignLabelWithHint: true,
                      border: OutlineInputBorder(),
                    ),
                    validator: (v) => (v == null || v.trim().length < 20)
                        ? 'Escreva ao menos 20 caracteres'
                        : null,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Row(
                    children: [
                      Expanded(
                        child: Text('Fotos (${_fotos.length}/$maxFotosPorVisita)',
                            style: theme.textTheme.titleSmall),
                      ),
                      if (_enviandoFoto)
                        const SizedBox(
                            width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      else
                        TextButton.icon(
                          onPressed: podeAnexar ? _escolherOrigem : null,
                          icon: const Icon(Icons.add_a_photo_outlined, size: 18),
                          label: const Text('Anexar'),
                        ),
                    ],
                  ),
                  if (_fotos.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                      child: Text('Nenhuma foto anexada.',
                          style: theme.textTheme.bodySmall),
                    )
                  else
                    SizedBox(
                      height: 96,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: _fotos.length,
                        separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.sm),
                        itemBuilder: (context, i) {
                          final foto = _fotos[i];
                          return Stack(
                            clipBehavior: Clip.none,
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: Image.network(
                                  foto.url,
                                  width: 96,
                                  height: 96,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) => Container(
                                    width: 96,
                                    height: 96,
                                    color: theme.colorScheme.surfaceContainerHighest,
                                    child: const Icon(Icons.broken_image_outlined),
                                  ),
                                ),
                              ),
                              Positioned(
                                right: -6,
                                top: -6,
                                child: IconButton(
                                  iconSize: 18,
                                  tooltip: 'Remover',
                                  style: IconButton.styleFrom(
                                    backgroundColor: theme.colorScheme.surface,
                                  ),
                                  icon: const Icon(Icons.close),
                                  onPressed: () => _removerFoto(foto),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  if (_erro != null) ...[
                    const SizedBox(height: 12),
                    Text(_erro!, style: TextStyle(color: theme.colorScheme.error)),
                  ],
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    'Ao finalizar, o relatório fica visível aos irmãos da sua Loja e '
                    'a edição é travada. Você pode reabri-lo depois se precisar corrigir.',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _salvando
                ? null
                : () => Navigator.of(context).pop(_fotosAlteradas ? widget.visita : null),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: _salvando ? null : _finalizar,
            child: _salvando
                ? const SizedBox(
                    width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('Finalizar'),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _anfitriaoController.dispose();
    _relatoController.dispose();
    super.dispose();
  }
}
