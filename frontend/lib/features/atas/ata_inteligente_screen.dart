import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:record/record.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/models/models.dart';
import '../../core/session/auth_session.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/spacing.dart';
import '../../core/widgets/content_width.dart';
import '../events/attendance_screen.dart';

/// Assistente Inteligente de Atas de um evento/reunião: grava o áudio,
/// envia para transcrição (Faster-Whisper) + geração dos artefatos (API da
/// Groq) no servidor, e permite revisar, aprovar e exportar.
class AtaInteligenteScreen extends StatefulWidget {
  final Evento evento;

  const AtaInteligenteScreen({super.key, required this.evento});

  @override
  State<AtaInteligenteScreen> createState() => _AtaInteligenteScreenState();
}

class _AtaInteligenteScreenState extends State<AtaInteligenteScreen> {
  final ApiClient _api = ApiClient();
  final AudioRecorder _recorder = AudioRecorder();

  late Evento _evento;
  AtaReuniao? _ata;
  bool _carregando = true;
  String? _erroCarregar;

  bool _gravando = false;
  bool _enviando = false;
  bool _alterandoStatusReuniao = false;
  Duration _tempoGravado = Duration.zero;
  Timer? _timerGravacao;
  Timer? _timerPolling;

  // Controladores dos artefatos editáveis (preenchidos quando a ata fica pronta).
  final _ataCtrl = TextEditingController();
  final _resumoCtrl = TextEditingController();
  final _decisoesCtrl = TextEditingController();
  final _pendenciasCtrl = TextEditingController();
  final _tarefasCtrl = TextEditingController();
  final _proximosCtrl = TextEditingController();
  bool _controllersPreenchidos = false;

  @override
  void initState() {
    super.initState();
    _evento = widget.evento;
    _carregar();
  }

  @override
  void dispose() {
    _timerGravacao?.cancel();
    _timerPolling?.cancel();
    _recorder.dispose();
    _ataCtrl.dispose();
    _resumoCtrl.dispose();
    _decisoesCtrl.dispose();
    _pendenciasCtrl.dispose();
    _tarefasCtrl.dispose();
    _proximosCtrl.dispose();
    super.dispose();
  }

  Future<void> _carregar() async {
    setState(() {
      _carregando = true;
      _erroCarregar = null;
    });
    try {
      final ata = await _api.getAta(AuthSession.instance.token!, _evento.id);
      _aplicarAta(ata);
    } on ApiException catch (e) {
      // 404 = ainda não existe ata para este evento (fluxo normal).
      if (e.statusCode == 404) {
        setState(() {
          _ata = null;
          _carregando = false;
        });
      } else {
        setState(() {
          _erroCarregar = e.message;
          _carregando = false;
        });
      }
    } catch (e) {
      setState(() {
        _erroCarregar = 'Erro ao carregar a ata: $e';
        _carregando = false;
      });
    }
  }

  void _aplicarAta(AtaReuniao ata) {
    setState(() {
      _ata = ata;
      _carregando = false;
    });
    if (ata.isConcluido && !_controllersPreenchidos) {
      _ataCtrl.text = ata.ata ?? '';
      _resumoCtrl.text = ata.resumoExecutivo ?? '';
      _decisoesCtrl.text = ata.decisoes ?? '';
      _pendenciasCtrl.text = ata.pendencias ?? '';
      _tarefasCtrl.text = ata.tarefas ?? '';
      _proximosCtrl.text = ata.proximosEventos ?? '';
      _controllersPreenchidos = true;
    }
    if (ata.isProcessando) {
      _iniciarPolling();
    } else {
      _timerPolling?.cancel();
    }
  }

  void _iniciarPolling() {
    _timerPolling?.cancel();
    _timerPolling = Timer.periodic(const Duration(seconds: 5), (_) async {
      try {
        final ata = await _api.getAta(AuthSession.instance.token!, _evento.id);
        if (!mounted) return;
        _aplicarAta(ata);
      } catch (_) {
        // Mantém tentando no próximo tick.
      }
    });
  }

  // ---------------- Gravação ----------------

