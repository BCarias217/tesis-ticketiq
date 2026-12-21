import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/ticket.dart';
import '../models/usuario.dart';
import '../services/auth_service.dart';
import '../services/dashboard_service.dart';
import '../services/empresa_service.dart';
import '../services/ticket_service.dart';
import '../services/user_service.dart';
import '../utils/brand_colors.dart';
import '../utils/sla.dart';
import '../utils/ticket_style.dart';
import '../widgets/calendario_tab.dart';
import '../widgets/dashboard_chart.dart';
import '../widgets/dashboard_ia_panel.dart';
import '../widgets/notification_bell.dart';
import '../widgets/reportes_panel.dart';
import '../widgets/notificaciones_tab.dart';
import '../widgets/nuevo_ticket_dialog.dart';
import '../widgets/ticket_detail_dialog.dart';
import '../widgets/ticket_filter_bar.dart';
import '../widgets/ticket_maestro_detalle.dart';
import '../widgets/app_shell.dart';

class AdminPanelScreen extends StatefulWidget {
  const AdminPanelScreen({super.key});

  @override
  State<AdminPanelScreen> createState() => _AdminPanelScreenState();
}

class _AdminPanelScreenState extends State<AdminPanelScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  String _busqueda = '';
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
        TicketService.listar(const TicketFilters()),
        TicketService.listarTecnicos(),
      ]);
      if (!mounted) return;
      setState(() {
        _ticketsGlobal = resultados[0] as List<Ticket>;
        _tecnicosGlobal = resultados[1] as List<TecnicoResumen>;
      });
    } catch (_) {
      // Silencioso: solo alimenta la campana de notificaciones y el botón "Nuevo ticket" del encabezado.
    }
  }

  Future<void> _handleLogout() async {
    await AuthService.logout();
    if (!mounted) return;
    Navigator.of(context).pushReplacementNamed('/login');
  }

  void _abrirCriteriosClasificacion() {
    showDialog(context: context, builder: (context) => const _CriteriosClasificacionDialog());
  }

  /// Abre el detalle de un ticket desde una notificación.
  void _abrirTicketPorId(int ticketId) {
    final encontrados = _ticketsGlobal.where((t) => t.id == ticketId).toList();
    if (encontrados.isNotEmpty) {
      showTicketDetailDialog(context, encontrados.first, allowEdit: true, tecnicos: _tecnicosGlobal, onUpdated: (_) => _cargarDatosGlobales());
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No se encontró ese ticket en esta vista')),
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
    ShellDestino(etiqueta: 'Usuarios', icono: Icons.people_outline, iconoActivo: Icons.people),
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
              const _DashboardTab(),
              _UsuariosTab(query: _busqueda),
              _TicketsTab(query: _busqueda),
              CalendarioTab(
                cargarTickets: () => TicketService.listar(const TicketFilters()),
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
            rol: 'Administrador',
            buscador: _buildBuscador(),
            acciones: [
              IconButton(
                onPressed: _abrirCriteriosClasificacion,
                icon: Icon(Icons.rule_outlined, color: BrandColors.text),
                tooltip: 'Reglas de clasificación del asistente IA',
              ),
              NotificationBell(onAbrirTicket: _abrirTicketPorId),
            ],
            onNuevoTicket: _abrirNuevoTicket,
            onCerrarSesion: _handleLogout,
            cuerpo: cuerpo!,
          ),
        ),
      ),
    );
  }
}

class _DashboardTab extends StatefulWidget {
  const _DashboardTab();

  @override
  State<_DashboardTab> createState() => _DashboardTabState();
}

class _DashboardTabState extends State<_DashboardTab> {
  List<Ticket> _tickets = [];
  List<Usuario> _usuarios = [];
  bool _loading = true;
  String? _error;

