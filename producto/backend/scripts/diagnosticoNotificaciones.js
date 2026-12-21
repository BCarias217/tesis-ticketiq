// ============================================================================
// scripts/diagnosticoNotificaciones.js — Revisa por qué no se guardan o no
// se muestran las notificaciones. NO modifica nada en la base de datos:
// solo LEE y muestra resultados (la prueba de inserción final se hace
// dentro de una transacción que se deshace con ROLLBACK).
//
// Se corre desde la carpeta TicketIQ_Backend:
//   node scripts/diagnosticoNotificaciones.js
// ============================================================================

require('dotenv').config({ quiet: true });
const pool = require('../db');

async function main() {
  console.log('=== 1) Columnas de la tabla notificaciones ===');
  const cols = await pool.query(
    `SELECT column_name, data_type FROM information_schema.columns
     WHERE table_name = 'notificaciones' ORDER BY ordinal_position`
  );
  if (cols.rows.length === 0) {
    console.log('✘ La tabla notificaciones NO existe.');
    return;
  }
  cols.rows.forEach((c) => console.log(`   ${c.column_name} (${c.data_type})`));
  const nombres = cols.rows.map((c) => c.column_name);
  for (const necesaria of ['comentario', 'comentario_autor']) {
    console.log(nombres.includes(necesaria)
      ? `✔ Existe la columna ${necesaria}`
      : `✘ FALTA la columna ${necesaria} -> correr: node scripts/migrarComentarioNotificaciones.js`);
  }

  console.log('\n=== 2) Restricciones CHECK de la tabla ===');
  const checks = await pool.query(
    `SELECT conname, pg_get_constraintdef(oid) AS def FROM pg_constraint
     WHERE conrelid = 'notificaciones'::regclass AND contype = 'c'`
  );
  if (checks.rows.length === 0) console.log('✔ Sin restricciones CHECK');
  checks.rows.forEach((c) => console.log(`   ${c.conname}: ${c.def}`));

  console.log('\n=== 3) Notificaciones guardadas por usuario ===');
  const porUsuario = await pool.query(
    `SELECT u.nombre, u.rol, u.email, COUNT(n.id)::int AS total, MAX(n.creado_en) AS ultima
     FROM usuarios u LEFT JOIN notificaciones n ON n.usuario_id = u.id
     GROUP BY u.id ORDER BY total DESC`
  );
  porUsuario.rows.forEach((r) =>
    console.log(`   ${r.nombre} (${r.rol}) -> ${r.total} notificaciones, última: ${r.ultima ? r.ultima.toISOString() : 'nunca'}`)
  );

  console.log('\n=== 3b) Actividad reciente (¿hubo eventos después de la última notificación?) ===');
  const tickets = await pool.query(
    `SELECT t.id, t.creado_en, t.titulo, tec.nombre AS tecnico
     FROM tickets t LEFT JOIN usuarios tec ON tec.id = t.tecnico_asignado
     ORDER BY t.creado_en DESC LIMIT 5`
  );
  console.log('   Últimos tickets creados:');
  tickets.rows.forEach((t) =>
    console.log(`     #${t.id} ${t.creado_en.toISOString()} técnico: ${t.tecnico || 'sin asignar'} - ${t.titulo}`)
  );
  const comentarios = await pool.query(
    `SELECT c.ticket_id, c.creado_en, u.nombre FROM ticket_comentarios c
     JOIN usuarios u ON u.id = c.usuario_id ORDER BY c.creado_en DESC LIMIT 5`
  );
  console.log('   Últimos comentarios:');
  comentarios.rows.forEach((c) =>
    console.log(`     ticket #${c.ticket_id} ${c.creado_en.toISOString()} por ${c.nombre}`)
  );
  const ultimas = await pool.query(
    `SELECT n.creado_en, n.tipo, u.nombre, n.titulo FROM notificaciones n
     JOIN usuarios u ON u.id = n.usuario_id ORDER BY n.creado_en DESC LIMIT 5`
  );
  console.log('   Últimas notificaciones guardadas:');
  ultimas.rows.forEach((n) =>
    console.log(`     ${n.creado_en.toISOString()} [${n.tipo}] para ${n.nombre}: ${n.titulo}`)
  );

  console.log('\n=== 4) Prueba de guardado (se deshace al final) ===');
  const destino = await pool.query(`SELECT id, empresa_id, nombre FROM usuarios WHERE activo = true LIMIT 1`);
  if (destino.rows.length === 0) {
    console.log('   No hay usuarios activos para probar.');
    return;
  }
  const u = destino.rows[0];
  const cliente = await pool.connect();
  try {
    await cliente.query('BEGIN');
    await cliente.query(
      `INSERT INTO notificaciones (empresa_id, usuario_id, tipo, titulo, mensaje, ticket_id, conversacion_id, comentario, comentario_autor)
       VALUES ($1, $2, 'ticket_creado', 'Prueba', 'Prueba', NULL, NULL, NULL, NULL)`,
      [u.empresa_id, u.id]
    );
    console.log(`✔ Se PUEDE guardar una notificación (probado con ${u.nombre}).`);
  } catch (error) {
    console.log(`✘ NO se puede guardar una notificación. Error de PostgreSQL:\n   ${error.message}`);
  } finally {
    await cliente.query('ROLLBACK');
    cliente.release();
  }
}

main()
  .catch((error) => {
    console.error('\n✘ Error ejecutando el diagnóstico:', error.message);
    process.exitCode = 1;
  })
  .finally(() => pool.end());
