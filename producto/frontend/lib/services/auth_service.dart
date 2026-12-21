import '../models/usuario.dart';
import 'api_client.dart';
import 'session.dart';

class AuthService {
  static Future<Usuario> login(String email, String password) async {
    final data = await ApiClient.post('/auth/login', {
      'email': email,
      'password': password,
    }, auth: false);

    final usuario = Usuario.fromJson(data['usuario'] as Map<String, dynamic>);
    await AppSession.save(data['token'] as String, usuario);
    return usuario;
  }

  // register() y registrarEmpleado() YA NO devuelven un Usuario con sesión
  // iniciada: el backend ahora exige confirmar el correo antes de poder
  // entrar, así que la cuenta se crea pero queda "pendiente" — por eso
  // aquí solo se regresa el mensaje que el backend manda, para que la
  // pantalla le diga a la persona "revisa tu correo" en vez de llevarla
  // directo a la aplicación.
  static Future<String> register({
    required String empresa,
    required String nombre,
    required String email,
    required String password,
  }) async {
    final data = await ApiClient.post('/auth/register', {
      'empresa': empresa,
      'nombre': nombre,
      'email': email,
      'password': password,
    }, auth: false);

    return data['mensaje'] as String? ??
        'Cuenta creada. Revisa tu correo para confirmarla antes de iniciar sesión.';
  }

  static Future<String> registrarEmpleado({
    required String codigo,
    required String nombre,
    required String email,
    required String password,
  }) async {
    final data = await ApiClient.post('/auth/registro-empleado', {
      'codigo': codigo,
      'nombre': nombre,
      'email': email,
      'password': password,
    }, auth: false);

    return data['mensaje'] as String? ??
        'Cuenta creada. Revisa tu correo para confirmarla antes de iniciar sesión.';
  }

  /// Pide que se vuelva a mandar el correo de verificación (por ejemplo si
  /// el primero se fue a spam o el enlace ya caducó).
  /// "¿Olvidaste tu contraseña?": pide al backend que mande al correo un
  /// enlace para cambiarla. El backend responde el mismo mensaje exista o
  /// no la cuenta (para no revelar qué correos están registrados).
  static Future<String> solicitarRecuperacion(String email) async {
    final data = await ApiClient.post('/auth/olvide-password', {
      'email': email,
    }, auth: false);

    return data['mensaje'] as String? ?? 'Si el correo está registrado, te enviamos un enlace.';
  }

  static Future<String> reenviarVerificacion(String email) async {
    final data = await ApiClient.post('/auth/reenviar-verificacion', {
      'email': email,
    }, auth: false);

    return data['mensaje'] as String? ?? 'Si la cuenta existe, se envió un nuevo correo.';
  }

  /// Intenta restaurar la sesión a partir de un token guardado en el dispositivo.
  /// Devuelve el usuario si el token sigue siendo válido, o null si no hay sesión que restaurar.
  static Future<Usuario?> restaurarSesion() async {
    final token = await AppSession.tokenGuardado();
    if (token == null) return null;

    AppSession.token = token;
    try {
      final data = await ApiClient.get('/auth/me');
      final usuario = Usuario.fromJson(data['usuario'] as Map<String, dynamic>);
      await AppSession.save(token, usuario);
      return usuario;
    } catch (_) {
      await AppSession.clear();
      return null;
    }
  }

  static Future<void> logout() async {
    await AppSession.clear();
  }
}
