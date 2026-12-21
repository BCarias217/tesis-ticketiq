import '../models/usuario.dart';
import 'api_client.dart';

class UserService {
  static Future<List<Usuario>> listar() async {
    final data = await ApiClient.get('/usuarios');
    return (data as List).map((json) => Usuario.fromJson(json as Map<String, dynamic>)).toList();
  }

  static Future<Usuario> crear({
    required String nombre,
    required String email,
    required String password,
    required UserRole rol,
  }) async {
    final data = await ApiClient.post('/usuarios', {
      'nombre': nombre,
      'email': email,
      'password': password,
      'rol': userRoleToString(rol),
    });
    return Usuario.fromJson(data as Map<String, dynamic>);
  }

  static Future<void> cambiarEstado(String id, bool activo) async {
    await ApiClient.patch('/usuarios/$id/estado', {'activo': activo});
  }

  static Future<void> cambiarPassword(String id, String password) async {
    await ApiClient.patch('/usuarios/$id/password', {'password': password});
  }

  static Future<Usuario> editar({
    required String id,
    required String nombre,
    required String email,
    required UserRole rol,
  }) async {
    final data = await ApiClient.patch('/usuarios/$id', {
      'nombre': nombre,
      'email': email,
      'rol': userRoleToString(rol),
    });
    return Usuario.fromJson(data as Map<String, dynamic>);
  }

  static Future<void> eliminar(String id) async {
    await ApiClient.delete('/usuarios/$id');
  }
}
