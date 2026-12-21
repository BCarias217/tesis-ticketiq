// ============================================================================
// services/migracionesAutomaticas.js — Se ejecuta cada vez que arranca el
// servidor y se asegura de que existan las tablas/columnas nuevas de:
//   * el módulo de ayuda entre técnicos (ticket_colaboradores)
//   * las fotos (perfil, chat del ticket, chat con el técnico)
//
// ¿Por qué automático? Porque si alguien olvida correr los scripts de
// migración a mano, varias rutas fallarían (por ejemplo, la lista de
// tickets del técnico consulta ticket_colaboradores). Todas las
// sentencias usan "IF NOT EXISTS", así que correrlas muchas veces es
// seguro: si ya existe, PostgreSQL simplemente no hace nada (a esto se le
// llama una operación "idempotente").
//
// Los scripts de la carpeta scripts/ siguen sirviendo para correrlo a mano.
// ============================================================================

const pool = require('../db');

const SENTENCIAS = [
  `CREATE TABLE IF NOT EXISTS ticket_colaboradores (
     id             BIGSERIAL PRIMARY KEY,
     ticket_id      BIGINT NOT NULL REFERENCES tickets(id) ON DELETE CASCADE,
     tecnico_id     UUID   NOT NULL REFERENCES usuarios(id) ON DELETE CASCADE,
     solicitado_por UUID   NOT NULL REFERENCES usuarios(id) ON DELETE CASCADE,
     mensaje        TEXT,
     estado         VARCHAR(20) NOT NULL DEFAULT 'pendiente'
                    CHECK (estado IN ('pendiente', 'aceptada', 'rechazada', 'cancelada')),
     creado_en      TIMESTAMPTZ NOT NULL DEFAULT now(),
     respondido_en  TIMESTAMPTZ,
     UNIQUE (ticket_id, tecnico_id)
   )`,
  `CREATE INDEX IF NOT EXISTS idx_ticket_colaboradores_tecnico ON ticket_colaboradores (tecnico_id, estado)`,
  `ALTER TABLE usuarios ADD COLUMN IF NOT EXISTS foto_archivo VARCHAR(150)`,
  `ALTER TABLE ticket_comentarios ADD COLUMN IF NOT EXISTS archivo_id BIGINT REFERENCES ticket_archivos(id) ON DELETE SET NULL`,
  `ALTER TABLE chat_mensajes ADD COLUMN IF NOT EXISTS archivo_nombre VARCHAR(150)`,
  `ALTER TABLE chat_mensajes ADD COLUMN IF NOT EXISTS archivo_mime VARCHAR(100)`,
  // Recuperación de contraseña ("¿Olvidaste tu contraseña?"): se guarda el
  // HASH del token (no el token) y hasta cuándo sirve.
  `ALTER TABLE usuarios ADD COLUMN IF NOT EXISTS token_reset_hash VARCHAR(64)`,
  `ALTER TABLE usuarios ADD COLUMN IF NOT EXISTS token_reset_expira TIMESTAMPTZ`,
];

async function aplicarMigracionesAutomaticas() {
  for (const sql of SENTENCIAS) {
    try {
      await pool.query(sql);
    } catch (error) {
      // No se tumba el servidor: se avisa en consola cuál falló.
      console.error('⚠ No se pudo aplicar una migración automática:', error.message);
    }
  }
  console.log('✔ Migraciones automáticas revisadas (ayuda entre técnicos y fotos).');
}

module.exports = { aplicarMigracionesAutomaticas };
