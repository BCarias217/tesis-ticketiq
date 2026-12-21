// ============================================================================
// services/asistenteIA.js — Integración con Gemini (Google Generative AI)
// Aquí vive la parte más avanzada del proyecto: usa "function calling"
// (o "tool use"), una técnica donde en vez de solo pedirle texto a la IA,
// le "enseñas" funciones que ella puede decidir llamar.
// ============================================================================

const { GoogleGenerativeAI, SchemaType } = require('@google/generative-ai');
const pool = require('../db');
const { conReintentos } = require('./geminiUtils');

const genAI = new GoogleGenerativeAI(process.env.GEMINI_API_KEY);
// Historial de este valor: 'gemini-2.5-flash' funcionó un tiempo, pero
// Google lo retiró para proyectos nuevos (la API responde 404 con
// "...no longer available to new users. Please update your code to use
// models/gemini-3.6-flash..."). Se actualiza a ese modelo, que sigue
// soportando "function calling" (lo que usa este archivo).
const MODEL = 'gemini-3.6-flash';

const CATEGORIAS = ['Incidente', 'Solicitud de servicio'];
const IMPACTOS = ['Alto', 'Medio', 'Bajo'];
const URGENCIAS = ['Alta', 'Media', 'Baja'];

// Tabla fija que traduce (impacto, urgencia) -> prioridad. Nota que la
// prioridad NO se le pide a la IA: se calcula en tu propio código con
// esta tabla. Es una buena decisión de diseño: dejas que la IA maneje
// lo ambiguo (entender el problema en lenguaje natural) pero mantienes
// la lógica de negocio importante determinista, no a merced de lo que
// "decida" el modelo.
const MATRIZ_PRIORIDAD = {
  Alto: { Alta: 'Crítica', Media: 'Alta', Baja: 'Media' },
  Medio: { Alta: 'Alta', Media: 'Media', Baja: 'Baja' },
  Bajo: { Alta: 'Media', Media: 'Baja', Baja: 'Baja' },
};

function calcularPrioridad(impacto, urgencia) {
  return MATRIZ_PRIORIDAD[impacto]?.[urgencia] || 'Media';
}

// Esto NO es una función de JavaScript que se ejecuta — es una
// DESCRIPCIÓN que le mandamos a Gemini para que entienda "existe una
// acción llamada crear_ticket, y así se ven sus datos". Cuando el
// modelo decide que ya tiene suficiente información en la conversación,
// responde diciendo "quiero llamar a crear_ticket con estos datos" en
// vez de solo texto.
const FUNCION_CREAR_TICKET = {
  name: 'crear_ticket',
  description:
    'Crea un ticket de soporte cuando ya tengas suficiente información: un título breve, una descripción clara del problema, la categoría, el impacto y la urgencia. No la uses si aún falta información importante; en ese caso pregunta primero.',
  parameters: {
    type: SchemaType.OBJECT,
    properties: {
      titulo: { type: SchemaType.STRING, description: 'Título corto y claro del problema' },
      descripcion: { type: SchemaType.STRING, description: 'Descripción detallada de lo que reportó el usuario' },
      categoria: { type: SchemaType.STRING, format: 'enum', enum: CATEGORIAS },
      impacto: { type: SchemaType.STRING, format: 'enum', enum: IMPACTOS, description: 'Qué tanto afecta el trabajo del usuario' },
      urgencia: { type: SchemaType.STRING, format: 'enum', enum: URGENCIAS, description: 'Qué tan pronto se necesita resolver' },
    },
    required: ['titulo', 'descripcion', 'categoria', 'impacto', 'urgencia'],
  },
};

// Segunda función disponible para el modelo: escalar a un humano en vez
// de resolver todo por chat.
const FUNCION_SOLICITAR_TECNICO = {
  name: 'solicitar_tecnico',
  description:
    'Úsala cuando el usuario pida explícitamente hablar con una persona/técnico humano, o cuando el problema sea demasiado ambiguo o complejo para resolverlo solo con esta conversación.',
  parameters: {
    type: SchemaType.OBJECT,
    properties: {
      motivo: { type: SchemaType.STRING, description: 'Breve razón de por qué se escala a un técnico humano' },
    },
    required: [],
  },
};