  // Filtros del dashboard: null significa "sin filtrar por esto". Se
  // aplican sobre los tickets ya cargados (no se vuelve a pedir nada al
  // backend), porque todos los datos que necesitamos para filtrar
  // (fecha de creación, técnico asignado) ya vienen en cada Ticket.
  DateTimeRange? _rangoFechas;
  String? _tecnicoFiltroId;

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
        TicketService.listar(const TicketFilters()),
        UserService.listar(),
      ]);
      setState(() {
        _tickets = resultados[0] as List<Ticket>;
        _usuarios = resultados[1] as List<Usuario>;
      });
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Aplica los filtros de fecha y técnico sobre la lista completa de
  /// tickets. Todo lo demás en build() (tarjetas, gráficas) parte de esta
  /// lista ya filtrada, así que no hay que duplicar la lógica de filtrado.
  List<Ticket> get _ticketsFiltrados {
    return _tickets.where((t) {
      if (_rangoFechas != null) {
        final inicio = _rangoFechas!.start;
        // Se le suma un día al final para incluir todo el día seleccionado
        // (si no, "hasta el 5" excluiría los tickets creados esa misma tarde).
        final finExclusivo = _rangoFechas!.end.add(const Duration(days: 1));
        if (t.creadoEn.isBefore(inicio) || !t.creadoEn.isBefore(finExclusivo)) return false;
      }
      if (_tecnicoFiltroId != null && t.tecnicoAsignadoId != _tecnicoFiltroId) return false;
      return true;
    }).toList();
  }

  Future<void> _elegirRangoFechas() async {
    final ahora = DateTime.now();
    final rango = await showDateRangePicker(
      context: context,
      firstDate: DateTime(ahora.year - 3),
      lastDate: ahora,
      initialDateRange: _rangoFechas,
    );
    if (rango != null) setState(() => _rangoFechas = rango);
  }

  /// Convierte una duración en algo legible como "2d 3h" o "45m", para
  /// mostrar el tiempo promedio de resolución sin decimales raros.
  String _formatearDuracion(Duration d) {
    if (d.inDays >= 1) return '${d.inDays}d ${d.inHours % 24}h';
    if (d.inHours >= 1) return '${d.inHours}h ${d.inMinutes % 60}m';
    return '${d.inMinutes}m';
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

  /// Tarjeta blanca con título + la gráfica real (fl_chart) adentro. Antes
  /// aquí vivía la lógica de las barras de progreso (_barraDistribucion);
  /// ahora solo envuelve lo que dibuje DashboardChart.
  Widget _tarjetaGrafica(String titulo, Widget grafica) {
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
          grafica,
        ],
      ),
    );
  }

  Widget _botonRangoFechas() {
    final formato = DateFormat('dd/MM/yyyy');
    final etiqueta = _rangoFechas == null
        ? 'Todo el periodo'
        : '${formato.format(_rangoFechas!.start)} - ${formato.format(_rangoFechas!.end)}';
    return OutlinedButton.icon(
      onPressed: _elegirRangoFechas,
      icon: const Icon(Icons.date_range, size: 16),
      label: Text(etiqueta, style: const TextStyle(fontSize: 12.5)),
      style: OutlinedButton.styleFrom(
        backgroundColor: BrandColors.surface,
        side: BorderSide(color: Colors.black.withOpacity(0.1)),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      ),
    );
  }

  Widget _filtroTecnico() {
    final tecnicos = _usuarios.where((u) => u.rol == UserRole.tecnico).toList();
    return SizedBox(
      width: 200,
      child: DropdownButtonFormField<String?>(
        initialValue: _tecnicoFiltroId,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: 'Técnico',
          isDense: true,
          filled: true,
          fillColor: BrandColors.surface,
          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
        ),
        items: [
          const DropdownMenuItem<String?>(value: null, child: Text('Todos')),
          ...tecnicos.map((t) => DropdownMenuItem<String?>(value: t.id, child: Text(t.nombre, overflow: TextOverflow.ellipsis))),
        ],
        onChanged: (v) => setState(() => _tecnicoFiltroId = v),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) return Center(child: Text(_error!, style: const TextStyle(color: Colors.red)));

    final tickets = _ticketsFiltrados;

    final total = tickets.length;
    final abiertos = tickets.where((t) => t.estado == 'Abierto').length;
    final enProgreso = tickets.where((t) => t.estado == 'En progreso').length;
    final criticos = tickets.where((t) => t.prioridad == 'Crítica' && t.estado != 'Resuelto').length;
    final resueltos = tickets.where((t) => t.estado == 'Resuelto').length;
    final tecnicosActivos = _usuarios.where((u) => u.rol == UserRole.tecnico && u.activo).length;

    // Tiempo promedio de RESPUESTA y su cumplimiento de SLA: se calculan
    // solo sobre tickets que YA tuvieron una primera respuesta (tienen
    // tiempoRespuesta) — uno que sigue "Abierto" sin que nadie lo toque
    // todavía no tiene con qué medir cuánto tardó.
    final respondidosConTiempo = tickets.where((t) => t.tiempoRespuesta != null).toList();
    final tiempoPromRespuestaTexto = respondidosConTiempo.isEmpty
        ? 'Sin datos'
        : _formatearDuracion(
            Duration(
              milliseconds: (respondidosConTiempo
                          .map((t) => t.tiempoRespuesta!.difference(t.creadoEn).inMilliseconds)
                          .fold<int>(0, (a, b) => a + b) /
                      respondidosConTiempo.length)
                  .round(),
            ),
          );
    final cumplidosRespuestaDentroDePlazo = respondidosConTiempo.where(Sla.cumplioRespuesta).length;
    final cumplimientoSlaRespuestaTexto = respondidosConTiempo.isEmpty
        ? 'Sin datos'
        : '${((cumplidosRespuestaDentroDePlazo / respondidosConTiempo.length) * 100).round()}%';

    // Lo mismo, pero para RESOLUCIÓN. Antes esta era la única mitad que
    // existía en el dashboard (por eso "Cumplimiento SLA" a secas, sin
    // aclarar de qué) — ahora que hay dos, se renombra a "resolución"
    // para que no se confunda con la de respuesta de arriba.
    final resueltosConTiempo = tickets.where((t) => t.tiempoResolucion != null).toList();
    final tiempoPromedioTexto = resueltosConTiempo.isEmpty
        ? 'Sin datos'
        : _formatearDuracion(
            Duration(
              milliseconds: (resueltosConTiempo
                          .map((t) => t.tiempoResolucion!.difference(t.creadoEn).inMilliseconds)
                          .fold<int>(0, (a, b) => a + b) /
                      resueltosConTiempo.length)
                  .round(),
            ),
          );
    // Antes esta línea repetía "a mano" la comparación contra la fecha
    // límite (!t.tiempoResolucion!.isAfter(...)); ahora usa
    // Sla.cumplioResolucion(), la misma función que se usa más abajo para
    // la tabla por técnico — así la regla de "qué cuenta como cumplido"
    // vive en un solo lugar (sla.dart) en vez de repetirse en cada sitio
    // que la necesita.
    final cumplidosDentroDePlazo = resueltosConTiempo.where(Sla.cumplioResolucion).length;
    final cumplimientoSlaTexto =
        resueltosConTiempo.isEmpty ? 'Sin datos' : '${((cumplidosDentroDePlazo / resueltosConTiempo.length) * 100).round()}%';

    final porCategoria = <String, int>{};
    for (final t in tickets) {
      porCategoria[t.categoria] = (porCategoria[t.categoria] ?? 0) + 1;
    }
    final porPrioridad = <String, int>{};
    for (final p in ['Crítica', 'Alta', 'Media', 'Baja']) {
      final n = tickets.where((t) => t.prioridad == p).length;
      if (n > 0) porPrioridad[p] = n;
    }
    final datosCategoria = porCategoria.entries.map((e) => GraficaDato(etiqueta: e.key, valor: e.value)).toList();
    final datosPrioridad = porPrioridad.entries.map((e) => GraficaDato(etiqueta: e.key, valor: e.value)).toList();

    return RefreshIndicator(
      onRefresh: _cargar,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _botonRangoFechas(),
                _filtroTecnico(),
                if (_rangoFechas != null || _tecnicoFiltroId != null)
                  TextButton(
                    onPressed: () => setState(() {
                      _rangoFechas = null;
                      _tecnicoFiltroId = null;
                    }),
                    child: const Text('Limpiar filtros'),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(child: _statCard('Total Tickets', '$total', 'con los filtros actuales', Icons.inbox_outlined, BrandColors.text)),
                const SizedBox(width: 12),
                Expanded(child: _statCard('Abiertos', '$abiertos', 'por asignar', Icons.schedule, BrandColors.slateLight)),
                const SizedBox(width: 12),
                Expanded(child: _statCard('En Progreso', '$enProgreso', 'en atención', Icons.trending_up, BrandColors.orange)),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(child: _statCard('Críticos Activos', '$criticos', 'atención prioritaria', Icons.priority_high, Colors.red)),
                const SizedBox(width: 12),
                Expanded(child: _statCard('Resueltos', '$resueltos', 'completados', Icons.check_circle_outline, Colors.green)),
                const SizedBox(width: 12),
                Expanded(child: _statCard('Técnicos activos', '$tecnicosActivos', 'disponibles para asignar', Icons.support_agent, Colors.purple)),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(child: _statCard('Tiempo prom. respuesta', tiempoPromRespuestaTexto, 'primera respuesta (ITIL4/SLA)', Icons.bolt_outlined, Colors.blueAccent)),
                const SizedBox(width: 12),
                Expanded(child: _statCard('Cumplimiento SLA respuesta', cumplimientoSlaRespuestaTexto, 'respondidos dentro del plazo', Icons.rule_outlined, Colors.blueAccent)),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(child: _statCard('Tiempo prom. resolución', tiempoPromedioTexto, 'sobre tickets resueltos', Icons.timer_outlined, Colors.indigo)),
                const SizedBox(width: 12),
                Expanded(child: _statCard('Cumplimiento SLA resolución', cumplimientoSlaTexto, 'resueltos dentro del plazo', Icons.verified_outlined, Colors.teal)),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _tarjetaGrafica(
                    'Tickets por categoría',
                    DashboardChart(
                      tipo: 'pastel',
                      datos: datosCategoria,
                      colores: const {
                        'Incidente': Colors.red,
                        'Solicitud de servicio': BrandColors.slateLight,
                      },
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _tarjetaGrafica(
                    'Tickets por prioridad',
                    DashboardChart(
                      tipo: 'barra',
                      datos: datosPrioridad,
                      colores: {
                        'Crítica': Colors.red,
                        'Alta': BrandColors.orange,
                        'Media': Colors.amber.shade800,
                        'Baja': Colors.green,
                      },
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            // La tabla que pediste: los mismos dos indicadores de arriba
            // (tiempo promedio y cumplimiento de SLA), pero desglosados
            // POR TÉCNICO en vez de como un solo número para toda la
            // empresa. Es la que permite comparar y detectar oportunidades
            // de mejora (quién responde rápido pero resuelve lento, quién
            // tiene tickets Críticos incumpliendo, etc.) en vez de solo
            // saber el promedio general.
            _tarjetaGrafica('Eficacia por técnico (ITIL4 / SLA)', _tablaEficaciaTecnicos(_calcularEficaciaPorTecnico(tickets))),
            const SizedBox(height: 16),
            // Descarga de reportes en PDF / Excel (widgets/reportes_panel.dart).
            const ReportesPanel(),
            const SizedBox(height: 16),
            const DashboardIAPanel(),
          ],
        ),
      ),
    );
  }

  /// Calcula, para cada técnico de la empresa, sus métricas de SLA sobre
  /// la lista de tickets YA FILTRADA (respeta el mismo rango de fechas y
  /// filtro de técnico que el resto del dashboard). Un técnico sin ningún
  /// ticket en el periodo igual aparece en la tabla, con "—" en sus
  /// columnas — así se ve de un vistazo quién no tuvo actividad, no solo
  /// quién sí, en vez de que simplemente desaparezca de la lista.
  List<_EficaciaTecnico> _calcularEficaciaPorTecnico(List<Ticket> tickets) {
    final tecnicos = _usuarios.where((u) => u.rol == UserRole.tecnico).toList()
      ..sort((a, b) => a.nombre.compareTo(b.nombre));

    Duration? promedio(List<Ticket> lista, DateTime? Function(Ticket) campo) {
      if (lista.isEmpty) return null;
      final totalMs = lista.fold<int>(0, (acc, t) => acc + campo(t)!.difference(t.creadoEn).inMilliseconds);
      return Duration(milliseconds: (totalMs / lista.length).round());
    }

    double? cumplimiento(List<Ticket> lista, bool Function(Ticket) cumplioFn) {
      if (lista.isEmpty) return null;
      return lista.where(cumplioFn).length / lista.length;
    }

    return tecnicos.map((tecnico) {
      final propios = tickets.where((t) => t.tecnicoAsignadoId == tecnico.id).toList();
      final respondidos = propios.where((t) => t.tiempoRespuesta != null).toList();
      final resueltos = propios.where((t) => t.tiempoResolucion != null).toList();

      return _EficaciaTecnico(
        nombre: tecnico.nombre,
        asignados: propios.length,
        respondidos: respondidos.length,
        tiempoPromRespuesta: promedio(respondidos, (t) => t.tiempoRespuesta),
        cumplimientoRespuesta: cumplimiento(respondidos, Sla.cumplioRespuesta),
        resueltos: resueltos.length,
        tiempoPromResolucion: promedio(resueltos, (t) => t.tiempoResolucion),
        cumplimientoResolucion: cumplimiento(resueltos, Sla.cumplioResolucion),
      );
    }).toList();
  }

  /// Verde/ámbar/rojo según qué tan bien está cumpliendo ese porcentaje —
  /// el mismo criterio "semáforo" que ya se usa en otras partes de la app
  /// (por ejemplo statusColor en ticket_style.dart) para que el color siga
  /// significando lo mismo en toda la aplicación.
  Color _colorCumplimiento(double? pct) {
    if (pct == null) return Colors.grey.shade400;
    if (pct >= 0.9) return Colors.green;
    if (pct >= 0.7) return Colors.amber.shade800;
    return Colors.red;
  }

  String _formatearPorcentaje(double? pct) => pct == null ? '—' : '${(pct * 100).round()}%';

  Widget _celdaTabla(String texto, {Color? color, bool negrita = false}) {
    return Expanded(
      child: Text(
        texto,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 12,
          color: color ?? Colors.grey.shade700,
          fontWeight: negrita ? FontWeight.bold : FontWeight.normal,
        ),
      ),
    );
  }

  Widget _tablaEficaciaTecnicos(List<_EficaciaTecnico> filas) {
    if (filas.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Center(child: Text('Todavía no hay técnicos registrados', style: TextStyle(fontSize: 12, color: Colors.grey.shade500))),
      );
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            children: [
              Expanded(
                flex: 2,
                child: Text('Técnico', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: BrandColors.text)),
              ),
              _celdaTabla('Asignados', negrita: true),
              _celdaTabla('Resp. prom.', negrita: true),
              _celdaTabla('SLA resp.', negrita: true),
              _celdaTabla('Resol. prom.', negrita: true),
              _celdaTabla('SLA resol.', negrita: true),
            ],
          ),
        ),
        const Divider(height: 1),
        for (final fila in filas) ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              children: [
                Expanded(
                  flex: 2,
                  child: Text(fila.nombre, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: BrandColors.text)),
                ),
                _celdaTabla('${fila.asignados}'),
                _celdaTabla(fila.tiempoPromRespuesta == null ? '—' : _formatearDuracion(fila.tiempoPromRespuesta!)),
                _celdaTabla(
                  _formatearPorcentaje(fila.cumplimientoRespuesta),
                  color: _colorCumplimiento(fila.cumplimientoRespuesta),
                  negrita: true,
                ),
                _celdaTabla(fila.tiempoPromResolucion == null ? '—' : _formatearDuracion(fila.tiempoPromResolucion!)),
                _celdaTabla(
                  _formatearPorcentaje(fila.cumplimientoResolucion),
                  color: _colorCumplimiento(fila.cumplimientoResolucion),
                  negrita: true,
                ),
              ],
            ),
          ),
          const Divider(height: 1),
        ],
      ],
    );
  }
}

