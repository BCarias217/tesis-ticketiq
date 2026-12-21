import 'dart:async';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/archivo_adjunto.dart';
import '../models/comentario.dart';
import '../models/solicitud_ayuda.dart';
import '../models/usuario.dart';
import '../models/ticket.dart';
import '../services/api_client.dart';
import '../services/ayuda_service.dart';
import '../services/foto_service.dart';
import '../services/session.dart';
import '../services/socket_service.dart';
import '../services/ticket_comment_service.dart';
import '../services/ticket_service.dart';
import '../utils/brand_colors.dart';
import '../utils/sla.dart';
import '../utils/ticket_style.dart';
import 'avatar_usuario.dart';

const List<String> kEstados = ['Abierto', 'En progreso', 'Resuelto'];

Future<void> showTicketDetailDialog(
  BuildContext context,
  Ticket ticket, {
  bool allowEdit = false,
  List<TecnicoResumen> tecnicos = const [],
  void Function(Ticket actualizado)? onUpdated,
}) {
  return showDialog(
    context: context,
    builder: (context) => _TicketDetailDialog(
      ticket: ticket,
      allowEdit: allowEdit,
      tecnicos: tecnicos,
      onUpdated: onUpdated,
    ),
  );
}

/// Versión "incrustada" del detalle de ticket, para el patrón
/// master-detail: en vez de abrirse como ventana flotante (diálogo), se
/// dibuja dentro del panel derecho de la pantalla, al lado de la lista.
/// Por dentro usa EXACTAMENTE el mismo widget que el diálogo, así que
/// tiene las mismas funciones (estado, comentarios, archivos, ayuda...).
///
/// Ojo: quien lo use debe ponerle `key: ValueKey(ticket.id)`. La "key" le
/// dice a Flutter que, si cambia el ticket seleccionado, tiene que crear
/// el detalle desde cero (y volver a cargar sus comentarios y archivos)
/// en vez de reciclar el del ticket anterior.
class TicketDetailPanel extends StatelessWidget {
  final Ticket ticket;
  final bool allowEdit;
  final List<TecnicoResumen> tecnicos;
  final void Function(Ticket actualizado)? onUpdated;

  const TicketDetailPanel({
    super.key,
    required this.ticket,
    this.allowEdit = false,
    this.tecnicos = const [],
    this.onUpdated,
  });

  @override
  Widget build(BuildContext context) {
    return _TicketDetailDialog(
      ticket: ticket,
      allowEdit: allowEdit,
      tecnicos: tecnicos,
      onUpdated: onUpdated,
      embebido: true,
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final String text;
  const _SectionLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10, top: 4),
      child: Text(
        text,
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: BrandColors.orange, letterSpacing: 0.6),
      ),
    );
  }
}

class _TicketDetailDialog extends StatefulWidget {
  final Ticket ticket;
  final bool allowEdit;
  final List<TecnicoResumen> tecnicos;
  final void Function(Ticket actualizado)? onUpdated;

  /// true = se dibuja dentro de la pantalla (TicketDetailPanel) y no
  /// como diálogo flotante. Cambia solo el "marco": sin botón de cerrar
  /// y con el tamaño que le dé el panel.
  final bool embebido;

  const _TicketDetailDialog({
    required this.ticket,
    required this.allowEdit,
    required this.tecnicos,
    this.onUpdated,
    this.embebido = false,
  });

  @override
  State<_TicketDetailDialog> createState() => _TicketDetailDialogState();
}

class _TicketDetailDialogState extends State<_TicketDetailDialog> {
  late Ticket _ticket;
  bool _loadingEstado = false;
  String? _error;

  List<Comentario> _comentarios = [];
  bool _loadingComentarios = true;
  final _mensajeController = TextEditingController();
  final _comentariosScroll = ScrollController();
  bool _enviandoComentario = false;

  List<ArchivoAdjunto> _archivos = [];
  bool _loadingArchivos = true;
  bool _subiendoArchivo = false;