// Ambas funciones se agrupan en un arreglo de "herramientas" (tools) que
// se le pasa al modelo — así Gemini sabe que puede usar cualquiera de las dos.
const HERRAMIENTAS = [{ functionDeclarations: [FUNCION_CREAR_TICKET, FUNCION_SOLICITAR_TECNICO] }];

// Trae los últimos 12 tickets de la empresa, para dárselos a la IA como
// "contexto" — así entiende cómo se nombran las cosas en esa empresa en
// particular y no repite preguntas obvias si el problema es parecido a uno anterior.
async function obtenerContextoTickets(empresaId) {
  const result = await pool.query(
    `SELECT titulo, categoria, impacto, urgencia, prioridad, estado
     FROM tickets WHERE empresa_id = $1
     ORDER BY creado_en DESC LIMIT 12`,
    [empresaId]
  );
  if (result.rows.length === 0) return 'Aún no hay tickets previos en esta empresa.';
  return result.rows
    .map((t) => `- "${t.titulo}" · ${t.categoria} · impacto ${t.impacto} · urgencia ${t.urgencia} · prioridad ${t.prioridad} · ${t.estado}`)
    .join('\n');
}

// Trae el texto libre que el administrador escribió en routes/empresa.js
// (las reglas propias de clasificación de esa empresa).
async function obtenerCriteriosClasificacion(empresaId) {
  const result = await pool.query('SELECT criterios_clasificacion FROM empresas WHERE id = $1', [empresaId]);
  return result.rows[0]?.criterios_clasificacion?.trim() || null;
}

// Arma el "system prompt": las instrucciones generales que le dicen a la
// IA cómo comportarse durante toda la conversación (quién es, qué debe
// lograr, y qué reglas particulares de esta empresa debe respetar).
function construirSystemPrompt(empresaNombre, contexto, criterios) {
  return `Eres el asistente de soporte técnico de TicketIQ para la empresa "${empresaNombre}". Ayudas a los empleados a reportar problemas o solicitudes de manera conversacional, en español, de forma breve y cordial.

Tu objetivo es reunir la información necesaria para crear un ticket: un título, una descripción del problema, la categoría (Incidente o Solicitud de servicio), el impacto (Alto/Medio/Bajo) y la urgencia (Alta/Media/Baja). Si el usuario no da suficiente detalle, haz preguntas cortas para completarlo antes de usar la función crear_ticket.

Si el usuario pide hablar con un técnico humano, o el caso es confuso/delicado y prefieres que lo atienda una persona, usa la función solicitar_tecnico en vez de crear el ticket tú mismo.
${criterios ? `\nREGLAS DE CLASIFICACIÓN DEFINIDAS POR EL EQUIPO DE ESTA EMPRESA (tienen prioridad sobre tu propio criterio, síguelas de forma estricta y literal, no las relajes ni las interpretes libremente):\n${criterios}\n` : ''}
Ejemplos de tickets recientes de esta empresa (úsalos como referencia de terminología y para no repetir preguntas obvias si el problema es similar):
${contexto}`;
}

// Convierte el historial {role: 'user'|'assistant', content: string} al formato de Gemini.
// Gemini exige que el primer turno del historial sea del usuario, así que se recorta
// el saludo inicial del bot si quedó antes del primer mensaje real del usuario.
function historialAGemini(historial) {
  const mapeado = historial.map((m) => ({
    role: m.role === 'assistant' ? 'model' : 'user',
    parts: [{ text: m.content }],
  }));
  const primerIndiceUsuario = mapeado.findIndex((m) => m.role === 'user');
  return primerIndiceUsuario === -1 ? [] : mapeado.slice(primerIndiceUsuario);
}

/**
 * Envía el historial de la conversación a Gemini y devuelve:
 * { texto, accion: null | { tipo: 'crear_ticket', datos } | { tipo: 'solicitar_tecnico', motivo } }
 */
