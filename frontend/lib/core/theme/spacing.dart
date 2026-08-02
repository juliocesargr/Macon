/// Escala de espaçamento única usada em todo o app, para evitar valores de
/// padding/margin soltos e inconsistentes entre telas.
class AppSpacing {
  AppSpacing._();

  static const double xs = 4;
  static const double sm = 8;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;

  /// Espaço padrão entre cards de uma mesma lista (ex.: eventos, usuários,
  /// lançamentos financeiros) — único valor usado em toda a listagem do
  /// app para manter o ritmo vertical consistente.
  static const double listGap = 12;

  /// Espaço reservado no fim de listas que têm um [FloatingActionButton]
  /// flutuando sobre o conteúdo, para o último item nunca ficar coberto.
  static const double fabClearance = 88;
}
