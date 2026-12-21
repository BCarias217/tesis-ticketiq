// ============================================================================
// screens/technician_panel_screen.dart — Panel del Técnico.
//
// Se reconstruyó para que tenga la MISMA estructura que el panel de
// Administrador (admin_panel_screen.dart): encabezado blanco con
// buscador + campana + botón "Nuevo ticket", y pestañas debajo. La única
// pestaña que NO tiene (a propósito) es "Usuarios", porque gestionar
// usuarios es una tarea de administrador, no de técnico. En su lugar
// suma la pestaña "Calendario", compartida con el panel de administrador
// a través de widgets/calendario_tab.dart.
//
// Los datos SIEMPRE se piden con scope: 'asignados' por defecto (los
// tickets de ESTE técnico), salvo en la pestaña Tickets, que trae su
// propio botón "Mis asignados / Todos" para poder ver el resto también.
//
// Otra pestaña que el panel de administrador NO tiene: "Asistente"
// (widgets/asistente_tecnico_tab.dart) — un chat con IA donde el técnico
// puede preguntar qué tiene pendiente hoy/mañana/esta semana, cuáles son
// sus tickets más críticos o qué debe contestar. Tiene sentido que sea
// exclusiva del técnico: el administrador ya ve todo desde el Dashboard
// con DashboardIAPanel (gráficas de toda la empresa); esta pestaña, en
// cambio, es más como una lista de pendientes personal, día a día.
// ============================================================================

import 'package:flutter/material.dart';
import '../models/ticket.dart';
import '../services/auth_service.dart';
import '../services/ticket_service.dart';
import '../utils/brand_colors.dart';
import '../utils/sla.dart';
import '../utils/ticket_style.dart';
import '../widgets/asistente_tecnico_tab.dart';
import '../widgets/calendario_tab.dart';
import '../widgets/dashboard_ia_panel.dart';
import '../widgets/notification_bell.dart';
import '../widgets/reportes_panel.dart';
import '../widgets/notificaciones_tab.dart';
import '../widgets/solicitudes_ayuda_panel.dart';
import '../widgets/nuevo_ticket_dialog.dart';
import '../widgets/ticket_detail_dialog.dart';
import '../widgets/ticket_filter_bar.dart';
import '../widgets/ticket_maestro_detalle.dart';
import '../widgets/app_shell.dart';

class TechnicianPanelScreen extends StatefulWidget {
  const TechnicianPanelScreen({super.key});

  @override
  State<TechnicianPanelScreen> createState() => _TechnicianPanelScreenState();
}

