import 'package:flutter/material.dart';
import 'theme_controller.dart';

/// Paleta oficial extraída directamente de assets/images/logo.png,
/// para que toda la app use los mismos colores del logo de TicketIQ.
///
/// Hay dos tipos de colores aquí:
///  * "static const": colores FIJOS de marca, iguales en modo claro y
///    nocturno (el naranja, el gris del menú de pestañas, etc.).
///  * "static Color get": colores que CAMBIAN según el modo. Un "getter"
///    es como una variable que se calcula cada vez que se lee; por eso
///    devuelve un color u otro dependiendo de ThemeController.esOscuro.
///    Ojo: como cambian, NO pueden usarse dentro de algo marcado "const".
class BrandColors {
  BrandColors._();

  // ---------- Colores fijos de marca ----------

  /// Naranja del logo (flecha / punto).
  static const Color orange = Color(0xFFFE962C);

  /// Gris azulado oscuro del logo (texto "Ticket" / "IQ").
  /// Se usa como FONDO (barra de pestañas, burbujas propias, etc.).
  static const Color slateDark = Color(0xFF515E66);

  /// Gris azulado claro del logo (silueta del ticket).
  static const Color slateLight = Color(0xFFA7AFB2);

  // ---------- Colores que cambian con el modo nocturno ----------

  static bool get _oscuro => ThemeController.esOscuro;

  /// Fondo general de las pantallas.
  static Color get background => _oscuro ? const Color(0xFF121416) : const Color(0xFFE5E7E9);

  /// Fondo de tarjetas, encabezado, filas y diálogos (antes Colors.white).
  static Color get surface => _oscuro ? const Color(0xFF1E2226) : Colors.white;

  /// Fondo de campos de texto y cajas suaves.
  static Color get field => _oscuro ? const Color(0xFF2A2F34) : const Color(0xFFF5F6F6);

  /// Líneas divisorias suaves.
  static Color get divider => _oscuro ? const Color(0xFF2E3338) : const Color(0xFFF0F0F0);

  /// Color principal de textos e íconos (antes BrandColors.slateDark
  /// cuando se usaba como color de letra).
  static Color get text => _oscuro ? const Color(0xFFE3E6E8) : const Color(0xFF515E66);

  /// Texto oscuro "fuerte" de login, registro y chat (antes 0xFF2C3539).
  static Color get textStrong => _oscuro ? const Color(0xFFF1F3F4) : const Color(0xFF2C3539);
}