/// Una fila de la tabla "Eficacia por técnico": los mismos dos indicadores
/// del dashboard general (tiempo promedio y cumplimiento de SLA), pero ya
/// calculados para UN técnico en particular. Las duraciones/porcentajes
/// son null (en vez de 0) cuando ese técnico no tiene ningún ticket
/// respondido/resuelto todavía — null significa literalmente "sin datos",
/// distinto de "cumplió 0%", que sería un dato real pero muy malo.
class _EficaciaTecnico {
  final String nombre;
  final int asignados;
  final int respondidos;
  final Duration? tiempoPromRespuesta;
  final double? cumplimientoRespuesta;
  final int resueltos;
  final Duration? tiempoPromResolucion;
  final double? cumplimientoResolucion;

  const _EficaciaTecnico({
    required this.nombre,
    required this.asignados,
    required this.respondidos,
    this.tiempoPromRespuesta,
    this.cumplimientoRespuesta,
    required this.resueltos,
    this.tiempoPromResolucion,
    this.cumplimientoResolucion,
  });
}

class _UsuariosTab extends StatefulWidget {
  final String query;
  const _UsuariosTab({this.query = ''});

  @override
  State<_UsuariosTab> createState() => _UsuariosTabState();
}

class _UsuariosTabState extends State<_UsuariosTab> {
  List<Usuario> _usuarios = [];
  bool _loading = true;
  String? _error;

