// ============================================================================
// services/asistenteTecnicoIA.js — El "Asistente" del técnico (Gemini)
//
// Es un chatbot personal para cada técnico: puede preguntarle cosas como
// "¿qué tengo pendiente hoy?", "¿qué tengo para mañana?", "¿qué tengo esta
// semana?", "¿cuáles son mis tickets más críticos?", "¿qué debo
// contestar?" o pedirle cualquier otra ayuda.
//
// DECISIÓN DE DISEÑO IMPORTANTE — por qué esto NO usa "function calling"
// (a diferencia de services/dashboardIA.js, que sí lo usa):
//
// dashboardIA.js necesita function calling porque no sabe de antemano QUÉ
// va a preguntar el administrador (puede pedir cualquier agrupación,
// cualquier filtro) — por eso deja que el modelo arme la consulta.
//
// Aquí el problema es distinto: YA sabemos exactamente qué datos importan
// (los tickets abiertos del técnico, con sus plazos de SLA) y ya sabemos
// que las fechas ("¿es hoy, mañana o esta semana?") las tiene que decidir
// CÓDIGO, no el modelo — los modelos de lenguaje son famosos por
// equivocarse sumando/restando fechas. Entonces, en vez de dejar que
// Gemini "pida" los datos, aquí se hace al revés: se calculan los plazos
// y se clasifican ("vencido"/"hoy"/"mañana"/"esta semana") con JavaScript
// puro y determinista, y se le entrega a Gemini ese resumen YA LISTO como
// contexto de la conversación — su único trabajo es leerlo y redactar una
// respuesta breve, clara y útil en español. Así nunca puede "inventarse"
// un ticket o una fecha que no exista.
// ============================================================================

const { GoogleGenerativeAI } = require('@google/generative-ai');
const pool = require('../db');
const { conReintentos } = require('./geminiUtils');
const { limiteRespuesta, limiteResolucion } = require('./sla');

const genAI = new GoogleGenerativeAI(process.env.GEMINI_API_KEY);
// Mismo modelo que ya usan asistenteIA.js y dashboardIA.js — ver el
// historial de nombres de modelo probados en los comentarios de esos
// archivos (dashboardIA.js tiene el detalle completo).
const MODEL = 'gemini-3.6-flash';

// Honduras (America/Tegucigalpa) está en UTC-6 TODO el año — no tiene
// horario de verano — así que, a diferencia de otras zonas horarias, es
// seguro usar un desfase fijo aquí en vez de necesitar una librería de
// fechas completa (como date-fns-tz o luxon) solo para esto.
const OFFSET_HONDURAS_MS = -6 * 60 * 60 * 1000;

/**
 * Regresa la medianoche (00:00) de "hoy + diasExtra", medida en hora de
 * Honduras, pero expresada como un instante real (un Date normal, que
 * internamente sigue siendo UTC). El truco: se "traslada" la fecha a la
 * hora de Honduras usando los métodos UTC de Date como si fueran hora
 * local (por eso getUTCFullYear/getUTCMonth/getUTCDate en vez de los
 * normales), se arma la medianoche de ESE día con Date.UTC, y se regresa
 * a UTC real restando el mismo desfase.
 */
function inicioDiaHonduras(fechaUtc, diasExtra = 0) {
  const comoLocalHonduras = new Date(fechaUtc.getTime() + OFFSET_HONDURAS_MS);
  const medianocheComoLocal = Date.UTC(
    comoLocalHonduras.getUTCFullYear(),
    comoLocalHonduras.getUTCMonth(),
    comoLocalHonduras.getUTCDate() + diasExtra,
    0, 0, 0, 0
  );
  return new Date(medianocheComoLocal - OFFSET_HONDURAS_MS);
}

/** 'vencido' | 'hoy' | 'manana' | 'estaSemana' | 'despues' — respecto a "ahora". */
function clasificarFecha(fecha, ahora) {
  if (fecha.getTime() < ahora.getTime()) return 'vencido';
  const inicioManana = inicioDiaHonduras(ahora, 1);
  const inicioPasadoManana = inicioDiaHonduras(ahora, 2);
  const inicioProximaSemana = inicioDiaHonduras(ahora, 7);
  if (fecha < inicioManana) return 'hoy';
  if (fecha < inicioPasadoManana) return 'manana';
  if (fecha < inicioProximaSemana) return 'estaSemana';
  return 'despues';
}

