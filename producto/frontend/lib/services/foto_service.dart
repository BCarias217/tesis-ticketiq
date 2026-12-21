// ============================================================================
// services/foto_service.dart — Subida de fotos (perfil y chat del ticket).
//
// Incluye un "selector" de imágenes reutilizable (elegirImagen) basado en
// file_picker, que ya estaba instalado en el proyecto, para no repetir la
// misma configuración en cada pantalla.
// ============================================================================

import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import '../models/comentario.dart';
import 'api_client.dart';

/// Imagen elegida por el usuario: sus bytes y su nombre de archivo.
class ImagenElegida {
  final Uint8List bytes;
  final String nombre;
  const ImagenElegida(this.bytes, this.nombre);
}

class FotoService {
  /// Versión de la foto de perfil. Cada vez que alguien cambia su foto se
  /// suma 1: todos los AvatarUsuario están "escuchando" este valor y se
  /// redibujan con la URL nueva (ver ApiClient.fotoPerfilUrl).
  static final ValueNotifier<int> versionFotos = ValueNotifier<int>(DateTime.now().millisecondsSinceEpoch);

  /// Abre el explorador de archivos y deja elegir imágenes.
  /// Devuelve una lista vacía si la persona cancela.
  static Future<List<ImagenElegida>> elegirImagenes({bool varias = false}) async {
    final resultado = await FilePicker.platform.pickFiles(
      withData: true, // en la web necesitamos los bytes (no hay "ruta" de archivo)
      allowMultiple: varias,
      type: FileType.custom,
      allowedExtensions: ['jpg', 'jpeg', 'png', 'gif', 'webp'],
    );
    if (resultado == null) return [];
    return resultado.files
        .where((f) => f.bytes != null)
        .map((f) => ImagenElegida(f.bytes!, f.name))
        .toList();
  }

  static Future<void> subirFotoPerfil(ImagenElegida imagen) async {
    await ApiClient.uploadFile('/perfil/foto', imagen.bytes, imagen.nombre);
    versionFotos.value++;
  }

  static Future<void> quitarFotoPerfil() async {
    await ApiClient.delete('/perfil/foto');
    versionFotos.value++;
  }

  /// Envía una foto como comentario dentro del chat del ticket.
  static Future<Comentario> enviarFotoComentario(int ticketId, ImagenElegida imagen, {String? mensaje}) async {
    final data = await ApiClient.uploadFile(
      '/tickets/$ticketId/comentarios/foto',
      imagen.bytes,
      imagen.nombre,
      fields: {if (mensaje != null && mensaje.trim().isNotEmpty) 'mensaje': mensaje.trim()},
    );
    return Comentario.fromJson(data as Map<String, dynamic>);
  }
}
