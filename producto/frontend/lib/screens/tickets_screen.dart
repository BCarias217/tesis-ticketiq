import 'package:flutter/material.dart';
import '../models/ticket.dart';
import '../services/auth_service.dart';
import '../services/ticket_service.dart';
import '../utils/brand_colors.dart';
import '../utils/ticket_style.dart';
import '../widgets/chat_dialog.dart';
import '../widgets/notification_bell.dart';
import '../widgets/ticket_detail_dialog.dart';
import '../widgets/app_shell.dart';
import '../widgets/ticket_maestro_detalle.dart';

enum _Orden { recientes, antiguos, prioridad }

enum _FiltroRapido { todos, abiertos, progreso, criticos, resueltos }

const Map<String, int> _pesoPrioridad = {'Crítica': 0, 'Alta': 1, 'Media': 2, 'Baja': 3};

class TicketsScreen extends StatefulWidget {
  const TicketsScreen({super.key});

  @override
  State<TicketsScreen> createState() => _TicketsScreenState();
}

class _TicketsScreenState extends State<TicketsScreen> {
  List<Ticket> _tickets = [];
  bool _loading = true;
  String? _error;
  String _busqueda = '';
  _Orden _orden = _Orden.recientes;
  _FiltroRapido _filtroRapido = _FiltroRapido.todos;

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
      final tickets = await TicketService.listar(const TicketFilters());
      setState(() => _tickets = tickets);
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _handleLogout() async {
    await AuthService.logout();
    if (!mounted) return;
    Navigator.of(context).pushReplacementNamed('/login');
  }

  void _abrirChatNuevoTicket() {
    showChatUsuarioDialog(context).then((_) => _cargar());
  }

  bool _cumpleFiltroRapido(Ticket t) {
    switch (_filtroRapido) {
      case _FiltroRapido.todos:
        return true;
      case _FiltroRapido.abiertos:
        return t.estado == 'Abierto';
      case _FiltroRapido.progreso:
        return t.estado == 'En progreso';
      case _FiltroRapido.criticos:
        return t.prioridad == 'Crítica' && t.estado != 'Resuelto';
      case _FiltroRapido.resueltos:
        return t.estado == 'Resuelto';
    }
  }

  List<Ticket> get _ticketsVisibles {
    var lista = _tickets.where(_cumpleFiltroRapido).where((t) {
      if (_busqueda.trim().isEmpty) return true;
      final q = _busqueda.trim().toLowerCase();
      return t.titulo.toLowerCase().contains(q) ||
          t.descripcion.toLowerCase().contains(q) ||
          '#${t.id}'.contains(q);
    }).toList();

    switch (_orden) {
      case _Orden.recientes:
        lista.sort((a, b) => b.creadoEn.compareTo(a.creadoEn));
        break;
      case _Orden.antiguos:
        lista.sort((a, b) => a.creadoEn.compareTo(b.creadoEn));
        break;
      case _Orden.prioridad:
        lista.sort((a, b) => (_pesoPrioridad[a.prioridad] ?? 9).compareTo(_pesoPrioridad[b.prioridad] ?? 9));
        break;
    }
    return lista;
  }

