// ============================================================================
// services/socket_service.dart — Conexión de Socket.IO con el backend
//
// Este archivo es el único lugar de la app que sabe cómo conectarse por
// WebSocket al servidor. El resto de las pantallas nunca hablan
// directamente con Socket.IO: solo se "suscriben" al stream que expone
// este servicio, sin saber cómo llegó ahí la notificación. Es el mismo
// patrón de "capa de servicio" que usamos en el backend con
// crearNotificacion().
// ============================================================================

import 'dart:async';
import 'package:socket_io_client/socket_io_client.dart' as io;
import 'api_client.dart';
import 'session.dart';

class SocketService {
  // Un "singleton": solo existe UNA instancia de esta clase en toda la
  // app (SocketService.instance), para que todas las pantallas compartan
  // la misma conexión en vez de abrir una nueva cada vez.
  SocketService._();
  static final SocketService instance = SocketService._();

  io.Socket? _socket;

  // Un StreamController es como un "altavoz": cualquier parte de la app
  // puede ponerse a escuchar (.listen) lo que se transmite por acá, y
  // pueden escuchar varias pantallas a la vez ("broadcast").
  final _controller = StreamController<Map<String, dynamic>>.broadcast();
  Stream<Map<String, dynamic>> get notificaciones => _controller.stream;

  bool get conectado => _socket?.connected ?? false;

  /// Conecta el socket, si todavía no hay una conexión abierta. Se puede
  /// llamar desde cualquier pantalla sin miedo a abrir conexiones
  /// duplicadas — si ya existe una, esta función no hace nada.
  void connect() {
    if (_socket != null) return;
    final token = AppSession.token;
    if (token == null) return; // Sin sesión iniciada, no hay nada que conectar.

    _socket = io.io(
      ApiClient.baseUrl,
      io.OptionBuilder()
          .setTransports(['websocket'])
          // Así es como el servidor (server.js, en io.use) recibe el
          // token: dentro de "auth", no como un header normal.
          .setAuth({'token': token})
          .build(),
    );

    // Cada vez que el backend emite un evento 'notificacion' (desde
    // crearNotificacion(), en services/notificaciones.js), este callback
    // se dispara y lo retransmite por nuestro "altavoz" (_controller).
    _socket!.on('notificacion', (data) {
      if (data is Map) {
        _controller.add(Map<String, dynamic>.from(data));
      }
    });
  }

  /// Cierra la conexión. Se debe llamar al cerrar sesión, para no dejar
  /// un socket abierto autenticado con un usuario que ya salió.
  void disconnect() {
    _socket?.disconnect();
    _socket?.dispose();
    _socket = null;
  }
}