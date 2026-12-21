// Postgres devuelve las columnas BIGINT como String (para no perder precisión),
// así que aceptamos tanto int como String al parsear cualquier id.
int _parseInt(dynamic value) => value is int ? value : int.parse(value as String);
int? _parseIntOrNull(dynamic value) => value == null ? null : _parseInt(value);

class Conversacion {
  final int id;
  final String usuarioId;
  final String? tecnicoId;
  final int? ticketId;
  final String estado; // 'bot' | 'esperando_tecnico' | 'con_tecnico' | 'cerrada'

  const Conversacion({
    required this.id,
    required this.usuarioId,
    this.tecnicoId,
    this.ticketId,
    required this.estado,
  });

  factory Conversacion.fromJson(Map<String, dynamic> json) {
    return Conversacion(
      id: _parseInt(json['id']),
      usuarioId: json['usuario_id'] as String,
      tecnicoId: json['tecnico_id'] as String?,
      ticketId: _parseIntOrNull(json['ticket_id']),
      estado: json['estado'] as String,
    );
  }
}

class MensajeChat {
  final int id;
  final String remitenteTipo; // 'usuario' | 'bot' | 'tecnico' | 'sistema'
  final String mensaje;
  final DateTime creadoEn;
  final String? remitenteNombre;
  /// true si el mensaje trae una foto (se muestra con ApiClient.fotoChatUrl).
  final bool tieneFoto;

  const MensajeChat({
    required this.id,
    required this.remitenteTipo,
    required this.mensaje,
    required this.creadoEn,
    this.remitenteNombre,
    this.tieneFoto = false,
  });

  factory MensajeChat.fromJson(Map<String, dynamic> json) {
    return MensajeChat(
      id: _parseInt(json['id']),
      remitenteTipo: json['remitente_tipo'] as String,
      mensaje: json['mensaje'] as String,
      creadoEn: DateTime.parse(json['creado_en'] as String).toLocal(),
      remitenteNombre: json['remitente_nombre'] as String?,
      tieneFoto: json['tiene_foto'] == true,
    );
  }
}

class SolicitudChat {
  final int id;
  final String usuarioNombre;
  final String? ultimoMensaje;
  final DateTime actualizadoEn;

  const SolicitudChat({
    required this.id,
    required this.usuarioNombre,
    this.ultimoMensaje,
    required this.actualizadoEn,
  });

  factory SolicitudChat.fromJson(Map<String, dynamic> json) {
    return SolicitudChat(
      id: _parseInt(json['id']),
      usuarioNombre: json['usuario_nombre'] as String,
      ultimoMensaje: json['ultimo_mensaje'] as String?,
      actualizadoEn: DateTime.parse(json['actualizado_en'] as String).toLocal(),
    );
  }
}