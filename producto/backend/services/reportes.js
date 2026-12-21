// ============================================================================
// services/reportes.js — Arma los DATOS de cada reporte del Dashboard.
//
// Este archivo solo decide QUÉ información lleva cada reporte. El dibujo en
// PDF o Excel lo hace services/reportesGeneradores.js. Cada función de
// abajo devuelve el mismo tipo de objeto { titulo, subtitulo, resumen,
// secciones } que ese archivo sabe dibujar.
//
// Seguridad (quién ve qué) — se decide en UN solo lugar, consultarTickets():
//   * administrador -> todos los tickets de SU empresa.
//   * tecnico       -> solo los tickets que tiene asignados.
// ============================================================================

const pool = require('../db');
const { limiteRespuesta, limiteResolucion } = require('./sla');

// Lista de reportes disponibles. El frontend muestra estos nombres en el
// selector, y la ruta valida que el tipo pedido exista aquí.
const TIPOS_REPORTE = {
  tickets: 'Listado de tickets',
  sla: 'Cumplimiento de SLA',
  tecnicos: 'Rendimiento por técnico',
  resumen: 'Resumen por categoría, prioridad y estado',
  pendientes: 'Tickets pendientes por antigüedad',
  solicitantes: 'Tickets por solicitante',
};

const HORA_MS = 60 * 60 * 1000;

function porcentaje(parte, total) {
  if (!total) return '—';
  return `${Math.round((parte / total) * 100)}%`;
}

function formatoFecha(fecha) {
  const d = (n) => String(n).padStart(2, '0');
  return `${d(fecha.getDate())}/${d(fecha.getMonth() + 1)}/${fecha.getFullYear()}`;
}

/** Horas entre dos fechas, con un decimal (o vacío si falta alguna). */
function horasEntre(inicio, fin) {
  if (!inicio || !fin) return null;
  return Math.round(((new Date(fin) - new Date(inicio)) / HORA_MS) * 10) / 10;
}

/**
 * Trae los tickets que el usuario puede ver, dentro del rango de fechas
 * (por fecha de creación). Todas las consultas usan parámetros ($1, $2...)
 * en vez de pegar texto en el SQL, para evitar inyección SQL.
 */
async function consultarTickets(usuario, { desde, hasta }) {
  const condiciones = ['t.empresa_id = $1'];
  const valores = [usuario.empresa_id];

  if (usuario.rol === 'tecnico') {
    valores.push(usuario.id);
    condiciones.push(`t.tecnico_asignado = $${valores.length}`);
  }
  if (desde) {
    valores.push(desde);
    condiciones.push(`t.creado_en >= $${valores.length}::date`);
  }
  if (hasta) {
    // "+ 1 day" para incluir TODO el día "hasta" (hasta las 23:59:59).
    valores.push(hasta);
    condiciones.push(`t.creado_en < ($${valores.length}::date + INTERVAL '1 day')`);
  }

  const result = await pool.query(
    `SELECT t.id, t.titulo, t.categoria, t.impacto, t.urgencia, t.prioridad, t.estado,
            t.creado_en, t.tiempo_respuesta, t.tiempo_resolucion, t.validado_en,
            t.tecnico_asignado,
            sol.nombre AS solicitante, sol.email AS solicitante_email,
            tec.nombre AS tecnico
     FROM tickets t
     JOIN usuarios sol ON sol.id = t.solicitado_por
     LEFT JOIN usuarios tec ON tec.id = t.tecnico_asignado
     WHERE ${condiciones.join(' AND ')}
     ORDER BY t.creado_en DESC`,
    valores
  );
  return result.rows;
}

/**
 * Calcula el estado de SLA de un ticket. Mismo criterio que la app
 * (utils/sla.dart): "Cumplido", "Incumplido" (llegó tarde), "Vencido"
 * (aún no llega y ya pasó el plazo) o "En plazo".
 */
