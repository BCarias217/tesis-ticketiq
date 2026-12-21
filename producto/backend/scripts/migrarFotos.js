// ============================================================================
// scripts/migrarFotos.js — Migración: fotos de perfil y fotos en chats
//
// Agrega tres cosas a la base de datos:
//  1) usuarios.foto_archivo: nombre del archivo de la foto de perfil
//     (la imagen en sí se guarda en la carpeta uploads/perfiles, no en la
//     base de datos: guardar imágenes grandes dentro de PostgreSQL la
//     haría pesada y lenta; lo normal es guardar solo el NOMBRE).
//  2) ticket_comentarios.archivo_id: un comentario del chat del ticket
//     puede ahora "apuntar" a una foto de ticket_archivos.
//  3) chat_mensajes.archivo_nombre / archivo_mime: fotos en el chat con
//     el técnico (asistente).
//
// Se corre UNA VEZ desde la carpeta TicketIQ_Backend:
//   node scripts/migrarFotos.js
// ============================================================================

require('dotenv').config({ quiet: true });
const pool = require('../db');

async function main() {
  console.log('Aplicando migración de fotos...\n');

  await pool.query(`ALTER TABLE usuarios ADD COLUMN IF NOT EXISTS foto_archivo VARCHAR(150)`);
  console.log('✔ Columna usuarios.foto_archivo lista.');

  // ON DELETE SET NULL: si se borra el archivo, el comentario se queda
  // (solo pierde la referencia a la foto), en vez de borrarse también.
  await pool.query(`
    ALTER TABLE ticket_comentarios
    ADD COLUMN IF NOT EXISTS archivo_id BIGINT REFERENCES ticket_archivos(id) ON DELETE SET NULL
  `);
  console.log('✔ Columna ticket_comentarios.archivo_id lista.');

  await pool.query(`
    ALTER TABLE chat_mensajes
    ADD COLUMN IF NOT EXISTS archivo_nombre VARCHAR(150),
    ADD COLUMN IF NOT EXISTS archivo_mime VARCHAR(100)
  `);
  console.log('✔ Columnas chat_mensajes.archivo_nombre / archivo_mime listas.');

  console.log('\nMigración completada. Ya puede reiniciar el servidor normalmente.');
}

main()
  .catch((error) => {
    console.error('\n✘ Ocurrió un error aplicando la migración:', error.message);
    process.exitCode = 1;
  })
  .finally(() => pool.end());
