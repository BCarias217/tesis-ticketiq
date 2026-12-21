// ============================================================================
// services/dashboardIA.js — "Pídele un dashboard a la IA" (Gemini + function calling)
//
// Es el mismo patrón que ya usa services/asistenteIA.js para crear tickets
// por chat, aplicado a otro problema: en vez de "crear_ticket", aquí la
// única función que el modelo puede pedir es "consultar_datos". La idea
// central del function calling sigue siendo la misma: el modelo NUNCA
// inventa los números — solo decide QUÉ consultar (agrupado por qué campo,
// con qué filtros, y qué tipo de gráfica tiene más sentido), y este
// archivo es el que de verdad va a la base de datos a traer la respuesta.
//
// El flujo tiene dos "vueltas" con el modelo (por eso se usa un chat y no
// una sola llamada):
//   1) El administrador pregunta algo → el modelo responde "quiero llamar
//      a consultar_datos con estos parámetros".
//   2) Este archivo ejecuta esa consulta en PostgreSQL y le manda el
//      resultado REAL de vuelta al modelo (functionResponse), para que
//      redacte una respuesta breve en español sobre esos datos concretos.
// ============================================================================

const { GoogleGenerativeAI, SchemaType } = require('@google/generative-ai');
const pool = require('../db');
const { conReintentos } = require('./geminiUtils');

const genAI = new GoogleGenerativeAI(process.env.GEMINI_API_KEY);
// Historial de este valor (para no repetir el mismo ciclo de prueba y error):
//   - 'gemini-3.6-flash': en su momento esto NO era un modelo real, así que
//     fallaba.
//   - 'gemini-2.5-flash': funcionó durante un tiempo, pero Google lo retiró
//     para proyectos nuevos — la API empezó a responder 404 con el mensaje
//     "This model models/gemini-2.5-flash is no longer available to new
//     users. Please update your code to use models/gemini-3.6-flash...".
//   - 'gemini-1.5-flash': se probó como alternativa, pero esta clave/API
//     no tiene acceso a ese modelo (404 también).
// Si esto vuelve a fallar, antes de adivinar otro nombre, hacer la prueba
// manual con PowerShell/curl contra generativelanguage.googleapis.com para
// leer el mensaje de error real de Google (trae el nombre correcto).
const MODEL = 'gemini-3.6-flash';

// Campos por los que se puede agrupar, y cómo se traduce cada uno a SQL.
// Esta tabla es la que evita una inyección SQL: sin importar qué mande el
// modelo en "agruparPor", solo se usa como LLAVE para buscar aquí — nunca
// se concatena texto del modelo directo dentro de la consulta.
const COLUMNAS_AGRUPAR = {
  tecnico: `COALESCE(tec.nombre, 'Sin asignar')`,
  categoria: 't.categoria',
  prioridad: 't.prioridad',
  estado: 't.estado',
  impacto: 't.impacto',
  urgencia: 't.urgencia',
  dia: `to_char(t.creado_en, 'YYYY-MM-DD')`,
  semana: `to_char(date_trunc('week', t.creado_en), 'YYYY-MM-DD')`,
  mes: `to_char(date_trunc('month', t.creado_en), 'YYYY-MM')`,
};

const TIPOS_GRAFICA_VALIDOS = ['barra', 'pastel', 'linea'];
const AGRUPACIONES_POR_TIEMPO = ['dia', 'semana', 'mes'];

// Cuando agruparPor es "tecnico", COALESCE(tec.nombre, 'Sin asignar')
// tiene sentido para un administrador (ve nombres de todos), pero para un
// técnico viendo solo SUS PROPIOS tickets esa columna sería siempre su
// propio nombre — no aporta nada agrupar por ella. Igual se deja
// disponible por si la IA la elige; el filtro de seguridad real está en
// ejecutarConsulta(), no aquí.

