import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Controla si la app está en modo claro o modo nocturno.
///
/// Es una clase con miembros "static" para que CUALQUIER pantalla o widget
/// pueda leer o cambiar el modo con ThemeController.modo, sin tener que
/// pasarlo de pantalla en pantalla.
class ThemeController {
  ThemeController._();

  /// Llave con la que se guarda la preferencia en el navegador/dispositivo.
  static const _clave = 'ticketiq_modo_oscuro';

  /// ValueNotifier es una "caja" que guarda un valor y AVISA a quien la
  /// esté escuchando cada vez que ese valor cambia. main.dart la escucha
  /// para redibujar toda la app con el tema nuevo.
  static final ValueNotifier<ThemeMode> modo = ValueNotifier<ThemeMode>(ThemeMode.light);

  /// Atajo para preguntar "¿estamos en modo nocturno?".
  static bool get esOscuro => modo.value == ThemeMode.dark;

  /// Se llama UNA vez en main() antes de arrancar la app, para recuperar
  /// lo que el usuario eligió la última vez (shared_preferences guarda
  /// datos pequeños que sobreviven aunque se cierre la app).
  static Future<void> cargar() async {
    final prefs = await SharedPreferences.getInstance();
    final oscuro = prefs.getBool(_clave) ?? false;
    modo.value = oscuro ? ThemeMode.dark : ThemeMode.light;
  }

  /// Cambia de claro a oscuro (o al revés) y guarda la elección.
  static Future<void> alternar() async {
    modo.value = esOscuro ? ThemeMode.light : ThemeMode.dark;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_clave, esOscuro);
  }
}