  Future<bool> _confirmar(String titulo, String mensagem, {String confirmarLabel = 'Continuar'}) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(titulo),
        content: Text(mensagem),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text(confirmarLabel)),
        ],
      ),
    );
    return ok ?? false;
  }

  Future<void> _iniciarGravacao() async {
    if (_evento.reuniaoCancelada || _evento.reuniaoFinalizada) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Não é possível gravar: esta reunião está ${_evento.statusReuniao}.')),
        );
      }
      return;
    }

    final usuarioAtual = AuthSession.instance.currentUser;
    if (usuarioAtual != null && usuarioAtual.id != _evento.organizadorId) {
      final prosseguir = await _confirmar(
        'Gravar no lugar do organizador?',
        'Esta reunião foi organizada por ${_evento.organizador.nome}. '
            'A gravação será iniciada por você (${usuarioAtual.nome}) e isso ficará registrado. Deseja continuar?',
        confirmarLabel: 'Iniciar gravação',
      );
      if (!prosseguir) return;
    }

    final agora = DateTime.now();
    final agendado = _evento.dataHora;
    final diferentesDias =
        agora.year != agendado.year || agora.month != agendado.month || agora.day != agendado.day;
    final diferencaMinutos = agora.difference(agendado).inMinutes.abs();
    if (diferentesDias || diferencaMinutos > 30) {
      final f = DateFormat('dd/MM/yyyy HH:mm');
      final prosseguir = await _confirmar(
        'Horário diferente do agendado',
        'Esta reunião estava marcada para ${f.format(agendado)}, mas o horário atual é diferente. '
            'Deseja iniciar a gravação mesmo assim?',
        confirmarLabel: 'Iniciar mesmo assim',
      );
      if (!prosseguir) return;
    }

    await _iniciarGravacaoDeFato();
  }

  Future<void> _iniciarGravacaoDeFato() async {
    try {
      if (!await _recorder.hasPermission()) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Permita o acesso ao microfone para gravar.')),
          );
        }
        return;
      }
      // Opus/WebM é o formato que o MediaRecorder do navegador suporta de
      // forma confiável (e que o backend aceita).
      await _recorder.start(const RecordConfig(encoder: AudioEncoder.opus), path: 'reuniao');
      setState(() {
        _gravando = true;
        _tempoGravado = Duration.zero;
      });
      _timerGravacao = Timer.periodic(const Duration(seconds: 1), (_) {
        setState(() => _tempoGravado += const Duration(seconds: 1));
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erro ao iniciar gravação: $e')));
      }
    }
  }

  Future<void> _pararGravacaoEEnviar() async {
    _timerGravacao?.cancel();
    setState(() => _gravando = false);
    String? path;
    try {
      path = await _recorder.stop();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erro ao finalizar gravação: $e')));
      }
      return;
    }
    if (path == null) return;

    setState(() => _enviando = true);
    try {
      // Na web, `stop()` devolve uma URL blob; lemos os bytes e o MIME dela.
      final resp = await http.get(Uri.parse(path));
      final bytes = resp.bodyBytes;
      final mime = resp.headers['content-type'] ?? 'audio/webm';
      final ext = mime.contains('ogg')
          ? 'ogg'
          : mime.contains('mp4') || mime.contains('m4a')
              ? 'm4a'
              : mime.contains('wav')
                  ? 'wav'
                  : 'webm';

      final ata = await _api.uploadAtaAudio(
        AuthSession.instance.token!,
        _evento.id,
        bytes,
        'reuniao.$ext',
        mime.split(';').first,
      );
      _controllersPreenchidos = false;
      _aplicarAta(ata);
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erro ao enviar áudio: $e')));
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  // ---------------- Ações da ata pronta ----------------

  Future<void> _salvar() async {
    final ata = _ata;
    if (ata == null) return;
    try {
      final atualizada = await _api.updateAta(
        AuthSession.instance.token!,
        ata.id,
        ata: _ataCtrl.text,
        resumoExecutivo: _resumoCtrl.text,
        decisoes: _decisoesCtrl.text,
        pendencias: _pendenciasCtrl.text,
        tarefas: _tarefasCtrl.text,
        proximosEventos: _proximosCtrl.text,
      );
      setState(() => _ata = atualizada);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Ata salva!')));
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erro ao salvar: $e')));
    }
  }

  Future<void> _aprovar() async {
    final ata = _ata;
    if (ata == null) return;
    // Salva as edições antes de aprovar.
    await _salvar();
    try {
      final aprovada = await _api.approveAta(AuthSession.instance.token!, ata.id);
      setState(() => _ata = aprovada);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Ata aprovada!')));
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erro ao aprovar: $e')));
    }
  }

  /// Confere se a frequência de todos os membros já foi registrada (exigido
  /// pelo backend para exportar a ata). Se faltar alguém, mostra um aviso
  /// com atalho para a tela de Frequência e devolve `false`.
  Future<bool> _frequenciaCompleta() async {
    List<PresencaEntry> frequencia;
    try {
      frequencia = await _api.getAttendance(AuthSession.instance.token!, _evento.id);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erro ao verificar frequência: $e')));
      return false;
    }
    final semRegistro = frequencia.where((p) => p.status == null).map((p) => p.usuario.nome).toList();
    if (semRegistro.isEmpty) return true;

    if (!mounted) return false;
    final abrirFrequencia = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Frequência incompleta'),
        content: Text(
          'Antes de exportar a ata, registre a frequência (presença, falta ou falta justificada) de todos os membros. '
          'Faltando: ${semRegistro.join(', ')}.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Fechar')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Abrir frequência')),
        ],
      ),
    );
    if (abrirFrequencia == true && mounted) {
      await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => AttendanceScreen(evento: _evento)),
      );
    }
    return false;
  }

  Future<void> _baixarPdf() async {
    final ata = _ata;
    if (ata == null) return;
    if (!await _frequenciaCompleta()) return;

    final url = _api.ataPdfDownloadUrl(AuthSession.instance.token!, ata.id);
    final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Não foi possível baixar o PDF')));
    }
  }

  Future<void> _compartilharPdf() async {
    final ata = _ata;
    if (ata == null) return;
    if (!await _frequenciaCompleta()) return;

    final url = _api.ataPdfUrl(AuthSession.instance.token!, ata.id);
    await Clipboard.setData(ClipboardData(text: url));
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Link do PDF copiado! Cole para compartilhar.')));
    }
  }

  Future<void> _reprocessar() async {
    final ata = _ata;
    if (ata == null) return;
    try {
      final r = await _api.reprocessAta(AuthSession.instance.token!, ata.id);
      _controllersPreenchidos = false;
      _aplicarAta(r);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erro: $e')));
    }
  }

  void _regravar() {
    setState(() {
      _ata = null;
      _controllersPreenchidos = false;
    });
  }

  // ---------------- Status da reunião ----------------

  Future<void> _alterarStatusReuniao(String novoStatus, {required String titulo, required String mensagem}) async {
    final prosseguir = await _confirmar(titulo, mensagem, confirmarLabel: 'Confirmar');
    if (!prosseguir) return;
    setState(() => _alterandoStatusReuniao = true);
    try {
      final atualizado = await _api.updateStatusReuniao(AuthSession.instance.token!, _evento.id, novoStatus);
      setState(() => _evento = atualizado);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Reunião marcada como $novoStatus.')));
      }
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erro: $e')));
    } finally {
      if (mounted) setState(() => _alterandoStatusReuniao = false);
    }
  }

  Future<void> _finalizarReuniao() => _alterarStatusReuniao(
        'finalizada',
        titulo: 'Finalizar reunião?',
        mensagem: 'Depois de finalizada, o status da reunião não pode mais ser alterado. Deseja continuar?',
      );

  Future<void> _cancelarReuniao() => _alterarStatusReuniao(
        'cancelada',
        titulo: 'Cancelar reunião?',
        mensagem: 'A reunião será marcada como cancelada e não será mais possível gravar a ata. Deseja continuar?',
      );

  // ---------------- UI ----------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Assistente de Ata')),
      body: ContentWidth(
        child: _carregando
            ? const Center(child: CircularProgressIndicator())
            : _erroCarregar != null
                ? _buildErroCarregar()
                : SingleChildScrollView(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: _buildConteudo(),
                  ),
      ),
    );
  }

  Widget _buildErroCarregar() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.error_outline, size: 48, color: Theme.of(context).colorScheme.error),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(_erroCarregar!, textAlign: TextAlign.center),
          ),
          const SizedBox(height: 16),
          FilledButton(onPressed: _carregar, child: const Text('Tentar novamente')),
        ],
      ),
    );
  }

  Widget _buildConteudo() {
    final ata = _ata;
    if (ata == null) return _buildGravador();
    if (ata.isProcessando) return _buildProcessando();
    if (ata.isErro) return _buildErroProcessamento(ata);
    return _buildConcluido(ata);
  }

  Color _corStatusReuniao(BuildContext context) {
    switch (_evento.statusReuniao) {
      case 'cancelada':
        return context.statusColors.danger;
      case 'finalizada':
        return context.statusColors.success;
      default:
        return Theme.of(context).colorScheme.primary;
    }
  }

  Widget _buildCabecalhoEvento() {
    final f = DateFormat('dd/MM/yyyy');
    final ata = _ata;
    final iniciadoPorOutro = ata?.iniciadoPor != null && ata!.iniciadoPor!.id != _evento.organizadorId;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(_evento.titulo,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
            ),
            Chip(
              label: Text(_evento.statusReuniao.toUpperCase(), style: const TextStyle(fontSize: 11)),
              backgroundColor: _corStatusReuniao(context).withValues(alpha: 0.15),
              labelStyle: TextStyle(color: _corStatusReuniao(context)),
              visualDensity: VisualDensity.compact,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ],
        ),
        Text('${f.format(_evento.data)} • ${_evento.local}',
            style: Theme.of(context).textTheme.bodySmall),
        if (iniciadoPorOutro)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'Gravação iniciada por: ${ata.iniciadoPor!.nome}',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(fontStyle: FontStyle.italic),
            ),
          ),
        if (!_evento.reuniaoFinalizada)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: Wrap(
              spacing: AppSpacing.sm,
              children: [
                if (!_evento.reuniaoCancelada)
                  OutlinedButton.icon(
                    onPressed: _alterandoStatusReuniao ? null : _cancelarReuniao,
                    icon: const Icon(Icons.event_busy, size: 18),
                    label: const Text('Cancelar reunião'),
                  ),
                OutlinedButton.icon(
                  onPressed: _alterandoStatusReuniao ? null : _finalizarReuniao,
                  icon: const Icon(Icons.event_available, size: 18),
                  label: const Text('Finalizar reunião'),
                ),
              ],
            ),
          ),
        const Divider(height: AppSpacing.lg),
      ],
    );
  }

  Widget _buildGravador() {
    String dois(int n) => n.toString().padLeft(2, '0');
    final tempo = '${dois(_tempoGravado.inMinutes)}:${dois(_tempoGravado.inSeconds % 60)}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildCabecalhoEvento(),
        const SizedBox(height: AppSpacing.lg),
        Icon(
          _gravando ? Icons.mic : Icons.mic_none,
          size: 72,
          color: _gravando ? context.statusColors.danger : Theme.of(context).colorScheme.primary,
        ),
        const SizedBox(height: AppSpacing.sm),
        Center(
          child: Text(
            _enviando
                ? 'Enviando áudio...'
                : _gravando
                    ? 'Gravando  $tempo'
                    : 'Grave o áudio da reunião. Ao finalizar, a IA gera a ata automaticamente.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        if (_enviando)
          const Center(child: CircularProgressIndicator())
        else if (_gravando)
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: context.statusColors.danger),
            onPressed: _pararGravacaoEEnviar,
            icon: const Icon(Icons.stop),
            label: const Text('Parar e gerar ata'),
          )
        else
          FilledButton.icon(
            onPressed: _iniciarGravacao,
            icon: const Icon(Icons.fiber_manual_record),
            label: const Text('Iniciar gravação'),
          ),
      ],
    );
  }

  Widget _buildProcessando() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildCabecalhoEvento(),
        const SizedBox(height: AppSpacing.xl),
        const Center(child: CircularProgressIndicator()),
        const SizedBox(height: AppSpacing.md),
        Center(
          child: Text(
            'Transcrevendo o áudio e gerando a ata com IA...\nIsso pode levar alguns minutos.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
      ],
    );
  }

  Widget _buildErroProcessamento(AtaReuniao ata) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildCabecalhoEvento(),
        const SizedBox(height: AppSpacing.lg),
        Icon(Icons.error_outline, size: 48, color: Theme.of(context).colorScheme.error),
        const SizedBox(height: AppSpacing.sm),
        Center(
          child: Text(
            'Não foi possível gerar a ata:\n${ata.erroMsg ?? 'erro desconhecido'}',
            textAlign: TextAlign.center,
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        FilledButton.icon(
          onPressed: _evento.reuniaoFinalizada ? null : _reprocessar,
          icon: const Icon(Icons.refresh),
          label: const Text('Tentar processar de novo'),
        ),
        const SizedBox(height: AppSpacing.sm),
        OutlinedButton.icon(
          onPressed: _evento.reuniaoFinalizada ? null : _regravar,
          icon: const Icon(Icons.mic),
          label: const Text('Gravar novamente'),
        ),
      ],
    );
  }

  Widget _campo(String label, TextEditingController ctrl, {int minLines = 2, int maxLines = 10}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: TextField(
        controller: ctrl,
        minLines: minLines,
        maxLines: maxLines,
        readOnly: _evento.reuniaoFinalizada,
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
          alignLabelWithHint: true,
        ),
      ),
    );
  }

  Widget _buildConcluido(AtaReuniao ata) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildCabecalhoEvento(),
        if (ata.aprovada)
          Container(
            margin: const EdgeInsets.only(bottom: AppSpacing.md),
            padding: const EdgeInsets.all(AppSpacing.sm + 2),
            decoration: BoxDecoration(
              color: context.statusColors.success.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                Icon(Icons.verified, color: context.statusColors.success, size: 20),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'Ata aprovada${ata.aprovadaPor != null ? ' por ${ata.aprovadaPor!.nome}' : ''}',
                    style: TextStyle(color: context.statusColors.success),
                  ),
                ),
              ],
            ),
          ),
        _campo('Resumo executivo', _resumoCtrl, minLines: 3),
        _campo('Ata da reunião', _ataCtrl, minLines: 5, maxLines: 20),
        _campo('Decisões tomadas', _decisoesCtrl),
        _campo('Pendências', _pendenciasCtrl),
        _campo('Tarefas e responsáveis', _tarefasCtrl),
        _campo('Próximos eventos', _proximosCtrl),
        if (ata.transcricao != null && ata.transcricao!.isNotEmpty)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('Ver transcrição completa'),
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.md),
                child: Text(ata.transcricao!, style: Theme.of(context).textTheme.bodySmall),
              ),
            ],
          ),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            FilledButton.icon(
              onPressed: _evento.reuniaoFinalizada ? null : _salvar,
              icon: const Icon(Icons.save),
              label: const Text('Salvar'),
            ),
            if (!ata.aprovada)
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: context.statusColors.success),
                onPressed: _evento.reuniaoFinalizada ? null : _aprovar,
                icon: const Icon(Icons.check),
                label: const Text('Aprovar'),
              ),
            PopupMenuButton<String>(
              tooltip: 'Exportar PDF',
              onSelected: (acao) {
                if (acao == 'baixar') _baixarPdf();
                if (acao == 'compartilhar') _compartilharPdf();
              },
              itemBuilder: (context) => const [
                PopupMenuItem(
                  value: 'baixar',
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.download_outlined),
                    title: Text('Baixar PDF'),
                  ),
                ),
                PopupMenuItem(
                  value: 'compartilhar',
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.share_outlined),
                    title: Text('Compartilhar'),
                  ),
                ),
              ],
              child: IgnorePointer(
                child: OutlinedButton.icon(
                  onPressed: () {},
                  icon: const Icon(Icons.picture_as_pdf_outlined),
                  label: const Text('Exportar PDF'),
                ),
              ),
            ),
            OutlinedButton.icon(
              onPressed: _evento.reuniaoFinalizada ? null : _regravar,
              icon: const Icon(Icons.mic),
              label: const Text('Regravar'),
            ),
          ],
        ),
      ],
    );
  }
}
