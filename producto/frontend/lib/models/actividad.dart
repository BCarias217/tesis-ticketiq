// ============================================================================
// models/actividad.dart — Una "actividad" del calendario que NO es un
// ticket (una reunión, un mantenimiento, una tarea personal, etc).
//
// A diferencia de Ticket, el id de esta tabla es UUID (texto), no BIGINT,
// así que aquí no hace falta el truco de "parseInt" que sí necesitan
// Ticket y Comentario.
// ============================================================================

class Actividad {
  final String id;
  final String titulo;
  final String? descripcion;
  final DateTime fechaInicio;
  final DateTime? fechaFin;

  const Actividad({
    required this.id,
    required this.titulo,
    this.descripcion,
    required this.fechaInicio,
    this.fechaFin,
  });

  factory Actividad.fromJson(Map<String, dynamic> json) {
    return Actividad(
      id: json['id'] as String,
      titulo: json['titulo'] as String,
      descripcion: json['descripcion'] as String?,
      fechaInicio: DateTime.parse(json['fecha_inicio'] as String).toLocal(),
      fechaFin: json['fecha_fin'] == null ? null : DateTime.parse(json['fecha_fin'] as String).toLocal(),
    );
  }
}