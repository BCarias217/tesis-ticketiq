// ============================================================================
// services/actividad_service.dart — Llamadas al backend para las
// actividades propias del calendario (routes/actividades.js).
// ============================================================================

import '../models/actividad.dart';
import 'api_client.dart';

class ActividadService {
  static Future<List<Actividad>> listar() async {
    final data = await ApiClient.get('/actividades');
    return (data as List).map((e) => Actividad.fromJson(e as Map<String, dynamic>)).toList();
  }

  static Future<Actividad> crear({
    required String titulo,
    String? descripcion,
    required DateTime fechaInicio,
    DateTime? fechaFin,
  }) async {
    final data = await ApiClient.post('/actividades', {
      'titulo': titulo,
      if (descripcion != null && descripcion.trim().isNotEmpty) 'descripcion': descripcion.trim(),
      'fecha_inicio': fechaInicio.toUtc().toIso8601String(),
      if (fechaFin != null) 'fecha_fin': fechaFin.toUtc().toIso8601String(),
    });
    return Actividad.fromJson(data as Map<String, dynamic>);
  }

  static Future<Actividad> actualizar({
    required String id,
    required String titulo,
    String? descripcion,
    required DateTime fechaInicio,
    DateTime? fechaFin,
  }) async {
    final data = await ApiClient.patch('/actividades/$id', {
      'titulo': titulo,
      'descripcion': (descripcion != null && descripcion.trim().isNotEmpty) ? descripcion.trim() : null,
      'fecha_inicio': fechaInicio.toUtc().toIso8601String(),
      'fecha_fin': fechaFin?.toUtc().toIso8601String(),
    });
    return Actividad.fromJson(data as Map<String, dynamic>);
  }

  static Future<void> eliminar(String id) async {
    await ApiClient.delete('/actividades/$id');
  }
}