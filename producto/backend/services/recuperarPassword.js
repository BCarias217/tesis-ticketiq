// ============================================================================
// services/recuperarPassword.js — "¿Olvidaste tu contraseña?"
//
// Flujo (igual de seguro que la verificación de correo):
//   1) La persona escribe su correo en la app. solicitarRecuperacion()
//      genera un token aleatorio, guarda en la base de datos solo su HASH
//      (sha256) con una caducidad de 1 hora, y manda un correo con un
//      botón hacia /auth/restablecer-password?token=...
//   2) Ese enlace abre una página web sencilla con un formulario para
//      escribir la contraseña nueva dos veces.
//   3) restablecerConToken() busca el hash del token; si existe y no ha
//      caducado, guarda la contraseña nueva (con bcrypt) y BORRA el token
//      para que el enlace no se pueda volver a usar.
//
// ¿Por qué guardar el hash y no el token? Si alguien llegara a ver la base
// de datos, con el hash no puede armar el enlace: necesita el token
// original, que solo viaja en el correo.
// ============================================================================

const crypto = require('crypto');
const bcrypt = require('bcryptjs');
const pool = require('../db');
const { enviarCorreo } = require('./correo');

const MINUTOS_EXPIRACION = 60;

const hashToken = (token) => crypto.createHash('sha256').update(token).digest('hex');

/** Genera el token y manda el correo. Si el correo no existe o la cuenta
 *  está inactiva, no hace nada (la ruta responde igual en ambos casos). */
async function solicitarRecuperacion(email) {
  const resultado = await pool.query(
    'SELECT id, nombre, email, activo FROM usuarios WHERE email = $1',
    [email]
  );
  const usuario = resultado.rows[0];
  if (!usuario || usuario.activo === false) return;

  const token = crypto.randomBytes(32).toString('hex');
  const expira = new Date(Date.now() + MINUTOS_EXPIRACION * 60 * 1000);
  await pool.query(
    'UPDATE usuarios SET token_reset_hash = $1, token_reset_expira = $2 WHERE id = $3',
    [hashToken(token), expira, usuario.id]
  );

  const backendUrl = process.env.BACKEND_URL || `http://localhost:${process.env.PORT || 4000}`;
  await enviarCorreo({
    para: usuario.email,
    asunto: 'Restablece tu contraseña de TicketIQ',
    mensaje: `Hola ${usuario.nombre}, recibimos una solicitud para cambiar tu contraseña. Si fuiste tú, usa el botón de abajo; el enlace vence en ${MINUTOS_EXPIRACION} minutos. Si no lo pediste, ignora este correo: tu contraseña no cambia.`,
    botonUrl: `${backendUrl}/auth/restablecer-password?token=${token}`,
    botonTexto: 'Cambiar mi contraseña',
  });
}

/** Revisa si un token sigue siendo válido (para mostrar o no el formulario). */
async function tokenValido(token) {
  const r = await pool.query(
    'SELECT id FROM usuarios WHERE token_reset_hash = $1 AND token_reset_expira > NOW()',
    [hashToken(token)]
  );
  return r.rows.length > 0;
}

/** Cambia la contraseña si el token es válido. Devuelve true/false. */
async function restablecerConToken(token, passwordNueva) {
  const r = await pool.query(
    'SELECT id, nombre, email FROM usuarios WHERE token_reset_hash = $1 AND token_reset_expira > NOW()',
    [hashToken(token)]
  );
  const usuario = r.rows[0];
  if (!usuario) return false;

  const passwordHash = await bcrypt.hash(passwordNueva, 12);
  await pool.query(
    `UPDATE usuarios
     SET password_hash = $1, token_reset_hash = NULL, token_reset_expira = NULL
     WHERE id = $2`,
    [passwordHash, usuario.id]
  );

  // Aviso DESPUÉS del cambio: si no fue la persona (por ejemplo, alguien
  // entró a su correo), se entera de inmediato. Si este correo falla, el
  // cambio igual queda hecho; solo se registra el error.
  try {
    const fecha = new Date().toLocaleString('es-HN', { timeZone: 'America/Tegucigalpa', dateStyle: 'long', timeStyle: 'short' });
    await enviarCorreo({
      para: usuario.email,
      asunto: 'Tu contraseña de TicketIQ fue cambiada',
      mensaje: `Hola ${usuario.nombre}, te confirmamos que la contraseña de tu cuenta de TicketIQ se cambió el ${fecha}. Si fuiste tú, no tienes que hacer nada. Si NO fuiste tú, contacta de inmediato al administrador de TicketIQ de tu empresa para que bloquee la cuenta.`,
    });
  } catch (error) {
    console.error('No se pudo enviar el aviso de contraseña cambiada:', error);
  }
  return true;
}

module.exports = { solicitarRecuperacion, tokenValido, restablecerConToken, MINUTOS_EXPIRACION };
