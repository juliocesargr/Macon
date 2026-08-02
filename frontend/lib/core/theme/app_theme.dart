import 'package:flutter/material.dart';

/// Cores semânticas usadas para indicar status (pago/pendente, receita/
/// despesa, aprovado/rejeitado etc.) em qualquer parte do app, mantendo
/// consistência entre os temas claro e escuro.
class AppStatusColors extends ThemeExtension<AppStatusColors> {
  final Color success;
  final Color warning;
  final Color danger;
  final Color info;

  const AppStatusColors({
    required this.success,
    required this.warning,
    required this.danger,
    required this.info,
  });

  static const light = AppStatusColors(
    success: Color(0xFF2E7D42),
    warning: Color(0xFFB08A1E),
    danger: Color(0xFFC0362C),
    info: Color(0xFF0E8C8A),
  );

  static const dark = AppStatusColors(
    success: Color(0xFF6FCF97),
    warning: Color(0xFFE0C24C),
    danger: Color(0xFFE5786F),
    info: Color(0xFF4FD4CF),
  );

  @override
  AppStatusColors copyWith({Color? success, Color? warning, Color? danger, Color? info}) {
    return AppStatusColors(
      success: success ?? this.success,
      warning: warning ?? this.warning,
      danger: danger ?? this.danger,
      info: info ?? this.info,
    );
  }

  @override
  AppStatusColors lerp(ThemeExtension<AppStatusColors>? other, double t) {
    if (other is! AppStatusColors) return this;
    return AppStatusColors(
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      info: Color.lerp(info, other.info, t)!,
    );
  }
}

class AppTheme {
  /// Paleta extraída do vetor da marca da Loja Simbólica "Estrella
  /// Rioverdense" nº 1.139 — os valores abaixo são as cores literais do
  /// arquivo, não aproximações.
  ///
  /// Azul do anel, dos raios e do fundo da letra G. É a cor dominante da
  /// marca, então vira a semente do ColorScheme.
  static const Color brandAzul = Color(0xFF41476E);

  /// Ouro do esquadro, do compasso e da letra G. No original é um degradê;
  /// este é o tom cheio, usado como cor de destaque.
  static const Color brandOuro = Color(0xFF776116);

  /// Realce claro do degradê dourado, para superfícies e estados sobre o
  /// azul escuro, onde o ouro cheio não teria contraste suficiente.
  static const Color brandOuroClaro = Color(0xFFC2A94E);

  static const Color _seed = brandAzul;

  static const _shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(14)),
  );

  static ThemeData get lightTheme => _buildTheme(Brightness.light);

  static ThemeData get darkTheme => _buildTheme(Brightness.dark);

  static ThemeData _buildTheme(Brightness brightness) {
    final isLight = brightness == Brightness.light;
    final colorScheme = ColorScheme.fromSeed(
      seedColor: _seed,
      brightness: brightness,
      // O ouro entra como cor secundária/terciária para o par azul+ouro da
      // marca aparecer no app (chips, destaques, indicadores), em vez de um
      // harmônico gerado automaticamente a partir só do azul.
      secondary: isLight ? brandOuro : brandOuroClaro,
      tertiary: isLight ? brandOuro : brandOuroClaro,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      // Neutros levemente puxados para o azul da marca, para o fundo não
      // brigar com a logo.
      scaffoldBackgroundColor:
          isLight ? const Color(0xFFF6F7FB) : const Color(0xFF12141C),
      appBarTheme: AppBarTheme(
        centerTitle: true,
        backgroundColor: colorScheme.surface,
        foregroundColor: colorScheme.onSurface,
        surfaceTintColor: colorScheme.surfaceTint,
        elevation: 0,
        scrolledUnderElevation: 2,
      ),
      cardTheme: CardThemeData(
        elevation: 1,
        shape: _shape,
        clipBehavior: Clip.antiAlias,
        margin: EdgeInsets.zero,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colorScheme.surfaceContainerHighest.withValues(alpha: isLight ? 0.4 : 0.3),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colorScheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colorScheme.primary, width: 2),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        side: BorderSide.none,
        backgroundColor: colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: colorScheme.surface,
        indicatorColor: colorScheme.primaryContainer,
        surfaceTintColor: colorScheme.surfaceTint,
        elevation: 2,
        height: 64,
      ),
      dialogTheme: DialogThemeData(shape: _shape),
      bottomSheetTheme: const BottomSheetThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      extensions: [isLight ? AppStatusColors.light : AppStatusColors.dark],
    );
  }
}

/// Acesso rápido às cores semânticas do tema atual, ex.:
/// `context.statusColors.success`.
extension AppStatusColorsX on BuildContext {
  AppStatusColors get statusColors =>
      Theme.of(this).extension<AppStatusColors>() ?? AppStatusColors.light;
}
