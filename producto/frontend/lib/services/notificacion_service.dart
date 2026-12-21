// ============================================================================
// services/notificacion_service.dart — Llamadas al backend para el sistema
// de notificaciones. Cada función corresponde 1 a 1 con una ruta de
// routes/notificaciones.js.
// ============================================================================

import '../models/notificacion.dart';
import 'api_client.dart';

class NotificacionService {
  /// Trae las últimas notificaciones del usuario, más recientes primero
  /// (el backend ya las limita a 50 y las ordena).
  static Future<List<Notificacion>> listar() async {
    final data = await ApiClient.get('/notificaciones');
    return (data as List)
        .map((e) => Notificacion.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// Solo el número de notificaciones sin leer — para el numerito rojo
  /// de la campana, sin tener que traer la lista completa.
  static Future<int> contadorNoLeidas() async {
    final data = await ApiClient.get('/notificaciones/no-leidas/contador');
    return data['total'] as int;
  }

  static Future<void> marcarLeida(String id) async {
    await ApiClient.patch('/notificaciones/$id/leida', {});
  }

  static Future<void> marcarTodasLeidas() async {
    await ApiClient.patch('/notificaciones/leidas/todas', {});
  }
}