function formatearFechaHonduras(fecha) {
  return fecha.toLocaleString('es-HN', {
    timeZone: 'America/Tegucigalpa',
    weekday: 'short',
    day: '2-digit',
    month: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
    hour12: false,
  });
}

const ETIQUETA_CLASIFICACION = {
  vencido: 'YA VENCIDO',
  hoy: 'vence HOY',
  manana: 'vence MAÑANA',
  estaSemana: 'vence esta semana',
  despues: 'vence más adelante',
};

const PESO_URGENCIA = { vencido: 0, hoy: 1, manana: 2, estaSemana: 3, despues: 4 };

/**
 * Trae los tickets ABIERTOS (no Resuelto/Cerrado) asignados a este
 * técnico y arma, por cada uno, sus plazos de SLA ya clasificados.
 * Regresa la lista ordenada del más urgente al menos urgente, más un
 * resumen de conteos — todo esto es lo que se le entrega a Gemini como
 * "la verdad" sobre el día del técnico.
 */
async function obtenerAgendaTecnico(empresaId, tecnicoId) {
  const resultado = await pool.query(
    `SELECT id, titulo, prioridad, estado, creado_en, tiempo_respuesta
     FROM tickets
     WHERE empresa_id = $1 AND tecnico_asignado = $2 AND estado NOT IN ('Resuelto', 'Cerrado')
     ORDER BY creado_en ASC`,
    [empresaId, tecnicoId]
  );

  const ahora = new Date();

  const tickets = resultado.rows.map((t) => {
    const necesitaRespuesta = t.tiempo_respuesta === null;
    const eventoRespuesta = necesitaRespuesta
      ? { tipo: 'respuesta', fecha: limiteRespuesta(t), clasificacion: clasificarFecha(limiteRespuesta(t), ahora) }
      : null;
    const fechaResolucion = limiteResolucion(t);
    const eventoResolucion = { tipo: 'resolucion', fecha: fechaResolucion, clasificacion: clasificarFecha(fechaResolucion, ahora) };

    // Para ordenar del más urgente al menos urgente: el evento que ya
    // esté vencido, o el que venza primero entre respuesta/resolución.
    const eventos = [eventoRespuesta, eventoResolucion].filter(Boolean);
    const pesoUrgencia = Math.min(...eventos.map((e) => PESO_URGENCIA[e.clasificacion]));
    const fechaMasCercana = eventos.reduce((min, e) => (e.fecha < min ? e.fecha : min), eventos[0].fecha);

    return {
      id: t.id,
      titulo: t.titulo,
      prioridad: t.prioridad,
      estado: t.estado,
      eventoRespuesta,
      eventoResolucion,
      pesoUrgencia,
      fechaMasCercana,
    };
  });

  tickets.sort((a, b) => a.pesoUrgencia - b.pesoUrgencia || a.fechaMasCercana - b.fechaMasCercana);

  const resumen = {
    total: tickets.length,
    vencidos: tickets.filter((t) => t.pesoUrgencia === PESO_URGENCIA.vencido).length,
    venceHoy: tickets.filter((t) => t.pesoUrgencia === PESO_URGENCIA.hoy).length,
    veneManana: tickets.filter((t) => t.pesoUrgencia === PESO_URGENCIA.manana).length,
    sinResponder: tickets.filter((t) => t.eventoRespuesta !== null).length,
    criticosOAltos: tickets.filter((t) => t.prioridad === 'Crítica' || t.prioridad === 'Alta').length,
  };

  return { tickets, resumen, ahora };
}