  // Módulo de ayuda: técnicos de apoyo del ticket (aceptados y pendientes).
  List<SolicitudAyuda> _colaboradores = [];
  bool _loadingColaboradores = true;

  // Guarda la "suscripción" al stream de notificaciones en tiempo real,
  // para poder cancelarla cuando se cierre este diálogo (si no la
  // cancelamos, seguiría escuchando notificaciones de un ticket que el
  // usuario ya ni siquiera tiene abierto en pantalla).
  StreamSubscription<Map<String, dynamic>>? _socketSub;

  @override
  void initState() {
    super.initState();
    _ticket = widget.ticket;
    _cargarComentarios();
    _cargarArchivos();
    _cargarColaboradores();

    // Se asegura de que el socket esté conectado (si ya lo estaba, esta
    // llamada no hace nada) y empieza a escuchar notificaciones. Cada vez
    // que llega una, se revisa si es de ESTE ticket en particular — si es
    // así, se vuelven a cargar los comentarios para que aparezca el nuevo
    // sin que el usuario tenga que cerrar y volver a abrir el ticket.
    SocketService.instance.connect();
    _socketSub = SocketService.instance.notificaciones.listen((data) {
      final ticketId = data['ticket_id'];
      if (ticketId != null && int.tryParse(ticketId.toString()) == _ticket.id) {
        _cargarComentarios();
        _cargarColaboradores();
      }
    });
  }

  @override
  void dispose() {
    _socketSub?.cancel();
    _mensajeController.dispose();
    _comentariosScroll.dispose();
    super.dispose();
  }

