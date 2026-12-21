// ============================================================================
// services/verificacionCorreo.js — Verificación de que un correo es real
//
// La única forma confiable de saber que alguien realmente controla una
// dirección de correo (y no solo escribió algo con forma de correo, como
// "asdf@asdf.com") es mandarle un enlace secreto A ESE correo y esperar a
// que la persona lo abra desde su bandeja de entrada. Si lo abre, es porque
// tiene acceso real a esa cuenta. Eso es justo lo que hace este archivo.
//
// Flujo:
//   1) enviarVerificacion() se llama justo después de crear un usuario
//      (en auth.js o usuarios.js). Genera un "token" (una cadena aleatoria
//      imposible de adivinar), lo guarda en la base de datos junto con
//      esa cuenta, y manda un correo con un botón que apunta a
//      "/auth/verificar-correo?token=...".
//   2) Cuando la persona hace clic en ese botón desde su correo, el
//      navegador abre esa URL — que es una ruta pública (sin necesidad de
//      haber iniciado sesión) que llama a verificarToken().
//   3) verificarToken() busca ese token exacto en la base de datos. Si
//      existe y no ha caducado, marca la cuenta como verificada y borra el
//      token (ya cumplió su propósito, no debe poder reusarse).
//
// El token caduca en 24 horas por seguridad: un enlace de verificación que
// viviera para siempre en una bandeja de entrada vieja sería un riesgo
// innecesario.
// ============================================================================

const crypto = require('crypto');
const pool = require('../db');
const { enviarCorreo } = require('./correo');

const HORAS_EXPIRACION = 24;

/**
 * Genera un token de verificación nuevo para un usuario, lo guarda en la
 * base de datos y le manda el correo con el enlace de confirmación.
 *
 * Si el envío de correos no está configurado (no hay EMAIL_USER/
 * EMAIL_APP_PASSWORD en el .env), enviarCorreo() simplemente no hace nada
 * — igual que en el resto del sistema — así que esta función nunca hace
 * fallar el registro de un usuario aunque el correo no llegue.
 */
async function enviarVerificacion({ usuarioId, nombre, email }) {
  // randomBytes(32) da 32 bytes al azar, y toString('hex') los convierte a
  // texto (64 caracteres, solo 0-9 y a-f). Es, en la práctica, imposible de
  // adivinar por fuerza bruta.
  const token = crypto.randomBytes(32).toString('hex');
  const expira = new Date(Date.now() + HORAS_EXPIRACION * 60 * 60 * 1000);

  await pool.query(
    `UPDATE usuarios
     SET token_verificacion = $1, token_verificacion_expira = $2
     WHERE id = $3`,
    [token, expira, usuarioId]
  );

  // BACKEND_URL es la dirección pública donde vive ESTE backend (por
  // ejemplo "https://miapi.onrender.com"). Si no se configura, se asume que
  // se está probando en la misma PC y se usa localhost — funciona para
  // pruebas, pero para producción hay que configurar BACKEND_URL en el
  // .env con la URL real donde esté desplegado el backend, porque el
  // enlace del correo lo abre el navegador de quien se registra, no este
  // mismo servidor.
  const backendUrl = process.env.BACKEND_URL || `http://localhost:${process.env.PORT || 4000}`;
  const urlVerificacion = `${backendUrl}/auth/verificar-correo?token=${token}`;

  await enviarCorreo({
    para: email,
    asunto: 'Confirma tu correo en TicketIQ',
    mensaje: `Hola ${nombre}, gracias por registrarte en TicketIQ. Antes de poder iniciar sesión necesitamos confirmar que este correo es realmente tuyo. Este enlace vence en ${HORAS_EXPIRACION} horas.`,
    botonUrl: urlVerificacion,
    botonTexto: 'Confirmar mi correo',
  });
}

/**
 * Se llama cuando alguien abre el enlace del correo. Busca el token en la
 * base de datos y, si es válido y no ha caducado, marca la cuenta como
 * verificada.
 *
 * Regresa un objeto simple que la ruta usa para decidir qué página de
 * resultado mostrarle a la persona (éxito, expirado, o inválido).
 */
async function verificarToken(token) {
  const resultado = await pool.query(
    `SELECT id, nombre, email, email_verificado, token_verificacion_expira
     FROM usuarios
     WHERE token_verificacion = $1`,
    [token]
  );
  const usuario = resultado.rows[0];

  if (!usuario) {
    return { ok: false, motivo: 'invalido' };
  }

  if (usuario.email_verificado) {
    // Ya se había verificado antes (por ejemplo, la persona hizo doble
    // clic en el botón, o volvió a abrir un correo viejo). No es un error,
    // solo no hay nada nuevo que hacer.
    return { ok: true, yaEstaba: true, nombre: usuario.nombre };
  }

  if (!usuario.token_verificacion_expira || new Date(usuario.token_verificacion_expira) < new Date()) {
    return { ok: false, motivo: 'expirado', usuarioId: usuario.id, email: usuario.email };
  }

  await pool.query(
    `UPDATE usuarios
     SET email_verificado = true, token_verificacion = NULL, token_verificacion_expira = NULL
     WHERE id = $1`,
    [usuario.id]
  );

  return { ok: true, yaEstaba: false, nombre: usuario.nombre };
}

module.exports = { enviarVerificacion, verificarToken, HORAS_EXPIRACION };
