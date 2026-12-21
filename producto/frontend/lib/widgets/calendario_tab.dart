// ============================================================================
// widgets/calendario_tab.dart — Pestaña "Calendario", compartida entre el
// panel de Administrador y el de Técnico.
//
// Muestra, en un calendario mensual (usando el paquete table_calendar):
//   • BANDERA (píldora de color con el texto adentro) NARANJA en el día
//     en que un ticket "debería" tener su primera respuesta (según
//     utils/sla.dart), si todavía no la tiene.
//   • BANDERA ROJA/MORADA en el día en que un ticket "debería" estar
//     resuelto, si todavía no lo está.
//   • BANDERA AZUL en el día de cada "actividad" propia (algo que TÚ
//     agregaste a mano, que no es un ticket — una reunión, una tarea...).
//
// Antes cada evento se marcaba con un puntito de color debajo del número
// del día (solo un indicador de "aquí pasa algo"). Ahora, siguiendo el
// diseño pedido (como Google Calendar), cada evento dibuja su propia
// "bandera": un rectángulo de color con el TEXTO de la descripción
// adentro, para poder leer de un vistazo QUÉ pasa ese día sin tener que
// tocarlo primero. Si caben más banderas de las que hay espacio, se
// resume con "+N más".
//
// NOTA IMPORTANTE sobre un bug que hubo: el paquete table_calendar, por
// su cuenta, YA dibuja puntitos automáticos por cada evento que devuelve
// `eventLoader` (hasta calendarStyle.markersMaxCount, que por defecto es
// 4) — esto pasa AUNQUE tú definas tus propias celdas con
// calendarBuilders, porque son dos capas distintas: la celda (lo que tú
// dibujas) y los "markers" (lo que table_calendar dibuja solo). Por eso,
// aunque ya habíamos reemplazado el contenido de la celda por las
// banderas, seguían apareciendo puntitos: eran los del paquete, no los
// nuestros. Se arregla poniendo `markersMaxCount: 0` en el
// CalendarStyle, para apagar esa capa automática y dejar que solo se
// vean nuestras banderas.
//
// También se agregó la posibilidad de saltar directamente a otro mes
// (sin tener que darle "siguiente" muchas veces): tocando el título del
// mes, o el botón "Ir a un mes", se abre _MesAnioDialog, un selector
// simple de año + mes.
//
// Al tocar un día se muestra, debajo, la lista de esas cosas para ESE día.
// Tocar un ticket abre su detalle de siempre; tocar una actividad permite
// editarla o borrarla. El botón "+ Nueva actividad" crea una.
//
// Este widget NO decide qué tickets mostrar — eso lo decide quien lo usa
// (el panel de administrador pasa "todos los tickets de la empresa", el
// de técnico pasa "solo los míos"), pasándole la función `cargarTickets`.
// Así, un mismo widget sirve para los dos paneles sin repetir código.
// ============================================================================

import 'package:flutter/material.dart';
import 'package:table_calendar/table_calendar.dart';
import '../models/actividad.dart';
import '../models/ticket.dart';
import '../services/actividad_service.dart';
import '../services/ticket_service.dart';
import '../utils/brand_colors.dart';
import '../utils/sla.dart';
import '../utils/ticket_style.dart';
import 'ticket_detail_dialog.dart';

enum _TipoEvento { respuesta, resolucion, actividad }

class _EventoCalendario {
  final _TipoEvento tipo;
  final DateTime fecha;
  final String titulo;
  final String subtitulo;
  final Color color;
  final IconData icono;
  final Ticket? ticket;
  final Actividad? actividad;

  const _EventoCalendario({
    required this.tipo,
    required this.fecha,
    required this.titulo,
    required this.subtitulo,
    required this.color,
    required this.icono,
    this.ticket,
    this.actividad,
  });
}

/// Quita la hora de una fecha, para poder usarla como llave de un mapa
/// ("2 de marzo a las 14:32" y "2 de marzo a las 09:10" deben caer en la
/// misma casilla del calendario).
DateTime _soloFecha(DateTime d) => DateTime(d.year, d.month, d.day);

