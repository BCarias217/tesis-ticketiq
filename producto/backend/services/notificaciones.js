// ============================================================================
// services/notificaciones.js — Servicio central de notificaciones
//
// Todo lo relacionado con "avisar" a un usuario pasa por aquí: guardar la
// notificación en la base de datos, mandarla en tiempo real por Socket.IO
// (si el usuario tiene la app abierta) y mandarla como push por Firebase
// (si tiene un dispositivo registrado, aunque tenga la app cerrada).
//
// El resto del backend (tickets.js, asistente.js, etc.) NUNCA habla
// directo con Socket.IO ni con Firebase: solo llama a crearNotificacion(),
// y este archivo se encarga de todo lo demás. Esto se llama "capa de
// servicio": centraliza una responsabilidad para no repetir la misma
// lógica en cada ruta.
// ============================================================================

const pool = require('../db');
const { enviarCorreo } = require('./correo');

// io y admin se "inyectan" desde server.js cuando el servidor arranca,
// en vez de importarlos aquí directamente. Se hace así para evitar una
// "dependencia circular" (server.js necesita las rutas, las rutas
// necesitan este servicio, y si este servicio necesitara importar
// server.js de vuelta, Node se hace bolas). Guardarlos en variables del
// módulo y exponer funciones para "inyectarlos" resuelve el problema.
let io = null;
let firebaseAdmin = null;

function setIO(ioInstancia) {
  io = ioInstancia;
}

function setFirebaseAdmin(adminInstancia) {
  firebaseAdmin = adminInstancia;
}

/**
 * Registra (o actualiza) el token FCM de un dispositivo para un usuario.
 * Un usuario puede tener varios dispositivos (celular + navegador), por
 * eso el token es la clave única, no el usuario_id.
 */
async function registrarTokenFCM(usuarioId, token, plataforma) {
  await pool.query(
    `INSERT INTO fcm_tokens (usuario_id, token, plataforma)
     VALUES ($1, $2, $3)
     ON CONFLICT (token) DO UPDATE SET usuario_id = $1, plataforma = $3`,
    [usuarioId, token, plataforma || null]
  );
}

async function eliminarTokenFCM(token) {
  await pool.query('DELETE FROM fcm_tokens WHERE token = $1', [token]);
}

/**
 * La función principal del archivo. Crea una notificación completa:
 * 1) La guarda en la base de datos (para que el usuario la vea después,
 *    aunque no esté conectado en este momento).
 * 2) Si el usuario tiene la app abierta (conectado por Socket.IO), se la
 *    manda EN VIVO.
 * 3) Manda un push por Firebase a todos sus dispositivos registrados,
 *    para que le llegue aunque tenga la app cerrada.
 *
 * Los pasos 2 y 3 nunca deben tumbar la petición HTTP que los disparó
 * (por ejemplo, crear un ticket) — si Firebase falla, el ticket de
 * todas formas ya se creó. Por eso cada paso está en su propio try/catch.
 */
