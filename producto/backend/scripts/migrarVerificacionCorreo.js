// ============================================================================
// scripts/migrarVerificacionCorreo.js — Migración: verificación de correo
//
// Este proyecto no usa un ORM con migraciones automáticas (el esquema se
// creó a mano en Postgres), así que los cambios de esquema se aplican con
// scripts como este, que se corren UNA VEZ desde la terminal:
//
//   node scripts/migrarVerificacionCorreo.js
//
// Agrega a la tabla "usuarios" tres columnas nuevas:
//   - email_verificado          boolean → ¿ya confirmó que su correo es real?
//   - token_verificacion        texto   → el código secreto que se manda por correo
//   - token_verificacion_expira fecha   → cuándo caduca ese código (24 horas)
//
// El truco de las dos líneas de ADD COLUMN / SET DEFAULT de abajo es para
// no dejar fuera a nadie que ya tenga cuenta: si pusiéramos DEFAULT false
// desde el principio, todos los usuarios que YA existen en la base de datos
// quedarían de golpe "no verificados" y no podrían volver a iniciar sesión
// hasta confirmar un correo que nunca les llegó. En cambio:
//   1) Se agrega la columna con DEFAULT true → todos los que ya existían
//      quedan marcados como "ya verificados" (porque, de hecho, ya venían
//      usando el sistema con ese correo sin problema).
//   2) Luego se cambia el default a false → de ahí en adelante, cualquier
//      cuenta NUEVA que se cree sí nace sin verificar, y debe confirmar su
//      correo antes de poder entrar.
//
// "IF NOT EXISTS" hace que el script se pueda correr más de una vez sin
// error (si la columna ya existe, simplemente no hace nada) — así no hay
// riesgo de romper algo si alguien lo corre por accidente dos veces.
// ============================================================================

require('dotenv').config();
const pool = require('../db');

async function main() {
  console.log('Aplicando migración de verificación de correo...\n');

  await pool.query(`
    ALTER TABLE usuarios
    ADD COLUMN IF NOT EXISTS email_verificado BOOLEAN NOT NULL DEFAULT true
  `);
  console.log('✔ Columna "email_verificado" lista (cuentas existentes marcadas como verificadas).');

  await pool.query(`
    ALTER TABLE usuarios
    ALTER COLUMN email_verificado SET DEFAULT false
  `);
  console.log('✔ A partir de ahora, las cuentas NUEVAS nacen como no verificadas.');

  await pool.query(`
    ALTER TABLE usuarios
    ADD COLUMN IF NOT EXISTS token_verificacion TEXT
  `);
  console.log('✔ Columna "token_verificacion" lista.');

  await pool.query(`
    ALTER TABLE usuarios
    ADD COLUMN IF NOT EXISTS token_verificacion_expira TIMESTAMPTZ
  `);
  console.log('✔ Columna "token_verificacion_expira" lista.');

  console.log('\nMigración completada. Ya puede reiniciar el servidor normalmente.');
}

main()
  .catch((error) => {
    console.error('\n✘ Ocurrió un error aplicando la migración:', error.message);
    process.exitCode = 1;
  })
  .finally(() => pool.end());
