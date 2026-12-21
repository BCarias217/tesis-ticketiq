import 'package:flutter/material.dart';
import '../utils/brand_colors.dart';
import '../models/usuario.dart';
import '../services/asistente_service.dart';
import '../services/foto_service.dart';
import '../services/session.dart';
import '../services/ticket_comment_service.dart';
import '../services/ticket_service.dart';
import 'ticket_filter_bar.dart';

Future<void> showNuevoTicketDialog(
  BuildContext context, {
  required VoidCallback onCreado,
  List<TecnicoResumen> tecnicos = const [],
  ResumenTicket? prefill,
  String? solicitadoPor,
  int? conversacionId,
}) {
  return showDialog(
    context: context,
    builder: (context) => _NuevoTicketDialog(
      onCreado: onCreado,
      tecnicos: tecnicos,
      prefill: prefill,
      solicitadoPor: solicitadoPor,
      conversacionId: conversacionId,
    ),
  );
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
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.bold,
          color: Color(0xFFF68B1E),
          letterSpacing: 0.6,
        ),
      ),
    );
  }
}

class _NuevoTicketDialog extends StatefulWidget {
  final VoidCallback onCreado;
  final List<TecnicoResumen> tecnicos;
  final ResumenTicket? prefill;
  final String? solicitadoPor;
  final int? conversacionId;

  const _NuevoTicketDialog({
    required this.onCreado,
    required this.tecnicos,
    this.prefill,
    this.solicitadoPor,
    this.conversacionId,
  });

  @override
  State<_NuevoTicketDialog> createState() => _NuevoTicketDialogState();
}