function evaluarSla(ticket, ahora = new Date()) {
  const limResp = limiteRespuesta(ticket);
  const limResol = limiteResolucion(ticket);
  const estado = (real, limite) => {
    if (real) return new Date(real) <= limite ? 'Cumplido' : 'Incumplido';
    return ahora > limite ? 'Vencido' : 'En plazo';
  };
  // Un ticket Cerrado sin fecha de resolución se considera resuelto al validarse.
  const resolucionReal = ticket.tiempo_resolucion || (ticket.estado === 'Cerrado' ? ticket.validado_en : null);
  return {
    limiteRespuesta: limResp,
    limiteResolucion: limResol,
    respuesta: estado(ticket.tiempo_respuesta, limResp),
    resolucion: estado(resolucionReal, limResol),
  };
}

const esResuelto = (t) => t.estado === 'Resuelto' || t.estado === 'Cerrado';

// ---------------------------------------------------------------------------
// Cada reporte
// ---------------------------------------------------------------------------

function reporteTickets(tickets) {
  return {
    resumen: [
      ['Total de tickets', tickets.length],
      ['Abiertos', tickets.filter((t) => t.estado === 'Abierto').length],
      ['En progreso', tickets.filter((t) => t.estado === 'En progreso').length],
      ['Resueltos / Cerrados', tickets.filter(esResuelto).length],
    ],
    secciones: [
      {
        titulo: 'Tickets',
        columnas: [
          { titulo: '#', clave: 'id', ancho: 5 },
          { titulo: 'Título', clave: 'titulo', ancho: 30 },
          { titulo: 'Categoría', clave: 'categoria', ancho: 14 },
          { titulo: 'Prioridad', clave: 'prioridad', ancho: 9 },
          { titulo: 'Estado', clave: 'estado', ancho: 10 },
          { titulo: 'Solicitante', clave: 'solicitante', ancho: 15 },
          { titulo: 'Técnico', clave: 'tecnico', ancho: 14 },
          { titulo: 'Creado', clave: 'creado_en', ancho: 13 },
          { titulo: 'Respuesta', clave: 'tiempo_respuesta', ancho: 13 },
          { titulo: 'Resolución', clave: 'tiempo_resolucion', ancho: 13 },
        ],
        filas: tickets.map((t) => ({ ...t, id: Number(t.id), tecnico: t.tecnico || 'Sin asignar' })),
      },
    ],
  };
}

function reporteSla(tickets) {
  const filas = tickets.map((t) => {
    const sla = evaluarSla(t);
    return {
      id: Number(t.id),
      titulo: t.titulo,
      prioridad: t.prioridad,
      tecnico: t.tecnico || 'Sin asignar',
      creado_en: t.creado_en,
      limite_respuesta: sla.limiteRespuesta,
      respuesta: sla.respuesta,
      limite_resolucion: sla.limiteResolucion,
      resolucion: sla.resolucion,
    };
  });
  // Solo se miden los que ya tienen resultado (cumplido o incumplido/vencido).
  const medidos = (campo) => filas.filter((f) => f[campo] !== 'En plazo');
  const cumplidos = (campo) => filas.filter((f) => f[campo] === 'Cumplido').length;

  return {
    resumen: [
      ['Tickets analizados', filas.length],
      ['SLA de respuesta cumplido', porcentaje(cumplidos('respuesta'), medidos('respuesta').length)],
      ['SLA de resolución cumplido', porcentaje(cumplidos('resolucion'), medidos('resolucion').length)],
      ['Vencidos sin atender', filas.filter((f) => f.respuesta === 'Vencido' || f.resolucion === 'Vencido').length],
    ],
    secciones: [
      {
        titulo: 'Detalle de SLA por ticket',
        columnas: [
          { titulo: '#', clave: 'id', ancho: 5 },
          { titulo: 'Título', clave: 'titulo', ancho: 26 },
          { titulo: 'Prioridad', clave: 'prioridad', ancho: 9 },
          { titulo: 'Técnico', clave: 'tecnico', ancho: 14 },
          { titulo: 'Creado', clave: 'creado_en', ancho: 13 },
          { titulo: 'Límite respuesta', clave: 'limite_respuesta', ancho: 13 },
          { titulo: 'SLA respuesta', clave: 'respuesta', ancho: 10 },
          { titulo: 'Límite resolución', clave: 'limite_resolucion', ancho: 13 },
          { titulo: 'SLA resolución', clave: 'resolucion', ancho: 10 },
        ],
        filas,
      },
    ],
  };
}