class CalendarioTab extends StatefulWidget {
  /// Quien use este widget decide QUÉ tickets se muestran (admin: todos
  /// los de la empresa; técnico: solo los suyos).
  final Future<List<Ticket>> Function() cargarTickets;
  final List<TecnicoResumen> tecnicos;
  final bool allowEditTickets;

  const CalendarioTab({
    super.key,
    required this.cargarTickets,
    this.tecnicos = const [],
    this.allowEditTickets = true,
  });

  @override
  State<CalendarioTab> createState() => _CalendarioTabState();
}

class _CalendarioTabState extends State<CalendarioTab> {
  List<Ticket> _tickets = [];
  List<Actividad> _actividades = [];
  Map<DateTime, List<_EventoCalendario>> _eventosPorDia = {};
  bool _loading = true;
  String? _error;

  DateTime _mesEnfocado = DateTime.now();
  DateTime _diaSeleccionado = _soloFecha(DateTime.now());

  @override
  void initState() {
    super.initState();
    _cargarTodo();
  }

  Future<void> _cargarTodo() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final resultados = await Future.wait([
        widget.cargarTickets(),
        ActividadService.listar(),
      ]);
      if (!mounted) return;
      _tickets = resultados[0] as List<Ticket>;
      _actividades = resultados[1] as List<Actividad>;
      _construirEventos();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // Recorre tickets + actividades UNA sola vez y arma un mapa
  // "día -> lista de eventos ese día", para que el calendario no tenga
  // que recalcular nada cada vez que dibuja una casilla.
  void _construirEventos() {
    final mapa = <DateTime, List<_EventoCalendario>>{};

    void agregar(_EventoCalendario evento) {
      final llave = _soloFecha(evento.fecha);
      mapa.putIfAbsent(llave, () => []).add(evento);
    }

    for (final t in _tickets) {
      if (t.tiempoRespuesta == null && t.estado != 'Resuelto' && t.estado != 'Cerrado') {
        agregar(_EventoCalendario(
          tipo: _TipoEvento.respuesta,
          fecha: Sla.fechaLimiteRespuesta(t),
          titulo: 'Responder ticket #${t.id}',
          subtitulo: t.titulo,
          color: Sla.respuestaVencida(t) ? Colors.red : BrandColors.orange,
          icono: Icons.reply_outlined,
          ticket: t,
        ));
      }
      if (t.estado != 'Resuelto' && t.estado != 'Cerrado') {
        agregar(_EventoCalendario(
          tipo: _TipoEvento.resolucion,
          fecha: Sla.fechaLimiteResolucion(t),
          titulo: 'Resolver ticket #${t.id}',
          subtitulo: t.titulo,
          color: Sla.resolucionVencida(t) ? Colors.red.shade900 : Colors.purple,
          icono: Icons.task_alt_outlined,
          ticket: t,
        ));
      }
    }

    for (final a in _actividades) {
      agregar(_EventoCalendario(
        tipo: _TipoEvento.actividad,
        fecha: a.fechaInicio,
        titulo: a.titulo,
        subtitulo: a.descripcion ?? '',
        color: Colors.blue,
        icono: Icons.event_note_outlined,
        actividad: a,
      ));
    }

    setState(() => _eventosPorDia = mapa);
  }

  List<_EventoCalendario> _eventosDe(DateTime dia) => _eventosPorDia[_soloFecha(dia)] ?? [];

  Future<void> _abrirTicket(Ticket ticket) async {
    await showTicketDetailDialog(
      context,
      ticket,
      allowEdit: widget.allowEditTickets,
      tecnicos: widget.tecnicos,
      onUpdated: (_) => _cargarTodo(),
    );
  }

  Future<void> _abrirFormularioActividad({Actividad? actividadExistente}) async {
    final resultado = await showDialog<bool>(
      context: context,
      builder: (context) => _ActividadDialog(
        actividadExistente: actividadExistente,
        fechaSugerida: _diaSeleccionado,
      ),
    );
    if (resultado == true) _cargarTodo();
  }

