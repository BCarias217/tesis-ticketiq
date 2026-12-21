import '../models/archivo_adjunto.dart';
import '../models/comentario.dart';
import 'api_client.dart';

class TicketCommentService {
  static Future<List<Comentario>> listarComentarios(int ticketId) async {
    final data = await ApiClient.get('/tickets/$ticketId/comentarios');
    return (data as List).map((json) => Comentario.fromJson(json as Map<String, dynamic>)).toList();
  }

  static Future<Comentario> enviarComentario(int ticketId, String mensaje) async {
    final data = await ApiClient.post('/tickets/$ticketId/comentarios', {'mensaje': mensaje});
    return Comentario.fromJson(data as Map<String, dynamic>);
  }

  static Future<List<ArchivoAdjunto>> listarArchivos(int ticketId) async {
    final data = await ApiClient.get('/tickets/$ticketId/archivos');
    return (data as List).map((json) => ArchivoAdjunto.fromJson(json as Map<String, dynamic>)).toList();
  }

  static Future<ArchivoAdjunto> subirArchivo(int ticketId, List<int> bytes, String filename) async {
    final data = await ApiClient.uploadFile('/tickets/$ticketId/archivos', bytes, filename);
    return ArchivoAdjunto.fromJson(data as Map<String, dynamic>);
  }

  static String urlArchivo(int ticketId, int archivoId) => ApiClient.archivoUrl(ticketId, archivoId);
}