function reporteTecnicos(tickets) {
  const grupos = new Map();
  for (const t of tickets) {
    const nombre = t.tecnico || 'Sin asignar';
    if (!grupos.has(nombre)) grupos.set(nombre, []);
    grupos.get(nombre).push(t);
  }

  const filas = [...grupos.entries()].map(([tecnico, lista]) => {
    const evaluados = lista.map((t) => evaluarSla(t));
    const medResp = evaluados.filter((e) => e.respuesta !== 'En plazo');
    const medResol = evaluados.filter((e) => e.resolucion !== 'En plazo');
    const horasResol = lista.map((t) => horasEntre(t.creado_en, t.tiempo_resolucion)).filter((h) => h !== null);
    const horasResp = lista.map((t) => horasEntre(t.creado_en, t.tiempo_respuesta)).filter((h) => h !== null);
    const promedio = (arr) => (arr.length ? Math.round((arr.reduce((a, b) => a + b, 0) / arr.length) * 10) / 10 : '—');
    return {
      tecnico,
      asignados: lista.length,
      abiertos: lista.filter((t) => t.estado === 'Abierto').length,
      en_progreso: lista.filter((t) => t.estado === 'En progreso').length,
      resueltos: lista.filter(esResuelto).length,
      criticos: lista.filter((t) => t.prioridad === 'Crítica').length,
      prom_respuesta: promedio(horasResp),
      prom_resolucion: promedio(horasResol),
      sla_respuesta: porcentaje(medResp.filter((e) => e.respuesta === 'Cumplido').length, medResp.length),
      sla_resolucion: porcentaje(medResol.filter((e) => e.resolucion === 'Cumplido').length, medResol.length),
    };
  });
  filas.sort((a, b) => b.asignados - a.asignados);

  return {
    resumen: [
      ['Técnicos con tickets', filas.filter((f) => f.tecnico !== 'Sin asignar').length],
      ['Tickets en el periodo', tickets.length],
      ['Tickets sin asignar', grupos.get('Sin asignar')?.length || 0],
      ['Resueltos / Cerrados', tickets.filter(esResuelto).length],
    ],
    secciones: [
      {
        titulo: 'Rendimiento por técnico',
        columnas: [
          { titulo: 'Técnico', clave: 'tecnico', ancho: 18 },
          { titulo: 'Asignados', clave: 'asignados', ancho: 8 },
          { titulo: 'Abiertos', clave: 'abiertos', ancho: 8 },
          { titulo: 'En progreso', clave: 'en_progreso', ancho: 9 },
          { titulo: 'Resueltos', clave: 'resueltos', ancho: 8 },
          { titulo: 'Críticos', clave: 'criticos', ancho: 8 },
          { titulo: 'Prom. respuesta (h)', clave: 'prom_respuesta', ancho: 11 },
          { titulo: 'Prom. resolución (h)', clave: 'prom_resolucion', ancho: 11 },
          { titulo: '% SLA respuesta', clave: 'sla_respuesta', ancho: 10 },
          { titulo: '% SLA resolución', clave: 'sla_resolucion', ancho: 10 },
        ],
        filas,
      },
    ],
  };
}

/** Cuenta tickets agrupando por un campo, con porcentaje del total. */
function conteoPor(tickets, campo, ordenFijo) {
  const conteo = new Map();
  for (const t of tickets) conteo.set(t[campo], (conteo.get(t[campo]) || 0) + 1);
  const claves = ordenFijo ? ordenFijo.filter((k) => conteo.has(k)) : [...conteo.keys()];
  for (const k of conteo.keys()) if (!claves.includes(k)) claves.push(k);
  return claves.map((k) => ({
    valor: k,
    cantidad: conteo.get(k),
    porcentaje: porcentaje(conteo.get(k), tickets.length),
    resueltos: tickets.filter((t) => t[campo] === k && esResuelto(t)).length,
  }));
}

