// ============================================================================
// models/solicitud_ayuda.dart — Una fila de la tabla ticket_colaboradores
// (módulo de ayuda entre técnicos), tal como la devuelve el backend.
//
// La misma clase sirve para dos cosas:
//  * Una INVITACIÓN que me llegó (estado 'pendiente'): trae además los
//    datos del ticket (título, prioridad) para mostrarla sin pedir más.
//  * Un miembro del EQUIPO DE APOYO de un ticket (estado 'aceptada').
// ============================================================================

class SolicitudAyuda {
  final int id;
  final int ticketId;
  final String tecnicoId;
  final String tecnicoNombre;
  final String solicitadoPorNombre;
  final String estado; // 'pendiente' | 'aceptada' | 'rechazada' | 'cancelada'
  final String? mensaje;
  final DateTime creadoEn;
  final String? ticketTitulo;
  final String? ticketPrioridad;

  const SolicitudAyuda({
    required this.id,
    required this.ticketId,
    required this.tecnicoId,
    required this.tecnicoNombre,
    required this.solicitadoPorNombre,
    required this.estado,
    this.mensaje,
    required this.creadoEn,
    this.ticketTitulo,
    this.ticketPrioridad,
  });

  bool get esPendiente => estado == 'pendiente';
  bool get esAceptada => estado == 'aceptada';

  factory SolicitudAyuda.fromJson(Map<String, dynamic> json) {
    // Las columnas BIGINT de Postgres llegan como texto en el JSON, por
    // eso se aceptan tanto int como String (igual que en models/ticket.dart).
    int parseInt(dynamic v) => v is int ? v : int.parse(v.toString());

    return SolicitudAyuda(
      id: parseInt(json['id']),
      ticketId: parseInt(json['ticket_id']),
      tecnicoId: json['tecnico_id'] as String,
      tecnicoNombre: (json['tecnico_nombre'] as String?) ?? 'Técnico',
      solicitadoPorNombre: (json['solicitado_por_nombre'] as String?) ?? '',
      estado: json['estado'] as String,
      mensaje: json['mensaje'] as String?,
      creadoEn: DateTime.parse(json['creado_en'] as String).toLocal(),
      ticketTitulo: json['ticket_titulo'] as String?,
      ticketPrioridad: json['ticket_prioridad'] as String?,
    );
  }
}
