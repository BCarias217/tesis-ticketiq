// ============================================================================
// widgets/solicitudes_ayuda_panel.dart — Tarjeta "Te pidieron ayuda"
//
// Se muestra arriba de la pestaña Tickets del panel del técnico. Lista
// las invitaciones de ayuda PENDIENTES que otros técnicos le enviaron, con
// los botones Aceptar / Rechazar. Si no hay ninguna, no ocupa espacio
// (devuelve un SizedBox.shrink(), que es un widget "vacío").
//
// Se actualiza sola en tiempo real: escucha las notificaciones que llegan
// por Socket.IO y, si alguna es de tipo 'ayuda_solicitada', vuelve a pedir
// la lista al backend, sin que el técnico tenga que recargar la página.
// ============================================================================

import 'dart:async';
import 'package:flutter/material.dart';
import '../models/solicitud_ayuda.dart';
import '../services/ayuda_service.dart';
import '../services/socket_service.dart';
import '../utils/brand_colors.dart';
import '../utils/ticket_style.dart';

class SolicitudesAyudaPanel extends StatefulWidget {
  /// Se llama cuando el técnico acepta una invitación, para que la
  /// pantalla que contiene este panel recargue su lista de tickets (el
  /// ticket aceptado ahora aparece en "Mis asignados").
  final VoidCallback? onAceptada;

  const SolicitudesAyudaPanel({super.key, this.onAceptada});

  @override
  State<SolicitudesAyudaPanel> createState() => _SolicitudesAyudaPanelState();
}

class _SolicitudesAyudaPanelState extends State<SolicitudesAyudaPanel> {
  List<SolicitudAyuda> _pendientes = [];
  // Guarda el id de la invitación que se está respondiendo, para
  // desactivar SOLO sus botones mientras espera al backend.
  int? _respondiendoId;
  StreamSubscription<Map<String, dynamic>>? _socketSub;

  @override
  void initState() {
    super.initState();
    _cargar();
    SocketService.instance.connect();
    _socketSub = SocketService.instance.notificaciones.listen((data) {
      if (data['tipo'] == 'ayuda_solicitada') _cargar();
    });
  }

  @override
  void dispose() {
    _socketSub?.cancel();
    super.dispose();
  }

  Future<void> _cargar() async {
    try {
      final lista = await AyudaService.pendientes();
      if (mounted) setState(() => _pendientes = lista);
    } catch (_) {
      // Silencioso: si falla, simplemente no se muestra la tarjeta.
    }
  }

  Future<void> _responder(SolicitudAyuda s, bool aceptar) async {
    setState(() => _respondiendoId = s.id);
    try {
      await AyudaService.responder(s.id, aceptar);
      if (!mounted) return;
      setState(() => _pendientes = _pendientes.where((p) => p.id != s.id).toList());
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(aceptar
            ? 'Te uniste al ticket #${s.ticketId}. Ya aparece en "Mis asignados".'
            : 'Rechazaste la solicitud del ticket #${s.ticketId}.'),
      ));
      if (aceptar) widget.onAceptada?.call();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => _respondiendoId = null);
    }
  }

  Widget _fila(SolicitudAyuda s) {
    final ocupado = _respondiendoId == s.id;
    final prioridad = s.ticketPrioridad;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 16,
            backgroundColor: BrandColors.orange.withValues(alpha: 0.15),
            child: const Icon(Icons.support_agent, size: 18, color: BrandColors.orange),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('#${s.ticketId} ${s.ticketTitulo ?? ''}',
                        style: TextStyle(fontWeight: FontWeight.bold, color: BrandColors.text)),
                    if (prioridad != null)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: priorityColor(prioridad).withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(prioridad,
                            style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: priorityColor(prioridad))),
                      ),
                  ],
                ),
                const SizedBox(height: 2),
                Text('${s.solicitadoPorNombre} te pide apoyo · ${formatFecha(s.creadoEn)}',
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                if (s.mensaje != null && s.mensaje!.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text('"${s.mensaje}"', style: TextStyle(fontSize: 12.5, fontStyle: FontStyle.italic, color: BrandColors.text)),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            onPressed: ocupado ? null : () => _responder(s, false),
            child: const Text('Rechazar'),
          ),
          const SizedBox(width: 8),
          FilledButton.icon(
            onPressed: ocupado ? null : () => _responder(s, true),
            style: FilledButton.styleFrom(backgroundColor: BrandColors.orange, foregroundColor: Colors.white),
            icon: ocupado
                ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.check, size: 18),
            label: const Text('Aceptar'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_pendientes.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      decoration: BoxDecoration(
        color: BrandColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: BrandColors.orange, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.handshake_outlined, color: BrandColors.orange),
              const SizedBox(width: 8),
              Text('Te pidieron ayuda (${_pendientes.length})',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: BrandColors.text)),
            ],
          ),
          const SizedBox(height: 4),
          for (var i = 0; i < _pendientes.length; i++) ...[
            if (i > 0) const Divider(height: 1),
            _fila(_pendientes[i]),
          ],
        ],
      ),
    );
  }
}
