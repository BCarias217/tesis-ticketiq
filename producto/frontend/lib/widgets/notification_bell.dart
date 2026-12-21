// ============================================================================
// widgets/notification_bell.dart — La campanita de notificaciones real.
//
// Reemplaza al ícono "de mentiras" que solo mostraba tickets críticos.
// Este widget:
//  1) Al aparecer en pantalla, pregunta al backend cuántas notificaciones
//     sin leer tiene el usuario (para el numerito rojo).
//  2) Se conecta a Socket.IO (SocketService) y escucha notificaciones
//     nuevas EN VIVO — cuando llega una, sube el contador solo, sin que
//     el usuario tenga que recargar la página.
//  3) Al tocar la campana, abre un panel con la lista completa (pidiéndola
//     al backend en ese momento) y permite marcar como leídas.
//
// Se puede reutilizar en cualquier pantalla (usuario, técnico, admin)
// simplemente poniendo <NotificationBell /> donde antes iba el ícono viejo.
// ============================================================================

import 'dart:async';
import 'package:flutter/material.dart';
import '../models/notificacion.dart';
import '../services/notificacion_service.dart';
import '../services/socket_service.dart';
import '../utils/brand_colors.dart';
import '../utils/ticket_style.dart';

class NotificationBell extends StatefulWidget {
  /// Se llama cuando el usuario toca una notificación que está ligada a
  /// un ticket (ticket_id no nulo). Quien use este widget decide qué
  /// hacer con ese id — normalmente, abrir el detalle de ese ticket.
  final void Function(int ticketId)? onAbrirTicket;

  const NotificationBell({super.key, this.onAbrirTicket});

  @override
  State<NotificationBell> createState() => _NotificationBellState();
}

class _NotificationBellState extends State<NotificationBell> {
  // LayerLink + OverlayEntry es la forma "manual" de Flutter de mostrar
  // un panel flotante pegado a un botón (como un menú desplegable), pero
  // con control total sobre lo que va adentro — a diferencia de
  // PopupMenuButton, que es más rígido para listas con botones propios
  // como "marcar como leída".
  final _layerLink = LayerLink();
  OverlayEntry? _overlayEntry;
  StreamSubscription<Map<String, dynamic>>? _socketSub;

  int _noLeidas = 0;
  List<Notificacion> _notificaciones = [];
  bool _cargandoLista = false;

  @override
  void initState() {
    super.initState();
    _cargarContador();

    SocketService.instance.connect();
    _socketSub = SocketService.instance.notificaciones.listen((data) {
      // Llegó una notificación nueva en tiempo real: sumamos 1 al
      // contador y la agregamos arriba de la lista (por si el panel ya
      // se había abierto antes y la lista está en memoria).
      final nueva = Notificacion.fromJson(data);
      setState(() {
        _noLeidas++;
        _notificaciones = [nueva, ..._notificaciones];
      });
      // IMPORTANTE: el panel desplegable (_overlayEntry) vive "fuera" del
      // árbol normal de esta pantalla (lo mete un Overlay aparte), así que
      // un setState() normal NO lo redibuja solo. Hay que avisarle a mano
      // con markNeedsBuild() cada vez que algo que él muestra cambió.
      _overlayEntry?.markNeedsBuild();
    });
  }

  @override
  void dispose() {
    _socketSub?.cancel();
    _quitarOverlay();
    super.dispose();
  }

  Future<void> _cargarContador() async {
    try {
      final total = await NotificacionService.contadorNoLeidas();
      if (mounted) setState(() => _noLeidas = total);
    } catch (_) {
      // Silencioso: si falla, la campana simplemente se queda sin numerito.
    }
  }

  Future<void> _cargarLista() async {
    setState(() => _cargandoLista = true);
    // El panel ya pudo haberse insertado con el spinner encendido; esto
    // fuerza a que lo pinte de una vez con ese estado inicial.
    _overlayEntry?.markNeedsBuild();
    try {
      final lista = await NotificacionService.listar();
      if (mounted) setState(() => _notificaciones = lista);
    } catch (_) {
      // Silencioso.
    } finally {
      if (mounted) setState(() => _cargandoLista = false);
      // Aquí estaba el bug: sin esta línea, cuando terminaba de cargar
      // (bien o mal) el panel se quedaba congelado mostrando el spinner
      // para siempre, aunque _cargandoLista ya fuera false por dentro.
      _overlayEntry?.markNeedsBuild();
    }
  }

  void _alternarPanel() {
    if (_overlayEntry != null) {
      _quitarOverlay();
      return;
    }
    _cargarLista();
    _overlayEntry = _crearOverlay();
    Overlay.of(context).insert(_overlayEntry!);
  }

  void _quitarOverlay() {
    _overlayEntry?.remove();
    _overlayEntry = null;
  }

