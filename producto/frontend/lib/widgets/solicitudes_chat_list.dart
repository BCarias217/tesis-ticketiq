import 'dart:async';
import 'package:flutter/material.dart';
import '../utils/brand_colors.dart';
import '../models/chat_models.dart';
import '../services/asistente_service.dart';
import '../utils/ticket_style.dart';
import 'chat_dialog.dart';

class SolicitudesChatList extends StatefulWidget {
  const SolicitudesChatList({super.key});

  @override
  State<SolicitudesChatList> createState() => _SolicitudesChatListState();
}

class _SolicitudesChatListState extends State<SolicitudesChatList> {
  List<SolicitudChat> _solicitudes = [];
  bool _loading = true;
  String? _error;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _cargar();
    _timer = Timer.periodic(const Duration(seconds: 6), (_) => _cargar(silencioso: true));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _cargar({bool silencioso = false}) async {
    if (!silencioso) setState(() => _loading = true);
    try {
      final solicitudes = await AsistenteService.listarSolicitudes();
      if (mounted) setState(() => _solicitudes = solicitudes);
    } catch (e) {
      if (mounted && !silencioso) setState(() => _error = e.toString());
    } finally {
      if (mounted && !silencioso) setState(() => _loading = false);
    }
  }

  Future<void> _atender(SolicitudChat solicitud) async {
    try {
      await AsistenteService.tomarConversacion(solicitud.id);
      if (!mounted) return;
      await showChatTecnicoDialog(
        context,
        conversacionId: solicitud.id,
        usuarioNombre: solicitud.usuarioNombre,
        onTicketCreado: _cargar,
      );
      _cargar();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) return Center(child: Text(_error!, style: const TextStyle(color: Colors.red)));

    return RefreshIndicator(
      onRefresh: _cargar,
      child: _solicitudes.isEmpty
          ? ListView(
              children: [
                Padding(
                  padding: const EdgeInsets.all(48),
                  child: Center(
                    child: Column(
                      children: [
                        Icon(Icons.chat_bubble_outline, size: 40, color: Colors.grey.shade400),
                        const SizedBox(height: 12),
                        Text('No hay solicitudes de chat pendientes', style: TextStyle(color: Colors.grey.shade600)),
                      ],
                    ),
                  ),
                ),
              ],
            )
          : ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: _solicitudes.length,
              itemBuilder: (context, index) {
                final s = _solicitudes[index];
                return Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  decoration: BoxDecoration(
                    color: BrandColors.surface,
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 10, offset: const Offset(0, 3))],
                  ),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                    leading: const CircleAvatar(
                      backgroundColor: Color(0xFFF68B1E),
                      child: Icon(Icons.person, color: Colors.white),
                    ),
                    title: Text(s.usuarioNombre, style: TextStyle(fontWeight: FontWeight.bold, color: BrandColors.textStrong)),
                    subtitle: Text(
                      s.ultimoMensaje ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                    ),
                    trailing: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        FilledButton(
                          style: FilledButton.styleFrom(backgroundColor: const Color(0xFF2C3539), padding: const EdgeInsets.symmetric(horizontal: 14)),
                          onPressed: () => _atender(s),
                          child: const Text('Atender'),
                        ),
                        const SizedBox(height: 4),
                        Text(formatFecha(s.actualizadoEn), style: TextStyle(fontSize: 10, color: Colors.grey.shade500)),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}