  Future<void> _eliminarActividad(Actividad a) async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('¿Eliminar actividad?'),
        content: Text('Se eliminará "${a.titulo}". Esto no se puede deshacer.'),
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
    if (confirmar != true) return;
    try {
      await ActividadService.eliminar(a.id);
      _cargarTodo();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  /// Abre el selector de "año + mes" y, si el usuario elige uno, salta el
  /// calendario directamente a ese mes — sin tener que tocar "siguiente"
  /// una y otra vez para llegar, por ejemplo, a diciembre desde enero.
  Future<void> _elegirMesAnio() async {
    final elegido = await showDialog<DateTime>(
      context: context,
      builder: (context) => _MesAnioDialog(inicial: _mesEnfocado),
    );
    if (elegido != null) {
      setState(() {
        _mesEnfocado = elegido;
        // Si el mes elegido no es el mes del día seleccionado, movemos
        // también la selección al día 1 de ese mes — así el usuario ve
        // de inmediato el resumen de "ese" día en vez de quedarse viendo
        // la lista de un día de un mes que ya ni se ve en pantalla.
        if (elegido.year != _diaSeleccionado.year || elegido.month != _diaSeleccionado.month) {
          _diaSeleccionado = _soloFecha(elegido);
        }
      });
    }
  }

  /// Cuántas banderas caben antes de resumir el resto con "+N más" —
  /// número chico a propósito, porque cada bandera ahora ocupa una línea
  /// completa (ya no es un puntito de 6px que cabían diez en una fila).
  static const int _maxBanderasPorCelda = 2;

  /// Dibuja UNA casilla del calendario (un día), con borde propio — así
  /// se ve una cuadrícula real en vez de números "flotando" sin marcar,
  /// como en la referencia de Google Calendar que se pidió imitar.
  ///
  /// `esHoy` y `seleccionado` cambian el color de fondo/borde para que
  /// esos dos casos se distingan de un día normal; `fueraDeMes` atenúa el
  /// número (días del mes anterior/siguiente, cuando llegan a mostrarse).
  Widget _celdaDia(DateTime day, {bool esHoy = false, bool seleccionado = false, bool fueraDeMes = false}) {
    final eventos = _eventosDe(day);
    final visibles = eventos.take(_maxBanderasPorCelda).toList();
    final restantes = eventos.length - visibles.length;

    Color colorTexto = fueraDeMes ? Colors.grey.shade400 : BrandColors.text;
    Color colorFondo = BrandColors.surface;
    Border borde = Border.all(color: Colors.black.withOpacity(0.08));

    if (seleccionado) {
      colorFondo = BrandColors.orange;
      colorTexto = Colors.white;
      borde = Border.all(color: BrandColors.orange, width: 1.4);
    } else if (esHoy) {
      colorFondo = BrandColors.orange.withOpacity(0.10);
      borde = Border.all(color: BrandColors.orange, width: 1.4);
    }

    // OJO con esto: antes (cuando el contenido de la celda era un Stack
    // con el número y los puntitos) el recuadro llenaba SOLO todo el
    // espacio que le daba la cuadrícula, porque un Stack sin hijos "no
    // posicionados" se estira automáticamente al tamaño disponible. Al
    // cambiar a un Column para poder apilar las banderas, ese llenado
    // automático se perdió: un Column, por defecto, solo ocupa el alto
    // de SU CONTENIDO — así que el recuadro (blanco, con borde) quedaba
    // chico y "flotando" en el medio de una celda mucho más alta,
    // dejando esos huecos feos entre casillas que se ven en la imagen.
    // width/height: double.infinity fuerzan al recuadro a estirarse y
    // ocupar TODA la celda otra vez, como al inicio.
    return Container(
      width: double.infinity,
      height: double.infinity,
      margin: const EdgeInsets.all(3),
      padding: const EdgeInsets.fromLTRB(6, 5, 5, 4),
      decoration: BoxDecoration(
        color: colorFondo,
        borderRadius: BorderRadius.circular(10),
        border: borde,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // El número del día. Cuando es "hoy" (y no está además
          // seleccionado, que ya pinta toda la celda de naranja), se
          // dibuja dentro de un círculo — el mismo "badge" redondo que
          // se pidió imitar de la imagen de referencia para marcar el
          // día actual.
          if (esHoy && !seleccionado)
            Container(
              width: 22,
              height: 22,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: BrandColors.orange,
                shape: BoxShape.circle,
                boxShadow: [BoxShadow(color: BrandColors.orange.withOpacity(0.35), blurRadius: 4, offset: const Offset(0, 1))],
              ),
              child: Text(
                '${day.day}',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white),
              ),
            )
          else
            Text(
              '${day.day}',
              style: TextStyle(
                fontSize: 13,
                fontWeight: seleccionado ? FontWeight.bold : FontWeight.w600,
                color: colorTexto,
              ),
            ),
          const SizedBox(height: 4),
          // Una "bandera" por evento: antes aquí solo había un puntito de
          // color (ver _EventoCalendario más arriba); ahora es una
          // píldora con el TEXTO del evento adentro, para leer de un
          // vistazo qué pasa ese día.
          for (final e in visibles) _banderaEvento(e, sobreFondoOscuro: seleccionado),
          if (restantes > 0)
            Padding(
              padding: const EdgeInsets.only(left: 1, top: 1),
              child: Text(
                '+$restantes más',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: seleccionado ? Colors.white70 : Colors.grey.shade600,
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Una "bandera": un rectángulo redondeado del color del evento
  /// (naranja = respuesta pendiente, morado/rojo = resolución, azul =
  /// actividad propia — los mismos colores que ya usaba _tarjetaEvento y
  /// la leyenda de abajo) con el título del evento adentro, cortado con
  /// "…" si no cabe. Esto es lo que reemplaza al puntito de antes.
  ///
  /// `sobreFondoOscuro` es true cuando la celda del día está seleccionada
  /// (fondo naranja sólido): ahí se usa una bandera semitransparente
  /// blanca en vez del color normal, porque el color del evento se
  /// perdería contra el naranja del fondo.
  Widget _banderaEvento(_EventoCalendario e, {bool sobreFondoOscuro = false}) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 2.5),
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2.5),
      decoration: BoxDecoration(
        color: sobreFondoOscuro ? Colors.white.withOpacity(0.3) : e.color,
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        e.titulo,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: Colors.white, height: 1.1),
      ),
    );
  }

  /// Encabezado de cada columna (LUN, MAR...), con el mismo estilo de
  /// casillas marcadas que el resto de la cuadrícula.
  Widget _celdaEncabezado(DateTime day) {
    const nombres = ['LUN', 'MAR', 'MIÉ', 'JUE', 'VIE', 'SÁB', 'DOM'];
    return Container(
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(vertical: 10),
      margin: const EdgeInsets.symmetric(horizontal: 2.5),
      decoration: BoxDecoration(
        color: BrandColors.background,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
      ),
      child: Text(
        nombres[day.weekday - 1],
        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: BrandColors.text, letterSpacing: 0.3),
      ),
    );
  }

  Widget _chipLeyenda(String texto, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 5),
        Text(texto, style: TextStyle(fontSize: 11.5, color: Colors.grey.shade700)),
      ],
    );
  }

  Widget _tarjetaEvento(_EventoCalendario e) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: BrandColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.black.withOpacity(0.06)),
      ),
      child: ListTile(
        onTap: e.ticket != null
            ? () => _abrirTicket(e.ticket!)
            : () => _abrirFormularioActividad(actividadExistente: e.actividad),
        leading: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(color: e.color.withOpacity(0.12), borderRadius: BorderRadius.circular(10)),
          alignment: Alignment.center,
          child: Icon(e.icono, size: 18, color: e.color),
        ),
        title: Text(e.titulo, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: BrandColors.text)),
        subtitle: e.subtitulo.isEmpty
            ? Text(formatFecha(e.fecha), style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600))
            : Text('${e.subtitulo}\n${formatFecha(e.fecha)}', style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600)),
        isThreeLine: e.subtitulo.isNotEmpty,
        trailing: e.actividad != null
            ? IconButton(
                icon: const Icon(Icons.delete_outline, size: 20, color: Colors.red),
                tooltip: 'Eliminar actividad',
                onPressed: () => _eliminarActividad(e.actividad!),
              )
            : Icon(Icons.chevron_right, color: Colors.grey.shade400),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) return Center(child: Text(_error!, style: const TextStyle(color: Colors.red)));

    final eventosDelDia = _eventosDe(_diaSeleccionado)..sort((a, b) => a.fecha.compareTo(b.fecha));

    return RefreshIndicator(
      onRefresh: _cargarTodo,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Botón para saltar directo a cualquier mes (no solo con las
            // flechitas de "anterior/siguiente" del calendario, que para
            // llegar lejos obligan a tocar muchas veces). Abre el mismo
            // selector que tocar el título del mes.
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Calendario',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: BrandColors.text),
                  ),
                  OutlinedButton.icon(
                    onPressed: _elegirMesAnio,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: BrandColors.text,
                      side: BorderSide(color: Colors.black.withOpacity(0.12)),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    icon: const Icon(Icons.calendar_month_outlined, size: 17),
                    label: const Text('Ir a un mes', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5)),
                  ),
                ],
              ),
            ),
            Container(
              decoration: BoxDecoration(
                color: BrandColors.surface,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 10, offset: const Offset(0, 3))],
              ),
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: TableCalendar<_EventoCalendario>(
                locale: 'es',
                firstDay: DateTime.utc(2020, 1, 1),
                lastDay: DateTime.utc(2035, 12, 31),
                focusedDay: _mesEnfocado,
                selectedDayPredicate: (day) => isSameDay(day, _diaSeleccionado),
                eventLoader: _eventosDe,
                startingDayOfWeek: StartingDayOfWeek.monday,
                calendarFormat: CalendarFormat.month,
                availableCalendarFormats: const {CalendarFormat.month: 'Mes'},
                headerStyle: HeaderStyle(
                  formatButtonVisible: false,
                  titleCentered: true,
                  titleTextStyle: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: BrandColors.text),
                ),
                // Antes bastaba con 54px de alto porque solo había un
                // número y, debajo, puntitos de 6px. Ahora cada celda
                // puede mostrar el número + hasta _maxBanderasPorCelda
                // banderas (una línea de texto cada una) + "+N más", así
                // que necesita más espacio vertical para no recortarse.
                // (No hace falta pasarse de alto: como la celda ahora SÍ
                // llena por completo su espacio — ver el comentario en
                // _celdaDia — con un valor ajustado al contenido real
                // alcanza, sin dejar tanto relleno vacío como antes.)
                rowHeight: 84,
                daysOfWeekHeight: 40,
                calendarStyle: const CalendarStyle(
                  outsideDaysVisible: false,
                  // Los estados (hoy, seleccionado, normal) ahora los pinta
                  // por completo _celdaDia como una casilla con borde —
                  // estas decoraciones circulares de antes ya no aplican.
                  isTodayHighlighted: false,
                  // ESTA es la línea que realmente apaga los puntitos:
                  // sin ella, table_calendar dibuja sus propios puntitos
                  // automáticos (hasta 4) por cada evento del día, POR
                  // ENCIMA de nuestras banderas — son dos capas distintas
                  // (ver la nota grande al inicio del archivo).
                  markersMaxCount: 0,
                ),
                // Tocar el título del mes ("septiembre 2026") también
                // abre el selector de mes/año — además del botón "Ir a
                // un mes" de arriba, para quien intente tocar el título
                // directamente (como en Google Calendar).
                onHeaderTapped: (_) => _elegirMesAnio(),
                // table_calendar, por defecto, solo dibuja el número del
                // día y deja que tú agregues "marcadores" encima. Acá se
                // reemplaza el día COMPLETO por _celdaDia(), que dibuja
                // el número + las banderas de eventos + el recuadro de la
                // celda — así se ve una cuadrícula real con el contenido
                // de cada día visible de un vistazo, como en la imagen de
                // referencia, en vez de números sueltos con puntitos.
                calendarBuilders: CalendarBuilders<_EventoCalendario>(
                  dowBuilder: (context, day) => _celdaEncabezado(day),
                  defaultBuilder: (context, day, focusedDay) => _celdaDia(day),
                  todayBuilder: (context, day, focusedDay) => _celdaDia(day, esHoy: true),
                  selectedBuilder: (context, day, focusedDay) => _celdaDia(day, seleccionado: true),
                  outsideBuilder: (context, day, focusedDay) => _celdaDia(day, fueraDeMes: true),
                ),
                onDaySelected: (seleccionado, enfocado) {
                  setState(() {
                    _diaSeleccionado = _soloFecha(seleccionado);
                    _mesEnfocado = enfocado;
                  });
                },
                onPageChanged: (enfocado) => _mesEnfocado = enfocado,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 16,
              runSpacing: 6,
              children: [
                _chipLeyenda('Respuesta pendiente', BrandColors.orange),
                _chipLeyenda('Resolución pendiente', Colors.purple),
                _chipLeyenda('Vencido', Colors.red),
                _chipLeyenda('Actividad propia', Colors.blue),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  formatFecha(_diaSeleccionado).split(' ').first,
                  style: TextStyle(fontWeight: FontWeight.bold, color: BrandColors.text, fontSize: 14),
                ),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: BrandColors.orange,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    elevation: 0,
                  ),
                  onPressed: () => _abrirFormularioActividad(),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Nueva actividad', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (eventosDelDia.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Center(child: Text('Nada para este día', style: TextStyle(color: Colors.grey.shade500))),
              )
            else
              ...eventosDelDia.map(_tarjetaEvento),
          ],
        ),
      ),
    );
  }
}

