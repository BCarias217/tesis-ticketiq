import 'dart:async';
import 'package:flutter/material.dart';
import '../utils/brand_colors.dart';
import '../models/chat_models.dart';
import '../services/api_client.dart';
import '../services/asistente_service.dart';
import '../services/foto_service.dart';
import 'nuevo_ticket_dialog.dart';

/// Abre el chat del asistente para el usuario dueño de la conversación (la crea si no tiene una).
Future<void> showChatUsuarioDialog(BuildContext context) {
  return showDialog(
    context: context,
    barrierDismissible: true,
    builder: (context) => const _ChatDialog(modoTecnico: false),
  );
}

/// Abre el chat para un técnico/administrador que ya tomó la conversación.
Future<void> showChatTecnicoDialog(
  BuildContext context, {
  required int conversacionId,
  required String usuarioNombre,
  VoidCallback? onTicketCreado,
}) {
  return showDialog(
    context: context,
    barrierDismissible: true,
    builder: (context) => _ChatDialog(
      modoTecnico: true,
      conversacionIdInicial: conversacionId,
      usuarioNombre: usuarioNombre,
      onTicketCreado: onTicketCreado,
    ),
  );
}

class _ChatDialog extends StatefulWidget {
  final bool modoTecnico;
  final int? conversacionIdInicial;
  final String? usuarioNombre;
  final VoidCallback? onTicketCreado;

  const _ChatDialog({
    required this.modoTecnico,
    this.conversacionIdInicial,
    this.usuarioNombre,
    this.onTicketCreado,
  });

  @override
  State<_ChatDialog> createState() => _ChatDialogState();
}

class _ChatDialogState extends State<_ChatDialog> {
  Conversacion? _conversacion;
  List<MensajeChat> _mensajes = [];
  bool _loading = true;
  bool _enviando = false;
  bool _generandoResumen = false;
  String? _error;