  Widget _statCard({
    required String titulo,
    required String valor,
    required String subtitulo,
    required IconData icon,
    required Color color,
    required _FiltroRapido filtro,
  }) {
    final activo = _filtroRapido == filtro;
    return Material(
        color: BrandColors.surface,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => setState(() => _filtroRapido = activo ? _FiltroRapido.todos : filtro),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: activo ? color : Colors.black.withValues(alpha: 0.06), width: activo ? 2 : 1),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.max,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Text(titulo,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: color)),
                    ),
                    Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(8)),
                      child: Icon(icon, size: 15, color: color),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(valor, style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: BrandColors.text)),
                const SizedBox(height: 2),
                Text(subtitulo, style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600)),
              ],
            ),
          ),
        ),
    );
  }

  /// [porFila]: cuántas tarjetas van por fila (5 en la lista ancha, 3
  /// cuando la lista está al lado del detalle).
  Widget _buildResumen({int porFila = 5}) {
    final total = _tickets.length;
    final abiertos = _tickets.where((t) => t.estado == 'Abierto').length;
    final enProgreso = _tickets.where((t) => t.estado == 'En progreso').length;
    final criticos = _tickets.where((t) => t.prioridad == 'Crítica' && t.estado != 'Resuelto').length;
    final resueltos = _tickets.where((t) => t.estado == 'Resuelto').length;

    final tarjetas = [
      _statCard(
          titulo: 'Total Tickets',
          valor: '$total',
          subtitulo: 'ver todos',
          icon: Icons.inbox_outlined,
          color: BrandColors.text,
          filtro: _FiltroRapido.todos),
      _statCard(
          titulo: 'Abiertos',
          valor: '$abiertos',
          subtitulo: 'por asignar',
          icon: Icons.schedule,
          color: BrandColors.slateLight,
          filtro: _FiltroRapido.abiertos),
      _statCard(
          titulo: 'En Progreso',
          valor: '$enProgreso',
          subtitulo: 'en atención',
          icon: Icons.trending_up,
          color: BrandColors.orange,
          filtro: _FiltroRapido.progreso),
      _statCard(
          titulo: 'Críticos Activos',
          valor: '$criticos',
          subtitulo: 'atención prioritaria',
          icon: Icons.priority_high,
          color: Colors.red,
          filtro: _FiltroRapido.criticos),
      _statCard(
          titulo: 'Resueltos',
          valor: '$resueltos',
          subtitulo: 'completados',
          icon: Icons.check_circle_outline,
          color: Colors.green,
          filtro: _FiltroRapido.resueltos),
    ];

    return Column(
      children: [
        for (var f = 0; f < tarjetas.length; f += porFila) ...[
          if (f > 0) const SizedBox(height: 12),
          Row(
            children: [
              for (var i = f; i < f + porFila; i++) ...[
                if (i > f) const SizedBox(width: 12),
                // Si la última fila queda incompleta, se rellena con
                // espacios vacíos para que las tarjetas midan lo mismo.
                Expanded(child: i < tarjetas.length ? tarjetas[i] : const SizedBox()),
              ],
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildBuscador() {
    return Container(
      decoration: BoxDecoration(
        color: BrandColors.field,
        borderRadius: BorderRadius.circular(12),
      ),
      child: TextField(
        onChanged: (v) => setState(() => _busqueda = v),
        decoration: const InputDecoration(
          hintText: 'Buscar por #ID, título o descripción',
          prefixIcon: Icon(Icons.search, size: 20),
          border: InputBorder.none,
          contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 14),
        ),
      ),
    );
  }

  /// Abre el detalle de un ticket desde una notificación.
  void _abrirTicketPorId(int ticketId) {
    final encontrados = _tickets.where((t) => t.id == ticketId).toList();
    if (encontrados.isNotEmpty) {
      showTicketDetailDialog(context, encontrados.first);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No se encontró ese ticket en esta vista')),
      );
    }
  }

  Widget _buildResultadosYOrden() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text('${_ticketsVisibles.length} tickets encontrados',
            style: TextStyle(fontWeight: FontWeight.w600, color: BrandColors.text)),
        SizedBox(
          width: 190,
          child: DropdownButtonFormField<_Orden>(
            initialValue: _orden,
            isExpanded: true,
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: BrandColors.surface,
              contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: Colors.black.withValues(alpha: 0.06))),
            ),
            items: const [
              DropdownMenuItem(value: _Orden.recientes, child: Text('Más recientes')),
              DropdownMenuItem(value: _Orden.antiguos, child: Text('Más antiguos')),
              DropdownMenuItem(value: _Orden.prioridad, child: Text('Prioridad')),
            ],
            onChanged: (v) => setState(() => _orden = v ?? _Orden.recientes),
          ),
        ),
      ],
    );
  }

  static const List<int> _colFlex = [1, 4, 2, 2, 2, 3, 2, 1];

  Widget _celda(int i, Widget child, {Alignment align = Alignment.centerLeft}) {
    return Expanded(flex: _colFlex[i], child: Align(alignment: align, child: child));
  }

  Widget _buildTablaHeader() {
    const style = TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Colors.grey, letterSpacing: 0.3);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: BrandColors.field,
        borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
      ),
      child: Row(
        children: [
          _celda(0, const Text('# ID', style: style)),
          _celda(1, const Text('TÍTULO', style: style)),
          _celda(2, const Text('ESTADO', style: style)),
          _celda(3, const Text('PRIORIDAD', style: style)),
          _celda(4, const Text('CATEGORÍA', style: style)),
          _celda(5, const Text('ASIGNADO', style: style)),
          _celda(6, const Text('CREADO', style: style)),
          _celda(7, const Text('ACCIÓN', style: style), align: Alignment.centerRight),
        ],
      ),
    );
  }

  Widget _buildTicketRow(Ticket ticket, {required bool esUltimo, bool maestro = false}) {
    // Lista al lado del detalle: tarjeta compacta; al tocarla solo cambia
    // el panel derecho.
    // En el teléfono también se usa la tarjeta compacta (la fila ancha no
    // cabe), pero al tocarla se abre el detalle en ventana, como antes.
    if (usaFilaCompacta(context, maestro)) {
      return TicketFilaCompacta(
        ticket: ticket,
        seleccionado: maestro && ticket.id == _ticketSeleccionado?.id,
        onTap: maestro
            ? () => setState(() => _seleccionadoId = ticket.id)
            : () => showTicketDetailDialog(context, ticket),
      );
    }
    final color = statusColor(ticket.estado);
    return Material(
      color: BrandColors.surface,
      child: InkWell(
        onTap: () => showTicketDetailDialog(context, ticket),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            border: esUltimo ? null : Border(bottom: BorderSide(color: Colors.black.withValues(alpha: 0.06))),
          ),
          child: Row(
            children: [
              _celda(0, Text('#${ticket.id}', style: TextStyle(fontWeight: FontWeight.bold, color: BrandColors.text))),
              _celda(
                1,
                Text(ticket.titulo, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600, color: BrandColors.text)),
              ),
              _celda(2, _estadoPill(ticket.estado, color)),
              _celda(3, _miniTag(ticket.prioridad, color: priorityColor(ticket.prioridad))),
              _celda(4, Text(ticket.categoria, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: Colors.grey.shade700))),
              _celda(5, ticket.tecnicoAsignadoNombre != null ? _asignadoCelda(ticket.tecnicoAsignadoNombre!) : Text('Sin asignar', style: TextStyle(fontSize: 12.5, color: Colors.grey.shade500))),
              _celda(6, Text(formatFecha(ticket.creadoEn), style: TextStyle(fontSize: 12, color: Colors.grey.shade600))),
              _celda(
                7,
                IconButton(
                  onPressed: () => showTicketDetailDialog(context, ticket),
                  icon: Icon(Icons.chevron_right, color: BrandColors.text),
                  tooltip: 'Ver detalle',
                ),
                align: Alignment.centerRight,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _estadoPill(String estado, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(8)),
      child: Text(estado, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.bold), overflow: TextOverflow.ellipsis),
    );
  }

  Widget _asignadoCelda(String nombre) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        CircleAvatar(
          radius: 10,
          backgroundColor: BrandColors.orange,
          child: Text(nombre.isNotEmpty ? nombre[0].toUpperCase() : '?', style: const TextStyle(fontSize: 10, color: Colors.white, fontWeight: FontWeight.bold)),
        ),
        const SizedBox(width: 6),
        Flexible(child: Text(nombre, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: BrandColors.text))),
      ],
    );
  }

  Widget _miniTag(String texto, {Color? color}) {
    final c = color ?? BrandColors.text;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(8)),
      child: Text(texto, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: c)),
    );
  }

  static const List<ShellDestino> _destinos = [
    ShellDestino(etiqueta: 'Mis tickets', icono: Icons.confirmation_number_outlined, iconoActivo: Icons.confirmation_number),
  ];

  // Master-detail: id del ticket que se ve en el panel derecho.
  int? _seleccionadoId;

  /// Ticket del detalle. Si el elegido ya no está en la lista (por filtros
  /// o búsqueda), se muestra el primero de la lista.
  Ticket? get _ticketSeleccionado {
    final lista = _ticketsVisibles;
    if (lista.isEmpty) return null;
    return lista.firstWhere((t) => t.id == _seleccionadoId, orElse: () => lista.first);
  }

  @override
  Widget build(BuildContext context) {
    // Mismo cascarón que los paneles de técnico y administrador
    // (widgets/app_shell.dart), con una sola sección: "Mis tickets".
    return Scaffold(
      backgroundColor: BrandColors.background,
      body: SafeArea(
        child: AppShell(
          destinos: _destinos,
          indice: 0,
          onCambiar: (_) {},
          rol: 'Usuario',
          buscador: _buildBuscador(),
          acciones: [NotificationBell(onAbrirTicket: _abrirTicketPorId)],
          // Nuevo ticket: abre el chat de IA (igual que antes)
          onNuevoTicket: _abrirChatNuevoTicket,
          onCerrarSesion: _handleLogout,
          cuerpo: TicketMaestroDetalle(
            lista: _buildLista,
            seleccionado: _ticketSeleccionado,
            onUpdated: (_) => _cargar(),
          ),
        ),
      ),
    );
  }

  /// Lista de tickets (lo que antes era todo el build). [maestro] es true
  /// cuando se dibuja al lado del detalle (versión compacta).
  Widget _buildLista(bool maestro) {
    final visibles = _ticketsVisibles;
    final compacta = usaFilaCompacta(context, maestro);
    return RefreshIndicator(
          onRefresh: _cargar,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildResumen(porFila: compacta ? 3 : 5),
                const SizedBox(height: 16),
                _buildResultadosYOrden(),
                const SizedBox(height: 16),
                if (_loading)
                  const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
                else if (_error != null)
                  Padding(padding: const EdgeInsets.all(32), child: Center(child: Text(_error!, style: const TextStyle(color: Colors.red))))
                else if (visibles.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(32),
                    child: Center(child: Text('No se encontraron tickets', style: TextStyle(color: Colors.grey.shade600))),
                  )
                else
                  Container(
                    decoration: BoxDecoration(
                      color: BrandColors.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Colors.black.withValues(alpha: 0.06)),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        if (!compacta) _buildTablaHeader(),
                        for (var i = 0; i < visibles.length; i++) ...[
                          _buildTicketRow(visibles[i], esUltimo: i == visibles.length - 1, maestro: maestro),
                          if (compacta && i != visibles.length - 1) const Divider(height: 1),
                        ],
                      ],
                    ),
                  ),
                const SizedBox(height: 80),
              ],
            ),
          ),
    );
  }
}