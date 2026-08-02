import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/models/models.dart';
import '../../core/widgets/cep_field.dart';
import 'login_screen.dart';

/// Tela pública (sem login) aberta a partir de um link de convite
/// (`?convite=TOKEN`). Confirma o convite, mostra o formulário de
/// cadastro e, ao enviar, informa que o cadastro aguarda aprovação de um
/// administrador — não faz login automático, já que a conta nasce com
/// status "Pendente".
class InviteRegisterScreen extends StatefulWidget {
  final String inviteToken;

  const InviteRegisterScreen({super.key, required this.inviteToken});

  @override
  State<InviteRegisterScreen> createState() => _InviteRegisterScreenState();
}

class _InviteData {
  final ConviteInfo info;
  final List<LojaOption> lojas;

  _InviteData(this.info, this.lojas);
}

class _InviteRegisterScreenState extends State<InviteRegisterScreen> {
  final ApiClient _api = ApiClient();
  late Future<_InviteData> _inviteFuture;

  @override
  void initState() {
    super.initState();
    _inviteFuture = _load();
  }

  Future<_InviteData> _load() async {
    final results = await Future.wait([
      _api.getInviteInfo(widget.inviteToken),
      _api.getPublicLojas(),
    ]);
    return _InviteData(results[0] as ConviteInfo, results[1] as List<LojaOption>);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24.0),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: FutureBuilder<_InviteData>(
              future: _inviteFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return _InviteError(
                    message: snapshot.error is ApiException
                        ? (snapshot.error as ApiException).message
                        : 'Não foi possível validar este convite.',
                  );
                }
                final data = snapshot.data!;
                return _InviteForm(
                  inviteToken: widget.inviteToken,
                  lojas: data.lojas,
                  lojaIdSugerido: data.info.lojaId,
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _InviteError extends StatelessWidget {
  final String message;

  const _InviteError({required this.message});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.link_off, size: 64, color: Theme.of(context).colorScheme.error),
        const SizedBox(height: 16),
        Text(
          message,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 24),
        FilledButton(
          onPressed: () => Navigator.of(context).pushReplacement(
            MaterialPageRoute(builder: (_) => const LoginScreen()),
          ),
          child: const Text('Ir para o login'),
        ),
      ],
    );
  }
}

class _InviteForm extends StatefulWidget {
  final String inviteToken;
  final List<LojaOption> lojas;
  final String lojaIdSugerido;

  const _InviteForm({
    required this.inviteToken,
    required this.lojas,
    required this.lojaIdSugerido,
  });

  @override
  State<_InviteForm> createState() => _InviteFormState();
}

class _InviteFormState extends State<_InviteForm> {
  final _formKey = GlobalKey<FormState>();
  final _api = ApiClient();

  final _nomeController = TextEditingController();
  final _emailController = TextEditingController();
  final _nicknameController = TextEditingController();
  final _senhaController = TextEditingController();
  final _cepController = TextEditingController();
  final _cidadeController = TextEditingController();
  final _estadoController = TextEditingController();

  late String? _lojaId = widget.lojas.any((c) => c.id == widget.lojaIdSugerido)
      ? widget.lojaIdSugerido
      : (widget.lojas.isNotEmpty ? widget.lojas.first.id : null);

  bool _enviando = false;
  bool _enviado = false;
  String? _erro;