class _TechnicianPanelScreenState extends State<TechnicianPanelScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  String _busqueda = '';

  // Estos dos solo alimentan la campana de notificaciones (para poder
  // abrir el ticket correcto al tocar una) y el diálogo "Nuevo ticket"
  // (para la lista de técnicos a los que se puede autoasignar). Cada
  // pestaña pide sus propios datos por separado, como en el panel admin.
  List<Ticket> _ticketsGlobal = [];
  List<TecnicoResumen> _tecnicosGlobal = [];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 5, vsync: this);
    _cargarDatosGlobales();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _cargarDatosGlobales() async {
    try {
      final resultados = await Future.wait([
        TicketService.listar(const TicketFilters(scope: 'asignados')),
        TicketService.listarTecnicos(),
      ]);
      if (!mounted) return;
      setState(() {
        _ticketsGlobal = resultados[0] as List<Ticket>;
        _tecnicosGlobal = resultados[1] as List<TecnicoResumen>;
      });
    } catch (_) {
      // Silencioso: solo alimenta la campana y el botón "Nuevo ticket" del encabezado.
    }
  }

  Future<void> _handleLogout() async {
    await AuthService.logout();
    if (!mounted) return;
    Navigator.of(context).pushReplacementNamed('/login');
  }

  /// Abre el detalle de un ticket a partir de su id (al tocar una
  /// notificación). Si no está en la lista cargada, se recarga una vez:
  /// por ejemplo, un ticket donde el técnico acaba de aceptar ayudar.
  /// Si aun así no aparece, normalmente es una invitación de ayuda que
  /// todavía no se responde: se lleva al técnico a la pestaña Tickets,
  /// donde está la tarjeta "Te pidieron ayuda".
  Future<void> _abrirTicketPorId(int ticketId) async {
    var encontrados = _ticketsGlobal.where((t) => t.id == ticketId).toList();
    if (encontrados.isEmpty) {
      await _cargarDatosGlobales();
      encontrados = _ticketsGlobal.where((t) => t.id == ticketId).toList();
    }
    if (!mounted) return;
    if (encontrados.isNotEmpty) {
      showTicketDetailDialog(context, encontrados.first, allowEdit: true, tecnicos: _tecnicosGlobal, onUpdated: (_) => _cargarDatosGlobales());
    } else {
      _tabController.index = 2;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Si es una solicitud de ayuda, respóndela en la tarjeta "Te pidieron ayuda"')),
      );
    }
  }

  void _abrirNuevoTicket() {
    showNuevoTicketDialog(context, onCreado: _cargarDatosGlobales, tecnicos: _tecnicosGlobal);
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

  // Secciones del menú lateral (mismo orden que las páginas del TabBarView).
  static const List<ShellDestino> _destinos = [
    ShellDestino(etiqueta: 'Dashboard', icono: Icons.dashboard_outlined, iconoActivo: Icons.dashboard),
    ShellDestino(etiqueta: 'Asistente', icono: Icons.auto_awesome, iconoActivo: Icons.auto_awesome),
    ShellDestino(etiqueta: 'Tickets', icono: Icons.confirmation_number_outlined, iconoActivo: Icons.confirmation_number),
    ShellDestino(etiqueta: 'Calendario', icono: Icons.calendar_month_outlined, iconoActivo: Icons.calendar_month),
    ShellDestino(etiqueta: 'Notificaciones', etiquetaCorta: 'Avisos', icono: Icons.notifications_none, iconoActivo: Icons.notifications),
  ];

  @override
  Widget build(BuildContext context) {
    // Antes: encabezado blanco + barra de pestañas arriba.
    // Ahora: AppShell (widgets/app_shell.dart) = menú lateral + barra
    // superior. Las páginas siguen dentro del mismo TabBarView; solo se
    // le quitó el deslizamiento con el dedo (NeverScrollableScrollPhysics)
    // porque ahora se cambia de sección desde el menú.
    return Scaffold(
      backgroundColor: BrandColors.background,
      body: SafeArea(
        // AnimatedBuilder vuelve a dibujar el menú cada vez que cambia la
        // sección activa del TabController (por ejemplo, al tocar una
        // notificación que nos manda a "Tickets"). El TabBarView va en
        // "child" para no reconstruirlo en cada cambio.
        child: AnimatedBuilder(
          animation: _tabController,
          child: TabBarView(
            controller: _tabController,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              const _DashboardTabTecnico(),
              const AsistenteTecnicoTab(),
              _TicketsTabTecnico(query: _busqueda),
              CalendarioTab(
                cargarTickets: () => TicketService.listar(const TicketFilters(scope: 'asignados')),
                tecnicos: _tecnicosGlobal,
              ),
              // La pestaña "Solicitudes" (SolicitudesChatList) se quitó
              // a pedido de Bryan: no la necesita en el panel.
              NotificacionesTab(
                onAbrirTicket: _abrirTicketPorId,
              ),
            ],
          ),
          builder: (context, cuerpo) => AppShell(
            destinos: _destinos,
            indice: _tabController.index,
            onCambiar: (i) => _tabController.index = i,
            rol: 'Técnico',
            buscador: _buildBuscador(),
            acciones: [NotificationBell(onAbrirTicket: _abrirTicketPorId)],
            onNuevoTicket: _abrirNuevoTicket,
            onCerrarSesion: _handleLogout,
            cuerpo: cuerpo!,
          ),
        ),
      ),
    );
  }
}

