import 'package:flutter/animation.dart';

/// Paleta de la app. Mantiene los verdes y cremas originales y añade los
/// colores de las banderitas para los detalles festivos.
abstract final class AppColors {
  static const green = Color(0xFF087F4E);
  static const greenBright = Color(0xFF078B45);
  static const greenLight = Color(0xFF14A866);
  static const greenDeep = Color(0xFF05603A);
  static const mint = Color(0xFFD8F6D8);
  static const ink = Color(0xFF10251D);
  static const inkSoft = Color(0xFF44534B);
  /// Subtítulos y textos secundarios del panel de superadministración:
  /// más oscuro que [inkSoft] para que se lean bien en letra pequeña.
  static const inkSubtitle = Color(0xFF26342C);
  static const cream = Color(0xFFFFFCF4);
  static const sand = Color(0xFFF9F5E9);
  static const paper = Color(0xFFFFF5DF);

  /// Relleno y borde de los campos de formulario.
  static const field = Color(0xFFF3F7F0);
  static const fieldBorder = Color(0xFFDCE6D5);
  static const danger = Color(0xFFB3261E);

  static const flagYellow = Color(0xFFF2C94C);
  static const flagOrange = Color(0xFFE99232);
  static const flagRed = Color(0xFFD95B3D);
  static const flagGreen = Color(0xFF3FA66B);
  static const twine = Color(0xFF9B7740);

  static const festiveFlags = [flagYellow, flagOrange, flagRed, flagGreen];

  /// "Noche de feria": fondo verde muy oscuro del interior de la app.
  static const nightTop = Color(0xFF0B241B);
  static const nightMid = Color(0xFF103427);
  static const nightBottom = Color(0xFF091D15);

  /// Texto que va directamente sobre el fondo de noche.
  static const onNight = Color(0xFFF6F1E4);
  static const onNightSoft = Color(0xFFB7C7BD);

  /// Acento cálido para destacar (cuenta atrás, saldo pendiente…).
  static const terracotta = Color(0xFFD9603B);
  static const mustard = Color(0xFFE9A23B);

  /// Colores de categoría de los gráficos, validados para daltonismo
  /// (orden fijo; lo que pase de cinco se agrupa en "Otros").
  static const chart = [
    Color(0xFF1E8E5A),
    Color(0xFFE9A23B),
    Color(0xFF2A7FB8),
    Color(0xFFD9603B),
    Color(0xFF8E5BA8),
  ];
  static const chartOther = Color(0xFF9AA59F);
}

/// Duraciones y curvas compartidas para que todas las animaciones
/// tengan el mismo "ritmo".
abstract final class AppMotion {
  static const fast = Duration(milliseconds: 180);
  static const medium = Duration(milliseconds: 320);
  static const slow = Duration(milliseconds: 600);
  static const emphasized = Curves.easeOutCubic;
}
