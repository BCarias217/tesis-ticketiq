class Comentario {
  final int id;
  final String mensaje;
  final DateTime creadoEn;
  final String usuarioId;
  final String usuarioNombre;
  final String usuarioRol;
  /// Si el comentario es una FOTO: id del archivo en ticket_archivos.
  final int? archivoId;
  final String? archivoMime;

  bool get esFoto => archivoId != null;

  const Comentario({
    required this.id,
    required this.mensaje,
    required this.creadoEn,
    required this.usuarioId,
    required this.usuarioNombre,
    required this.usuarioRol,
    this.archivoId,
    this.archivoMime,
  });

  factory Comentario.fromJson(Map<String, dynamic> json) {
    // Igual que con Ticket.id: la columna id de ticket_comentarios es
    // BIGINT en la base de datos, y Postgres la manda como texto en el
    // JSON (para no perder precisión en números grandes). Por eso hay que
    // aceptar tanto int como String, en vez de convertir directo con "as int".
    int parseInt(dynamic value) => value is int ? value : int.parse(value as String);

    return Comentario(
      id: parseInt(json['id']),
      mensaje: json['mensaje'] as String,
      creadoEn: DateTime.parse(json['creado_en'] as String).toLocal(),
      usuarioId: json['usuario_id'] as String,
      usuarioNombre: json['usuario_nombre'] as String,
      usuarioRol: json['usuario_rol'] as String,
      archivoId: json['archivo_id'] == null ? null : parseInt(json['archivo_id']),
      archivoMime: json['archivo_mime'] as String?,
    );
  }
}