// ----------------------------------------------------------------------------
// Pestaña "Dashboard": un resumen de SOLO los tickets asignados a este
// técnico (a diferencia del Dashboard del administrador, que ve toda la
// empresa). Es casi igual al del administrador, pero sin la tarjeta de
// "Técnicos activos" ni la lista de usuarios (eso no aplica aquí).
// ----------------------------------------------------------------------------
class _DashboardTabTecnico extends StatefulWidget {
  const _DashboardTabTecnico();

  @override
  State<_DashboardTabTecnico> createState() => _DashboardTabTecnicoState();
}

class _DashboardTabTecnicoState extends State<_DashboardTabTecnico> {
  List<Ticket> _tickets = [];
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
      final tickets = await TicketService.listar(const TicketFilters(scope: 'asignados'));
      setState(() => _tickets = tickets);
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Widget _statCard(String titulo, String valor, String subtitulo, IconData icon, Color color) {
    return Material(
      color: BrandColors.surface,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.black.withOpacity(0.06)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(child: Text(titulo, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: color))),
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(color: color.withOpacity(0.12), borderRadius: BorderRadius.circular(8)),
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
    );
  }

  Widget _barraDistribucion(String titulo, Map<String, int> conteos, Map<String, Color> colores) {
    final total = conteos.values.fold(0, (a, b) => a + b);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: BrandColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.black.withOpacity(0.06)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(titulo, style: TextStyle(fontWeight: FontWeight.bold, color: BrandColors.text)),
          const SizedBox(height: 14),
          if (total == 0)
            Text('Sin datos todavía', style: TextStyle(fontSize: 12, color: Colors.grey.shade500))
          else
            ...conteos.entries.map((e) {
              final color = colores[e.key] ?? BrandColors.slateLight;
              final proporcion = total == 0 ? 0.0 : e.value / total;
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(e.key, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: BrandColors.text)),
                        Text('${e.value}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: color)),
                      ],
                    ),
                    const SizedBox(height: 4),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: proporcion,
                        minHeight: 8,
                        backgroundColor: color.withOpacity(0.12),
                        valueColor: AlwaysStoppedAnimation(color),
                      ),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) return Center(child: Text(_error!, style: const TextStyle(color: Colors.red)));

    final total = _tickets.length;
    final abiertos = _tickets.where((t) => t.estado == 'Abierto').length;
    final enProgreso = _tickets.where((t) => t.estado == 'En progreso').length;
    final criticos = _tickets.where((t) => t.prioridad == 'Crítica' && t.estado != 'Resuelto').length;
    final resueltos = _tickets.where((t) => t.estado == 'Resuelto').length;

    final porCategoria = <String, int>{};
    for (final t in _tickets) {
      porCategoria[t.categoria] = (porCategoria[t.categoria] ?? 0) + 1;
    }
    final porPrioridad = <String, int>{};
    for (final p in ['Crítica', 'Alta', 'Media', 'Baja']) {
      final n = _tickets.where((t) => t.prioridad == p).length;
      if (n > 0) porPrioridad[p] = n;
    }

    return RefreshIndicator(
      onRefresh: _cargar,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: _statCard('Mis Tickets', '$total', 'asignados a mí', Icons.inbox_outlined, BrandColors.text)),
                const SizedBox(width: 12),
                Expanded(child: _statCard('Abiertos', '$abiertos', 'por atender', Icons.schedule, BrandColors.slateLight)),
                const SizedBox(width: 12),
                Expanded(child: _statCard('En Progreso', '$enProgreso', 'trabajando ahora', Icons.trending_up, BrandColors.orange)),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(child: _statCard('Críticos Activos', '$criticos', 'atención prioritaria', Icons.priority_high, Colors.red)),
                const SizedBox(width: 12),
                Expanded(child: _statCard('Resueltos', '$resueltos', 'completados por mí', Icons.check_circle_outline, Colors.green)),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _barraDistribucion('Mis tickets por categoría', porCategoria, {
                    'Incidente': Colors.red,
                    'Solicitud de servicio': BrandColors.slateLight,
                  }),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _barraDistribucion('Mis tickets por prioridad', porPrioridad, {
                    'Crítica': Colors.red,
                    'Alta': BrandColors.orange,
                    'Media': Colors.amber.shade800,
                    'Baja': Colors.green,
                  }),
                ),
              ],
            ),
            const SizedBox(height: 16),
            // Mismo panel de IA que tiene el Dashboard del administrador,
            // pero aquí las preguntas quedan automáticamente limitadas a
            // los tickets asignados a este técnico (el backend lo
            // restringe, sin importar qué se pregunte).
            // Descarga de reportes en PDF / Excel (widgets/reportes_panel.dart).
            const ReportesPanel(),
            const SizedBox(height: 16),
            const DashboardIAPanel(),
          ],
        ),
      ),
    );
  }
}

