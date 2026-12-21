// ============================================================================
// scripts/migrarSlaAvisos.js — Migración: aviso de SLA próximo a vencer
//
// Agrega a "tickets" la columna aviso_respuesta_enviado, que usa
// services/sla.js para no mandarle al técnico la misma alerta de "se te
// está por vencer el tiempo de respuesta" una y otra vez cada vez que
// corre el chequeo automático.
//
// Se corre UNA VEZ desde la terminal:
//   node scripts/migrarSlaAvisos.js
//
// DEFAULT false es seguro para los tickets que ya existen: como todos
// arrancan en "todavía no se avisó", el peor caso es que a un ticket viejo
// que ya está vencido desde hace rato le llegue un aviso (tarde, pero sin
// romper nada) — nunca al revés (perder avisos que sí debían salir).
// ============================================================================

require('dotenv').config();
const pool = require('../db');

async function main() {
  console.log('Aplicando migración de avisos de SLA...\n');

  await pool.query(`
    ALTER TABLE tickets
    ADD COLUMN IF NOT EXISTS aviso_respuesta_enviado BOOLEAN NOT NULL DEFAULT false
  `);
  console.log('✔ Columna "aviso_respuesta_enviado" lista en la tabla tickets.');

  console.log('\nMigración completada. Ya puede reiniciar el servidor normalmente.');
}

main()
  .catch((error) => {
    console.error('\n✘ Ocurrió un error aplicando la migración:', error.message);
    process.exitCode = 1;
  })
  .finally(() => pool.end());
