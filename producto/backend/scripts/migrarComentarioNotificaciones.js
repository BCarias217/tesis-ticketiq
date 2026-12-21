// ============================================================================
// scripts/migrarComentarioNotificaciones.js — Migración: detalle del
// comentario en las notificaciones
//
// Agrega a "notificaciones" las columnas comentario y comentario_autor.
//
// Antes, cuando alguien comentaba en un ticket, ese texto (comentario y
// comentarioAutor) se armaba en routes/tickets.js y se le pasaba a
// crearNotificacion() — pero services/notificaciones.js solo lo usaba para
// mandar el correo (enviarCorreo → bloqueComentario), nunca lo guardaba en
// la fila de la notificación. Por eso el correo mostraba el comentario
// completo, pero la pestaña de Notificaciones y la campanita de la app
// nunca podían mostrarlo: simplemente no estaba guardado en ningún lado
// más que en ese correo que ya se mandó y desapareció.
//
// Se corre UNA VEZ desde la terminal, parado en la carpeta TicketIQ_Backend:
//   node scripts/migrarComentarioNotificaciones.js
//
// Ambas columnas quedan en NULL para las notificaciones que ya existen —no
// hay forma de "reconstruir" un comentario viejo que nunca se guardó—, pero
// eso no rompe nada: el frontend ya está preparado para no mostrar ese
// bloque cuando viene en null. Las notificaciones NUEVAS, a partir de que
// se aplique esta migración y se actualice services/notificaciones.js, sí
// van a guardarlo.
// ============================================================================

require('dotenv').config();
const pool = require('../db');

async function main() {
  console.log('Aplicando migración de comentario en notificaciones...\n');

  await pool.query(`
    ALTER TABLE notificaciones
    ADD COLUMN IF NOT EXISTS comentario TEXT,
    ADD COLUMN IF NOT EXISTS comentario_autor VARCHAR(150)
  `);
  console.log('✔ Columnas "comentario" y "comentario_autor" listas en la tabla notificaciones.');

  console.log('\nMigración completada. Ya puede reiniciar el servidor normalmente.');
}

main()
  .catch((error) => {
    console.error('\n✘ Ocurrió un error aplicando la migración:', error.message);
    process.exitCode = 1;
  })
  .finally(() => pool.end());