// ----------------------------------------------------------------------------
// Pestaña "Tickets": es la pantalla que ya tenías, movida tal cual dentro
// de una pestaña. Conserva el botón "Mis asignados / Todos" (eso es lo
// que hace que un técnico pueda ver, si quiere, los tickets de los demás
// aunque no pueda tocarlos), y ahora además tiene las tarjetas-filtro
// (tocar una tarjeta filtra la tabla) igual que en el panel admin.
// ----------------------------------------------------------------------------
enum _OrdenTec { recientes, antiguos, prioridad }

const Map<String, int> _pesoPrioridadTec = {'Crítica': 0, 'Alta': 1, 'Media': 2, 'Baja': 3};

class _TicketsTabTecnico extends StatefulWidget {
  final String query;
  const _TicketsTabTecnico({this.query = ''});

  @override
  State<_TicketsTabTecnico> createState() => _TicketsTabTecnicoState();
}

class _TicketsTabTecnicoState extends State<_TicketsTabTecnico> {
  TicketFilters _filters = const TicketFilters(scope: 'asignados');
  List<Ticket> _tickets = [];
  List<TecnicoResumen> _tecnicos = [];
  bool _loading = true;
  String? _error;
  _OrdenTec _orden = _OrdenTec.recientes;

  // Master-detail: id del ticket que se ve en el panel derecho.
  int? _seleccionadoId;

  /// Ticket que se muestra en el detalle. Si el elegido ya no está en la
  /// lista (por filtros o búsqueda), se muestra el primero de la lista.
  Ticket? get _ticketSeleccionado {
    final lista = _ticketsOrdenados;
    if (lista.isEmpty) return null;
    return lista.firstWhere((t) => t.id == _seleccionadoId, orElse: () => lista.first);
  }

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
      final resultados = await Future.wait([
        TicketService.listar(_filters),
        TicketService.listarTecnicos(),
      ]);
      setState(() {
        _tickets = resultados[0] as List<Ticket>;
        _tecnicos = resultados[1] as List<TecnicoResumen>;
      });
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _cambiarScope(String scope) {
    setState(() => _filters = TicketFilters(
          estado: _filters.estado,
          categoria: _filters.categoria,
          impacto: _filters.impacto,
          urgencia: _filters.urgencia,
          prioridad: _filters.prioridad,
          scope: scope,
        ));
    _cargar();
  }

  void _toggleFiltroEstado(String estado) {
    final nuevoEstado = _filters.estado == estado ? null : estado;
    setState(() => _filters = TicketFilters(
          estado: nuevoEstado,
          categoria: _filters.categoria,
          impacto: _filters.impacto,
          urgencia: _filters.urgencia,
          prioridad: _filters.prioridad,
          scope: _filters.scope,
        ));
    _cargar();
  }

