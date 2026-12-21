import '../models/chat_models.dart';
import 'api_client.dart';

class ConversacionConMensajes {
  final Conversacion conversacion;
  final List<MensajeChat> mensajes;

  const ConversacionConMensajes(this.conversacion, this.mensajes);

  factory ConversacionConMensajes.fromJson(Map<String, dynamic> json) {
    return ConversacionConMensajes(
      Conversacion.fromJson(json['conversacion'] as Map<String, dynamic>),
      (json['mensajes'] as List).map((m) => MensajeChat.fromJson(m as Map<String, dynamic>)).toList(),
    );
  }
}

class ResumenTicket {
  final String titulo;
  final String descripcion;
  final String categoria;
  final String impacto;
  final String urgencia;
  final String prioridad;

  const ResumenTicket({
    required this.titulo,
    required this.descripcion,
    required this.categoria,
    required this.impacto,
    required this.urgencia,
    required this.prioridad,
  });

  factory ResumenTicket.fromJson(Map<String, dynamic> json) {
    return ResumenTicket(
      titulo: json['titulo'] as String,
      descripcion: json['descripcion'] as String,
      categoria: json['categoria'] as String,
      impacto: json['impacto'] as String,
      urgencia: json['urgencia'] as String,
      prioridad: json['prioridad'] as String,
    );
  }
}

class AsistenteService {
  static Future<ConversacionConMensajes> obtenerConversacion() async {
    final data = await ApiClient.get('/asistente/conversacion');
    return ConversacionConMensajes.fromJson(data as Map<String, dynamic>);
  }

  static Future<ConversacionConMensajes> obtenerMensajes(int conversacionId) async {
    final data = await ApiClient.get('/asistente/conversacion/$conversacionId/mensajes');
    return ConversacionConMensajes.fromJson(data as Map<String, dynamic>);
  }

  static Future<ConversacionConMensajes> enviarMensaje(int conversacionId, String mensaje) async {
    final data = await ApiClient.post('/asistente/conversacion/$conversacionId/mensajes', {'mensaje': mensaje});
    return ConversacionConMensajes.fromJson(data as Map<String, dynamic>);
  }

  /// Envía una foto al chat (con un texto opcional que la acompaña).
  static Future<ConversacionConMensajes> enviarFoto(int conversacionId, List<int> bytes, String nombre, {String? mensaje}) async {
    final data = await ApiClient.uploadFile(
      '/asistente/conversacion/$conversacionId/foto',
      bytes,
      nombre,
      fields: {if (mensaje != null && mensaje.trim().isNotEmpty) 'mensaje': mensaje.trim()},
    );
    return ConversacionConMensajes.fromJson(data as Map<String, dynamic>);
  }

  static Future<List<SolicitudChat>> listarSolicitudes() async {
    final data = await ApiClient.get('/asistente/solicitudes');
    return (data as List).map((json) => SolicitudChat.fromJson(json as Map<String, dynamic>)).toList();
  }

  static Future<void> tomarConversacion(int conversacionId) async {
    await ApiClient.post('/asistente/conversacion/$conversacionId/tomar', {});
  }

  static Future<ResumenTicket> pedirResumen(int conversacionId) async {
    final data = await ApiClient.post('/asistente/conversacion/$conversacionId/resumen', {});
    return ResumenTicket.fromJson(data as Map<String, dynamic>);
  }

  static Future<void> cerrarConversacion(int conversacionId) async {
    await ApiClient.post('/asistente/conversacion/$conversacionId/cerrar', {});
  }
}