  final _mensajeController = TextEditingController();
  final _scrollController = ScrollController();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _iniciar();
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _actualizar(silencioso: true));
  }

  @override
  void dispose() {
    _timer?.cancel();
    _mensajeController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _iniciar() async {
    try {
      final resultado = widget.modoTecnico
          ? await AsistenteService.obtenerMensajes(widget.conversacionIdInicial!)
          : await AsistenteService.obtenerConversacion();
      setState(() {
        _conversacion = resultado.conversacion;
        _mensajes = resultado.mensajes;
      });
      _scrollAlFinal();
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _actualizar({bool silencioso = false}) async {
    if (_conversacion == null) return;
    try {
      final resultado = await AsistenteService.obtenerMensajes(_conversacion!.id);
      final huboNuevos = resultado.mensajes.length != _mensajes.length;
      if (mounted) {
        setState(() {
          _conversacion = resultado.conversacion;
          _mensajes = resultado.mensajes;
        });
        if (huboNuevos) _scrollAlFinal();
      }
    } catch (_) {
      // Silencioso: es solo una actualización periódica en segundo plano.
    }
  }

  void _scrollAlFinal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _enviar() async {
    final texto = _mensajeController.text.trim();
    if (texto.isEmpty || _conversacion == null) return;
    setState(() => _enviando = true);
    _mensajeController.clear();
    try {
      final resultado = await AsistenteService.enviarMensaje(_conversacion!.id, texto);
      setState(() {
        _conversacion = resultado.conversacion;
        _mensajes = resultado.mensajes;
      });
      _scrollAlFinal();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  /// Envía una foto al chat. Lo escrito en la caja va como pie de foto.
  Future<void> _enviarFoto() async {
    if (_conversacion == null) return;
    final elegidas = await FotoService.elegirImagenes();
    if (elegidas.isEmpty) return;
    setState(() => _enviando = true);
    final texto = _mensajeController.text;
    _mensajeController.clear();
    try {
      final resultado = await AsistenteService.enviarFoto(
        _conversacion!.id,
        elegidas.first.bytes,
        elegidas.first.nombre,
        mensaje: texto,
      );
      setState(() {
        _conversacion = resultado.conversacion;
        _mensajes = resultado.mensajes;
      });
      _scrollAlFinal();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  void _verFotoGrande(String url) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.all(24),
        child: Stack(
          children: [
            InteractiveViewer(child: Center(child: Image.network(url, fit: BoxFit.contain))),
            Positioned(
              top: 8,
              right: 8,
              child: IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close, color: Colors.white)),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _crearTicketDesdeChat() async {
    if (_conversacion == null) return;
    setState(() => _generandoResumen = true);
    try {
      final resumen = await AsistenteService.pedirResumen(_conversacion!.id);
      if (!mounted) return;
      Navigator.of(context).pop();
      showNuevoTicketDialog(
        context,
        onCreado: () => widget.onTicketCreado?.call(),
        prefill: resumen,
        solicitadoPor: _conversacion!.usuarioId,
        conversacionId: _conversacion!.id,
      );
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => _generandoResumen = false);
    }
  }

  Color _colorRemitente(String tipo) {
    switch (tipo) {
      case 'usuario':
        return const Color(0xFF2C3539);
      case 'bot':
        return const Color(0xFF6C63FF);
      case 'tecnico':
        return const Color(0xFFF68B1E);
      default:
        return Colors.grey.shade500;
    }
  }

  IconData _iconoRemitente(String tipo) {
    switch (tipo) {
      case 'usuario':
        return Icons.person;
      case 'bot':
        return Icons.smart_toy_outlined;
      case 'tecnico':
        return Icons.support_agent;
      default:
        return Icons.info_outline;
    }
  }

  Widget _burbuja(MensajeChat mensaje) {
    if (mensaje.remitenteTipo == 'sistema') {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(
            mensaje.mensaje,
            style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600, fontStyle: FontStyle.italic),
          ),
        ),
      );
    }

    final esPropio = widget.modoTecnico ? mensaje.remitenteTipo == 'tecnico' : mensaje.remitenteTipo == 'usuario';
    final color = _colorRemitente(mensaje.remitenteTipo);

    final avatar = CircleAvatar(
      radius: 15,
      backgroundColor: color,
      child: Icon(_iconoRemitente(mensaje.remitenteTipo), size: 16, color: Colors.white),
    );

    final bubble = Container(
      margin: const EdgeInsets.symmetric(vertical: 5),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      constraints: const BoxConstraints(maxWidth: 340),
      decoration: BoxDecoration(
        color: esPropio ? const Color(0xFF2C3539) : BrandColors.surface,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 5, offset: const Offset(0, 2))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!esPropio)
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Text(
                mensaje.remitenteTipo == 'bot' ? 'Asistente TicketIQ' : (mensaje.remitenteNombre ?? mensaje.remitenteTipo),
                style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: color),
              ),
            ),
          if (mensaje.tieneFoto && _conversacion != null) ...[
            Builder(builder: (context) {
              final url = ApiClient.fotoChatUrl(_conversacion!.id, mensaje.id);
              return GestureDetector(
                onTap: () => _verFotoGrande(url),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.network(
                    url,
                    width: 240,
                    height: 170,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const SizedBox(
                      width: 240,
                      height: 60,
                      child: Center(child: Icon(Icons.broken_image_outlined)),
                    ),
                  ),
                ),
              );
            }),
            if (mensaje.mensaje != '📷 Foto') const SizedBox(height: 6),
          ],
          if (!mensaje.tieneFoto || mensaje.mensaje != '📷 Foto')
            Text(mensaje.mensaje, style: TextStyle(fontSize: 13.5, color: esPropio ? Colors.white : BrandColors.textStrong)),
        ],
      ),
    );

    return Row(
      mainAxisAlignment: esPropio ? MainAxisAlignment.end : MainAxisAlignment.start,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: esPropio
          ? [Flexible(child: bubble), const SizedBox(width: 8), avatar]
          : [avatar, const SizedBox(width: 8), Flexible(child: bubble)],
    );
  }

  Widget _bannerEstado() {
    final estado = _conversacion?.estado;
    String? texto;
    Color color = const Color(0xFFF68B1E);
    if (estado == 'esperando_tecnico') {
      texto = 'Esperando a que un técnico se una...';
    } else if (estado == 'con_tecnico' && !widget.modoTecnico) {
      texto = 'Un técnico se unió a la conversación';
      color = const Color(0xFF2C3539);
    } else if (estado == 'cerrada') {
      texto = _conversacion?.ticketId != null ? 'Conversación cerrada · ticket creado' : 'Conversación cerrada';
      color = Colors.green;
    }
    if (texto == null) return const SizedBox();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 8),
      color: color.withValues(alpha: 0.08),
      child: Text(texto, textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.bold)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final estado = _conversacion?.estado;
    final chatCerrado = estado == 'cerrada';
    final puedeEscribir = widget.modoTecnico ? estado == 'con_tecnico' : true;

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      insetPadding: const EdgeInsets.all(24),
      child: SizedBox(
        width: 480,
        height: (MediaQuery.of(context).size.height * 0.8).clamp(420, 680),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
              child: Row(
                children: [
                  const Icon(Icons.smart_toy_outlined, color: Color(0xFFF68B1E)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      widget.modoTecnico ? 'Chat con ${widget.usuarioNombre ?? 'usuario'}' : 'Asistente TicketIQ',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: BrandColors.textStrong),
                    ),
                  ),
                  if (widget.modoTecnico && estado == 'con_tecnico')
                    TextButton.icon(
                      onPressed: _generandoResumen ? null : _crearTicketDesdeChat,
                      icon: _generandoResumen
                          ? const SizedBox(height: 14, width: 14, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.confirmation_number_outlined, size: 18),
                      label: const Text('Crear ticket'),
                    ),
                  IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close)),
                ],
              ),
            ),
            const Divider(height: 1),
            _bannerEstado(),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? Center(child: Text(_error!, style: const TextStyle(color: Colors.red)))
                      : ListView.builder(
                          controller: _scrollController,
                          padding: const EdgeInsets.all(16),
                          itemCount: _mensajes.length,
                          itemBuilder: (context, index) => _burbuja(_mensajes[index]),
                        ),
            ),
            if (!chatCerrado)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(border: Border(top: BorderSide(color: BrandColors.background))),
                child: Row(
                  children: [
                    // Botón para enviar una foto en el chat.
                    IconButton(
                      tooltip: 'Enviar foto',
                      onPressed: (puedeEscribir && !_enviando) ? _enviarFoto : null,
                      icon: const Icon(Icons.add_photo_alternate_outlined),
                      color: const Color(0xFFF68B1E),
                    ),
                    Expanded(
                      child: TextField(
                        controller: _mensajeController,
                        enabled: puedeEscribir,
                        decoration: InputDecoration(
                          hintText: puedeEscribir ? 'Escribe tu mensaje...' : 'Esperando a un técnico...',
                          filled: true,
                          fillColor: BrandColors.background,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                        ),
                        onSubmitted: (_) => _enviar(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      onPressed: (puedeEscribir && !_enviando) ? _enviar : null,
                      icon: _enviando
                          ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.send),
                      color: const Color(0xFFF68B1E),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
