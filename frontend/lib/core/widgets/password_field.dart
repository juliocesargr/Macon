import 'package:flutter/material.dart';

import '../theme/spacing.dart';

/// Tamanho mínimo da senha. Espelha `SENHA_TAMANHO_MINIMO` no backend, que é
/// quem de fato recusa uma senha fraca.
const int senhaTamanhoMinimo = 8;

/// Um critério da política de senha e se o texto atual o cumpre.
class RequisitoSenha {
  final String rotulo;
  final bool Function(String) atendido;

  const RequisitoSenha(this.rotulo, this.atendido);
}

/// A política, na mesma ordem em que o backend a enuncia.
///
/// "Especial" é qualquer caractere que não seja letra nem número; espaço não
/// conta, senão "Senha 1" passaria sem nenhum símbolo de verdade — a mesma
/// definição usada em `validar_senha_forte` no servidor.
final List<RequisitoSenha> requisitosSenha = [
  RequisitoSenha('Mínimo de $senhaTamanhoMinimo caracteres',
      (s) => s.length >= senhaTamanhoMinimo),
  RequisitoSenha('1 letra maiúscula', (s) => RegExp(r'[A-ZÀ-ÖØ-Þ]').hasMatch(s)),
  RequisitoSenha('1 letra minúscula', (s) => RegExp(r'[a-zß-öø-ÿ]').hasMatch(s)),
  RequisitoSenha('1 número', (s) => RegExp(r'[0-9]').hasMatch(s)),
  RequisitoSenha('1 caractere especial',
      (s) => RegExp(r'[^A-Za-zÀ-ÖØ-öø-ÿ0-9\s]').hasMatch(s)),
];

bool senhaAtendePolitica(String senha) =>
    requisitosSenha.every((r) => r.atendido(senha));

/// Mensagem de validação do formulário, ou `null` se a senha está boa.
String? validarSenha(String? senha, {bool obrigatoria = true}) {
  final s = senha ?? '';
  if (s.isEmpty) return obrigatoria ? 'Informe a senha' : null;
  final faltando = requisitosSenha.where((r) => !r.atendido(s)).map((r) => r.rotulo);
  if (faltando.isEmpty) return null;
  return 'Falta: ${faltando.join(', ').toLowerCase()}';
}

/// Campo de senha com botão de olho e a lista de critérios marcando-se
/// sozinha conforme o usuário digita.
///
/// A checagem ao vivo existe para o usuário não descobrir o que faltava só
/// depois de tentar salvar — o formulário valida de novo no envio, e o
/// backend pela terceira vez, que é onde a regra realmente vale.
class PasswordField extends StatefulWidget {
  final TextEditingController controller;
  final String label;
  final String? helperText;

  /// Quando falso, o campo vazio é aceito — usado em "nova senha (deixe em
  /// branco para manter)". Preenchido, a política vale igual.
  final bool obrigatoria;

  /// Mostra a lista de critérios abaixo do campo. Desligue em telas onde a
  /// senha é apenas digitada, não definida (ex.: login).
  final bool mostrarRequisitos;

  final TextInputAction? textInputAction;
  final void Function(String)? onFieldSubmitted;
  final Widget? prefixIcon;

  const PasswordField({
    super.key,
    required this.controller,
    this.label = 'Senha',
    this.helperText,
    this.obrigatoria = true,
    this.mostrarRequisitos = true,
    this.textInputAction,
    this.onFieldSubmitted,
    this.prefixIcon,
  });

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _visivel = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_aoDigitar);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_aoDigitar);
    super.dispose();
  }

  void _aoDigitar() {
    if (widget.mostrarRequisitos && mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final senha = widget.controller.text;
    // Só cobra os critérios depois que o usuário começou a digitar: uma
    // lista toda vermelha antes do primeiro caractere intimida sem informar.
    final mostrarLista = widget.mostrarRequisitos && senha.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextFormField(
          controller: widget.controller,
          obscureText: !_visivel,
          textInputAction: widget.textInputAction,
          onFieldSubmitted: widget.onFieldSubmitted,
          autofillHints: const [AutofillHints.password],
          decoration: InputDecoration(
            labelText: widget.label,
            helperText: widget.helperText,
            border: const OutlineInputBorder(),
            prefixIcon: widget.prefixIcon,
            suffixIcon: IconButton(
              icon: Icon(_visivel ? Icons.visibility_off_outlined : Icons.visibility_outlined),
              tooltip: _visivel ? 'Ocultar senha' : 'Mostrar senha',
              onPressed: () => setState(() => _visivel = !_visivel),
            ),
          ),
          validator: (v) => validarSenha(v, obrigatoria: widget.obrigatoria),
        ),
        if (mostrarLista)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm, left: AppSpacing.xs),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final requisito in requisitosSenha)
                  _ItemRequisito(
                    rotulo: requisito.rotulo,
                    atendido: requisito.atendido(senha),
                    theme: theme,
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _ItemRequisito extends StatelessWidget {
  final String rotulo;
  final bool atendido;
  final ThemeData theme;

  const _ItemRequisito({required this.rotulo, required this.atendido, required this.theme});

  @override
  Widget build(BuildContext context) {
    final cor = atendido ? theme.colorScheme.primary : theme.colorScheme.outline;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Row(
        children: [
          Icon(atendido ? Icons.check_circle : Icons.circle_outlined, size: 14, color: cor),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Text(rotulo, style: theme.textTheme.bodySmall?.copyWith(color: cor)),
          ),
        ],
      ),
    );
  }
}