  List<Usuario> get _usuariosFiltrados {
    if (widget.query.trim().isEmpty) return _usuarios;
    final q = widget.query.trim().toLowerCase();
    return _usuarios.where((u) => u.nombre.toLowerCase().contains(q) || u.correo.toLowerCase().contains(q)).toList();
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
      final usuarios = await UserService.listar();
      setState(() => _usuarios = usuarios);
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _toggleActivo(Usuario usuario) async {
    try {
      await UserService.cambiarEstado(usuario.id, !usuario.activo);
      _cargar();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  void _abrirNuevoUsuario() {
    showDialog(
      context: context,
      builder: (context) => _NuevoUsuarioDialog(onCreado: _cargar),
    );
  }

  Color _rolColor(UserRole rol) {
    switch (rol) {
      case UserRole.administrador:
        return Colors.purple;
      case UserRole.tecnico:
        return BrandColors.orange;
      case UserRole.usuario:
        return Colors.blueGrey;
    }
  }

  /// Versión para teléfono de la fila de usuario: en vez de una sola fila
  /// ancha (que no cabe), los datos van en 3 renglones:
  ///   Nombre ............................ [rol]
  ///   correo@empresa.com
  ///   [interruptor] Activo          ✏️ 🔑 🗑️
  Widget _buildRowCompacta(Usuario usuario) {
    final esAdmin = usuario.rol == UserRole.administrador;
    final colorRol = _rolColor(usuario.rol);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(usuario.nombre,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: BrandColors.text, fontWeight: FontWeight.w700, fontSize: 15)),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: colorRol.withOpacity(0.15), borderRadius: BorderRadius.circular(8)),
                child: Text(userRoleToString(usuario.rol),
                    style: TextStyle(color: colorRol, fontSize: 11, fontWeight: FontWeight.bold)),
              ),
              const SizedBox(width: 8),
            ],
          ),
          const SizedBox(height: 4),
          Text(usuario.correo, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.grey.shade600, fontSize: 12.5)),
          Row(
            children: [
              if (!esAdmin) ...[
                Switch(
                  value: usuario.activo,
                  activeThumbColor: BrandColors.slateDark,
                  onChanged: (_) => _toggleActivo(usuario),
                ),
                Text(usuario.activo ? 'Activo' : 'Inactivo', style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
              ],
              const Spacer(),
              if (!esAdmin)
                IconButton(
                  onPressed: () => _abrirEditarUsuario(usuario),
                  icon: Icon(Icons.edit_outlined, size: 20, color: BrandColors.text),
                  tooltip: 'Editar',
                ),
              IconButton(
                onPressed: () => _abrirCambiarPassword(usuario),
                icon: Icon(Icons.key_outlined, size: 20, color: BrandColors.text),
                tooltip: 'Cambiar contraseña',
              ),
              if (!esAdmin)
                IconButton(
                  onPressed: () => _confirmarEliminar(usuario),
                  icon: const Icon(Icons.delete_outline, size: 20, color: Colors.red),
                  tooltip: 'Eliminar',
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildRow(Usuario usuario) {
    // En pantallas angostas (teléfono) la fila ancha no cabe.
    if (MediaQuery.of(context).size.width < 700) return _buildRowCompacta(usuario);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Expanded(flex: 2, child: Text(usuario.nombre, style: TextStyle(color: BrandColors.text, fontWeight: FontWeight.w600))),
          Expanded(flex: 3, child: Text(usuario.correo, style: TextStyle(color: Colors.grey.shade600, fontSize: 12.5))),
          SizedBox(
            width: 120,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(color: _rolColor(usuario.rol).withOpacity(0.15), borderRadius: BorderRadius.circular(8)),
              alignment: Alignment.center,
              child: Text(
                userRoleToString(usuario.rol),
                style: TextStyle(color: _rolColor(usuario.rol), fontSize: 11, fontWeight: FontWeight.bold),
              ),
            ),
          ),
          SizedBox(
            width: 110,
            child: usuario.rol == UserRole.administrador
                ? const SizedBox()
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Switch(
                        value: usuario.activo,
                        activeThumbColor: BrandColors.slateDark,
                        onChanged: (_) => _toggleActivo(usuario),
                      ),
                      Text(usuario.activo ? 'Activo' : 'Inactivo', style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
                    ],
                  ),
          ),
          // Editar y Eliminar se ocultan para administradores por la misma
          // razón que ya se oculta el interruptor de activo/inactivo unas
          // líneas arriba: esta pantalla gestiona técnicos y usuarios
          // normales, no cuentas de administrador. El backend también
          // rechaza estas dos acciones sobre un administrador aunque se
          // llamara a la API directamente (ver routes/usuarios.js).
          if (usuario.rol != UserRole.administrador) ...[
            IconButton(
              onPressed: () => _abrirEditarUsuario(usuario),
              icon: Icon(Icons.edit_outlined, size: 20, color: BrandColors.text),
              tooltip: 'Editar',
            ),
            IconButton(
              onPressed: () => _abrirCambiarPassword(usuario),
              icon: Icon(Icons.key_outlined, size: 20, color: BrandColors.text),
              tooltip: 'Cambiar contraseña',
            ),
            IconButton(
              onPressed: () => _confirmarEliminar(usuario),
              icon: const Icon(Icons.delete_outline, size: 20, color: Colors.red),
              tooltip: 'Eliminar',
            ),
          ] else
            IconButton(
              onPressed: () => _abrirCambiarPassword(usuario),
              icon: Icon(Icons.key_outlined, size: 20, color: BrandColors.text),
              tooltip: 'Cambiar contraseña',
            ),
        ],
      ),
    );
  }

  void _abrirCambiarPassword(Usuario usuario) {
    showDialog(
      context: context,
      builder: (context) => _CambiarPasswordDialog(usuario: usuario),
    );
  }

  void _abrirEditarUsuario(Usuario usuario) {
    showDialog(
      context: context,
      builder: (context) => _EditarUsuarioDialog(usuario: usuario, onGuardado: _cargar),
    );
  }

  /// Pide confirmación antes de eliminar (una acción que no se puede
  /// deshacer) y, si la persona confirma, llama al backend. Si el
  /// backend responde que hay historial asociado (tickets, comentarios,
  /// chats), ese mensaje llega tal cual en el SnackBar — por eso el
  /// texto del backend está escrito para que la persona lo entienda
  /// directamente, sin que este widget tenga que "traducirlo".
  Future<void> _confirmarEliminar(Usuario usuario) async {
    final confirmado = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Eliminar usuario'),
        content: Text(
          '¿Eliminar a "${usuario.nombre}" permanentemente? Esta acción no se puede deshacer.\n\n'
          'Si esta persona tiene tickets, comentarios o chats asociados, el sistema no va a dejar eliminarla '
          '— en ese caso, desactívala en vez de eliminarla.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (confirmado != true) return;

    try {
      await UserService.eliminar(usuario.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${usuario.nombre} fue eliminado')));
      _cargar();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _abrirNuevoUsuario,
        backgroundColor: BrandColors.orange,
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('Nuevo usuario'),
      ),
      body: RefreshIndicator(
        onRefresh: _cargar,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? Center(child: Text(_error!, style: const TextStyle(color: Colors.red)))
                : ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Container(
                        decoration: BoxDecoration(
                          color: BrandColors.surface,
                          borderRadius: BorderRadius.circular(14),
                          boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 10, offset: const Offset(0, 3))],
                        ),
                        child: Column(
                          children: [
                            for (var i = 0; i < _usuariosFiltrados.length; i++) ...[
                              _buildRow(_usuariosFiltrados[i]),
                              if (i != _usuariosFiltrados.length - 1) const Divider(height: 1),
                            ],
                            if (_usuariosFiltrados.isEmpty)
                              Padding(
                                padding: const EdgeInsets.all(32),
                                child: Center(child: Text(widget.query.isEmpty ? 'Aún no hay usuarios creados' : 'Sin resultados para tu búsqueda', style: TextStyle(color: Colors.grey.shade600))),
                              ),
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

class _NuevoUsuarioDialog extends StatefulWidget {
  final VoidCallback onCreado;

  const _NuevoUsuarioDialog({required this.onCreado});

  @override
  State<_NuevoUsuarioDialog> createState() => _NuevoUsuarioDialogState();
}

class _NuevoUsuarioDialogState extends State<_NuevoUsuarioDialog> {
  final _formKey = GlobalKey<FormState>();
  final _nombreController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  UserRole _rol = UserRole.usuario;
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _nombreController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _crear() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await UserService.crear(
        nombre: _nombreController.text.trim(),
        email: _emailController.text.trim(),
        password: _passwordController.text,
        rol: _rol,
      );
      if (!mounted) return;
      widget.onCreado();
      Navigator.of(context).pop();
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: const Text('Nuevo usuario'),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: _nombreController,
                  decoration: const InputDecoration(labelText: 'Nombre completo'),
                  validator: (v) => (v == null || v.trim().length < 2) ? 'Nombre inválido' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _emailController,
                  decoration: const InputDecoration(labelText: 'Correo'),
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) return 'Correo requerido';
                    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v.trim())) return 'Correo inválido';
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _passwordController,
                  decoration: const InputDecoration(labelText: 'Contraseña temporal'),
                  obscureText: true,
                  validator: (v) => (v == null || v.length < 8) ? 'Mínimo 8 caracteres' : null,
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<UserRole>(
                  initialValue: _rol,
                  decoration: const InputDecoration(labelText: 'Rol'),
                  items: const [
                    DropdownMenuItem(value: UserRole.usuario, child: Text('Usuario')),
                    DropdownMenuItem(value: UserRole.tecnico, child: Text('Técnico')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _rol = v);
                  },
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, style: const TextStyle(color: Colors.red, fontSize: 12)),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancelar')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: BrandColors.orange, foregroundColor: BrandColors.slateDark),
          onPressed: _loading ? null : _crear,
          child: _loading
              ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Crear'),
        ),
      ],
    );
  }
}