  void _toggleFiltroPrioridad(String prioridad) {
    final nuevaPrioridad = _filters.prioridad == prioridad ? null : prioridad;
    setState(() => _filters = TicketFilters(
          estado: _filters.estado,
          categoria: _filters.categoria,
          impacto: _filters.impacto,
          urgencia: _filters.urgencia,
          prioridad: nuevaPrioridad,
          scope: _filters.scope,
        ));
    _cargar();
  }

  void _limpiarFiltroRapido() {
    setState(() => _filters = TicketFilters(scope: _filters.scope));
    _cargar();
  }

  List<Ticket> get _ticketsOrdenados {
    var lista = [..._tickets];
    if (widget.query.trim().isNotEmpty) {
      final q = widget.query.trim().toLowerCase();
      lista = lista.where((t) => t.titulo.toLowerCase().contains(q) || t.descripcion.toLowerCase().contains(q) || '#${t.id}'.contains(q)).toList();
    }
    switch (_orden) {
      case _OrdenTec.recientes:
        lista.sort((a, b) => b.creadoEn.compareTo(a.creadoEn));
        break;
      case _OrdenTec.antiguos:
        lista.sort((a, b) => a.creadoEn.compareTo(b.creadoEn));
        break;
      case _OrdenTec.prioridad:
        lista.sort((a, b) => (_pesoPrioridadTec[a.prioridad] ?? 9).compareTo(_pesoPrioridadTec[b.prioridad] ?? 9));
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
    required bool activo,
    required VoidCallback onTap,
  }) {
    return Material(
      color: BrandColors.surface,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: activo ? color : Colors.black.withOpacity(0.06), width: activo ? 2 : 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(child: Text(titulo, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: color))),
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(color: color.withOpacity(0.12), borderRadius: BorderRadius.circular(8)),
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

  /// [porFila]: cuántas tarjetas van por fila (6 en la lista ancha, 3
  /// cuando la lista está al lado del detalle y hay menos espacio).
  Widget _buildResumen({int porFila = 6}) {
    final total = _tickets.length;
    final abiertos = _tickets.where((t) => t.estado == 'Abierto').length;
    final enProgreso = _tickets.where((t) => t.estado == 'En progreso').length;
    final criticos = _tickets.where((t) => t.prioridad == 'Crítica' && t.estado != 'Resuelto').length;
    final resueltos = _tickets.where((t) => t.estado == 'Resuelto').length;
    final cerrados = _tickets.where((t) => t.estado == 'Cerrado').length;

    final tarjetas = [
      _statCard(
          titulo: 'Total',
          valor: '$total',
          subtitulo: 'ver todos',
          icon: Icons.inbox_outlined,
          color: BrandColors.text,
          activo: _filters.estado == null && _filters.prioridad == null,
          onTap: _limpiarFiltroRapido),
      _statCard(
          titulo: 'Abiertos',
          valor: '$abiertos',
          subtitulo: 'por atender',
          icon: Icons.schedule,
          color: BrandColors.slateLight,
          activo: _filters.estado == 'Abierto',
          onTap: () => _toggleFiltroEstado('Abierto')),
      _statCard(
          titulo: 'En Progreso',
          valor: '$enProgreso',
          subtitulo: 'en atención',
          icon: Icons.trending_up,
          color: BrandColors.orange,
          activo: _filters.estado == 'En progreso',
          onTap: () => _toggleFiltroEstado('En progreso')),
      _statCard(
          titulo: 'Críticos',
          valor: '$criticos',
          subtitulo: 'prioritarios',
          icon: Icons.priority_high,
          color: Colors.red,
          activo: _filters.prioridad == 'Crítica',
          onTap: () => _toggleFiltroPrioridad('Crítica')),
      _statCard(
          titulo: 'Resueltos',
          valor: '$resueltos',
          subtitulo: 'completados',
          icon: Icons.check_circle_outline,
          color: Colors.green,
          activo: _filters.estado == 'Resuelto',
          onTap: () => _toggleFiltroEstado('Resuelto')),
      // Tarjeta nueva: mismo patrón que las anteriores, solo cambia el
      // estado que compara/envía. _toggleFiltroEstado ya es genérico (no
      // hubo que crear un método nuevo) — solo hacía falta contar los
      // tickets en estado 'Cerrado' y dibujar una tarjeta más.
      _statCard(
          titulo: 'Cerrados',
          valor: '$cerrados',
          subtitulo: 'validados',
          icon: Icons.lock_outline,
          color: Colors.blueGrey,
          activo: _filters.estado == 'Cerrado',
          onTap: () => _toggleFiltroEstado('Cerrado')),
    ];

    return Column(
      children: [
        for (var f = 0; f < tarjetas.length; f += porFila) ...[
          if (f > 0) const SizedBox(height: 12),
          Row(
            children: [
              for (var i = f; i < f + porFila && i < tarjetas.length; i++) ...[
                if (i > f) const SizedBox(width: 12),
                Expanded(child: tarjetas[i]),
              ],
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildResultadosYOrden() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text('${_ticketsOrdenados.length} tickets encontrados', style: TextStyle(fontWeight: FontWeight.w600, color: BrandColors.text)),
        SizedBox(
          width: 190,
          child: DropdownButtonFormField<_OrdenTec>(
            initialValue: _orden,
            isExpanded: true,
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: BrandColors.surface,
              contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: Colors.black.withOpacity(0.06))),
            ),
            items: const [
              DropdownMenuItem(value: _OrdenTec.recientes, child: Text('Más recientes')),
              DropdownMenuItem(value: _OrdenTec.antiguos, child: Text('Más antiguos')),
              DropdownMenuItem(value: _OrdenTec.prioridad, child: Text('Prioridad')),
            ],
            onChanged: (v) => setState(() => _orden = v ?? _OrdenTec.recientes),
          ),
        ),
      ],
    );
  }

  /// Chip compacto con el veredicto de SLA del ticket (Sla.estadoResumen,
  /// en utils/sla.dart) — mismo helper y mismos colores que usa esta
  /// misma fila en el panel de administrador (admin_panel_screen.dart),
  /// para que un ticket se vea igual de "a tiempo" o "vencido" sin
  /// importar quién lo esté mirando.
  Widget _chipSla(Ticket ticket) {
    final sla = Sla.estadoResumen(ticket);
    return SizedBox(
      width: 110,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(color: sla.color.withOpacity(0.15), borderRadius: BorderRadius.circular(8)),
        alignment: Alignment.center,
        child: Text(sla.texto, style: TextStyle(color: sla.color, fontSize: 11, fontWeight: FontWeight.bold)),
      ),
    );
  }

