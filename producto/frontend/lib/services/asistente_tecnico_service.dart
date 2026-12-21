// ============================================================================
// services/asistente_tecnico_service.dart — Cliente del "Asistente" del
// técnico (POST /asistente-tecnico/preguntar).
//
// A diferencia de dashboard_service.dart (donde cada pregunta es
// independiente), aquí SÍ importa el historial: el técnico puede
// preguntar "¿qué tengo hoy?" y luego "¿y mañana?" como una conversación
// de verdad. Por eso este servicio no solo manda el mensaje nuevo, sino
// también la lista de mensajes anteriores — el backend no guarda nada
// entre peticiones (ver el comentario en asistenteTecnicoIA.js), así que
// es el frontend el que "recuerda" y reenvía la charla completa cada vez.
// ============================================================================

import 'api_client.dart';

class AsistenteTecnicoService {
  /// [historial] es la conversación previa, como una lista de mapas
  /// {'rol': 'usuario' | 'asistente', 'texto': '...'} — el mismo formato
  /// que espera el backend (ver routes/asistenteTecnico.js).
  static Future<String> preguntar(String mensaje, List<Map<String, String>> historial) async {
    final data = await ApiClient.post('/asistente-tecnico/preguntar', {
      'mensaje': mensaje,
      'historial': historial,
    });
    return (data as Map<String, dynamic>)['texto']?.toString() ?? '';
  }
}