/// Diálogo para corregir nombre, correo o rol de un usuario que ya existe.
/// Es casi idéntico a _NuevoUsuarioDialog, con dos diferencias: no pide
/// contraseña (eso ya tiene su propio diálogo, _CambiarPasswordDialog), y
/// los campos arrancan llenos con los datos actuales del usuario en vez
/// de vacíos.
class _EditarUsuarioDialog extends StatefulWidget {
  final Usuario usuario;
  final VoidCallback onGuardado;

  const _EditarUsuarioDialog({required this.usuario, required this.onGuardado});

  @override
  State<_EditarUsuarioDialog> createState() => _EditarUsuarioDialogState();
}

class _EditarUsuarioDialogState extends State<_EditarUsuarioDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nombreController;
  late final TextEditingController _emailController;
  late UserRole _rol;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // Se llenan los controladores con lo que ya tiene el usuario en vez
    // de arrancar vacíos, como sí hace _NuevoUsuarioDialog — la persona
    // está corrigiendo datos que ya existen, no escribiendo desde cero.
    _nombreController = TextEditingController(text: widget.usuario.nombre);
    _emailController = TextEditingController(text: widget.usuario.correo);
    _rol = widget.usuario.rol;
  }

  @override
  void dispose() {
    _nombreController.dispose();
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _guardar() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await UserService.editar(
        id: widget.usuario.id,
        nombre: _nombreController.text.trim(),
        email: _emailController.text.trim(),
        rol: _rol,
      );
      if (!mounted) return;
      widget.onGuardado();
      Navigator.of(context).pop();
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: const Text('Editar usuario'),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: _nombreController,
                  decoration: const InputDecoration(labelText: 'Nombre completo'),
                  validator: (v) => (v == null || v.trim().length < 2) ? 'Nombre inválido' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _emailController,
                  decoration: const InputDecoration(labelText: 'Correo'),
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) return 'Correo requerido';
                    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v.trim())) return 'Correo inválido';
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<UserRole>(
                  initialValue: _rol,
                  decoration: const InputDecoration(labelText: 'Rol'),
                  items: const [
                    DropdownMenuItem(value: UserRole.usuario, child: Text('Usuario')),
                    DropdownMenuItem(value: UserRole.tecnico, child: Text('Técnico')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _rol = v);
                  },
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, style: const TextStyle(color: Colors.red, fontSize: 12)),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancelar')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: BrandColors.orange, foregroundColor: BrandColors.slateDark),
          onPressed: _loading ? null : _guardar,
          child: _loading
              ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Guardar'),
        ),
      ],
    );
  }
}

