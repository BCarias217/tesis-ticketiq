// ============================================================================
// scripts/migrarAyudaTickets.js — Migración: módulo de ayuda entre técnicos
//
// Crea la tabla "ticket_colaboradores". Cada fila es UNA solicitud de
// ayuda: "el técnico X le pidió a Y que le ayude con el ticket Z". La
// misma fila guarda en qué quedó esa solicitud (columna "estado"):
//
//   pendiente  -> se envió la invitación y Y todavía no responde
//   aceptada   -> Y aceptó: ahora es COLABORADOR del ticket y tiene los
//                 mismos permisos que el técnico asignado
//   rechazada  -> Y dijo que no
//   cancelada  -> se le quitó del ticket (o él mismo se salió)
//
// ¿Por qué una tabla aparte y no una columna en "tickets"? Porque un
// ticket puede tener VARIOS técnicos de apoyo (relación uno-a-muchos), y
// una columna solo puede guardar un valor. Esta tabla "intermedia" es la
// forma estándar de modelar eso en una base de datos relacional.
//
// Se corre UNA VEZ desde la terminal, parado en la carpeta TicketIQ_Backend:
//   node scripts/migrarAyudaTickets.js
// ============================================================================

require('dotenv').config();
const pool = require('../db');

async function main() {
  console.log('Aplicando migración del módulo de ayuda entre técnicos...\n');

  await pool.query(`
    CREATE TABLE IF NOT EXISTS ticket_colaboradores (
      id             BIGSERIAL PRIMARY KEY,
      -- ON DELETE CASCADE: si se borra el ticket (o el usuario), sus
      -- solicitudes de ayuda se borran solas, sin dejar filas "huérfanas".
      ticket_id      BIGINT NOT NULL REFERENCES tickets(id) ON DELETE CASCADE,
      tecnico_id     UUID   NOT NULL REFERENCES usuarios(id) ON DELETE CASCADE,
      solicitado_por UUID   NOT NULL REFERENCES usuarios(id) ON DELETE CASCADE,
      mensaje        TEXT,
      -- CHECK: la base de datos misma rechaza cualquier estado inventado.
      estado         VARCHAR(20) NOT NULL DEFAULT 'pendiente'
                     CHECK (estado IN ('pendiente', 'aceptada', 'rechazada', 'cancelada')),
      creado_en      TIMESTAMPTZ NOT NULL DEFAULT now(),
      respondido_en  TIMESTAMPTZ,
      -- Un técnico aparece UNA sola vez por ticket. Si se le vuelve a
      -- invitar (por ejemplo, después de rechazar), se reutiliza la fila.
      UNIQUE (ticket_id, tecnico_id)
    )
  `);
  console.log('✔ Tabla "ticket_colaboradores" lista.');

  // Índice para que "¿qué invitaciones pendientes tengo?" sea rápido
  // aunque la tabla crezca mucho.
  await pool.query(`
    CREATE INDEX IF NOT EXISTS idx_ticket_colaboradores_tecnico
    ON ticket_colaboradores (tecnico_id, estado)
  `);
  console.log('✔ Índice por técnico listo.');

  // Revisión de seguridad: las notificaciones nuevas usan los tipos
  // 'ayuda_solicitada' y 'ayuda_respuesta'. Si la tabla notificaciones
  // tuviera una restricción CHECK que limite los tipos permitidos, esas
  // notificaciones no se podrían guardar. Aquí solo se AVISA (no se
  // modifica nada) para que lo sepas.
  const checks = await pool.query(`
    SELECT conname, pg_get_constraintdef(oid) AS definicion
    FROM pg_constraint
    WHERE conrelid = 'notificaciones'::regclass AND contype = 'c'
      AND pg_get_constraintdef(oid) ILIKE '%tipo%'
  `);
  if (checks.rows.length > 0) {
    console.log('\n⚠ La tabla notificaciones limita los valores de "tipo":');
    for (const c of checks.rows) console.log(`   ${c.conname}: ${c.definicion}`);
    console.log('  Envíale este mensaje a tu asistente para agregar los tipos nuevos.');
  } else {
    console.log('✔ La tabla notificaciones acepta los tipos nuevos de ayuda.');
  }

  console.log('\nMigración completada. Ya puede reiniciar el servidor normalmente.');
}

main()
  .catch((error) => {
    console.error('\n✘ Ocurrió un error aplicando la migración:', error.message);
    process.exitCode = 1;
  })
  .finally(() => pool.end());