  Future<void> _tocarNotificacion(Notificacion n) async {
    if (!n.leida) {
      // Se actualiza la pantalla al instante (sin esperar al backend),
      // y de todas formas se manda el PATCH para que quede guardado.
      setState(() {
        _noLeidas = (_noLeidas - 1).clamp(0, 999999);
        _notificaciones = _notificaciones.map((x) => x.id == n.id ? x.copyConLeida(true) : x).toList();
      });
      try {
        await NotificacionService.marcarLeida(n.id);
      } catch (_) {
        // Si falla, no revertimos: no vale la pena complicar la UI por
        // esto, la próxima vez que se abra el panel se corrige solo.
      }
    }
    _quitarOverlay();
    if (n.ticketId != null) {
      widget.onAbrirTicket?.call(n.ticketId!);
    }
  }

  Future<void> _marcarTodasLeidas() async {
    setState(() {
      _noLeidas = 0;
      _notificaciones = _notificaciones.map((n) => n.copyConLeida(true)).toList();
    });
    _overlayEntry?.markNeedsBuild();
    try {
      await NotificacionService.marcarTodasLeidas();
    } catch (_) {}
  }

  OverlayEntry _crearOverlay() {
    return OverlayEntry(
      builder: (overlayContext) => Stack(
        children: [
          // Una capa invisible que cubre toda la pantalla: tocar fuera
          // del panel lo cierra, igual que cualquier menú desplegable.
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: _quitarOverlay,
            ),
          ),
          CompositedTransformFollower(
            link: _layerLink,
            showWhenUnlinked: false,
            targetAnchor: Alignment.bottomRight,
            followerAnchor: Alignment.topRight,
            offset: const Offset(0, 8),
            child: Material(
              elevation: 8,
              borderRadius: BorderRadius.circular(12),
              color: BrandColors.surface,
              child: SizedBox(
                width: 320,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 420),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
                        child: Row(
                          children: [
                            Text('Notificaciones', style: TextStyle(fontWeight: FontWeight.bold, color: BrandColors.text)),
                            const Spacer(),
                            if (_notificaciones.any((n) => !n.leida))
                              TextButton(
                                onPressed: _marcarTodasLeidas,
                                child: const Text('Marcar todas', style: TextStyle(fontSize: 12)),
                              ),
                          ],
                        ),
                      ),
                      const Divider(height: 1),
                      Flexible(
                        child: _cargandoLista
                            ? const Padding(
                                padding: EdgeInsets.all(24),
                                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                              )
                            : _notificaciones.isEmpty
                                ? Padding(
                                    padding: const EdgeInsets.all(24),
                                    child: Center(
                                      child: Text('Sin notificaciones por ahora', style: TextStyle(color: Colors.grey.shade600, fontSize: 12.5)),
                                    ),
                                  )
                                : ListView.builder(
                                    shrinkWrap: true,
                                    padding: EdgeInsets.zero,
                                    itemCount: _notificaciones.length,
                                    itemBuilder: (context, i) => _itemNotificacion(_notificaciones[i]),
                                  ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _itemNotificacion(Notificacion n) {
    return InkWell(
      onTap: () => _tocarNotificacion(n),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: n.leida ? BrandColors.surface : BrandColors.orange.withValues(alpha: 0.06),
          border: Border(bottom: BorderSide(color: BrandColors.divider)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!n.leida)
              Container(
                margin: const EdgeInsets.only(top: 5, right: 8),
                width: 7,
                height: 7,
                decoration: const BoxDecoration(color: BrandColors.orange, shape: BoxShape.circle),
              )
            else
              const SizedBox(width: 15),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    n.titulo,
                    style: TextStyle(fontSize: 12.5, fontWeight: n.leida ? FontWeight.normal : FontWeight.bold, color: BrandColors.text),
                  ),
                  if (n.mensaje != null && n.mensaje!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(n.mensaje!, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600)),
                  ],
                  // Versión compacta del mismo recuadro de comentario que
                  // se ve completo en la pestaña de Notificaciones (ver
                  // notificaciones_tab.dart): aquí va con maxLines: 2 y
                  // letra más chica porque este panel flotante es angosto
                  // (320px) y no debe crecer sin control — para ver el
                  // comentario completo, la persona toca la notificación
                  // y se abre el ticket.
                  if (n.comentario != null && n.comentario!.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                      decoration: BoxDecoration(
                        color: BrandColors.field,
                        borderRadius: BorderRadius.circular(5),
                        border: const Border(left: BorderSide(color: BrandColors.orange, width: 3)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${n.comentarioAutor ?? 'Alguien'} comentó:',
                            style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: BrandColors.text),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            n.comentario!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 11, color: Colors.grey.shade800),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 3),
                  Text(formatFecha(n.creadoEn), style: TextStyle(fontSize: 10, color: Colors.grey.shade500)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return CompositedTransformTarget(
      link: _layerLink,
      child: Tooltip(
        message: 'Notificaciones',
        child: InkWell(
          borderRadius: BorderRadius.circular(21),
          onTap: _alternarPanel,
          child: Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: BrandColors.slateDark.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(21),
            ),
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                Icon(Icons.notifications_none, color: BrandColors.text, size: 20),
                if (_noLeidas > 0)
                  Positioned(
                    top: 4,
                    right: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                      decoration: BoxDecoration(color: Colors.red, borderRadius: BorderRadius.circular(8)),
                      constraints: const BoxConstraints(minWidth: 15),
                      child: Text(
                        '$_noLeidas',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}