class _CambiarPasswordDialog extends StatefulWidget {
  final Usuario usuario;

  const _CambiarPasswordDialog({required this.usuario});

  @override
  State<_CambiarPasswordDialog> createState() => _CambiarPasswordDialogState();
}

class _CambiarPasswordDialogState extends State<_CambiarPasswordDialog> {
  final _formKey = GlobalKey<FormState>();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  Future<void> _cambiar() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await UserService.cambiarPassword(widget.usuario.id, _passwordController.text);
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Contraseña de ${widget.usuario.nombre} actualizada')),
      );
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text('Cambiar contraseña de ${widget.usuario.nombre}'),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: _passwordController,
                  decoration: const InputDecoration(labelText: 'Nueva contraseña'),
                  obscureText: true,
                  validator: (v) => (v == null || v.length < 8) ? 'Mínimo 8 caracteres' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _confirmController,
                  decoration: const InputDecoration(labelText: 'Confirmar contraseña'),
                  obscureText: true,
                  validator: (v) => (v != _passwordController.text) ? 'Las contraseñas no coinciden' : null,
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, style: const TextStyle(color: Colors.red, fontSize: 12)),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancelar')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: BrandColors.orange, foregroundColor: BrandColors.slateDark),
          onPressed: _loading ? null : _cambiar,
          child: _loading
              ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Cambiar'),
        ),
      ],
    );
  }
}