function reporteResumen(tickets) {
  const columnas = (nombre) => [
    { titulo: nombre, clave: 'valor', ancho: 20 },
    { titulo: 'Cantidad', clave: 'cantidad', ancho: 10 },
    { titulo: '% del total', clave: 'porcentaje', ancho: 10 },
    { titulo: 'Resueltos / Cerrados', clave: 'resueltos', ancho: 12 },
  ];
  return {
    resumen: [
      ['Total de tickets', tickets.length],
      ['Incidentes', tickets.filter((t) => t.categoria === 'Incidente').length],
      ['Solicitudes de servicio', tickets.filter((t) => t.categoria === 'Solicitud de servicio').length],
      ['Críticos', tickets.filter((t) => t.prioridad === 'Crítica').length],
    ],
    secciones: [
      { titulo: 'Por categoría', columnas: columnas('Categoría'), filas: conteoPor(tickets, 'categoria') },
      { titulo: 'Por prioridad', columnas: columnas('Prioridad'), filas: conteoPor(tickets, 'prioridad', ['Crítica', 'Alta', 'Media', 'Baja']) },
      { titulo: 'Por estado', columnas: columnas('Estado'), filas: conteoPor(tickets, 'estado', ['Abierto', 'En progreso', 'Resuelto', 'Cerrado']) },
      { titulo: 'Por impacto', columnas: columnas('Impacto'), filas: conteoPor(tickets, 'impacto', ['Alto', 'Medio', 'Bajo']) },
    ],
  };
}

function reportePendientes(tickets) {
  const ahora = new Date();
  const pesoPrioridad = { Crítica: 0, Alta: 1, Media: 2, Baja: 3 };
  const filas = tickets
    .filter((t) => !esResuelto(t))
    .map((t) => {
      const sla = evaluarSla(t, ahora);
      const dias = Math.floor((ahora - new Date(t.creado_en)) / (24 * HORA_MS));
      return {
        id: Number(t.id),
        titulo: t.titulo,
        prioridad: t.prioridad,
        estado: t.estado,
        tecnico: t.tecnico || 'Sin asignar',
        solicitante: t.solicitante,
        creado_en: t.creado_en,
        dias,
        sla: sla.resolucion === 'Vencido' ? 'Vencido' : 'En plazo',
      };
    })
    // Primero los más urgentes: por prioridad y luego los más viejos.
    .sort((a, b) => (pesoPrioridad[a.prioridad] ?? 9) - (pesoPrioridad[b.prioridad] ?? 9) || b.dias - a.dias);

  const rango = (min, max) => filas.filter((f) => f.dias >= min && f.dias <= max).length;
  return {
    resumen: [
      ['Pendientes en total', filas.length],
      ['Con SLA vencido', filas.filter((f) => f.sla === 'Vencido').length],
      ['Sin asignar', filas.filter((f) => f.tecnico === 'Sin asignar').length],
      ['Más de 7 días abiertos', filas.filter((f) => f.dias > 7).length],
    ],
    secciones: [
      {
        titulo: 'Antigüedad',
        columnas: [
          { titulo: 'Antigüedad', clave: 'rango', ancho: 20 },
          { titulo: 'Tickets', clave: 'cantidad', ancho: 10 },
        ],
        filas: [
          { rango: 'Hoy (0 días)', cantidad: rango(0, 0) },
          { rango: '1 a 3 días', cantidad: rango(1, 3) },
          { rango: '4 a 7 días', cantidad: rango(4, 7) },
          { rango: '8 a 30 días', cantidad: rango(8, 30) },
          { rango: 'Más de 30 días', cantidad: rango(31, Number.MAX_SAFE_INTEGER) },
        ],
      },
      {
        titulo: 'Tickets pendientes',
        columnas: [
          { titulo: '#', clave: 'id', ancho: 5 },
          { titulo: 'Título', clave: 'titulo', ancho: 30 },
          { titulo: 'Prioridad', clave: 'prioridad', ancho: 9 },
          { titulo: 'Estado', clave: 'estado', ancho: 10 },
          { titulo: 'Técnico', clave: 'tecnico', ancho: 14 },
          { titulo: 'Solicitante', clave: 'solicitante', ancho: 14 },
          { titulo: 'Creado', clave: 'creado_en', ancho: 13 },
          { titulo: 'Días abierto', clave: 'dias', ancho: 8 },
          { titulo: 'SLA resolución', clave: 'sla', ancho: 10 },
        ],
        filas,
      },
    ],
  };
}