  Widget _buildRow(Ticket ticket, {bool maestro = false}) {
    // Lista al lado del detalle: tarjeta compacta, y al tocarla solo
    // cambia el panel derecho (ya no se abre el diálogo).
    // En el teléfono también se usa la tarjeta compacta (la fila ancha no
    // cabe), pero al tocarla se abre el detalle en ventana, como antes.
    if (usaFilaCompacta(context, maestro)) {
      return TicketFilaCompacta(
        ticket: ticket,
        seleccionado: maestro && ticket.id == _ticketSeleccionado?.id,
        onTap: maestro
            ? () => setState(() => _seleccionadoId = ticket.id)
            : () => showTicketDetailDialog(context, ticket, allowEdit: true, tecnicos: _tecnicos, onUpdated: (_) => _cargar()),
      );
    }
    return InkWell(
      onTap: () => showTicketDetailDialog(context, ticket, allowEdit: true, tecnicos: _tecnicos, onUpdated: (_) => _cargar()),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        // Mismo orden que en el panel de administrador: técnico ya no va
        // al final, y nivel (prioridad) y estado sí quedan al final.
        child: Row(
          children: [
            SizedBox(width: 50, child: Text('#${ticket.id}', style: TextStyle(fontWeight: FontWeight.bold, color: BrandColors.text))),
            Expanded(flex: 3, child: Text(ticket.titulo, maxLines: 1, overflow: TextOverflow.ellipsis)),
            Expanded(flex: 2, child: Text(ticket.solicitadoPorNombre, style: TextStyle(fontSize: 12, color: Colors.grey.shade600))),
            SizedBox(width: 130, child: Text(ticket.tecnicoAsignadoNombre ?? 'Sin asignar', style: TextStyle(fontSize: 12, color: Colors.grey.shade600))),
            _chipSla(ticket),
            SizedBox(
              width: 100,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(color: priorityColor(ticket.prioridad).withOpacity(0.15), borderRadius: BorderRadius.circular(8)),
                alignment: Alignment.center,
                child: Text(ticket.prioridad, style: TextStyle(color: priorityColor(ticket.prioridad), fontSize: 11, fontWeight: FontWeight.bold)),
              ),
            ),
            SizedBox(
              width: 120,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(color: statusColor(ticket.estado).withOpacity(0.15), borderRadius: BorderRadius.circular(8)),
                alignment: Alignment.center,
                child: Text(ticket.estado, style: TextStyle(color: statusColor(ticket.estado), fontSize: 11, fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // TicketMaestroDetalle (widgets/ticket_maestro_detalle.dart) decide
    // según el ancho: lista + detalle lado a lado, o solo la lista.
    return TicketMaestroDetalle(
      lista: _buildLista,
      seleccionado: _ticketSeleccionado,
      allowEdit: true,
      tecnicos: _tecnicos,
      onUpdated: (_) => _cargar(),
    );
  }

  /// La lista de tickets (lo que antes era todo el build). [maestro] es
  /// true cuando se dibuja al lado del detalle (versión compacta).
  Widget _buildLista(bool maestro) {
    return RefreshIndicator(
      onRefresh: _cargar,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Módulo de ayuda: invitaciones pendientes de otros técnicos.
            // Al aceptar una, se recarga la lista para que el ticket
            // aparezca en "Mis asignados".
            SolicitudesAyudaPanel(onAceptada: _cargar),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'asignados', label: Text('Mis asignados'), icon: Icon(Icons.assignment_ind_outlined)),
                ButtonSegment(value: 'todos', label: Text('Todos'), icon: Icon(Icons.list_alt_outlined)),
              ],
              selected: {_filters.scope ?? 'asignados'},
              onSelectionChanged: (s) => _cambiarScope(s.first),
              style: SegmentedButton.styleFrom(
                backgroundColor: BrandColors.surface,
                selectedBackgroundColor: BrandColors.slateDark,
                selectedForegroundColor: Colors.white,
                foregroundColor: BrandColors.text,
              ),
            ),
            const SizedBox(height: 16),
            _buildResumen(porFila: usaFilaCompacta(context, maestro) ? 3 : 6),
            const SizedBox(height: 16),
            TicketFilterBar(
              filters: _filters,
              onChanged: (f) {
                setState(() => _filters = f);
                _cargar();
              },
            ),
            const SizedBox(height: 16),
            if (_loading)
              const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
            else if (_error != null)
              Padding(padding: const EdgeInsets.all(32), child: Center(child: Text(_error!, style: const TextStyle(color: Colors.red))))
            else if (_ticketsOrdenados.isEmpty)
              Padding(
                padding: const EdgeInsets.all(32),
                child: Center(child: Text(widget.query.isEmpty ? 'No hay tickets con estos filtros' : 'Sin resultados para tu búsqueda', style: TextStyle(color: Colors.grey.shade600))),
              )
            else ...[
              _buildResultadosYOrden(),
              const SizedBox(height: 12),
              Container(
                decoration: BoxDecoration(
                  color: BrandColors.surface,
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 10, offset: const Offset(0, 3))],
                ),
                child: Column(
                  children: [
                    for (var i = 0; i < _ticketsOrdenados.length; i++) ...[
                      _buildRow(_ticketsOrdenados[i], maestro: maestro),
                      if (i != _ticketsOrdenados.length - 1) const Divider(height: 1),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}