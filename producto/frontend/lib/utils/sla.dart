// ============================================================================
// utils/sla.dart — Calcula, para cada ticket, "¿para cuándo se supone que
// debía tener una primera respuesta?" y "¿para cuándo se supone que debía
// estar resuelto?".
//
// IMPORTANTE — esto es una convención que yo (el asistente) definí, no
// algo que ya existiera en tu base de datos: tickets.tiempo_respuesta y
// tickets.tiempo_resolucion son las fechas REALES en que pasó cada cosa
// (se llenan solas cuando cambias el estado), pero antes de que eso pase
// son NULL — así que no sirven para planear "qué se me viene", que es
// para lo que quieres el calendario. Por eso se calcula una FECHA LÍMITE
// (meta) sumándole horas a la fecha de creación, según la prioridad.
//
// Los números de abajo son un punto de partida razonable; si tu proyecto
// de graduación ya tiene definidos otros tiempos de SLA (Service Level
// Agreement / Acuerdo de Nivel de Servicio), solo cambia estos mapas.
// ============================================================================

import 'package:flutter/material.dart';
import '../models/ticket.dart';

/// El resultado de Sla.estadoResumen(): un texto corto ("A tiempo",
/// "Vencido", "Fuera de plazo") y el color que le corresponde, listos
/// para pintar un chip sin que cada pantalla tenga que decidir sus
/// propios colores.
class SlaEstado {
  final String texto;
  final Color color;
  const SlaEstado(this.texto, this.color);
}

class Sla {
  /// Horas máximas para la primera respuesta, según prioridad.
  static const Map<String, int> horasRespuesta = {
    'Crítica': 1,
    'Alta': 2,
    'Media': 4,
    'Baja': 8,
  };

  /// Horas máximas para tener el ticket resuelto, según prioridad.
  static const Map<String, int> horasResolucion = {
    'Crítica': 4,
    'Alta': 8,
    'Media': 24,
    'Baja': 72,
  };

  static DateTime fechaLimiteRespuesta(Ticket t) {
    final horas = horasRespuesta[t.prioridad] ?? 8;
    return t.creadoEn.add(Duration(hours: horas));
  }

  static DateTime fechaLimiteResolucion(Ticket t) {
    final horas = horasResolucion[t.prioridad] ?? 72;
    return t.creadoEn.add(Duration(hours: horas));
  }

  /// true si ya se venció el plazo de respuesta y todavía nadie respondió.
  static bool respuestaVencida(Ticket t) {
    if (t.tiempoRespuesta != null) return false; // ya respondió, no importa cuándo
    return DateTime.now().isAfter(fechaLimiteRespuesta(t));
  }

  /// true si ya se venció el plazo de resolución y el ticket sigue abierto.
  static bool resolucionVencida(Ticket t) {
    if (t.estado == 'Resuelto' || t.estado == 'Cerrado') return false;
    return DateTime.now().isAfter(fechaLimiteResolucion(t));
  }

  // --- Cumplimiento HISTÓRICO -----------------------------------------------
  // respuestaVencida() y resolucionVencida() (arriba) responden "¿esto
  // TODAVÍA abierto va a incumplir si nadie hace nada?" -- comparan contra
  // DateTime.now(). Lo que sigue es distinto: mide, sobre un ticket que YA
  // tuvo su respuesta o resolución, si esa respuesta/resolución llegó
  // ANTES o DESPUÉS del límite de SLA. Sirve para reportes ("¿qué
  // porcentaje de los tickets se atendió a tiempo?"), no para alertas en
  // vivo.

  /// true si la primera respuesta llegó dentro del plazo de SLA. Un ticket
  /// que todavía no tiene respuesta no "cumplió" nada todavía, así que
  /// para ese caso esto da false (no confundir con respuestaVencida(),
  /// que es la pregunta contraria: "¿ya se pasó del límite?").
  static bool cumplioRespuesta(Ticket t) {
    if (t.tiempoRespuesta == null) return false;
    return !t.tiempoRespuesta!.isAfter(fechaLimiteRespuesta(t));
  }

  /// Lo mismo que cumplioRespuesta(), pero para la resolución.
  static bool cumplioResolucion(Ticket t) {
    if (t.tiempoResolucion == null) return false;
    return !t.tiempoResolucion!.isAfter(fechaLimiteResolucion(t));
  }

  /// Un solo veredicto resumido, para vistas compactas (listas, tablas)
  /// donde no hay espacio para separar respuesta y resolución como sí se
  /// hace en el detalle del ticket (ver ticket_detail_dialog.dart, que
  /// muestra los dos chips por separado con más detalle). Junta ambos
  /// plazos en un solo semáforo:
  ///
  /// - Ticket todavía abierto: "Vencido" (rojo) si CUALQUIERA de los dos
  ///   plazos ya se pasó sin cumplirse; "A tiempo" (verde) si ninguno se
  ///   ha vencido todavía — este es el caso que deja ver que un ticket se
  ///   está administrando bien, no solo cuándo algo salió mal.
  /// - Ticket ya resuelto/cerrado: "A tiempo" (verde) solo si AMBOS
  ///   plazos se cumplieron (el de respuesta no cuenta en contra si el
  ///   ticket saltó directo a "Resuelto" sin pasar por "En progreso" —
  ///   ahí tiempoRespuesta queda en null, y eso no es lo mismo que haber
  ///   incumplido); "Fuera de plazo" (rojo) si cualquiera de los dos se
  ///   incumplió.
  static SlaEstado estadoResumen(Ticket t) {
    final terminado = t.estado == 'Resuelto' || t.estado == 'Cerrado';
    if (terminado) {
      final respuestaOk = t.tiempoRespuesta == null || cumplioRespuesta(t);
      final resolucionOk = cumplioResolucion(t);
      return (respuestaOk && resolucionOk) ? const SlaEstado('A tiempo', Colors.green) : const SlaEstado('Fuera de plazo', Colors.red);
    }
    if (resolucionVencida(t) || respuestaVencida(t)) {
      return const SlaEstado('Vencido', Colors.red);
    }
    return const SlaEstado('A tiempo', Colors.green);
  }
}