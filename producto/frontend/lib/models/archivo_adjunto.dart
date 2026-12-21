class ArchivoAdjunto {
  final int id;
  final String nombreOriginal;
  final String? mimeType;
  final int? tamanio;
  final DateTime creadoEn;
  final String usuarioNombre;

  const ArchivoAdjunto({
    required this.id,
    required this.nombreOriginal,
    this.mimeType,
    this.tamanio,
    required this.creadoEn,
    required this.usuarioNombre,
  });

  bool get esImagen => mimeType?.startsWith('image/') ?? false;

  factory ArchivoAdjunto.fromJson(Map<String, dynamic> json) {
    return ArchivoAdjunto(
      id: json['id'] as int,
      nombreOriginal: json['nombre_original'] as String,
      mimeType: json['mime_type'] as String?,
      tamanio: json['tamanio'] as int?,
      creadoEn: DateTime.parse(json['creado_en'] as String).toLocal(),
      usuarioNombre: json['usuario_nombre'] as String,
    );
  }
}