async function crearNotificacion({
  empresaId,
  usuarioId,
  tipo,
  titulo,
  mensaje,
  ticketId = null,
  conversacionId = null,
  comentario = null,
  comentarioAutor = null,
}) {
  // 1) Guardar en base de datos — esto SÍ debe fallar la operación si
  //    algo sale mal, por eso no lleva try/catch propio aquí.
  //
  //    ANTES este INSERT no guardaba "comentario" ni "comentarioAutor":
  //    los parámetros llegaban hasta acá (se ven arriba, en la firma de la
  //    función) pero solo se usaban más abajo, en el paso 4, para armar el
  //    correo. Como nunca quedaban guardados en esta fila, ni el emit de
  //    Socket.IO (paso 2) ni el GET /notificaciones que usa el frontend
  //    podían mostrarlos — el dato simplemente no existía todavía en la
  //    base de datos. Por eso se agregan aquí también.
  const result = await pool.query(
    `INSERT INTO notificaciones (empresa_id, usuario_id, tipo, titulo, mensaje, ticket_id, conversacion_id, comentario, comentario_autor)
     VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9)
     RETURNING *`,
    [empresaId, usuarioId, tipo, titulo, mensaje || null, ticketId, conversacionId, comentario, comentarioAutor]
  );
  const notificacion = result.rows[0];

  // 2) Tiempo real por Socket.IO. Cada usuario, al conectarse desde el
  //    frontend, se une a una "sala" llamada `usuario:<su-id>` (lo vemos
  //    en server.js). Emitir a esa sala es como decir "esto es solo para
  //    ti" — si el usuario no está conectado en este momento, el emit
  //    simplemente no llega a nadie, sin generar ningún error.
  try {
    if (io) {
      io.to(`usuario:${usuarioId}`).emit('notificacion', notificacion);
    }
  } catch (error) {
    console.error('Error emitiendo notificación por socket:', error);
  }

  // 3) Push por Firebase Cloud Messaging, a cada dispositivo del usuario.
  try {
    if (firebaseAdmin) {
      const tokens = await pool.query('SELECT token FROM fcm_tokens WHERE usuario_id = $1', [usuarioId]);
      if (tokens.rows.length > 0) {
        const respuesta = await firebaseAdmin.sendEachForMulticast({
          tokens: tokens.rows.map((r) => r.token),
          notification: { title: titulo, body: mensaje || '' },
          data: {
            tipo,
            ticketId: ticketId || '',
            conversacionId: conversacionId ? String(conversacionId) : '',
          },
        });
        // Si un token ya no es válido (el usuario desinstaló la app,
        // por ejemplo), Firebase lo indica en la respuesta — aprovechamos
        // para limpiarlo de la base de datos y no seguir intentando.
        respuesta.responses.forEach((r, i) => {
          if (!r.success) {
            eliminarTokenFCM(tokens.rows[i].token).catch(() => {});
          }
        });
      }
    }
  } catch (error) {
    console.error('Error enviando push FCM:', error);
  }

  // 4) Correo electrónico. A diferencia del push (que solo le llega si
  //    instaló la app y aceptó las notificaciones), el correo casi
  //    siempre llega — es un buen respaldo cuando el usuario no tiene la
  //    app abierta ni un dispositivo registrado. Igual que los pasos
  //    anteriores, va en su propio try/catch: si el correo falla (o no
  //    está configurado), la notificación ya quedó guardada de todas
  //    formas y el resto del flujo no se ve afectado.
  try {
    const usuario = await pool.query('SELECT email FROM usuarios WHERE id = $1', [usuarioId]);
    const correoDestino = usuario.rows[0]?.email;
    if (correoDestino) {
      // Si la notificación está ligada a un ticket, se trae la info que
      // el correo necesita mostrar (técnico asignado y las tres fechas)
      // con una sola consulta extra — así el correo se ve completo sin
      // que cada ruta que llama a crearNotificacion tenga que acordarse
      // de mandar esos datos ella misma.
      let ticket = null;
      if (ticketId) {
        const resultadoTicket = await pool.query(
          `SELECT t.id, t.titulo, t.estado, t.creado_en, t.tiempo_respuesta, t.tiempo_resolucion,
                  tec.nombre AS tecnico_nombre
           FROM tickets t
           LEFT JOIN usuarios tec ON tec.id = t.tecnico_asignado
           WHERE t.id = $1`,
          [ticketId]
        );
        ticket = resultadoTicket.rows[0] || null;
      }

      await enviarCorreo({
        para: correoDestino,
        asunto: titulo,
        mensaje: mensaje || titulo,
        ticket,
        comentario,
        comentarioAutor,
      });
    }
  } catch (error) {
    console.error('Error enviando notificación por correo:', error);
  }

  return notificacion;
}

module.exports = {
  setIO,
  setFirebaseAdmin,
  registrarTokenFCM,
  eliminarTokenFCM,
  crearNotificacion,
};