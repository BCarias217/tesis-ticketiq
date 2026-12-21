// ============================================================================
// services/cierreAutomatico.js — Cierra solos los tickets "Resuelto" que
// el usuario nunca validó dentro de las 24 horas.
// ============================================================================

const pool = require('../db');
const { crearNotificacion } = require('./notificaciones');

/**
 * Busca tickets que:
 *  - están en estado 'Resuelto'
 *  - nadie los validó todavía (validado_en IS NULL)
 *  - ya pasaron más de 24 horas desde que se marcaron como resueltos
 * y los cierra automáticamente, avisando al usuario que los reportó.
 *
 * Se llama sola cada 15 minutos desde server.js (con node-cron), pero
 * también se exporta para poder probarla manualmente si hace falta.
 */
async function cerrarTicketsVencidos() {
  // NOW() - INTERVAL '24 hours' es la forma de PostgreSQL de decir
  // "la fecha y hora de hace 24 horas". Comparar tiempo_resolucion
  // contra eso es preguntar "¿ya pasaron más de 24 horas desde que
  // se resolvió?".
  const result = await pool.query(
    `UPDATE tickets
     SET estado = 'Cerrado', cierre_automatico = true
     WHERE estado = 'Resuelto'
       AND validado_en IS NULL
       AND tiempo_resolucion IS NOT NULL
       AND tiempo_resolucion < now() - INTERVAL '24 hours'
     RETURNING id, empresa_id, titulo, solicitado_por`
  );

  // Por cada ticket que se acaba de cerrar solo, se manda su notificación.
  // Se hace en un for...of (uno por uno) en vez de en paralelo, porque
  // normalmente van a ser pocos tickets a la vez y así el código queda
  // más simple de seguir.
  for (const ticket of result.rows) {
    await crearNotificacion({
      empresaId: ticket.empresa_id,
      usuarioId: ticket.solicitado_por,
      tipo: 'ticket_cerrado_auto',
      titulo: 'Ticket cerrado automáticamente',
      mensaje: `Tu ticket "${ticket.titulo}" se cerró automáticamente porque pasaron 24 horas sin que confirmaras la solución.`,
      ticketId: ticket.id,
    });
  }

  if (result.rows.length > 0) {
    console.log(`Cierre automático: se cerraron ${result.rows.length} ticket(s) vencido(s).`);
  }

  return result.rows;
}

module.exports = { cerrarTicketsVencidos };
