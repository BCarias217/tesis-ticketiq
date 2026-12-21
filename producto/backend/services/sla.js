// ============================================================================
// services/sla.js — Tiempo máximo de primera respuesta (ITIL 4 / SLA) y
// aviso automático al técnico cuando está por vencer.
//
// ITIL 4 no impone un número exacto de horas — cada organización define su
// propio Acuerdo de Nivel de Servicio (SLA, "Service Level Agreement") —
// pero sí establece el PRINCIPIO que se aplica aquí: el tiempo máximo de
// primera respuesta debe ser proporcional a la PRIORIDAD del ticket (que
// ya combina impacto + urgencia, ver la matriz en services/asistenteIA.js).
// Mientras más crítico el ticket, menos tiempo se le da al técnico para
// darle una primera respuesta.
//
// Los números de abajo son los MISMOS que ya usaba el frontend
// (ticketiq_frontend/lib/utils/sla.dart) para planear el calendario — se
// repiten aquí a propósito, para que la app y el backend estén de acuerdo
// en qué significa "a tiempo". Si tu proyecto de graduación ya define
// otros tiempos de SLA, cambia este mapa (y el de sla.dart, para que
// sigan coincidiendo).
//
// "Primera respuesta" en este sistema = el momento en que el técnico pasa
// el ticket a estado 'En progreso' (ver el UPDATE en routes/tickets.js,
// que llena tickets.tiempo_respuesta con now() justo en ese momento).
// ============================================================================

const pool = require('../db');
const { crearNotificacion } = require('./notificaciones');

const HORAS_RESPUESTA = {
  Crítica: 1,
  Alta: 2,
  Media: 4,
  Baja: 8,
};

// Igual que HORAS_RESPUESTA de arriba, pero para el plazo de RESOLUCIÓN
// (que un ticket ya quede resuelto, no solo que alguien le haya
// respondido). Estos números son los MISMOS que ya usaba
// ticketiq_frontend/lib/utils/sla.dart (horasResolucion) — se agregan
// aquí porque el nuevo asistente de IA para técnicos (ver
// services/asistenteTecnicoIA.js) necesita calcular esto en el backend,
// no solo mostrarlo en la app.
const HORAS_RESOLUCION = {
  Crítica: 4,
  Alta: 8,
  Media: 24,
  Baja: 72,
};

// A qué fracción del tiempo total se le avisa al técnico que se le está
// acabando el plazo. 0.75 quiere decir "avisar apenas se consuma el 75%
// del tiempo permitido" — por ejemplo, para un ticket Crítico (1 hora), el
// aviso sale a los 45 minutos, dejando 15 minutos de margen antes de
// incumplir el SLA.
const FRACCION_AVISO = 0.75;

function horasRespuesta(prioridad) {
  return HORAS_RESPUESTA[prioridad] || HORAS_RESPUESTA.Media;
}

function horasResolucion(prioridad) {
  return HORAS_RESOLUCION[prioridad] || HORAS_RESOLUCION.Media;
}

/** Para cuándo se supone que un ticket debía tener su primera respuesta. */
function limiteRespuesta(ticket) {
  const horas = horasRespuesta(ticket.prioridad);
  return new Date(new Date(ticket.creado_en).getTime() + horas * 60 * 60 * 1000);
}

/** Para cuándo se supone que un ticket debía quedar RESUELTO por completo. */
function limiteResolucion(ticket) {
  const horas = horasResolucion(ticket.prioridad);
  return new Date(new Date(ticket.creado_en).getTime() + horas * 60 * 60 * 1000);
}

/** A partir de qué momento se le debe avisar al técnico (75% del plazo). */
function umbralAviso(ticket) {
  const horas = horasRespuesta(ticket.prioridad) * FRACCION_AVISO;
  return new Date(new Date(ticket.creado_en).getTime() + horas * 60 * 60 * 1000);
}

/**
 * Revisa todos los tickets abiertos que todavía no tienen primera
 * respuesta, y manda UNA sola notificación al técnico asignado apenas se
 * cumple el 75% de su plazo (y todavía no se ha vencido del todo). La
 * columna tickets.aviso_respuesta_enviado evita mandar la misma alerta una
 * y otra vez cada vez que corre este chequeo (cada pocos minutos, desde
 * el cron de server.js) — por eso se marca en true justo después de
 * mandarla.
 */
async function avisarProximosAVencer() {
  const resultado = await pool.query(
    `SELECT id, empresa_id, titulo, prioridad, tecnico_asignado, creado_en
     FROM tickets
     WHERE estado = 'Abierto'
       AND tiempo_respuesta IS NULL
       AND tecnico_asignado IS NOT NULL
       AND aviso_respuesta_enviado = false`
  );

  let avisados = 0;
  const ahora = new Date();

  for (const ticket of resultado.rows) {
    const limite = limiteRespuesta(ticket);
    const umbral = umbralAviso(ticket);

    // Todavía no llega al 75% del plazo: nada que hacer, se revisa de
    // nuevo en el siguiente chequeo. Si ya pasó el límite por completo,
    // tampoco se manda el aviso de "está por vencer" (ya venció) — eso
    // se deja para un futuro aviso de "SLA incumplido", fuera del
    // alcance de este chequeo.
    if (ahora < umbral || ahora >= limite) continue;

    await crearNotificacion({
      empresaId: ticket.empresa_id,
      usuarioId: ticket.tecnico_asignado,
      tipo: 'sla_proximo_a_vencer',
      titulo: 'El tiempo de primera respuesta está por vencer',
      mensaje: `El ticket "${ticket.titulo}" (prioridad ${ticket.prioridad}) necesita una primera respuesta antes de ${limite.toLocaleString('es-HN', {
        timeZone: 'America/Tegucigalpa',
        day: '2-digit',
        month: '2-digit',
        hour: '2-digit',
        minute: '2-digit',
        hour12: false,
      })}.`,
      ticketId: ticket.id,
    });

    await pool.query('UPDATE tickets SET aviso_respuesta_enviado = true WHERE id = $1', [ticket.id]);
    avisados++;
  }

  if (avisados > 0) {
    console.log(`SLA: se avisó a ${avisados} técnico(s) de un tiempo de primera respuesta próximo a vencer.`);
  }

  return avisados;
}

module.exports = {
  HORAS_RESPUESTA,
  HORAS_RESOLUCION,
  horasRespuesta,
  horasResolucion,
  limiteRespuesta,
  limiteResolucion,
  avisarProximosAVencer,
};