class _NuevoTicketDialogState extends State<_NuevoTicketDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _tituloController;
  late final TextEditingController _descripcionController;

  late String _categoria;
  late String _impacto;
  late String _urgencia;
  late String _prioridad;
  String? _tecnicoAsignado;

  bool _loading = false;
  String? _error;

  // Fotos elegidas ANTES de crear el ticket. Todavía no existe el ticket
  // (no hay id), así que se guardan aquí en memoria y se suben justo
  // después de crearlo, como archivos adjuntos.
  final List<ImagenElegida> _fotos = [];

  Future<void> _agregarFotos() async {
    final elegidas = await FotoService.elegirImagenes(varias: true);
    if (elegidas.isEmpty) return;
    setState(() => _fotos.addAll(elegidas));
  }

  @override
  void initState() {
    super.initState();
    final p = widget.prefill;
    _tituloController = TextEditingController(text: p?.titulo ?? '');
    _descripcionController = TextEditingController(text: p?.descripcion ?? '');
    _categoria = p?.categoria ?? kCategorias.first;
    _impacto = p?.impacto ?? kImpactos.first;
    _urgencia = p?.urgencia ?? kUrgencias.first;
    _prioridad = p?.prioridad ?? kPrioridades.last;
  }

  @override
  void dispose() {
    _tituloController.dispose();
    _descripcionController.dispose();
    super.dispose();
  }

  Future<void> _crear() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final ticket = await TicketService.crear(
        titulo: _tituloController.text.trim(),
        descripcion: _descripcionController.text.trim(),
        categoria: _categoria,
        impacto: _impacto,
        urgencia: _urgencia,
        prioridad: _prioridad,
        tecnicoAsignado: _tecnicoAsignado,
        solicitadoPor: widget.solicitadoPor,
        conversacionId: widget.conversacionId,
      );
      // Se suben las fotos una por una al ticket recién creado. Si alguna
      // falla, el ticket ya existe igual; solo se avisa cuántas fallaron.
      var fallidas = 0;
      for (final foto in _fotos) {
        try {
          await TicketCommentService.subirArchivo(ticket.id, foto.bytes, foto.nombre);
        } catch (_) {
          fallidas++;
        }
      }
      if (!mounted) return;
      widget.onCreado();
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      messenger.showSnackBar(SnackBar(
        content: Text(fallidas == 0
            ? 'Ticket #${ticket.id} creado'
            : 'Ticket #${ticket.id} creado, pero $fallidas foto(s) no se pudieron subir'),
      ));
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  InputDecoration _decoration(String label) {
    return InputDecoration(
      labelText: label,
      filled: true,
      fillColor: BrandColors.field,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
    );
  }

  Widget _dropdown(String label, String value, List<String> options, ValueChanged<String> onSelected) {
    return DropdownButtonFormField<String>(
      initialValue: value,
      isExpanded: true,
      decoration: _decoration(label),
      items: options.map((o) => DropdownMenuItem(value: o, child: Text(o, overflow: TextOverflow.ellipsis))).toList(),
      onChanged: (v) {
        if (v != null) onSelected(v);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final rol = AppSession.usuario?.rol;
    final puedeAsignar = (rol == UserRole.administrador || rol == UserRole.tecnico) && widget.tecnicos.isNotEmpty;

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Form(
            key: _formKey,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: const Color(0xFFF68B1E).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        alignment: Alignment.center,
                        child: const Icon(Icons.add_circle_outline, color: Color(0xFFF68B1E)),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          'Nuevo ticket',
                          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: BrandColors.textStrong),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  const Divider(height: 32),

                  const _SectionLabel('DETALLES DEL TICKET'),
                  TextFormField(
                    controller: _tituloController,
                    decoration: _decoration('Título'),
                    validator: (v) => (v == null || v.trim().length < 3) ? 'El título es requerido' : null,
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _descripcionController,
                    decoration: _decoration('Descripción'),
                    maxLines: 4,
                  ),

                  const _SectionLabel('CLASIFICACIÓN'),
                  Row(
                    children: [
                      Expanded(child: _dropdown('Categoría', _categoria, kCategorias, (v) => setState(() => _categoria = v))),
                      const SizedBox(width: 14),
                      Expanded(child: _dropdown('Prioridad', _prioridad, kPrioridades, (v) => setState(() => _prioridad = v))),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(child: _dropdown('Impacto', _impacto, kImpactos, (v) => setState(() => _impacto = v))),
                      const SizedBox(width: 14),
                      Expanded(child: _dropdown('Urgencia', _urgencia, kUrgencias, (v) => setState(() => _urgencia = v))),
                    ],
                  ),

                  if (puedeAsignar) ...[
                    const _SectionLabel('ASIGNACIÓN'),
                    DropdownButtonFormField<String>(
                      initialValue: _tecnicoAsignado,
                      isExpanded: true,
                      decoration: _decoration('Técnico asignado (opcional)'),
                      items: [
                        const DropdownMenuItem<String>(value: null, child: Text('Sin asignar')),
                        ...widget.tecnicos.map((t) => DropdownMenuItem(value: t.id, child: Text(t.nombre))),
                      ],
                      onChanged: (v) => setState(() => _tecnicoAsignado = v),
                    ),
                  ],

                  // ---------- Fotos opcionales ----------
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const _SectionLabel('FOTOS (OPCIONAL)'),
                      TextButton.icon(
                        onPressed: _loading ? null : _agregarFotos,
                        icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
                        label: const Text('Agregar fotos'),
                      ),
                    ],
                  ),
                  if (_fotos.isEmpty)
                    Text('Puedes adjuntar fotos del problema (pantallazos, equipo dañado, etc.)',
                        style: TextStyle(fontSize: 12, color: Colors.grey.shade600))
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (var i = 0; i < _fotos.length; i++)
                          Stack(
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                // Image.memory dibuja la imagen desde los bytes en
                                // memoria (aún no se ha subido a ningún servidor).
                                child: Image.memory(_fotos[i].bytes, width: 84, height: 84, fit: BoxFit.cover),
                              ),
                              Positioned(
                                top: 2,
                                right: 2,
                                child: InkWell(
                                  onTap: _loading ? null : () => setState(() => _fotos.removeAt(i)),
                                  child: Container(
                                    decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                                    padding: const EdgeInsets.all(2),
                                    child: const Icon(Icons.close, size: 14, color: Colors.white),
                                  ),
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),

                  if (_error != null) ...[
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(color: Colors.red.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(8)),
                      child: Text(_error!, style: const TextStyle(color: Colors.red, fontSize: 12.5)),
                    ),
                  ],

                  const SizedBox(height: 24),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('Cancelar'),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFFF68B1E),
                          foregroundColor: const Color(0xFF2C3539),
                          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        onPressed: _loading ? null : _crear,
                        child: _loading
                            ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Text('Crear ticket', style: TextStyle(fontWeight: FontWeight.bold)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
