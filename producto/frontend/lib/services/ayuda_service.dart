// ============================================================================
// services/ayuda_service.dart — Llamadas al backend del módulo de ayuda
// entre técnicos (rutas nuevas en TicketIQ_Backend/routes/tickets.js).
//
// Igual que el resto de servicios, aquí NO hay nada de pantallas: solo
// "habla" con la API y convierte el JSON en objetos SolicitudAyuda. Así
// las pantallas no necesitan saber las URLs ni el formato del JSON.
// ============================================================================

import '../models/solicitud_ayuda.dart';
import 'api_client.dart';

class AyudaService {
  /// Equipo de apoyo de un ticket (aceptados + invitaciones pendientes).
  static Future<List<SolicitudAyuda>> listarColaboradores(int ticketId) async {
    final data = await ApiClient.get('/tickets/$ticketId/colaboradores');
    return (data as List).map((j) => SolicitudAyuda.fromJson(j as Map<String, dynamic>)).toList();
  }

  /// Envía una solicitud de ayuda a otro técnico.
  static Future<SolicitudAyuda> solicitar(int ticketId, String tecnicoId, String? mensaje) async {
    final data = await ApiClient.post('/tickets/$ticketId/ayuda', {
      'tecnico_id': tecnicoId,
      if (mensaje != null && mensaje.trim().isNotEmpty) 'mensaje': mensaje.trim(),
    });
    return SolicitudAyuda.fromJson(data as Map<String, dynamic>);
  }

  /// Invitaciones de ayuda que me enviaron y aún no respondo.
  static Future<List<SolicitudAyuda>> pendientes() async {
    final data = await ApiClient.get('/tickets/ayuda/pendientes');
    return (data as List).map((j) => SolicitudAyuda.fromJson(j as Map<String, dynamic>)).toList();
  }

  /// Acepta (true) o rechaza (false) una invitación.
  static Future<void> responder(int solicitudId, bool aceptar) async {
    await ApiClient.post('/tickets/ayuda/$solicitudId/responder', {'aceptar': aceptar});
  }

  /// Quita a un colaborador del ticket o cancela una invitación pendiente.
  static Future<void> quitar(int ticketId, int solicitudId) async {
    await ApiClient.delete('/tickets/$ticketId/colaboradores/$solicitudId');
  }
}