  Future<void> _cargarComentarios() async {
    setState(() => _loadingComentarios = true);
    try {
      final comentarios = await TicketCommentService.listarComentarios(_ticket.id);
      setState(() => _comentarios = comentarios);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_comentariosScroll.hasClients) {
          _comentariosScroll.jumpTo(_comentariosScroll.position.maxScrollExtent);
        }
      });
    } catch (_) {
      // Silencioso: la sección de comentarios no es crítica para ver el ticket.
    } finally {
      if (mounted) setState(() => _loadingComentarios = false);
    }
  }

  Future<void> _cargarArchivos() async {
    setState(() => _loadingArchivos = true);
    try {
      final archivos = await TicketCommentService.listarArchivos(_ticket.id);
      setState(() => _archivos = archivos);
    } catch (_) {
      // Silencioso.
    } finally {
      if (mounted) setState(() => _loadingArchivos = false);
    }
  }

  Future<void> _enviarMensaje() async {
    final texto = _mensajeController.text.trim();
    if (texto.isEmpty) return;
    setState(() => _enviandoComentario = true);
    try {
      final comentario = await TicketCommentService.enviarComentario(_ticket.id, texto);
      setState(() {
        _comentarios = [..._comentarios, comentario];
        _mensajeController.clear();
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_comentariosScroll.hasClients) {
          _comentariosScroll.animateTo(
            _comentariosScroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
          );
        }
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
      }
    } finally {
      if (mounted) setState(() => _enviandoComentario = false);
    }
  }

  /// Envía una foto al chat del ticket. Si hay texto escrito en la caja
  /// de mensaje, se manda como "pie de foto" junto con la imagen.
  Future<void> _enviarFoto() async {
    final elegidas = await FotoService.elegirImagenes();
    if (elegidas.isEmpty) return;
    setState(() => _enviandoComentario = true);
    try {
      final comentario = await FotoService.enviarFotoComentario(_ticket.id, elegidas.first, mensaje: _mensajeController.text);
      setState(() {
        _comentarios = [..._comentarios, comentario];
        _mensajeController.clear();
      });
      // La foto también queda como archivo adjunto del ticket.
      _cargarArchivos();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_comentariosScroll.hasClients) {
          _comentariosScroll.animateTo(
            _comentariosScroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
          );
        }
      });
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => _enviandoComentario = false);
    }
  }

  /// Muestra la foto en grande, encima de todo.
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
              child: IconButton(
                onPressed: () => Navigator.pop(ctx),
                icon: const Icon(Icons.close, color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _subirArchivo() async {
    final resultado = await FilePicker.platform.pickFiles(
      withData: true,
      type: FileType.custom,
      allowedExtensions: ['jpg', 'jpeg', 'png', 'gif', 'webp', 'pdf', 'doc', 'docx', 'xls', 'xlsx', 'txt'],
    );
    if (resultado == null || resultado.files.isEmpty) return;
    final archivo = resultado.files.first;
    if (archivo.bytes == null) return;

    setState(() => _subiendoArchivo = true);
    try {
      final adjunto = await TicketCommentService.subirArchivo(_ticket.id, archivo.bytes!, archivo.name);
      setState(() => _archivos = [..._archivos, adjunto]);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
      }
    } finally {
      if (mounted) setState(() => _subiendoArchivo = false);
    }
  }

  void _abrirArchivo(ArchivoAdjunto archivo) {
    final url = TicketCommentService.urlArchivo(_ticket.id, archivo.id);
    launchUrl(Uri.parse(url), webOnlyWindowName: '_blank');
  }

  Future<void> _cambiarEstado(String estado) async {
    setState(() {
      _loadingEstado = true;
      _error = null;
    });
    try {
      final actualizado = await TicketService.actualizarEstado(_ticket.id, estado);
      setState(() => _ticket = actualizado);
      widget.onUpdated?.call(actualizado);
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loadingEstado = false);
    }
  }

  Future<void> _asignarTecnico(String tecnicoId) async {
    setState(() {
      _loadingEstado = true;
      _error = null;
    });
    try {
      final actualizado = await TicketService.asignar(_ticket.id, tecnicoId);
      setState(() => _ticket = actualizado);
      widget.onUpdated?.call(actualizado);
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loadingEstado = false);
    }
  }

  // ---------------------------------------------------------------------
  // Módulo de ayuda entre técnicos
  // ---------------------------------------------------------------------

  Future<void> _cargarColaboradores() async {
    try {
      final lista = await AyudaService.listarColaboradores(_ticket.id);
      if (mounted) setState(() => _colaboradores = lista);
    } catch (_) {
      // Silencioso: si la migración aún no se corrió, la sección queda vacía.
    } finally {
      if (mounted) setState(() => _loadingColaboradores = false);
    }
  }

  String? get _miId => AppSession.usuario?.id;
  bool get _soyAdmin => AppSession.usuario?.rol == UserRole.administrador;

  /// ¿Puedo pedir ayuda en este ticket? Igual que en el backend: el
  /// técnico asignado, un colaborador aceptado o un administrador, y solo
  /// mientras el ticket siga abierto o en progreso.
  bool get _puedePedirAyuda {
    if (!widget.allowEdit) return false;
    if (_ticket.estado == 'Resuelto' || _ticket.estado == 'Cerrado') return false;
    final soyAsignado = _ticket.tecnicoAsignadoId != null && _ticket.tecnicoAsignadoId == _miId;
    final soyColaborador = _colaboradores.any((c) => c.esAceptada && c.tecnicoId == _miId);
    return _soyAdmin || soyAsignado || soyColaborador;
  }

  bool _puedeQuitar(SolicitudAyuda c) {
    if (!widget.allowEdit) return false;
    return _soyAdmin || _ticket.tecnicoAsignadoId == _miId || c.tecnicoId == _miId;
  }

  Future<void> _quitarColaborador(SolicitudAyuda c) async {
    final esYo = c.tecnicoId == _miId;
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(esYo ? 'Salir del ticket' : (c.esPendiente ? 'Cancelar invitación' : 'Quitar colaborador')),
        content: Text(esYo
            ? '¿Seguro que quieres dejar de apoyar este ticket?'
            : '¿Quitar a ${c.tecnicoNombre} del equipo de apoyo?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('No')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Sí')),
        ],
      ),
    );
    if (confirmar != true) return;
    try {
      await AyudaService.quitar(_ticket.id, c.id);
      await _cargarColaboradores();
      // Si me salí yo mismo, ya no tengo permiso sobre el ticket: se
      // cierra el diálogo y se avisa a la pantalla para que recargue.
      if (esYo && mounted) {
        widget.onUpdated?.call(_ticket);
        // Incrustado no hay diálogo que cerrar: la pantalla recarga la
        // lista y el ticket desaparece solo.
        if (!widget.embebido) Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  /// Abre la ventanita para elegir a qué técnico pedirle ayuda.
  Future<void> _abrirPedirAyuda() async {
    // Si la pantalla no pasó la lista de técnicos, se pide al backend.
    var tecnicos = widget.tecnicos;
    if (tecnicos.isEmpty) {
      try {
        tecnicos = await TicketService.listarTecnicos();
      } catch (_) {}
    }
    // Se quitan: yo mismo, el asignado y quienes ya están en el equipo.
    final yaEstan = _colaboradores.map((c) => c.tecnicoId).toSet();
    final disponibles = tecnicos
        .where((t) => t.id != _miId && t.id != _ticket.tecnicoAsignadoId && !yaEstan.contains(t.id))
        .toList();
    if (!mounted) return;
    if (disponibles.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No hay más técnicos disponibles para invitar')),
      );
      return;
    }

    String? elegido;
    final mensajeCtrl = TextEditingController();
    bool enviando = false;
    String? errorDialogo;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        // StatefulBuilder permite usar setState DENTRO de un diálogo
        // (que es otro "árbol" de widgets, separado de esta pantalla).
        builder: (ctx, setStateDialogo) => AlertDialog(
          title: const Text('Pedir ayuda a otro técnico'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: elegido,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Técnico de apoyo', border: OutlineInputBorder()),
                  items: disponibles.map((t) => DropdownMenuItem(value: t.id, child: Text(t.nombre))).toList(),
                  onChanged: (v) => setStateDialogo(() => elegido = v),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: mensajeCtrl,
                  maxLines: 3,
                  maxLength: 500,
                  decoration: const InputDecoration(
                    labelText: '¿En qué necesitas ayuda? (opcional)',
                    border: OutlineInputBorder(),
                  ),
                ),
                if (errorDialogo != null)
                  Text(errorDialogo!, style: const TextStyle(color: Colors.red, fontSize: 12)),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: enviando ? null : () => Navigator.pop(ctx), child: const Text('Cancelar')),
            FilledButton.icon(
              onPressed: (elegido == null || enviando)
                  ? null
                  : () async {
                      setStateDialogo(() {
                        enviando = true;
                        errorDialogo = null;
                      });
                      try {
                        await AyudaService.solicitar(_ticket.id, elegido!, mensajeCtrl.text);
                        if (ctx.mounted) Navigator.pop(ctx);
                        await _cargarColaboradores();
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Solicitud de ayuda enviada')),
                          );
                        }
                      } catch (e) {
                        setStateDialogo(() {
                          enviando = false;
                          errorDialogo = e.toString();
                        });
                      }
                    },
              icon: const Icon(Icons.send, size: 18),
              label: const Text('Enviar solicitud'),
            ),
          ],
        ),
      ),
    );
    mensajeCtrl.dispose();
  }

  Widget _chipColaborador(SolicitudAyuda c) {
    final color = c.esPendiente ? Colors.amber.shade800 : BrandColors.orange;
    return Container(
      padding: const EdgeInsets.fromLTRB(4, 4, 6, 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircleAvatar(
            radius: 11,
            backgroundColor: color,
            child: Text(
              c.tecnicoNombre.isNotEmpty ? c.tecnicoNombre[0].toUpperCase() : '?',
              style: const TextStyle(fontSize: 10, color: Colors.white, fontWeight: FontWeight.bold),
            ),
          ),
          const SizedBox(width: 6),
          Text(c.tecnicoNombre, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: BrandColors.text)),
          if (c.esPendiente) ...[
            const SizedBox(width: 6),
            Text('pendiente', style: TextStyle(fontSize: 10.5, fontStyle: FontStyle.italic, color: color)),
          ],
          if (_puedeQuitar(c)) ...[
            const SizedBox(width: 2),
            InkWell(
              onTap: () => _quitarColaborador(c),
              borderRadius: BorderRadius.circular(10),
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: Icon(Icons.close, size: 14, color: Colors.grey.shade600),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _infoRow(String label, String value, {Color? valueColor}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: BrandColors.text, fontWeight: FontWeight.bold, letterSpacing: 0.4)),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(fontSize: 13.5, color: valueColor ?? BrandColors.text, fontWeight: valueColor != null ? FontWeight.bold : FontWeight.normal),
          ),
        ],
      ),
    );
  }

  /// Fila de fecha "con semáforo de SLA": además del valor (o "Pendiente",
  /// igual que _infoRow), agrega un chip de color que dice si ese plazo
  /// de ITIL4/SLA se cumplió, está vencido, o todavía está corriendo bien.
  /// Es el mismo criterio de color que ya usa la tabla "Eficacia por
  /// técnico" del dashboard (admin_panel_screen.dart) — ahí es un
  /// promedio de muchos tickets, acá es el mismo semáforo pero para UN
  /// ticket puntual, que es justo lo que hacía falta para poder decir de
  /// un vistazo "este ticket se está administrando bien" o "este se
  /// atrasó", sin tener que hacer la cuenta a mano con las fechas.
  ///
  /// Los tres casos posibles:
  /// 1) Ya pasó (fechaReal no es null): chip verde "A tiempo" si pasó
  ///    antes del límite, o rojo "Fuera de plazo" si pasó después.
  /// 2) Todavía no pasa, y YA se venció el plazo: chip rojo "Vencido".
  /// 3) Todavía no pasa, pero el plazo sigue corriendo: chip ámbar con la
  ///    fecha límite, para que se vea que va bien encaminado (no es un
  ///    error, es información: "esto vence tal día a tal hora").
  Widget _filaSla({
    required String etiqueta,
    required DateTime? fechaReal,
    required DateTime fechaLimite,
    required bool cumplido,
    required bool vencido,
  }) {
    final String textoChip;
    final Color colorChip;
    if (fechaReal != null) {
      textoChip = cumplido ? 'A tiempo' : 'Fuera de plazo';
      colorChip = cumplido ? Colors.green : Colors.red;
    } else if (vencido) {
      textoChip = 'Vencido';
      colorChip = Colors.red;
    } else {
      textoChip = 'Vence ${formatFecha(fechaLimite)}';
      colorChip = Colors.amber.shade800;
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(etiqueta, style: TextStyle(fontSize: 12, color: BrandColors.text, fontWeight: FontWeight.bold, letterSpacing: 0.4)),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(fechaReal != null ? formatFecha(fechaReal) : 'Pendiente', style: TextStyle(fontSize: 13.5, color: BrandColors.text)),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(color: colorChip.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(8)),
                child: Text(textoChip, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: colorChip)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _chipRow(String label, String value, Color color) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: BrandColors.text, fontWeight: FontWeight.bold, letterSpacing: 0.4)),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(8)),
            child: Text(value, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: color)),
          ),
        ],
      ),
    );
  }

  Widget _personaRow(String label, String nombre) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: BrandColors.text, fontWeight: FontWeight.bold, letterSpacing: 0.4)),
          const SizedBox(height: 6),
          Row(
            children: [
              CircleAvatar(
                radius: 11,
                backgroundColor: BrandColors.orange,
                child: Text(nombre.isNotEmpty ? nombre[0].toUpperCase() : '?', style: const TextStyle(fontSize: 10, color: Colors.white, fontWeight: FontWeight.bold)),
              ),
              const SizedBox(width: 8),
              Flexible(child: Text(nombre, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: BrandColors.text))),
            ],
          ),
        ],
      ),
    );
  }

  Widget _estadoPillHeader(String estado) {
    final color = statusColor(estado);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(20)),
      child: Text(estado, style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: color)),
    );
  }

  IconData _iconoArchivo(ArchivoAdjunto archivo) {
    if (archivo.esImagen) return Icons.image_outlined;
    if (archivo.mimeType == 'application/pdf') return Icons.picture_as_pdf_outlined;
    return Icons.insert_drive_file_outlined;
  }

  Widget _archivoChip(ArchivoAdjunto archivo) {
    final url = TicketCommentService.urlArchivo(_ticket.id, archivo.id);
    return InkWell(
      onTap: () => _abrirArchivo(archivo),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: 96,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: BrandColors.background,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.black.withValues(alpha: 0.06)),
        ),
        child: Column(
          children: [
            SizedBox(
              height: 56,
              width: 80,
              child: archivo.esImagen
                  ? ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: Image.network(url, fit: BoxFit.cover, errorBuilder: (_, _, _) => Icon(_iconoArchivo(archivo), color: BrandColors.text)),
                    )
                  : Icon(_iconoArchivo(archivo), size: 32, color: BrandColors.text),
            ),
            const SizedBox(height: 4),
            Text(
              archivo.nombreOriginal,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 10, color: BrandColors.text),
            ),
          ],
        ),
      ),
    );
  }

  Widget _comentarioBurbuja(Comentario comentario) {
    final esPropio = comentario.usuarioId == AppSession.usuario?.id;
    final bubble = Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      constraints: const BoxConstraints(maxWidth: 260),
      decoration: BoxDecoration(
        color: esPropio ? BrandColors.slateDark : BrandColors.surface,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 4, offset: const Offset(0, 2))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!esPropio)
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Text(comentario.usuarioNombre, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: BrandColors.orange)),
            ),
          if (comentario.esFoto) ...[
            // Miniatura de la foto; al tocarla se abre en grande.
            Builder(builder: (context) {
              final url = ApiClient.archivoUrl(_ticket.id, comentario.archivoId!);
              return GestureDetector(
                onTap: () => _verFotoGrande(url),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.network(
                    url,
                    width: 220,
                    height: 160,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const SizedBox(
                      width: 220,
                      height: 60,
                      child: Center(child: Icon(Icons.broken_image_outlined)),
                    ),
                  ),
                ),
              );
            }),
            if (comentario.mensaje != '📷 Foto') const SizedBox(height: 6),
          ],
          if (!comentario.esFoto || comentario.mensaje != '📷 Foto')
            Text(comentario.mensaje, style: TextStyle(fontSize: 13, color: esPropio ? Colors.white : BrandColors.text)),
          const SizedBox(height: 3),
          Text(
            formatFecha(comentario.creadoEn),
            style: TextStyle(fontSize: 9.5, color: esPropio ? Colors.white70 : Colors.grey.shade500),
          ),
        ],
      ),
    );
    return Row(
      mainAxisAlignment: esPropio ? MainAxisAlignment.end : MainAxisAlignment.start,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        // Foto de perfil de quien escribió (solo en mensajes de otros).
        if (!esPropio) ...[
          AvatarUsuario(usuarioId: comentario.usuarioId, nombre: comentario.usuarioNombre, radio: 13),
          const SizedBox(width: 6),
        ],
        Flexible(child: bubble),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final ticket = _ticket;
    final screenHeight = MediaQuery.of(context).size.height;
    final screenWidth = MediaQuery.of(context).size.width;
    final anchoAngosto = screenWidth < 820;

    // Lista de técnicos sin repetidos (un mismo id dos veces también hace
    // fallar al DropdownButtonFormField).
    final tecnicosUnicos = {for (final t in widget.tecnicos) t.id: t}.values.toList();

    final infoYArchivos = SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(ticket.titulo, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: BrandColors.text)),
          const SizedBox(height: 16),
          if (ticket.descripcion.isNotEmpty) _infoRow('Descripción', ticket.descripcion),
          Row(
            children: [
              Expanded(child: _chipRow('Categoría', ticket.categoria, BrandColors.text)),
              Expanded(child: _chipRow('Prioridad', ticket.prioridad, priorityColor(ticket.prioridad))),
            ],
          ),
          Row(
            children: [
              Expanded(child: _chipRow('Impacto', ticket.impacto, BrandColors.slateLight)),
              Expanded(child: _chipRow('Urgencia', ticket.urgencia, BrandColors.slateLight)),
            ],
          ),
          _chipRow('Estado', ticket.estado, statusColor(ticket.estado)),
          _personaRow('Solicitado por', ticket.solicitadoPorNombre),
          _personaRow('Técnico asignado', ticket.tecnicoAsignadoNombre ?? 'Sin asignar'),
          Row(
            children: [
              Expanded(child: _infoRow('Apertura', formatFecha(ticket.creadoEn))),
              Expanded(
                child: _filaSla(
                  etiqueta: 'Respuesta',
                  fechaReal: ticket.tiempoRespuesta,
                  fechaLimite: Sla.fechaLimiteRespuesta(ticket),
                  cumplido: Sla.cumplioRespuesta(ticket),
                  vencido: Sla.respuestaVencida(ticket),
                ),
              ),
            ],
          ),
          _filaSla(
            etiqueta: 'Resolución',
            fechaReal: ticket.tiempoResolucion,
            fechaLimite: Sla.fechaLimiteResolucion(ticket),
            cumplido: Sla.cumplioResolucion(ticket),
            vencido: Sla.resolucionVencida(ticket),
          ),

          if (widget.allowEdit) ...[
            const Divider(height: 28),
            const _SectionLabel('CAMBIAR ESTADO'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: kEstados.map((estado) {
                final isSelected = ticket.estado == estado;
                final color = statusColor(estado);
                return GestureDetector(
                  onTap: _loadingEstado ? null : () => _cambiarEstado(estado),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: isSelected ? color : color.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: color),
                    ),
                    child: Text(estado, style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: isSelected ? Colors.white : color)),
                  ),
                );
              }).toList(),
            ),
            if (widget.tecnicos.isNotEmpty) ...[
              const _SectionLabel('TÉCNICO ASIGNADO'),
              DropdownButtonFormField<String>(
                // El valor inicial solo se usa si ese técnico está en la
                // lista. Si no está (por ejemplo, un técnico inactivo o de
                // otra vista), Flutter lanza un error rojo; en ese caso el
                // campo arranca vacío.
                initialValue: tecnicosUnicos.any((t) => t.id == ticket.tecnicoAsignadoId) ? ticket.tecnicoAsignadoId : null,
                hint: Text(ticket.tecnicoAsignadoNombre ?? 'Sin asignar'),
                isExpanded: true,
                decoration: InputDecoration(
                  filled: true,
                  fillColor: BrandColors.background,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                ),
                items: tecnicosUnicos.map((t) => DropdownMenuItem(value: t.id, child: Text(t.nombre))).toList(),
                onChanged: _loadingEstado ? null : (value) {
                  if (value != null) _asignarTecnico(value);
                },
              ),
            ],
          ],

          // ---------- Equipo de apoyo (módulo de ayuda) ----------
          const Divider(height: 28),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const _SectionLabel('EQUIPO DE APOYO'),
              if (_puedePedirAyuda)
                TextButton.icon(
                  onPressed: _abrirPedirAyuda,
                  icon: const Icon(Icons.group_add_outlined, size: 18),
                  label: const Text('Pedir ayuda'),
                ),
            ],
          ),
          if (_loadingColaboradores)
            const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
          else if (_colaboradores.isEmpty)
            Text('Ningún otro técnico apoya este ticket', style: TextStyle(fontSize: 12, color: Colors.grey.shade600))
          else
            Wrap(spacing: 8, runSpacing: 8, children: _colaboradores.map(_chipColaborador).toList()),

          const Divider(height: 28),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const _SectionLabel('ARCHIVOS ADJUNTOS'),
              TextButton.icon(
                onPressed: _subiendoArchivo ? null : _subirArchivo,
                icon: _subiendoArchivo
                    ? const SizedBox(height: 14, width: 14, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.attach_file, size: 18),
                label: const Text('Agregar'),
              ),
            ],
          ),
          if (_loadingArchivos)
            const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
          else if (_archivos.isEmpty)
            Text('Sin archivos adjuntos', style: TextStyle(fontSize: 12, color: Colors.grey.shade600))
          else
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: _archivos.map(_archivoChip).toList(),
            ),

          if (_error != null) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: Colors.red.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(8)),
              child: Text(_error!, style: const TextStyle(color: Colors.red, fontSize: 12)),
            ),
          ],
        ],
      ),
    );

    final comentariosPanel = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Row(
            children: [
              Icon(Icons.chat_bubble_outline, size: 16, color: BrandColors.text),
              SizedBox(width: 6),
              Text('Comentarios', style: TextStyle(fontWeight: FontWeight.bold, color: BrandColors.text)),
            ],
          ),
        ),
        Expanded(
          child: _loadingComentarios
              ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
              : _comentarios.isEmpty
                  ? Center(child: Text('Aún no hay comentarios', style: TextStyle(fontSize: 12, color: Colors.grey.shade600)))
                  : ListView.builder(
                      controller: _comentariosScroll,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      itemCount: _comentarios.length,
                      itemBuilder: (context, index) => _comentarioBurbuja(_comentarios[index]),
                    ),
        ),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: BrandColors.background)),
          ),
          child: Row(
            children: [
              // Botón para enviar una foto al chat del ticket.
              IconButton(
                tooltip: 'Enviar foto',
                onPressed: _enviandoComentario ? null : _enviarFoto,
                icon: const Icon(Icons.add_photo_alternate_outlined),
                color: BrandColors.orange,
              ),
              Expanded(
                child: TextField(
                  controller: _mensajeController,
                  decoration: InputDecoration(
                    hintText: 'Escribe una actualización...',
                    isDense: true,
                    filled: true,
                    fillColor: BrandColors.background,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: BorderSide.none),
                  ),
                  onSubmitted: (_) => _enviarMensaje(),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                onPressed: _enviandoComentario ? null : _enviarMensaje,
                icon: _enviandoComentario
                    ? const SizedBox(height: 16, width: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.send),
                color: BrandColors.orange,
              ),
            ],
          ),
        ),
      ],
    );

    // El contenido (encabezado + información + comentarios) es igual en
    // el diálogo y en el panel incrustado; solo cambia el marco de afuera.
    Widget contenido(bool angosto) => Column(
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 16),
              decoration: BoxDecoration(
                color: BrandColors.background,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
              ),
              child: Row(
                children: [
                  Text('Ticket #${ticket.id}', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: BrandColors.text)),
                  const SizedBox(width: 12),
                  _estadoPillHeader(ticket.estado),
                  const Spacer(),
                  if (!widget.embebido)
                    IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close))
                  else
                    const SizedBox(height: 40),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: angosto
                  ? Column(
                      children: [
                        Expanded(child: infoYArchivos),
                        const Divider(height: 1),
                        // En el diálogo los comentarios miden 320 px fijos.
                        // Incrustado, el alto depende de la ventana: se
                        // reparte el espacio para que nada se desborde.
                        if (widget.embebido)
                          Expanded(child: comentariosPanel)
                        else
                          SizedBox(height: 320, child: comentariosPanel),
                      ],
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(flex: 3, child: infoYArchivos),
                        const VerticalDivider(width: 1),
                        Expanded(flex: 2, child: comentariosPanel),
                      ],
                    ),
            ),
          ],
        );

    if (widget.embebido) {
      // Panel derecho del master-detail: toma el tamaño que le den y
      // decide si va en una o dos columnas según SU propio ancho.
      return Material(
        color: BrandColors.surface,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        // Desde 640 px de ancho ya caben información y comentarios lado a lado.
        child: LayoutBuilder(builder: (context, c) => contenido(c.maxWidth < 640)),
      );
    }

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      insetPadding: const EdgeInsets.all(24),
      child: SizedBox(
        width: 920,
        height: (screenHeight * 0.85).clamp(480, 760),
        child: contenido(anchoAngosto),
      ),
    );
  }
}