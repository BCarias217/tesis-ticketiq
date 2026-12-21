// ============================================================================
// models/notificacion.dart — Representa una fila de la tabla `notificaciones`
// tal como la devuelve el backend (routes/notificaciones.js).
// ============================================================================

class Notificacion {
  final String id;
  final String tipo;
  final String titulo;
  final String? mensaje;
  final int? ticketId;
  final int? conversacionId;
  final bool leida;
  final DateTime creadoEn;
  final String? comentario;
  final String? comentarioAutor;
  final String? ticketEstado;
  final String? ticketTecnico;

  const Notificacion({
    required this.id,
    required this.tipo,
    required this.titulo,
    this.mensaje,
    this.ticketId,
    this.conversacionId,
    required this.leida,
    required this.creadoEn,
    this.comentario,
    this.comentarioAutor,
    this.ticketEstado,
    this.ticketTecnico,
  });

  factory Notificacion.fromJson(Map<String, dynamic> json) {
    // ticket_id y conversacion_id son columnas BIGINT (igual que
    // tickets.id), así que Postgres las manda como texto en el JSON.
    // Además pueden venir en null (no todas las notificaciones están
    // ligadas a un ticket o a una conversación), por eso el resultado es
    // "int?" en vez de "int".
    int? parseIntOrNull(dynamic value) {
      if (value == null) return null;
      return value is int ? value : int.tryParse(value.toString());
    }

    return Notificacion(
      id: json['id'] as String,
      tipo: json['tipo'] as String,
      titulo: json['titulo'] as String,
      mensaje: json['mensaje'] as String?,
      ticketId: parseIntOrNull(json['ticket_id']),
      conversacionId: parseIntOrNull(json['conversacion_id']),
      leida: json['leida'] as bool,
      creadoEn: DateTime.parse(json['creado_en'] as String).toLocal(),
      // Estas cuatro son nuevas. comentario/comentario_autor son columnas
      // reales de la tabla notificaciones (desde la migración
      // migrarComentarioNotificaciones.js), así que en notificaciones
      // viejas van a venir en null — por eso todo este bloque es
      // "String?" y no "String". ticket_estado/ticket_tecnico NO son
      // columnas de esa tabla: el backend las agrega con un JOIN a
      // tickets/usuarios solo cuando responde a GET /notificaciones (ver
      // routes/notificaciones.js), así que cuando esta notificación llega
      // en vivo por Socket.IO (ver notification_bell.dart) esas dos
      // vienen en null hasta que se vuelva a pedir la lista completa.
      comentario: json['comentario'] as String?,
      comentarioAutor: json['comentario_autor'] as String?,
      ticketEstado: json['ticket_estado'] as String?,
      ticketTecnico: json['ticket_tecnico'] as String?,
    );
  }

  /// Crea una copia de esta notificación pero con "leida" cambiado.
  /// Se usa para actualizar la pantalla al instante cuando el usuario
  /// marca algo como leído, sin tener que esperar la respuesta del
  /// backend ni volver a pedir la lista completa.
  Notificacion copyConLeida(bool nuevaLeida) {
    return Notificacion(
      id: id,
      tipo: tipo,
      titulo: titulo,
      mensaje: mensaje,
      ticketId: ticketId,
      conversacionId: conversacionId,
      leida: nuevaLeida,
      creadoEn: creadoEn,
      comentario: comentario,
      comentarioAutor: comentarioAutor,
      ticketEstado: ticketEstado,
      ticketTecnico: ticketTecnico,
    );
  }
}