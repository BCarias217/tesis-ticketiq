// ============================================================================
// scripts/limpiarUsuarios.js — Borra todos los usuarios EXCEPTO los indicados
//
// Pensado para limpiar datos de prueba antes de entregar el proyecto: borra
// TODOS los usuarios de la base de datos menos los correos que se listan en
// CORREOS_A_CONSERVAR, y en cascada todo lo que dependía de los usuarios
// borrados (sus tickets, comentarios, archivos adjuntos, notificaciones,
// conversaciones con el asistente, actividades y tokens de notificaciones
// push) — para que no queden "huérfanos" en la base de datos apuntando a
// usuarios que ya no existen.
//
// MODO SEGURO POR DEFECTO (dry-run): si se corre sin el flag --confirmar,
// el script NO borra nada — solo se conecta a la base de datos, calcula
// exactamente qué borraría, y lo imprime en pantalla para que se pueda
// revisar antes de hacerlo de verdad. Esto es a propósito: un DELETE en
// cascada no se puede deshacer, así que primero hay que ver el reporte.
//
// Cómo usarlo:
//   node scripts/limpiarUsuarios.js                → solo reporte (no borra nada)
//   node scripts/limpiarUsuarios.js --confirmar     → borra de verdad
// ============================================================================

require('dotenv').config();
const pool = require('../db');

const CORREOS_A_CONSERVAR = ['lazarus@lazarus.hn', 'bcarias241@gmail.com'];
const CONFIRMAR = process.argv.includes('--confirmar');

async function contar(client, sql, params) {
  const resultado = await client.query(sql, params);
  return resultado.rows[0].c;
}