// ----------------------------------------------------------------------------
// Formulario para crear/editar una actividad. Se abre igual para las dos
// cosas: si "actividadExistente" viene con valor, es una edición (ya se
// sabe su id); si viene null, es una actividad nueva.
// ----------------------------------------------------------------------------
class _ActividadDialog extends StatefulWidget {
  final Actividad? actividadExistente;
  final DateTime fechaSugerida;

  const _ActividadDialog({this.actividadExistente, required this.fechaSugerida});

  @override
  State<_ActividadDialog> createState() => _ActividadDialogState();
}

class _ActividadDialogState extends State<_ActividadDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _tituloController;
  late final TextEditingController _descripcionController;
  late DateTime _fecha;
  late TimeOfDay _hora;
  bool _guardando = false;
  String? _error;

  bool get _esEdicion => widget.actividadExistente != null;

  @override
  void initState() {
    super.initState();
    final existente = widget.actividadExistente;
    _tituloController = TextEditingController(text: existente?.titulo ?? '');
    _descripcionController = TextEditingController(text: existente?.descripcion ?? '');
    final fechaBase = existente?.fechaInicio ?? widget.fechaSugerida;
    _fecha = _soloFecha(fechaBase);
    _hora = TimeOfDay(hour: fechaBase.hour, minute: fechaBase.minute);
  }

  @override
  void dispose() {
    _tituloController.dispose();
    _descripcionController.dispose();
    super.dispose();
  }

  Future<void> _elegirFecha() async {
    final elegida = await showDatePicker(
      context: context,
      initialDate: _fecha,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (elegida != null) setState(() => _fecha = elegida);
  }

  Future<void> _elegirHora() async {
    final elegida = await showTimePicker(context: context, initialTime: _hora);
    if (elegida != null) setState(() => _hora = elegida);
  }

  Future<void> _guardar() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _guardando = true;
      _error = null;
    });
    final fechaCompleta = DateTime(_fecha.year, _fecha.month, _fecha.day, _hora.hour, _hora.minute);
    try {
      if (_esEdicion) {
        await ActividadService.actualizar(
          id: widget.actividadExistente!.id,
          titulo: _tituloController.text.trim(),
          descripcion: _descripcionController.text,
          fechaInicio: fechaCompleta,
        );
      } else {
        await ActividadService.crear(
          titulo: _tituloController.text.trim(),
          descripcion: _descripcionController.text,
          fechaInicio: fechaCompleta,
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text(_esEdicion ? 'Editar actividad' : 'Nueva actividad'),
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
                  controller: _tituloController,
                  decoration: const InputDecoration(labelText: 'Título'),
                  validator: (v) => (v == null || v.trim().length < 2) ? 'Escribe un título' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _descripcionController,
                  decoration: const InputDecoration(labelText: 'Descripción (opcional)'),
                  maxLines: 3,
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _elegirFecha,
                        icon: const Icon(Icons.calendar_today, size: 16),
                        label: Text('${_fecha.day}/${_fecha.month}/${_fecha.year}'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _elegirHora,
                        icon: const Icon(Icons.access_time, size: 16),
                        label: Text(_hora.format(context)),
                      ),
                    ),
                  ],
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
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancelar')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: BrandColors.orange, foregroundColor: BrandColors.slateDark),
          onPressed: _guardando ? null : _guardar,
          child: _guardando
              ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Guardar'),
        ),
      ],
    );
  }
}