const FUNCION_CONSULTAR_DATOS = {
  name: 'consultar_datos',
  description:
    'Consulta datos reales y agregados de los tickets de soporte de la empresa, para mostrarlos como gráfica. Úsala SIEMPRE que el administrador pida ver información, estadísticas, tendencias o un "dashboard" de cualquier tipo. Nunca inventes cifras: esta función es la única fuente de datos verdaderos.',
  parameters: {
    type: SchemaType.OBJECT,
    properties: {
      agruparPor: {
        type: SchemaType.STRING,
        format: 'enum',
        enum: Object.keys(COLUMNAS_AGRUPAR),
        description:
          'Campo por el cual agrupar y contar los tickets. Usa "dia", "semana" o "mes" cuando la pregunta sea sobre una tendencia en el tiempo.',
      },
      tipoGrafica: {
        type: SchemaType.STRING,
        format: 'enum',
        enum: TIPOS_GRAFICA_VALIDOS,
        description:
          '"pastel" para ver proporciones de un total (ej. distribución por categoría), "barra" para comparar grupos (ej. por técnico o prioridad), "linea" para tendencias en el tiempo (cuando agruparPor es dia/semana/mes).',
      },
      titulo: { type: SchemaType.STRING, description: 'Título breve y descriptivo para la gráfica, en español.' },
      filtroEstado: { type: SchemaType.STRING, format: 'enum', enum: ['Abierto', 'En progreso', 'Resuelto'] },
      filtroPrioridad: { type: SchemaType.STRING, format: 'enum', enum: ['Crítica', 'Alta', 'Media', 'Baja'] },
      filtroCategoria: { type: SchemaType.STRING, format: 'enum', enum: ['Incidente', 'Solicitud de servicio'] },
      filtroTecnicoNombre: {
        type: SchemaType.STRING,
        description: 'Nombre (o parte del nombre) de un técnico, solo si el administrador lo menciona explícitamente.',
      },
      diasAtras: {
        type: SchemaType.NUMBER,
        description:
          'Si el administrador pide un periodo relativo (ej. "este mes" → 30, "esta semana" → 7, "hoy" → 1), cuántos días atrás desde hoy considerar. Si no menciona ningún periodo, no incluyas este campo (se consideran todos los tickets).',
      },
    },
    required: ['agruparPor', 'tipoGrafica', 'titulo'],
  },
};

const HERRAMIENTAS = [{ functionDeclarations: [FUNCION_CONSULTAR_DATOS] }];

function construirSystemPrompt(empresaNombre, rol) {
  // El técnico ve el mismo asistente, pero con el alcance ya recortado a
  // sus propios tickets (eso lo hace ejecutarConsulta, con código, no la
  // IA) — aquí solo se ajusta cómo se dirige a la persona, para que sus
  // respuestas digan "tus tickets" en vez de "los tickets de la empresa".
  const quienPregunta = rol === 'tecnico' ? 'un técnico, sobre SUS PROPIOS tickets asignados' : 'un administrador, sobre los tickets de toda su empresa';

  return `Eres el asistente de reportes de TicketIQ para la empresa "${empresaNombre}". Vas a recibir preguntas de ${quienPregunta}, en español y en lenguaje natural, pidiendo ver estadísticas de tickets de soporte (por ejemplo: "muéstrame los tickets por técnico este mes", "cuántos incidentes críticos hay abiertos", "dame la tendencia de tickets de la última semana").

Cuando pida ver información, estadísticas, un reporte o un "dashboard" de cualquier tipo, SIEMPRE usa la función consultar_datos para traer los datos reales — nunca inventes números tú mismo. Elige con cuidado agruparPor y tipoGrafica según lo que se pidió, y aplica los filtros (estado, prioridad, categoría, técnico, días atrás) que haya mencionado, incluso de forma implícita.

Si la pregunta no tiene nada que ver con estadísticas de tickets, respóndele brevemente que solo puedes generar reportes sobre tickets de soporte, sin llamar a la función.

Cuando recibas de vuelta el resultado real de la consulta, escribe una respuesta breve (1 o 2 oraciones), en español, destacando lo más relevante (por ejemplo, cuál es el valor más alto o si hay algo que llame la atención). No repitas toda la lista de números uno por uno — para eso ya se muestra la gráfica aparte.`;
}

/**
 * Traduce los parámetros que decidió el modelo en una consulta SQL segura
 * (con placeholders $1, $2... para cada valor) y la ejecuta.
 *
 * `tecnicoId` es la parte de seguridad: si viene (porque quien pregunta es
 * un técnico), se agrega SIEMPRE una condición `t.tecnico_asignado = ...`
 * sin importar lo que la IA haya decidido — así un técnico nunca puede,
 * ni por error ni a propósito con una pregunta "creativa", terminar
 * viendo tickets de otro técnico o de toda la empresa. Por la misma
 * razón, se ignora filtroTecnicoNombre cuando aplica esta restricción:
 * no tendría sentido que un técnico pida ver los tickets "de Juan".
 */
async function ejecutarConsulta(empresaId, args, tecnicoId = null) {
  const columnaSql = COLUMNAS_AGRUPAR[args.agruparPor] || COLUMNAS_AGRUPAR.categoria;
  const tipo = TIPOS_GRAFICA_VALIDOS.includes(args.tipoGrafica) ? args.tipoGrafica : 'barra';

  const condiciones = ['t.empresa_id = $1'];
  const valores = [empresaId];

  function agregarCondicion(expresionSql, valor) {
    valores.push(valor);
    condiciones.push(`${expresionSql} = $${valores.length}`);
  }

  if (tecnicoId) {
    agregarCondicion('t.tecnico_asignado', tecnicoId);
  }

  if (args.filtroEstado) agregarCondicion('t.estado', args.filtroEstado);
  if (args.filtroPrioridad) agregarCondicion('t.prioridad', args.filtroPrioridad);
  if (args.filtroCategoria) agregarCondicion('t.categoria', args.filtroCategoria);
  if (args.filtroTecnicoNombre && !tecnicoId) {
    valores.push(`%${args.filtroTecnicoNombre}%`);
    condiciones.push(`tec.nombre ILIKE $${valores.length}`);
  }
  if (args.diasAtras) {
    valores.push(Math.max(1, Math.round(Number(args.diasAtras))));
    condiciones.push(`t.creado_en >= now() - make_interval(days => $${valores.length})`);
  }

  const esAgrupacionPorTiempo = AGRUPACIONES_POR_TIEMPO.includes(args.agruparPor);

  const sql = `
    SELECT ${columnaSql} AS etiqueta, COUNT(*)::int AS valor
    FROM tickets t
    LEFT JOIN usuarios tec ON tec.id = t.tecnico_asignado
    WHERE ${condiciones.join(' AND ')}
    GROUP BY ${columnaSql}
    ORDER BY ${esAgrupacionPorTiempo ? 'etiqueta ASC' : 'valor DESC'}
  `;

  const resultado = await pool.query(sql, valores);
  return {
    titulo: (args.titulo || 'Resultado').toString().slice(0, 120),
    tipo,
    datos: resultado.rows,
  };
}

