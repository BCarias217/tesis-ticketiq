import 'dart:convert';
import 'package:http/http.dart' as http;
import 'session.dart';

class ApiException implements Exception {
  final String message;
  final int? statusCode;

  ApiException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

class ApiClient {
  // Dirección del backend. Se puede cambiar al compilar SIN tocar el código:
  //   flutter build apk --dart-define=API_URL=http://192.168.1.50:4000
  // (la IP de la PC donde corre el backend). Si no se pasa nada, se usa
  // localhost, que sirve cuando la app corre en la misma PC (Chrome).
  static const String baseUrl = String.fromEnvironment('API_URL', defaultValue: 'http://localhost:4000');

  static Map<String, String> _headers({bool auth = true}) {
    final headers = {'Content-Type': 'application/json'};
    if (auth && AppSession.token != null) {
      headers['Authorization'] = 'Bearer ${AppSession.token}';
    }
    return headers;
  }

  static dynamic _decode(http.Response response) {
    Map<String, dynamic> body = {};
    if (response.body.isNotEmpty) {
      try {
        final decoded = jsonDecode(utf8.decode(response.bodyBytes));
        if (decoded is Map<String, dynamic>) {
          body = decoded;
        } else {
          return decoded;
        }
      } catch (_) {
        // Respuesta no era JSON (por ejemplo, error 500 sin cuerpo estructurado).
      }
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return body;
    }

    throw ApiException(
      body['error']?.toString() ?? 'Ocurrió un error inesperado',
      statusCode: response.statusCode,
    );
  }

  static Future<dynamic> get(String path, {Map<String, String>? query}) async {
    final uri = Uri.parse('$baseUrl$path').replace(queryParameters: query);
    final response = await http.get(uri, headers: _headers());
    return _decode(response);
  }

  static Future<dynamic> post(String path, Map<String, dynamic> data, {bool auth = true}) async {
    final response = await http.post(
      Uri.parse('$baseUrl$path'),
      headers: _headers(auth: auth),
      body: jsonEncode(data),
    );
    return _decode(response);
  }

  static Future<dynamic> patch(String path, Map<String, dynamic> data) async {
    final response = await http.patch(
      Uri.parse('$baseUrl$path'),
      headers: _headers(),
      body: jsonEncode(data),
    );
    return _decode(response);
  }

  static Future<dynamic> delete(String path) async {
    final response = await http.delete(Uri.parse('$baseUrl$path'), headers: _headers());
    return _decode(response);
  }

  /// Sube un archivo como formulario "multipart" (así se envían archivos
  /// por HTTP). [fields] permite mandar texto junto con el archivo, por
  /// ejemplo el mensaje que acompaña a una foto en el chat.
  static Future<dynamic> uploadFile(String path, List<int> bytes, String filename, {Map<String, String>? fields}) async {
    final request = http.MultipartRequest('POST', Uri.parse('$baseUrl$path'));
    if (AppSession.token != null) {
      request.headers['Authorization'] = 'Bearer ${AppSession.token}';
    }
    if (fields != null) request.fields.addAll(fields);
    request.files.add(http.MultipartFile.fromBytes('archivo', bytes, filename: filename));
    final streamed = await request.send();
    final response = await http.Response.fromStream(streamed);
    return _decode(response);
  }

  /// URL directa para ver/descargar un archivo (incluye el token como query param,
  /// necesario para usarla en Image.network o al abrir en una nueva pestaña).
  /// URL de la foto de perfil de un usuario. [version] obliga al navegador
  /// a volver a descargarla cuando la persona cambia su foto (si la URL
  /// fuera siempre igual, el navegador mostraría la vieja guardada en caché).
  static String fotoPerfilUrl(String usuarioId, int version) {
    return '$baseUrl/perfil/$usuarioId/foto?token=${AppSession.token}&v=$version';
  }

  /// URL de una foto enviada en el chat con el técnico.
  static String fotoChatUrl(int conversacionId, int mensajeId) {
    return '$baseUrl/asistente/conversacion/$conversacionId/mensajes/$mensajeId/foto?token=${AppSession.token}';
  }

  static String archivoUrl(int ticketId, int archivoId) {
    return '$baseUrl/tickets/$ticketId/archivos/$archivoId/descargar?token=${AppSession.token}';
  }
}