async function main() {
  const client = await pool.connect();
  try {
    // Paso 1: encontrar los IDs reales de las cuentas que SÍ se deben
    // conservar. Se busca por correo (no por ID) porque los IDs son UUID
    // generados al crear cada cuenta y no se conocen de antemano.
    const { rows: conservar } = await client.query(
      `SELECT id, nombre, email, rol FROM usuarios WHERE lower(email) = ANY($1::text[])`,
      [CORREOS_A_CONSERVAR.map((correo) => correo.toLowerCase())]
    );

    console.log('Cuentas que se van a CONSERVAR:');
    if (conservar.length === 0) {
      console.log('  (ninguna encontrada)');
    } else {
      conservar.forEach((u) => console.log(`  - ${u.email}  (${u.rol}, id ${u.id})`));
    }

    // Si ninguna de las cuentas a conservar existe todavía en esta base de
    // datos, es más probable que sea un error (por ejemplo, correo mal
    // escrito, o conectado a la base de datos equivocada) que la intención
    // real — así que el script se detiene por seguridad en vez de borrar
    // TODOS los usuarios sin dejar a nadie.
    const faltantes = CORREOS_A_CONSERVAR.filter(
      (correo) => !conservar.some((u) => u.email.toLowerCase() === correo.toLowerCase())
    );
    if (faltantes.length > 0) {
      console.log(`\n⚠ Estas cuentas a conservar NO existen en la base de datos: ${faltantes.join(', ')}`);
      console.log('Por seguridad, el script se detiene sin borrar nada. Revise los correos o la conexión a la base de datos.');
      return;
    }

    const idsConservar = conservar.map((u) => u.id);

    // Paso 2: todo lo demás es lo que se va a borrar.
    const { rows: borrar } = await client.query(
      `SELECT id, nombre, email, rol FROM usuarios WHERE NOT (id = ANY($1::uuid[]))`,
      [idsConservar]
    );

    console.log(`\nUsuarios que se van a BORRAR (${borrar.length}):`);
    if (borrar.length === 0) {
      console.log('  (ninguno — no hay nada que hacer, la base de datos ya solo tiene las cuentas a conservar)');
      return;
    }
    borrar.forEach((u) => console.log(`  - ${u.email}  (${u.rol}, id ${u.id})`));

    const idsBorrar = borrar.map((u) => u.id);

    // Paso 3: reporte de todo lo que depende de esos usuarios y también
    // desaparecería (o se ajustaría) al borrarlos. Se cuenta ANTES de
    // borrar nada, para poder mostrar el reporte incluso en modo dry-run.
    const conteos = {
      'Tickets que se borrarán por completo (el usuario que los creó se borra)': await contar(
        client,
        `SELECT COUNT(*)::int AS c FROM tickets WHERE solicitado_por = ANY($1::uuid[])`,
        [idsBorrar]
      ),
      'Tickets que se conservan pero quedarán sin técnico asignado': await contar(
        client,
        `SELECT COUNT(*)::int AS c FROM tickets
         WHERE tecnico_asignado = ANY($1::uuid[]) AND NOT (solicitado_por = ANY($1::uuid[]))`,
        [idsBorrar]
      ),
      'Comentarios de tickets que se borrarán': await contar(
        client,
        `SELECT COUNT(*)::int AS c FROM ticket_comentarios
         WHERE usuario_id = ANY($1::uuid[])
            OR ticket_id IN (SELECT id FROM tickets WHERE solicitado_por = ANY($1::uuid[]))`,
        [idsBorrar]
      ),
      'Archivos adjuntos que se borrarán (solo el registro en la base de datos, no el archivo en disco)': await contar(
        client,
        `SELECT COUNT(*)::int AS c FROM ticket_archivos
         WHERE usuario_id = ANY($1::uuid[])
            OR ticket_id IN (SELECT id FROM tickets WHERE solicitado_por = ANY($1::uuid[]))`,
        [idsBorrar]
      ),
      'Conversaciones con el asistente que se borrarán': await contar(
        client,
        `SELECT COUNT(*)::int AS c FROM chat_conversaciones
         WHERE usuario_id = ANY($1::uuid[]) OR tecnico_id = ANY($1::uuid[])`,
        [idsBorrar]
      ),
      'Mensajes de chat que se borrarán': await contar(
        client,
        `SELECT COUNT(*)::int AS c FROM chat_mensajes
         WHERE remitente_id = ANY($1::uuid[])
            OR conversacion_id IN (
                 SELECT id FROM chat_conversaciones
                 WHERE usuario_id = ANY($1::uuid[]) OR tecnico_id = ANY($1::uuid[])
               )`,
        [idsBorrar]
      ),
      'Notificaciones que se borrarán': await contar(
        client,
        `SELECT COUNT(*)::int AS c FROM notificaciones
         WHERE usuario_id = ANY($1::uuid[])
            OR ticket_id IN (SELECT id FROM tickets WHERE solicitado_por = ANY($1::uuid[]))`,
        [idsBorrar]
      ),
      'Actividades (agenda) que se borrarán': await contar(
        client,
        `SELECT COUNT(*)::int AS c FROM actividades WHERE usuario_id = ANY($1::uuid[])`,
        [idsBorrar]
      ),
      'Tokens de notificaciones push que se borrarán': await contar(
        client,
        `SELECT COUNT(*)::int AS c FROM fcm_tokens WHERE usuario_id = ANY($1::uuid[])`,
        [idsBorrar]
      ),
    };

    console.log('\nEsto es lo que se verá afectado en cascada:');
    Object.entries(conteos).forEach(([etiqueta, cantidad]) => {
      console.log(`  - ${etiqueta}: ${cantidad}`);
    });

    if (!CONFIRMAR) {
      console.log('\n— Esto fue solo una simulación (dry-run). No se borró nada todavía. —');
      console.log('Si el reporte de arriba se ve correcto, corra de nuevo el script agregando --confirmar:');
      console.log('  node scripts/limpiarUsuarios.js --confirmar');
      return;
    }

    console.log('\n--confirmar detectado. Borrando de verdad...');

    await client.query('BEGIN');

    // El orden importa: primero se borra lo que depende de un ticket o de
    // un usuario, y solo al final el ticket o el usuario mismo — así nunca
    // se viola una llave foránea (borrar un usuario mientras todavía hay
    // filas que lo referencian daría un error de la base de datos).

    // 1) Todo lo que cuelga de un ticket cuyo SOLICITANTE se va a borrar
    //    (el ticket completo desaparece, así que también desaparece todo
    //    lo que hablaba de él).
    await client.query(
      `DELETE FROM ticket_archivos WHERE ticket_id IN (SELECT id FROM tickets WHERE solicitado_por = ANY($1::uuid[]))`,
      [idsBorrar]
    );
    await client.query(
      `DELETE FROM ticket_comentarios WHERE ticket_id IN (SELECT id FROM tickets WHERE solicitado_por = ANY($1::uuid[]))`,
      [idsBorrar]
    );
    await client.query(
      `DELETE FROM notificaciones WHERE ticket_id IN (SELECT id FROM tickets WHERE solicitado_por = ANY($1::uuid[]))`,
      [idsBorrar]
    );
    await client.query(`DELETE FROM tickets WHERE solicitado_por = ANY($1::uuid[])`, [idsBorrar]);

    // 2) Comentarios/archivos sueltos que dejó un usuario a borrar en un
    //    ticket que SÍ se conserva (por ejemplo, un técnico borrado
    //    comentó en un ticket de alguien que se conserva): se borra esa
    //    fila puntual, el ticket se queda intacto.
    await client.query(`DELETE FROM ticket_archivos WHERE usuario_id = ANY($1::uuid[])`, [idsBorrar]);
    await client.query(`DELETE FROM ticket_comentarios WHERE usuario_id = ANY($1::uuid[])`, [idsBorrar]);

    // 3) Tickets que se conservan pero tenían asignado a un técnico que se
    //    borra: no se borra el ticket, solo se le quita el técnico.
    await client.query(`UPDATE tickets SET tecnico_asignado = NULL WHERE tecnico_asignado = ANY($1::uuid[])`, [
      idsBorrar,
    ]);

    // 4) Chat con el asistente IA.
    await client.query(
      `DELETE FROM chat_mensajes WHERE conversacion_id IN (
         SELECT id FROM chat_conversaciones WHERE usuario_id = ANY($1::uuid[]) OR tecnico_id = ANY($1::uuid[])
       )`,
      [idsBorrar]
    );
    await client.query(
      `DELETE FROM chat_conversaciones WHERE usuario_id = ANY($1::uuid[]) OR tecnico_id = ANY($1::uuid[])`,
      [idsBorrar]
    );
    // Mensajes sueltos de un remitente borrado en una conversación que se conserva.
    await client.query(`DELETE FROM chat_mensajes WHERE remitente_id = ANY($1::uuid[])`, [idsBorrar]);

    // 5) Notificaciones, actividades y tokens FCM restantes del propio usuario.
    await client.query(`DELETE FROM notificaciones WHERE usuario_id = ANY($1::uuid[])`, [idsBorrar]);
    await client.query(`DELETE FROM actividades WHERE usuario_id = ANY($1::uuid[])`, [idsBorrar]);
    await client.query(`DELETE FROM fcm_tokens WHERE usuario_id = ANY($1::uuid[])`, [idsBorrar]);

    // 6) Por último, los usuarios mismos.
    await client.query(`DELETE FROM usuarios WHERE id = ANY($1::uuid[])`, [idsBorrar]);

    await client.query('COMMIT');

    console.log(`\n✔ Listo. Se eliminaron ${borrar.length} usuario(s) y todos sus datos asociados.`);
    console.log(`  Cuentas que quedaron: ${conservar.map((u) => u.email).join(', ')}`);
  } catch (error) {
    await client.query('ROLLBACK').catch(() => {});
    console.error('\n✘ Algo salió mal — no se borró nada (se deshizo todo):', error.message);
    process.exitCode = 1;
  } finally {
    client.release();
    await pool.end();
  }
}

main();