async function generarRespuestaBot({ empresaId, empresaNombre, historial }) {
  // Promise.all ejecuta las dos consultas AL MISMO TIEMPO en vez de una
  // después de la otra — como no dependen entre sí, esto ahorra tiempo.
  const [contexto, criterios] = await Promise.all([
    obtenerContextoTickets(empresaId),
    obtenerCriteriosClasificacion(empresaId),
  ]);
  const systemInstruction = construirSystemPrompt(empresaNombre, contexto, criterios);

  // Se crea el "modelo" con sus instrucciones y las herramientas que puede usar.
  const model = genAI.getGenerativeModel({ model: MODEL, systemInstruction, tools: HERRAMIENTAS });
  const mensajes = historialAGemini(historial);
  // Se separa el ÚLTIMO mensaje (el que se está respondiendo ahora) del
  // resto del historial: startChat recibe el historial previo, y
  // sendMessage manda solo el mensaje nuevo.
  const ultimo = mensajes.pop();

  const chat = model.startChat({ history: mensajes });
  // conReintentos: si Google responde 503 (modelo saturado, ver
  // geminiUtils.js), se reintenta un par de veces antes de rendirse.
  const result = await conReintentos(() => chat.sendMessage(ultimo.parts));
  const response = result.response;

  // Si el modelo decidió llamar una función, aparece aquí.
  const llamadas = response.functionCalls() || [];
  const llamada = llamadas[0];

  let accion = null;
  if (llamada?.name === 'crear_ticket') {
    const datos = llamada.args;
    // La prioridad se calcula aquí mismo con la tabla fija, no la manda la IA.
    accion = { tipo: 'crear_ticket', datos: { ...datos, prioridad: calcularPrioridad(datos.impacto, datos.urgencia) } };
  } else if (llamada?.name === 'solicitar_tecnico') {
    accion = { tipo: 'solicitar_tecnico', motivo: llamada.args?.motivo || null };
  }

  const texto = response.text()?.trim();
  return {
    // Si el modelo no mandó texto pero tampoco llamó ninguna función,
    // se usa un mensaje de respaldo para no dejar al usuario sin respuesta.
    texto: texto || (accion ? '' : 'Disculpa, ¿puedes darme más detalles?'),
    accion,
  };
}

/**
 * Pide a Gemini que resuma toda la conversación en los campos de un ticket,
 * sin crear nada todavía (lo usa el técnico para prellenar el formulario).
 */
async function resumirConversacionComoTicket({ empresaId, empresaNombre, historial }) {
  const [contexto, criterios] = await Promise.all([
    obtenerContextoTickets(empresaId),
    obtenerCriteriosClasificacion(empresaId),
  ]);
  const systemInstruction = `${construirSystemPrompt(empresaNombre, contexto, criterios)}\n\nAhora un técnico humano ya atendió esta conversación. Resume todo en un ticket usando la función crear_ticket, con la mejor información disponible aunque algún dato no haya quedado perfectamente claro.`;

  const model = genAI.getGenerativeModel({
    model: MODEL,
    systemInstruction,
    tools: HERRAMIENTAS,
    // A diferencia del chat normal (donde el modelo elige libremente
    // entre responder texto o llamar una función), aquí se FUERZA a que
    // use exactamente la función crear_ticket, porque el objetivo de
    // esta llamada es siempre generar el resumen del ticket.
    toolConfig: { functionCallingConfig: { mode: 'ANY', allowedFunctionNames: ['crear_ticket'] } },
  });

  const mensajes = historialAGemini(historial);
  const ultimo = mensajes.pop();
  const chat = model.startChat({ history: mensajes });
  const result = await conReintentos(() => chat.sendMessage(ultimo.parts));

  const llamadas = result.response.functionCalls() || [];
  const llamada = llamadas.find((l) => l.name === 'crear_ticket');
  if (!llamada) return null;
  const datos = llamada.args;
  return { ...datos, prioridad: calcularPrioridad(datos.impacto, datos.urgencia) };
}

module.exports = { generarRespuestaBot, resumirConversacionComoTicket, calcularPrioridad };