function reporteSolicitantes(tickets) {
  const grupos = new Map();
  for (const t of tickets) {
    const clave = t.solicitante;
    if (!grupos.has(clave)) grupos.set(clave, { solicitante: t.solicitante, email: t.solicitante_email, lista: [] });
    grupos.get(clave).lista.push(t);
  }
  const filas = [...grupos.values()]
    .map((g) => ({
      solicitante: g.solicitante,
      email: g.email,
      total: g.lista.length,
      incidentes: g.lista.filter((t) => t.categoria === 'Incidente').length,
      solicitudes: g.lista.filter((t) => t.categoria === 'Solicitud de servicio').length,
      pendientes: g.lista.filter((t) => !esResuelto(t)).length,
      resueltos: g.lista.filter(esResuelto).length,
      ultimo: g.lista.reduce((max, t) => (new Date(t.creado_en) > max ? new Date(t.creado_en) : max), new Date(0)),
    }))
    .sort((a, b) => b.total - a.total);

  return {
    resumen: [
      ['Solicitantes distintos', filas.length],
      ['Tickets en el periodo', tickets.length],
      ['Solicitante más frecuente', filas[0] ? `${filas[0].solicitante} (${filas[0].total})` : '—'],
    ],
    secciones: [
      {
        titulo: 'Tickets por solicitante',
        columnas: [
          { titulo: 'Solicitante', clave: 'solicitante', ancho: 18 },
          { titulo: 'Correo', clave: 'email', ancho: 22 },
          { titulo: 'Total', clave: 'total', ancho: 7 },
          { titulo: 'Incidentes', clave: 'incidentes', ancho: 8 },
          { titulo: 'Solicitudes', clave: 'solicitudes', ancho: 8 },
          { titulo: 'Pendientes', clave: 'pendientes', ancho: 8 },
          { titulo: 'Resueltos', clave: 'resueltos', ancho: 8 },
          { titulo: 'Último ticket', clave: 'ultimo', ancho: 13 },
        ],
        filas,
      },
    ],
  };
}

const CONSTRUCTORES = {
  tickets: reporteTickets,
  sla: reporteSla,
  tecnicos: reporteTecnicos,
  resumen: reporteResumen,
  pendientes: reportePendientes,
  solicitantes: reporteSolicitantes,
};

/**
 * Punto de entrada: arma el reporte completo listo para dibujar.
 * @param tipo     una de las claves de TIPOS_REPORTE
 * @param usuario  req.user (del token): define qué tickets se incluyen
 * @param filtros  { desde, hasta } en formato AAAA-MM-DD (opcionales)
 */
async function construirReporte(tipo, usuario, filtros, empresaNombre) {
  const tickets = await consultarTickets(usuario, filtros);
  return armarReporte(tipo, tickets, usuario, filtros, empresaNombre);
}

/** Separado de construirReporte para poder probarlo sin base de datos. */
function armarReporte(tipo, tickets, usuario, filtros, empresaNombre) {
  const datos = CONSTRUCTORES[tipo](tickets);
  const periodo =
    filtros.desde || filtros.hasta
      ? `del ${filtros.desde ? formatoFecha(new Date(filtros.desde + 'T00:00:00')) : 'inicio'} al ${filtros.hasta ? formatoFecha(new Date(filtros.hasta + 'T00:00:00')) : 'hoy'}`
      : 'todo el historial';
  const alcance = usuario.rol === 'tecnico' ? `Tickets asignados a ${usuario.nombre}` : empresaNombre || 'Toda la empresa';
  return {
    titulo: TIPOS_REPORTE[tipo],
    subtitulo: `${alcance} · ${periodo}`,
    ...datos,
  };
}

module.exports = { TIPOS_REPORTE, construirReporte, armarReporte, evaluarSla };
