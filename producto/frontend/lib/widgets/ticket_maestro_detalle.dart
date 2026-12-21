// ============================================================================
// widgets/ticket_maestro_detalle.dart — Patrón "master-detail" de tickets.
//
// "Master" = la lista de tickets (izquierda).
// "Detail" = el detalle del ticket elegido (derecha).
//
// En pantallas anchas los dos se ven al mismo tiempo: al tocar otro ticket
// de la lista, solo cambia el panel derecho (ya no se abre un diálogo
// encima). En pantallas angostas (teléfono o ventana pequeña) no caben los
// dos, así que se muestra solo la lista y el detalle se abre como antes,
// con showTicketDetailDialog.
// ============================================================================

import 'package:flutter/material.dart';
import '../models/ticket.dart';
import '../services/ticket_service.dart';
import '../utils/brand_colors.dart';
import '../utils/sla.dart';
import '../utils/ticket_style.dart';
import 'app_shell.dart';
import 'ticket_detail_dialog.dart';

/// Ancho mínimo del ÁREA DE CONTENIDO (sin contar el menú lateral) para
/// mostrar lista y detalle lado a lado.
const double kAnchoMaestroDetalle = 1000;

/// Dice si, con el tamaño actual de la ventana, se usa master-detail.
/// Se calcula igual que el AppShell: si hay menú lateral, se le restan
/// sus 232 px al ancho de la ventana.
bool usaMaestroDetalle(BuildContext context) {
  final ancho = MediaQuery.of(context).size.width;
  final anchoContenido = ancho >= kAnchoMenuLateral ? ancho - 232 : ancho;
  return anchoContenido >= kAnchoMaestroDetalle;
}

/// Dice si la lista debe usar tarjetas compactas en vez de filas anchas
/// tipo tabla: cuando está al lado del detalle ([maestro]) o cuando la
/// pantalla es angosta (teléfono), donde la fila ancha no cabe.
bool usaFilaCompacta(BuildContext context, bool maestro) {
  return maestro || MediaQuery.of(context).size.width < 700;
}

class TicketMaestroDetalle extends StatelessWidget {
  /// Construye la lista (master). Recibe `maestro`: true cuando se está
  /// mostrando al lado del detalle, para que la lista use su versión
  /// compacta (tarjetas en vez de filas anchas tipo tabla).
  final Widget Function(bool maestro) lista;

  /// Ticket que se muestra a la derecha (null = ninguno).
  final Ticket? seleccionado;

  final bool allowEdit;
  final List<TecnicoResumen> tecnicos;
  final void Function(Ticket actualizado)? onUpdated;

  const TicketMaestroDetalle({
    super.key,
    required this.lista,
    required this.seleccionado,
    this.allowEdit = false,
    this.tecnicos = const [],
    this.onUpdated,
  });

  @override
  Widget build(BuildContext context) {
    if (!usaMaestroDetalle(context)) return lista(false);

    final anchoContenido = MediaQuery.of(context).size.width - 232;
    // La lista ocupa ~40 % del ancho, pero nunca menos de 380 ni más de 500 px.
    final anchoLista = (anchoContenido * 0.4).clamp(380.0, 500.0).toDouble();
    final ticket = seleccionado;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(width: anchoLista, child: lista(true)),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(0, 16, 16, 16),
            child: ticket == null
                ? _buildSinSeleccion()
                : TicketDetailPanel(
                    // La key hace que, al cambiar de ticket, el detalle se
                    // cree de nuevo y cargue los comentarios del nuevo.
                    key: ValueKey(ticket.id),
                    ticket: ticket,
                    allowEdit: allowEdit,
                    tecnicos: tecnicos,
                    onUpdated: onUpdated,
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildSinSeleccion() {
    return Container(
      decoration: BoxDecoration(color: BrandColors.surface, borderRadius: BorderRadius.circular(20)),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.confirmation_number_outlined, size: 44, color: BrandColors.slateLight),
          const SizedBox(height: 12),
          Text('Selecciona un ticket de la lista para ver su detalle',
              style: TextStyle(color: BrandColors.text, fontSize: 14)),
        ],
      ),
    );
  }
}

/// Fila compacta de la lista (master). Está pensada para leerse "de un
/// vistazo", de arriba hacia abajo y por orden de importancia:
///
///   ▌ Título del ticket (lo más grande)              ● Estado
///   ▌ ⚑ Prioridad     ⏱ SLA (vencido / a tiempo)
///   ▌ #13 · Solicitante · 👤 Técnico   (lo menos importante, en gris)
///
/// La franja de color a la izquierda es la PRIORIDAD: así, sin leer nada,
/// los críticos (rojo) y altos (naranja) saltan a la vista en la lista.
class TicketFilaCompacta extends StatelessWidget {
  final Ticket ticket;
  final bool seleccionado;
  final VoidCallback onTap;

  const TicketFilaCompacta({super.key, required this.ticket, required this.seleccionado, required this.onTap});

  /// Ícono según el veredicto del SLA, para que se entienda sin leer.
  IconData _iconoSla(String texto) {
    final t = texto.toLowerCase();
    if (t.contains('vencido') || t.contains('fuera')) return Icons.error_outline;
    if (t.contains('tiempo') || t.contains('cumpl')) return Icons.check_circle_outline;
    return Icons.schedule;
  }

  /// Dato con ícono y color (prioridad y SLA).
  Widget _dato(IconData icono, String texto, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icono, size: 15, color: color),
        const SizedBox(width: 4),
        Text(texto, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: color)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final sla = Sla.estadoResumen(ticket);
    final colorPrioridad = priorityColor(ticket.prioridad);
    final colorEstado = statusColor(ticket.estado);
    // Texto del estado un poco más oscuro que su color, para que se lea
    // bien (el gris claro de "Abierto" casi no se veía).
    final textoEstado = Color.lerp(colorEstado, Colors.black, 0.35)!;
    final gris = TextStyle(fontSize: 12, color: Colors.grey.shade600);

    return Material(
      // Ticket elegido: fondo naranja suave.
      color: seleccionado ? BrandColors.orange.withOpacity(0.10) : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Franja de prioridad (siempre visible).
              Container(width: 5, color: colorPrioridad),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 1) Título + estado
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Text(
                              ticket.titulo,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: BrandColors.text, height: 1.3),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(color: colorEstado.withOpacity(0.15), borderRadius: BorderRadius.circular(20)),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(width: 7, height: 7, decoration: BoxDecoration(color: colorEstado, shape: BoxShape.circle)),
                                const SizedBox(width: 6),
                                Text(ticket.estado, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: textoEstado)),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      // 2) Prioridad + SLA (lo que define la urgencia)
                      Wrap(
                        spacing: 16,
                        runSpacing: 4,
                        children: [
                          _dato(Icons.flag_outlined, ticket.prioridad, colorPrioridad),
                          _dato(_iconoSla(sla.texto), sla.texto, sla.color),
                        ],
                      ),
                      const SizedBox(height: 8),
                      // 3) Datos de referencia, en gris
                      Row(
                        children: [
                          Text('#${ticket.id}', style: gris.copyWith(fontWeight: FontWeight.w700)),
                          Text('  ·  ', style: gris),
                          Flexible(child: Text(ticket.solicitadoPorNombre, overflow: TextOverflow.ellipsis, style: gris)),
                          Text('  ·  ', style: gris),
                          Icon(Icons.person_outline, size: 14, color: Colors.grey.shade600),
                          const SizedBox(width: 3),
                          Flexible(
                            child: Text(ticket.tecnicoAsignadoNombre ?? 'Sin asignar', overflow: TextOverflow.ellipsis, style: gris),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