// ----------------------------------------------------------------------------
// Selector de "a qué mes saltar": un año con flechitas < > arriba, y una
// cuadrícula con los 12 meses abajo. Se devuelve (con Navigator.pop) la
// fecha del día 1 del mes elegido, o null si el usuario cancela — el
// mismo patrón que ya usan los otros diálogos de este archivo
// (_ActividadDialog, la confirmación de eliminar).
//
// Es un StatefulWidget propio (no showDatePicker de Flutter) porque
// showDatePicker está pensado para elegir un DÍA exacto, con toda una
// cuadrícula de días — mucho más de lo que hace falta aquí, donde solo
// interesa el mes. Este diálogo es más chico y más rápido de usar para
// ese caso.
// ----------------------------------------------------------------------------
class _MesAnioDialog extends StatefulWidget {
  final DateTime inicial;
  const _MesAnioDialog({required this.inicial});

  @override
  State<_MesAnioDialog> createState() => _MesAnioDialogState();
}

class _MesAnioDialogState extends State<_MesAnioDialog> {
  late int _anio;

  static const _meses = ['Ene', 'Feb', 'Mar', 'Abr', 'May', 'Jun', 'Jul', 'Ago', 'Sep', 'Oct', 'Nov', 'Dic'];

  @override
  void initState() {
    super.initState();
    _anio = widget.inicial.year;
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Ir a un mes', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: BrandColors.text)),
            const SizedBox(height: 14),
            // Selector de año: no es un dropdown con una lista larga de
            // años (poco práctico), sino simples flechitas para moverse
            // de a un año a la vez, como en la mayoría de calendarios.
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  onPressed: () => setState(() => _anio--),
                  icon: const Icon(Icons.chevron_left),
                  color: BrandColors.text,
                ),
                SizedBox(
                  width: 70,
                  child: Text(
                    '$_anio',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: BrandColors.text),
                  ),
                ),
                IconButton(
                  onPressed: () => setState(() => _anio++),
                  icon: const Icon(Icons.chevron_right),
                  color: BrandColors.text,
                ),
              ],
            ),
            const SizedBox(height: 6),
            // Los 12 meses del año elegido, en una cuadrícula de 3
            // columnas. El mes que ya se estaba viendo queda resaltado en
            // naranja, para ubicarse rápido antes de elegir otro.
            SizedBox(
              width: 300,
              child: GridView.count(
                crossAxisCount: 3,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 1.7,
                children: List.generate(12, (i) {
                  final mes = i + 1;
                  final esElMesActual = _anio == widget.inicial.year && mes == widget.inicial.month;
                  return OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      backgroundColor: esElMesActual ? BrandColors.orange : BrandColors.surface,
                      foregroundColor: esElMesActual ? Colors.white : BrandColors.text,
                      side: BorderSide(color: esElMesActual ? BrandColors.orange : Colors.black12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: () => Navigator.of(context).pop(DateTime(_anio, mes, 1)),
                    child: Text(_meses[i], style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                  );
                }),
              ),
            ),
            const SizedBox(height: 6),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancelar'),
            ),
          ],
        ),
      ),
    );
  }
}