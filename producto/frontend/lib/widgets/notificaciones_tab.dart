// ============================================================================
// widgets/notificaciones_tab.dart — La pestaña "Notificaciones" de verdad.
//
// Antes, tanto el panel de Administrador como el de Técnico tenían una
// pestaña llamada "Notificaciones" que en realidad mostraba
// SolicitudesChatList (la lista de chats esperando a un técnico) — un
// error de "cableado": la etiqueta decía una cosa y el contenido era
// otro. Este widget es la pestaña de notificaciones real: la lista
// completa de avisos que ya le llegaron a este usuario (los mismos que
// también se mandan por correo electrónico y por la campanita del
// encabezado — es la MISMA fila en la base de datos, solo que aquí se ve
// el historial completo en vez de solo las últimas en un menú flotante).
// ============================================================================

import 'package:flutter/material.dart';
import '../models/notificacion.dart';
import '../services/notificacion_service.dart';
import '../utils/brand_colors.dart';
import '../utils/ticket_style.dart';

class NotificacionesTab extends StatefulWidget {
  /// Se llama cuando la persona toca una notificación ligada a un ticket
  /// (ticket_id no nulo). Igual que en NotificationBell, quien use este
  /// widget decide qué hacer (normalmente, abrir el detalle del ticket).
  final void Function(int ticketId)? onAbrirTicket;

  const NotificacionesTab({super.key, this.onAbrirTicket});

  @override
  State<NotificacionesTab> createState() => _NotificacionesTabState();
}

class _NotificacionesTabState extends State<NotificacionesTab> {
  List<Notificacion> _notificaciones = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final lista = await NotificacionService.listar();
      if (mounted) setState(() => _notificaciones = lista);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _marcarTodasLeidas() async {
    setState(() {
      _notificaciones = _notificaciones.map((n) => n.copyConLeida(true)).toList();
    });
    try {
      await NotificacionService.marcarTodasLeidas();
    } catch (_) {
      // Silencioso: si falla, la próxima vez que se abra esta pestaña se corrige solo.
    }
  }

  Future<void> _tocarNotificacion(Notificacion n) async {
    if (!n.leida) {
      setState(() {
        _notificaciones = _notificaciones.map((x) => x.id == n.id ? x.copyConLeida(true) : x).toList();
      });
      try {
        await NotificacionService.marcarLeida(n.id);
      } catch (_) {
        // No revertimos: no vale la pena complicar la UI por esto.
      }
    }
    if (n.ticketId != null) {
      widget.onAbrirTicket?.call(n.ticketId!);
    }
  }

  Widget _item(Notificacion n) {
    return InkWell(
      onTap: () => _tocarNotificacion(n),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        decoration: BoxDecoration(
          color: n.leida ? BrandColors.surface : BrandColors.orange.withValues(alpha: 0.05),
          border: Border(bottom: BorderSide(color: BrandColors.divider)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: n.leida
                  ? const SizedBox(width: 8)
                  : Container(
                      width: 8,
                      height: 8,
                      decoration: const BoxDecoration(color: BrandColors.orange, shape: BoxShape.circle),
                    ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    n.titulo,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: n.leida ? FontWeight.normal : FontWeight.bold,
                      color: BrandColors.text,
                    ),
                  ),
                  if (n.mensaje != null && n.mensaje!.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(n.mensaje!, style: TextStyle(fontSize: 12.5, color: Colors.grey.shade700)),
                  ],
                  const SizedBox(height: 5),
                  Text(formatFecha(n.creadoEn), style: TextStyle(fontSize: 11, color: Colors.grey.shade500)),
                ],
              ),
            ),
            if (n.ticketId != null) ...[
              const SizedBox(width: 8),
              Icon(Icons.chevron_right, size: 18, color: Colors.grey.shade400),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Container(
        decoration: BoxDecoration(
          color: BrandColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.black.withValues(alpha: 0.06)),
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 10, 10),
              child: Row(
                children: [
                  Icon(Icons.notifications_none, color: BrandColors.text, size: 20),
                  const SizedBox(width: 8),
                  Text('Notificaciones', style: TextStyle(fontWeight: FontWeight.bold, color: BrandColors.text)),
                  const Spacer(),
                  if (_notificaciones.any((n) => !n.leida))
                    TextButton(
                      onPressed: _marcarTodasLeidas,
                      child: const Text('Marcar todas como leídas', style: TextStyle(fontSize: 12.5)),
                    ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? Center(child: Text(_error!, style: const TextStyle(color: Colors.red)))
                      : RefreshIndicator(
                          onRefresh: _cargar,
                          child: _notificaciones.isEmpty
                              ? ListView(
                                  physics: const AlwaysScrollableScrollPhysics(),
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.symmetric(vertical: 60),
                                      child: Center(
                                        child: Text(
                                          'Sin notificaciones por ahora',
                                          style: TextStyle(color: Colors.grey.shade500, fontSize: 13),
                                        ),
                                      ),
                                    ),
                                  ],
                                )
                              : ListView.builder(
                                  physics: const AlwaysScrollableScrollPhysics(),
                                  padding: EdgeInsets.zero,
                                  itemCount: _notificaciones.length,
                                  itemBuilder: (context, i) => _item(_notificaciones[i]),
                                ),
                        ),
            ),
          ],
        ),
      ),
    );
  }
}
