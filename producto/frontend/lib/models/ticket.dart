class Ticket {
  final int id;
  final String titulo;
  final String descripcion;
  final String categoria; // 'Incidente' o 'Solicitud de servicio'
  final String estado; // 'Abierto', 'En progreso', 'Resuelto'
  final String impacto; // 'Alto', 'Medio', 'Bajo'
  final String urgencia; // 'Alta', 'Media', 'Baja'
  final String prioridad; // 'Crítica', 'Alta', 'Media', 'Baja'
  final String solicitadoPorNombre;
  final String? tecnicoAsignadoId;
  final String? tecnicoAsignadoNombre;
  final DateTime creadoEn;
  final DateTime? tiempoRespuesta;
  final DateTime? tiempoResolucion;

  const Ticket({
    required this.id,
    required this.titulo,
    required this.descripcion,
    required this.categoria,
    required this.estado,
    required this.impacto,
    required this.urgencia,
    required this.prioridad,
    required this.solicitadoPorNombre,
    this.tecnicoAsignadoId,
    this.tecnicoAsignadoNombre,
    required this.creadoEn,
    this.tiempoRespuesta,
    this.tiempoResolucion,
  });

  factory Ticket.fromJson(Map<String, dynamic> json) {
    DateTime? parseFecha(dynamic value) => value == null ? null : DateTime.parse(value as String).toLocal();
    // Postgres devuelve las columnas BIGINT como String (para no perder precisión),
    // así que aceptamos tanto int como String al parsear el id.
    int parseInt(dynamic value) => value is int ? value : int.parse(value as String);

    return Ticket(
      id: parseInt(json['id']),
      titulo: json['titulo'] as String,
      descripcion: (json['descripcion'] as String?) ?? '',
      categoria: json['categoria'] as String,
      estado: json['estado'] as String,
      impacto: json['impacto'] as String,
      urgencia: json['urgencia'] as String,
      prioridad: json['prioridad'] as String,
      solicitadoPorNombre: (json['solicitado_por_nombre'] as String?) ?? 'Desconocido',
      tecnicoAsignadoId: json['tecnico_asignado'] as String?,
      tecnicoAsignadoNombre: json['tecnico_asignado_nombre'] as String?,
      creadoEn: parseFecha(json['creado_en'])!,
      tiempoRespuesta: parseFecha(json['tiempo_respuesta']),
      tiempoResolucion: parseFecha(json['tiempo_resolucion']),
    );
  }
}