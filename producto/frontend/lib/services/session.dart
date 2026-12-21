import 'package:shared_preferences/shared_preferences.dart';
import '../models/usuario.dart';

class AppSession {
  static const _claveToken = 'ticketiq_token';

  static String? token;
  static Usuario? usuario;

  static Future<void> save(String token, Usuario usuario) async {
    AppSession.token = token;
    AppSession.usuario = usuario;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_claveToken, token);
  }

  static Future<void> clear() async {
    token = null;
    usuario = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_claveToken);
  }

  /// Recupera el token guardado en el dispositivo, si existe (sin validarlo todavía).
  static Future<String?> tokenGuardado() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_claveToken);
  }

  static bool get isLoggedIn => token != null && usuario != null;
}