  Future<void> _enviar() async {
    if (!_formKey.currentState!.validate()) return;
    if (_lojaId == null) {
      setState(() => _erro = 'Selecione uma loja');
      return;
    }

    setState(() {
      _enviando = true;
      _erro = null;
    });

    try {
      await _api.registerViaInvite(
        widget.inviteToken,
        nome: _nomeController.text.trim(),
        email: _emailController.text.trim(),
        nickname: _nicknameController.text.trim().isEmpty ? null : _nicknameController.text.trim(),
        senha: _senhaController.text,
        cep: _cepController.text.trim().isEmpty ? null : _cepController.text.trim(),
        cidade: _cidadeController.text.trim().isEmpty ? null : _cidadeController.text.trim(),
        estado: _estadoController.text.trim().isEmpty ? null : _estadoController.text.trim(),
        lojaId: _lojaId,
      );
      setState(() => _enviado = true);
    } on ApiException catch (e) {
      setState(() => _erro = e.message);
    } catch (e) {
      setState(() => _erro = 'Não foi possível concluir o cadastro: $e');
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_enviado) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.check_circle_outline, size: 64, color: Theme.of(context).colorScheme.primary),
          const SizedBox(height: 16),
          Text(
            'Cadastro enviado!',
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          const Text(
            'Um administrador da loja vai analisar seu cadastro. Você poderá entrar assim que ele for aprovado.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: () => Navigator.of(context).pushReplacement(
              MaterialPageRoute(builder: (_) => const LoginScreen()),
            ),
            child: const Text('Ir para o login'),
          ),
        ],
      );
    }

    return Form(
      key: _formKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Icon(Icons.shield, size: 72, color: Theme.of(context).colorScheme.primary),
          const SizedBox(height: 16),
          Text(
            'Cadastro',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          const Text(
            'Preencha seus dados. Seu cadastro ficará pendente até um administrador aprovar.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          DropdownButtonFormField<String>(
            initialValue: _lojaId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Loja', border: OutlineInputBorder()),
            items: widget.lojas
                .map((c) => DropdownMenuItem(
                    value: c.id, child: Text('${c.nome} nº ${c.numero}', overflow: TextOverflow.ellipsis)))
                .toList(),
            onChanged: (v) => setState(() => _lojaId = v),
            validator: (v) => v == null ? 'Selecione a loja' : null,
          ),
          const SizedBox(height: 12),
          if (_erro != null) ...[
            Container(
              padding: const EdgeInsets.all(12.0),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.errorContainer,
                borderRadius: BorderRadius.circular(8.0),
              ),
              child: Text(
                _erro!,
                style: TextStyle(color: Theme.of(context).colorScheme.onErrorContainer),
              ),
            ),
            const SizedBox(height: 16),
          ],
          TextFormField(
            controller: _nomeController,
            decoration: const InputDecoration(labelText: 'Nome', border: OutlineInputBorder()),
            validator: (v) => (v == null || v.isEmpty) ? 'Informe o nome' : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _emailController,
            decoration: const InputDecoration(labelText: 'E-mail', border: OutlineInputBorder()),
            keyboardType: TextInputType.emailAddress,
            validator: (v) => (v == null || v.isEmpty) ? 'Informe o e-mail' : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _nicknameController,
            decoration: const InputDecoration(
              labelText: 'Apelido (opcional, para login)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _senhaController,
            decoration: const InputDecoration(labelText: 'Senha', border: OutlineInputBorder()),
            obscureText: true,
            validator: (v) => (v == null || v.length < 6) ? 'Mínimo de 6 caracteres' : null,
          ),
          const SizedBox(height: 12),
          CepField(
            controller: _cepController,
            onEncontrado: (cidade, estado) {
              _cidadeController.text = cidade;
              _estadoController.text = estado;
            },
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: _cidadeController,
                  decoration: const InputDecoration(labelText: 'Cidade', border: OutlineInputBorder()),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextFormField(
                  controller: _estadoController,
                  decoration: const InputDecoration(labelText: 'UF', border: OutlineInputBorder()),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _enviando ? null : _enviar,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16.0),
              child: _enviando
                  ? const SizedBox(
                      height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Cadastrar'),
            ),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _nomeController.dispose();
    _emailController.dispose();
    _nicknameController.dispose();
    _senhaController.dispose();
    _cepController.dispose();
    _cidadeController.dispose();
    _estadoController.dispose();
    super.dispose();
  }
}