/**
 * Punto de entrada: recibe la pregunta (de un administrador o un técnico)
 * en texto libre y regresa { texto, grafica } — grafica es null si el
 * modelo decidió que la pregunta no ameritaba consultar datos.
 *
 * `rol` y `usuarioId` identifican a quién pregunta. Cuando rol es
 * 'tecnico', usuarioId se pasa como tecnicoId a ejecutarConsulta() para
 * que el resultado quede restringido a sus propios tickets — esa parte
 * no depende de la IA en absoluto, es una condición SQL que siempre se
 * aplica, así que no hay forma de "convencer" al asistente de saltársela.
 */
async function generarDashboardChat({ empresaId, empresaNombre, pregunta, rol = 'administrador', usuarioId = null }) {
  const systemInstruction = construirSystemPrompt(empresaNombre, rol);
  const model = genAI.getGenerativeModel({ model: MODEL, systemInstruction, tools: HERRAMIENTAS });

  // Antes esto usaba model.startChat() + chat.sendMessage() para las dos
  // vueltas con el modelo. El problema: cuando se le manda de vuelta el
  // resultado de la función (segunda vuelta), el paquete de Node arma esa
  // parte con role: 'function' automáticamente — y los modelos nuevos de
  // Gemini (a partir de gemini-3.6-flash) ya NO aceptan ese rol ("Role
  // 'function' is not supported"). Por eso ahora se arma el arreglo de
  // `contents` a mano, con generateContent() en vez del chat: así se
  // controla exactamente qué rol lleva cada turno, y se usa 'user' para
  // el resultado de la función (que sí es un rol válido) en vez de
  // dejar que el paquete use 'function' por su cuenta.
  // conReintentos: si Google responde 503 (modelo saturado, ver
  // geminiUtils.js), se reintenta un par de veces solo antes de rendirse.
  const primeraRespuesta = await conReintentos(() =>
    model.generateContent({
      contents: [{ role: 'user', parts: [{ text: pregunta }] }],
    })
  );
  const llamadas = primeraRespuesta.response.functionCalls() || [];
  const llamada = llamadas.find((l) => l.name === 'consultar_datos');

  if (!llamada) {
    const texto = primeraRespuesta.response.text()?.trim();
    return { texto: texto || 'No entendí bien qué información necesitas, ¿puedes ser más específico?', grafica: null };
  }

  const tecnicoId = rol === 'tecnico' ? usuarioId : null;
  const grafica = await ejecutarConsulta(empresaId, llamada.args, tecnicoId);

  // Segunda vuelta: se le regresa al modelo el resultado REAL de la
  // consulta (esto es "functionResponse"), para que redacte su respuesta
  // sobre datos concretos en vez de solo repetir la pregunta.
  //
  // El turno "model" (la llamada a función que el modelo pidió) se toma
  // TAL CUAL vino en la primera respuesta (`.candidates[0].content`), en
  // vez de reconstruirlo a mano con solo { name, args } — los modelos que
  // "piensan" (gemini-3.6-flash) devuelven ese turno con una
  // thought_signature adicional, y si no se la regresamos exactamente
  // igual, Google rechaza la petición ("Function call is missing a
  // thought_signature"). Reusando el objeto original, esa firma viaja
  // de vuelta sin que este código necesite saber nada de su formato.
  const turnoModelo = primeraRespuesta.response.candidates?.[0]?.content;

  const segundaRespuesta = await conReintentos(() =>
    model.generateContent({
      contents: [
        { role: 'user', parts: [{ text: pregunta }] },
        turnoModelo,
        {
          role: 'user',
          parts: [
            {
              functionResponse: {
                name: 'consultar_datos',
                response: { resultado: grafica.datos },
              },
            },
          ],
        },
      ],
    })
  );

  const texto = segundaRespuesta.response.text()?.trim();
  return { texto: texto || `Aquí tienes: ${grafica.titulo}.`, grafica };
}

module.exports = { generarDashboardChat };