/** Convierte la agenda ya calculada en el bloque de texto que se le pega al modelo. */
function construirContextoTexto({ tickets, resumen, ahora }) {
  const encabezado = `Hora actual en Honduras: ${formatearFechaHonduras(ahora)}.

RESUMEN RÁPIDO DE TU AGENDA:
- ${resumen.total} ticket(s) abiertos o en progreso asignados a ti.
- ${resumen.vencidos} ya está(n) VENCIDO(S) (fuera del plazo de SLA).
- ${resumen.venceHoy} vence(n) hoy.
- ${resumen.veneManana} vence(n) mañana.
- ${resumen.sinResponder} todavía no tiene(n) primera respuesta.
- ${resumen.criticosOAltos} es/son de prioridad Crítica o Alta.`;

  if (tickets.length === 0) {
    return `${encabezado}

No tienes tickets abiertos asignados en este momento — tu bandeja está al día.`;
  }

  const lineasTickets = tickets
    .map((t) => {
      const lineaRespuesta = t.eventoRespuesta
        ? `   - Responder: PENDIENTE, ${ETIQUETA_CLASIFICACION[t.eventoRespuesta.clasificacion]} (antes de ${formatearFechaHonduras(t.eventoRespuesta.fecha)}).`
        : `   - Responder: ya se respondió.`;
      const lineaResolucion = `   - Resolver: ${ETIQUETA_CLASIFICACION[t.eventoResolucion.clasificacion]} (antes de ${formatearFechaHonduras(t.eventoResolucion.fecha)}).`;
      return `#${t.id} "${t.titulo}" — prioridad ${t.prioridad} — estado ${t.estado}\n${lineaRespuesta}\n${lineaResolucion}`;
    })
    .join('\n');

  return `${encabezado}

TUS TICKETS ABIERTOS (ordenados del más urgente al menos urgente):
${lineasTickets}`;
}

function construirSystemPrompt(tecnicoNombre, empresaNombre, contextoTexto) {
  return `Eres el asistente personal de ${tecnicoNombre}, técnico de soporte en TicketIQ para la empresa "${empresaNombre}". Tu trabajo es ayudarle a organizar su día de trabajo: qué tiene pendiente hoy, qué tiene para mañana, qué le espera esta semana, cuáles de sus tickets son los más críticos o urgentes, y cuáles todavía necesita responder. También puedes ayudarle con dudas generales de soporte técnico o de cómo usar el sistema, si te pregunta algo así.

REGLA MÁS IMPORTANTE: a continuación se te da el contexto REAL Y ACTUALIZADO de los tickets de este técnico, ya con sus plazos de SLA calculados. SIEMPRE básate en ese contexto para responder sobre tickets, números de ticket, prioridades o fechas — nunca inventes un ticket, una fecha o una cifra que no esté ahí. Si el contexto dice que no tiene tickets vencidos, no digas que tiene tickets vencidos.

Responde siempre en español, de forma breve, clara y con un tono cercano y motivador — como un compañero de equipo dándole un resumen rápido, no como un reporte robótico lleno de listas. Si el técnico pregunta por "lo más urgente" o "lo más crítico", prioriza primero lo que ya está vencido, luego lo que vence hoy. Si pregunta algo que no tiene nada que ver con sus tickets ni con soporte técnico, respóndele brevemente y con amabilidad, sin inventar datos de la empresa.

CONTEXTO ACTUAL DE SUS TICKETS:
${contextoTexto}`;
}

/** {role:'usuario'|'asistente', texto} (como lo manda el frontend) -> formato de Gemini. */
function historialAGemini(historial) {
  return (historial || [])
    .filter((m) => m && typeof m.texto === 'string' && m.texto.trim().length > 0)
    .map((m) => ({
      role: m.rol === 'asistente' ? 'model' : 'user',
      parts: [{ text: m.texto }],
    }));
}

/**
 * Punto de entrada: recibe el mensaje nuevo del técnico + el historial de
 * la conversación (que el FRONTEND guarda y reenvía completo en cada
 * pregunta — a propósito no se persiste en el backend, igual que el chat
 * de dashboardIA.js, para mantenerlo simple) y regresa { texto }.
 */
async function responderAsistenteTecnico({ empresaId, empresaNombre, tecnicoId, tecnicoNombre, historial, mensaje }) {
  const agenda = await obtenerAgendaTecnico(empresaId, tecnicoId);
  const contextoTexto = construirContextoTexto(agenda);
  const systemInstruction = construirSystemPrompt(tecnicoNombre, empresaNombre, contextoTexto);

  const model = genAI.getGenerativeModel({ model: MODEL, systemInstruction });
  const historialPrevio = historialAGemini(historial);

  const chat = model.startChat({ history: historialPrevio });
  // conReintentos: si Google responde 503 (saturado) o 429 por cuota, se
  // reintenta un par de veces antes de rendirse (ver geminiUtils.js).
  const resultado = await conReintentos(() => chat.sendMessage(mensaje));

  const texto = resultado.response.text()?.trim();
  return { texto: texto || 'Disculpa, no pude procesar eso. ¿Puedes reformular tu pregunta?' };
}

module.exports = { responderAsistenteTecnico };