enum _OrdenAdmin { recientes, antiguos, prioridad }

const Map<String, int> _pesoPrioridadAdmin = {'Crítica': 0, 'Alta': 1, 'Media': 2, 'Baja': 3};

class _TicketsTab extends StatefulWidget {
  final String query;
  const _TicketsTab({this.query = ''});

  @override
  State<_TicketsTab> createState() => _TicketsTabState();
}

class _TicketsTabState extends State<_TicketsTab> {
  TicketFilters _filters = const TicketFilters();
  List<Ticket> _tickets = [];
  List<TecnicoResumen> _tecnicos = [];
  bool _loading = true;
  String? _error;
  _OrdenAdmin _orden = _OrdenAdmin.recientes;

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

  void _abrirNuevoTicket() {
    showNuevoTicketDialog(context, onCreado: _cargar, tecnicos: _tecnicos);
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
    setState(() => _filters = const TicketFilters());
    _cargar();
  }

  List<Ticket> get _ticketsOrdenados {
    var lista = [..._tickets];
    if (widget.query.trim().isNotEmpty) {
      final q = widget.query.trim().toLowerCase();
      lista = lista.where((t) => t.titulo.toLowerCase().contains(q) || t.descripcion.toLowerCase().contains(q) || '#${t.id}'.contains(q)).toList();
    }
    switch (_orden) {
      case _OrdenAdmin.recientes:
        lista.sort((a, b) => b.creadoEn.compareTo(a.creadoEn));
        break;
      case _OrdenAdmin.antiguos:
        lista.sort((a, b) => a.creadoEn.compareTo(b.creadoEn));
        break;
      case _OrdenAdmin.prioridad:
        lista.sort((a, b) => (_pesoPrioridadAdmin[a.prioridad] ?? 9).compareTo(_pesoPrioridadAdmin[b.prioridad] ?? 9));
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

    final tarjetas = [
      _statCard(
          titulo: 'Total Tickets',
          valor: '$total',
          subtitulo: 'ver todos',
          icon: Icons.inbox_outlined,
          color: BrandColors.text,
          activo: _filters.estado == null && _filters.prioridad == null,
          onTap: _limpiarFiltroRapido),
      _statCard(
          titulo: 'Abiertos',
          valor: '$abiertos',
          subtitulo: 'por asignar',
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
          titulo: 'Críticos Activos',
          valor: '$criticos',
          subtitulo: 'atención prioritaria',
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
          child: DropdownButtonFormField<_OrdenAdmin>(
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
              DropdownMenuItem(value: _OrdenAdmin.recientes, child: Text('Más recientes')),
              DropdownMenuItem(value: _OrdenAdmin.antiguos, child: Text('Más antiguos')),
              DropdownMenuItem(value: _OrdenAdmin.prioridad, child: Text('Prioridad')),
            ],
            onChanged: (v) => setState(() => _orden = v ?? _OrdenAdmin.recientes),
          ),
        ),
      ],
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
    return Scaffold(
      backgroundColor: Colors.transparent,
      // Con master-detail el botón flotante taparía el detalle (y la barra
      // superior ya tiene "Nuevo ticket"), así que solo se muestra sin él.
      floatingActionButton: maestro ? null : FloatingActionButton.extended(
        onPressed: _abrirNuevoTicket,
        backgroundColor: BrandColors.orange,
        icon: const Icon(Icons.add),
        label: const Text('Nuevo ticket'),
      ),
      body: RefreshIndicator(
      onRefresh: _cargar,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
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
      ),
    );
  }

  /// Chip compacto con el veredicto de SLA del ticket (Sla.estadoResumen,
  /// en utils/sla.dart) — mismo estilo de chip que ya usan prioridad y
  /// estado más abajo, para que se vea como parte de la misma fila y no
  /// como algo pegado aparte.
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
        // Orden pedido: el técnico ya no va al final (antes era lo
        // último de la fila) y nivel (prioridad) y estado sí quedan al
        // final, en ese orden — así la fila se lee de izquierda a
        // derecha como "qué es, quién lo pidió, quién lo atiende, va a
        // tiempo o no, y en qué nivel/estado está ahora".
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
}

class _CriteriosClasificacionDialog extends StatefulWidget {
  const _CriteriosClasificacionDialog();

  @override
  State<_CriteriosClasificacionDialog> createState() => _CriteriosClasificacionDialogState();
}

class _CriteriosClasificacionDialogState extends State<_CriteriosClasificacionDialog> {
  final _controller = TextEditingController();
  bool _loading = true;
  bool _guardando = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _cargar() async {
    try {
      final criterios = await EmpresaService.obtenerCriterios();
      _controller.text = criterios;
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _guardar() async {
    setState(() {
      _guardando = true;
      _error = null;
    });
    try {
      await EmpresaService.guardarCriterios(_controller.text);
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Reglas de clasificación actualizadas')));
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.rule_outlined, color: BrandColors.orange),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text('Reglas de clasificación del asistente', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: BrandColors.text)),
                  ),
                  IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close)),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Define aquí cómo debe clasificar el asistente de IA el impacto y la urgencia de un ticket. '
                'Estas reglas tienen prioridad sobre el criterio propio de la IA. Déjalo vacío para usar el criterio libre del asistente.',
                style: TextStyle(fontSize: 12.5, color: Colors.grey.shade600),
              ),
              const SizedBox(height: 16),
              if (_loading)
                const Padding(padding: EdgeInsets.symmetric(vertical: 32), child: Center(child: CircularProgressIndicator()))
              else
                TextField(
                  controller: _controller,
                  maxLines: 8,
                  decoration: InputDecoration(
                    hintText: 'Ej: Urgencia Alta solo si afecta a más de 10 personas o a un sistema crítico de facturación...',
                    filled: true,
                    fillColor: BrandColors.background,
                    contentPadding: const EdgeInsets.all(12),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                  ),
                ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: const TextStyle(color: Colors.red, fontSize: 12)),
              ],
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancelar')),
                  const SizedBox(width: 8),
                  FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: BrandColors.orange, foregroundColor: BrandColors.slateDark),
                    onPressed: (_loading || _guardando) ? null : _guardar,
                    child: _guardando
                        ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Text('Guardar'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}