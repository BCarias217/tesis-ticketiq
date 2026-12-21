// ============================================================================
// routes/auth.js — Registro, login y sesión de usuarios
// ============================================================================

const express = require('express');
const crypto = require('crypto');
const bcrypt = require('bcryptjs');
const jwt = require('jsonwebtoken');
const { body, validationResult } = require('express-validator');
const pool = require('../db');
const { authenticateToken } = require('../middleware/auth');
const { enviarVerificacion, verificarToken } = require('../services/verificacionCorreo');
const { solicitarRecuperacion, tokenValido, restablecerConToken } = require('../services/recuperarPassword');
const { limitarIntentos } = require('../middleware/seguridad');

// Protección contra fuerza bruta en el login: máximo 5 intentos por IP y
// correo cada 15 minutos. El 6.º intento responde 429 "Demasiados intentos".
const limiteLogin = limitarIntentos({ max: 5, ventanaMs: 15 * 60 * 1000 });

const router = express.Router();

function signToken(usuario) {
  return jwt.sign(
    {
      id: usuario.id,
      empresa_id: usuario.empresa_id,
      rol: usuario.rol,
      nombre: usuario.nombre,
      email: usuario.email,
    },
    process.env.JWT_SECRET,
    { expiresIn: process.env.JWT_EXPIRES_IN || '8h' }
  );
}

function generarCodigoEmpresa() {
  return crypto.randomBytes(5).toString('hex').toUpperCase();
}

// Registro de una nueva empresa junto con su primer usuario administrador.
router.post(
  '/register',
  [
    body('empresa').trim().isLength({ min: 2, max: 150 }).withMessage('Nombre de empresa inválido'),
    body('nombre').trim().isLength({ min: 2, max: 150 }).withMessage('Nombre inválido'),
    body('email').trim().isEmail().normalizeEmail().withMessage('Correo inválido'),
    body('password').isLength({ min: 8 }).withMessage('La contraseña debe tener al menos 8 caracteres'),
  ],
  async (req, res) => {
    const errors = validationResult(req);
    if (!errors.isEmpty()) {
      return res.status(400).json({ error: errors.array()[0].msg });
    }

    const { empresa, nombre, email, password } = req.body;
    const client = await pool.connect();
    try {
      await client.query('BEGIN');

      const existente = await client.query('SELECT id FROM usuarios WHERE email = $1', [email]);
      if (existente.rows.length > 0) {
        await client.query('ROLLBACK');
        return res.status(409).json({ error: 'Ya existe una cuenta con ese correo' });
      }

      const codigo = generarCodigoEmpresa();
      const empresaResult = await client.query(
        'INSERT INTO empresas (nombre, codigo) VALUES ($1, $2) RETURNING id, nombre, codigo',
        [empresa, codigo]
      );
      const empresaId = empresaResult.rows[0].id;

      const passwordHash = await bcrypt.hash(password, 12);
      const usuarioResult = await client.query(
        `INSERT INTO usuarios (empresa_id, nombre, email, password_hash, rol)
         VALUES ($1, $2, $3, $4, 'administrador')
         RETURNING id, empresa_id, nombre, email, rol`,
        [empresaId, nombre, email, passwordHash]
      );

      await client.query('COMMIT');

      const usuario = usuarioResult.rows[0];

      // Antes se generaba el token y quedaba con sesión iniciada de una
      // vez. Ahora ya no: primero hay que confirmar que el correo es
      // real. Se manda el correo de verificación y se responde SIN token
      // — el frontend debe mostrar un mensaje de "revisa tu correo" en
      // vez de entrar directo a la app.
      try {
        await enviarVerificacion({ usuarioId: usuario.id, nombre: usuario.nombre, email: usuario.email });
      } catch (errorCorreo) {
        // Si el correo falla, no tumbamos el registro (la cuenta ya se
        // creó) — solo lo dejamos anotado en los logs del servidor. La
        // persona igual puede pedir que se lo reenvíen con
        // POST /auth/reenviar-verificacion.
        console.error('No se pudo enviar el correo de verificación:', errorCorreo);
      }

      res.status(201).json({
        requiereVerificacion: true,
        mensaje: 'Cuenta creada. Revisa tu correo y confirma tu cuenta antes de iniciar sesión.',
        usuario: {
          id: usuario.id,
          nombre: usuario.nombre,
          email: usuario.email,
          rol: usuario.rol,
          empresa: { id: empresaId, nombre: empresa, codigo },
        },
      });
    } catch (error) {
      await client.query('ROLLBACK');
      console.error(error);
      res.status(500).json({ error: 'No se pudo completar el registro' });
    } finally {
      client.release();
    }
  }
);

router.post(
  '/login',
  limiteLogin,
  [
    body('email').trim().isEmail().normalizeEmail().withMessage('Correo inválido'),
    body('password').notEmpty().withMessage('Contraseña requerida'),
  ],
  async (req, res) => {
    const errors = validationResult(req);
    if (!errors.isEmpty()) {
      return res.status(400).json({ error: errors.array()[0].msg });
    }

    const { email, password } = req.body;
    try {
      const result = await pool.query(
        `SELECT u.id, u.empresa_id, u.nombre, u.email, u.password_hash, u.rol, u.activo, u.email_verificado,
                e.nombre AS empresa_nombre, e.codigo AS empresa_codigo
         FROM usuarios u
         JOIN empresas e ON e.id = u.empresa_id
         WHERE u.email = $1`,
        [email]
      );

      const credencialesInvalidas = { error: 'Correo o contraseña incorrectos' };

      if (result.rows.length === 0) {
        return res.status(401).json(credencialesInvalidas);
      }

      const usuario = result.rows[0];
      if (!usuario.activo) {
        return res.status(403).json({ error: 'Cuenta desactivada, contacta a tu administrador' });
      }

      const passwordValida = await bcrypt.compare(password, usuario.password_hash);
      if (!passwordValida) {
        return res.status(401).json(credencialesInvalidas);
      }

      // La contraseña ya es correcta (por eso este chequeo va DESPUÉS del
      // bcrypt.compare): así alguien que solo esté "adivinando" correos no
      // puede usar este mensaje para averiguar cuáles existen sin
      // verificar — primero tiene que saber la contraseña real.
      if (!usuario.email_verificado) {
        return res.status(403).json({
          error: 'Debes confirmar tu correo antes de iniciar sesión. Revisa tu bandeja de entrada (y la carpeta de spam).',
          correoSinVerificar: true,
        });
      }

      const token = signToken(usuario);
      const empresa = { id: usuario.empresa_id, nombre: usuario.empresa_nombre };
      if (usuario.rol === 'administrador') {
        empresa.codigo = usuario.empresa_codigo;
      }

      res.json({
        token,
        usuario: {
          id: usuario.id,
          nombre: usuario.nombre,
          email: usuario.email,
          rol: usuario.rol,
          empresa,
        },
      });
    } catch (error) {
      console.error(error);
      res.status(500).json({ error: 'No se pudo iniciar sesión' });
    }
  }
);

// Auto-registro de un empleado (rol "usuario") usando el código de invitación de su empresa.
router.post(
  '/registro-empleado',
  [
    body('codigo').trim().isLength({ min: 4, max: 12 }).withMessage('Código de empresa inválido'),
    body('nombre').trim().isLength({ min: 2, max: 150 }).withMessage('Nombre inválido'),
    body('email').trim().isEmail().normalizeEmail().withMessage('Correo inválido'),
    body('password').isLength({ min: 8 }).withMessage('La contraseña debe tener al menos 8 caracteres'),
  ],
  async (req, res) => {
    const errors = validationResult(req);
    if (!errors.isEmpty()) {
      return res.status(400).json({ error: errors.array()[0].msg });
    }

    const { codigo, nombre, email, password } = req.body;
    try {
      const empresaResult = await pool.query(
        'SELECT id, nombre FROM empresas WHERE codigo = $1',
        [codigo.trim().toUpperCase()]
      );
      if (empresaResult.rows.length === 0) {
        return res.status(404).json({ error: 'No existe ninguna empresa con ese código' });
      }
      const empresa = empresaResult.rows[0];

      const existente = await pool.query('SELECT id FROM usuarios WHERE email = $1', [email]);
      if (existente.rows.length > 0) {
        return res.status(409).json({ error: 'Ya existe una cuenta con ese correo' });
      }

      const passwordHash = await bcrypt.hash(password, 12);
      const usuarioResult = await pool.query(
        `INSERT INTO usuarios (empresa_id, nombre, email, password_hash, rol)
         VALUES ($1, $2, $3, $4, 'usuario')
         RETURNING id, empresa_id, nombre, email, rol`,
        [empresa.id, nombre, email, passwordHash]
      );

      const usuario = usuarioResult.rows[0];

      try {
        await enviarVerificacion({ usuarioId: usuario.id, nombre: usuario.nombre, email: usuario.email });
      } catch (errorCorreo) {
        console.error('No se pudo enviar el correo de verificación:', errorCorreo);
      }

      res.status(201).json({
        requiereVerificacion: true,
        mensaje: 'Cuenta creada. Revisa tu correo y confirma tu cuenta antes de iniciar sesión.',
        usuario: {
          id: usuario.id,
          nombre: usuario.nombre,
          email: usuario.email,
          rol: usuario.rol,
          empresa: { id: empresa.id, nombre: empresa.nombre },
        },
      });
    } catch (error) {
      console.error(error);
      res.status(500).json({ error: 'No se pudo completar el registro' });
    }
  }
);

// Página que abre el enlace del correo de verificación. Es una ruta
// PÚBLICA (no pasa por authenticateToken): quien la abre es un navegador,
// no la app de Flutter con su token de sesión, así que no tiene sentido
// exigir uno aquí. Por la misma razón, responde una página HTML sencilla
// en vez de JSON — es lo que se ve al hacer clic en el botón del correo.
router.get('/verificar-correo', async (req, res) => {
  const { token } = req.query;

  const paginaHtml = (titulo, mensaje, colorTitulo = '#16A34A') => `
    <!DOCTYPE html>
    <html lang="es">
      <head><meta charset="utf-8"><title>TicketIQ — Verificación de correo</title></head>
      <body style="font-family: Arial, Helvetica, sans-serif; background:#f3f4f6; margin:0; padding:40px 16px; display:flex; justify-content:center;">
        <div style="max-width:420px; background:#ffffff; border:1px solid #e5e7eb; border-radius:12px; padding:32px; text-align:center;">
          <h2 style="color:${colorTitulo}; margin:0 0 12px 0;">${titulo}</h2>
          <p style="color:#1f2937; font-size:14px; line-height:1.5; margin:0;">${mensaje}</p>
        </div>
      </body>
    </html>`;

  if (!token || typeof token !== 'string') {
    return res.status(400).send(paginaHtml('Enlace inválido', 'Falta el código de verificación en el enlace.', '#DC2626'));
  }

  try {
    const resultado = await verificarToken(token);

    if (!resultado.ok && resultado.motivo === 'expirado') {
      return res
        .status(400)
        .send(
          paginaHtml(
            'El enlace venció',
            'Este enlace de verificación ya caducó. Vuelve a la aplicación e inicia sesión para pedir que te envíen uno nuevo.',
            '#DC2626'
          )
        );
    }

    if (!resultado.ok) {
      return res
        .status(400)
        .send(paginaHtml('Enlace inválido', 'Este enlace de verificación no es válido o ya fue usado.', '#DC2626'));
    }

    return res.send(
      paginaHtml(
        '¡Correo confirmado!',
        resultado.yaEstaba
          ? 'Esta cuenta ya estaba verificada. Ya puedes iniciar sesión en TicketIQ.'
          : 'Tu cuenta quedó activada. Ya puedes volver a la aplicación e iniciar sesión.'
      )
    );
  } catch (error) {
    console.error(error);
    return res
      .status(500)
      .send(paginaHtml('Algo salió mal', 'No se pudo verificar el correo en este momento. Intenta de nuevo más tarde.', '#DC2626'));
  }
});

// Reenvía el correo de verificación — por ejemplo, si el primero se fue a
// spam o el enlace ya caducó. Responde SIEMPRE el mismo mensaje genérico
// exista o no esa cuenta (y esté o no ya verificada): así esta ruta no se
// puede usar para averiguar qué correos están registrados en el sistema.
router.post(
  '/reenviar-verificacion',
  [body('email').trim().isEmail().normalizeEmail().withMessage('Correo inválido')],
  async (req, res) => {
    const errors = validationResult(req);
    if (!errors.isEmpty()) {
      return res.status(400).json({ error: errors.array()[0].msg });
    }

    const mensajeGenerico = {
      mensaje: 'Si existe una cuenta pendiente de verificar con ese correo, se le envió un nuevo enlace.',
    };

    try {
      const resultado = await pool.query(
        `SELECT id, nombre, email, email_verificado FROM usuarios WHERE email = $1`,
        [req.body.email]
      );
      const usuario = resultado.rows[0];

      if (usuario && !usuario.email_verificado) {
        await enviarVerificacion({ usuarioId: usuario.id, nombre: usuario.nombre, email: usuario.email });
      }

      res.json(mensajeGenerico);
    } catch (error) {
      console.error(error);
      // Incluso si algo internamente falla, no conviene revelarlo con un
      // mensaje distinto — se responde igual el genérico.
      res.json(mensajeGenerico);
    }
  }
);

// ---------------------------------------------------------------------------
// "¿Olvidaste tu contraseña?" (services/recuperarPassword.js)
// ---------------------------------------------------------------------------

// 1) La app manda el correo. Siempre se responde el MISMO mensaje, exista o
//    no la cuenta, para que nadie pueda usar esta ruta para averiguar qué
//    correos están registrados (igual que /reenviar-verificacion).
router.post(
  '/olvide-password',
  [body('email').trim().isEmail().normalizeEmail().withMessage('Correo inválido')],
  async (req, res) => {
    const errors = validationResult(req);
    if (!errors.isEmpty()) {
      return res.status(400).json({ error: errors.array()[0].msg });
    }
    const mensajeGenerico = {
      mensaje: 'Si el correo está registrado, te enviamos un enlace para cambiar tu contraseña. Revisa tu bandeja de entrada.',
    };
    try {
      await solicitarRecuperacion(req.body.email);
    } catch (error) {
      console.error('No se pudo enviar el correo de recuperación:', error);
    }
    res.json(mensajeGenerico);
  }
);

// Página HTML sencilla (la abre el navegador desde el correo, no la app).
function paginaReset(contenido) {
  return `<!DOCTYPE html>
<html lang="es"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>TicketIQ — Cambiar contraseña</title></head>
<body style="font-family: Arial, Helvetica, sans-serif; background:#f3f4f6; margin:0; padding:40px 16px; display:flex; justify-content:center;">
<div style="width:100%; max-width:400px; background:#ffffff; border:1px solid #e5e7eb; border-radius:12px; padding:32px;">
${contenido}
</div></body></html>`;
}

function mensajeReset(titulo, texto, color = '#16A34A') {
  return paginaReset(`<h2 style="color:${color}; margin:0 0 12px 0; text-align:center;">${titulo}</h2>
<p style="color:#1f2937; font-size:14px; line-height:1.5; margin:0; text-align:center;">${texto}</p>`);
}

function formularioReset(token, error = '') {
  const estiloCampo = 'width:100%; box-sizing:border-box; padding:12px; margin:6px 0 14px 0; border:1px solid #d1d5db; border-radius:8px; font-size:15px;';
  return paginaReset(`<h2 style="color:#2C3539; margin:0 0 8px 0; text-align:center;">Nueva contraseña</h2>
<p style="color:#4b5563; font-size:13px; text-align:center; margin:0 0 18px 0;">Mínimo 8 caracteres.</p>
${error ? `<p style="color:#DC2626; font-size:13px; text-align:center;">${error}</p>` : ''}
<form method="POST" action="/auth/restablecer-password">
  <input type="hidden" name="token" value="${token}">
  <label style="font-size:13px; color:#374151;">Contraseña nueva
    <input type="password" name="password" minlength="8" required style="${estiloCampo}"></label>
  <label style="font-size:13px; color:#374151;">Confirmar contraseña
    <input type="password" name="confirmar" minlength="8" required style="${estiloCampo}"></label>
  <button type="submit" style="width:100%; padding:12px; border:0; border-radius:8px; background:#FE962C; color:#2C3539; font-weight:bold; font-size:15px; cursor:pointer;">Guardar contraseña</button>
</form>`);
}

// 2) El enlace del correo: muestra el formulario si el token sirve.
router.get('/restablecer-password', async (req, res) => {
  const { token } = req.query;
  // El token son 64 caracteres hexadecimales; cualquier otra cosa se rechaza
  // (así tampoco se puede inyectar HTML en la página por esta vía).
  if (typeof token !== 'string' || !/^[a-f0-9]{64}$/.test(token)) {
    return res.status(400).send(mensajeReset('Enlace inválido', 'El enlace no es válido.', '#DC2626'));
  }
  try {
    if (!(await tokenValido(token))) {
      return res
        .status(400)
        .send(mensajeReset('El enlace venció', 'Este enlace ya caducó o ya fue usado. Vuelve a la app y toca "¿Olvidaste tu contraseña?" para pedir uno nuevo.', '#DC2626'));
    }
    res.send(formularioReset(token));
  } catch (error) {
    console.error(error);
    res.status(500).send(mensajeReset('Algo salió mal', 'Intenta de nuevo más tarde.', '#DC2626'));
  }
});

// 3) El formulario envía la contraseña nueva (formato de formulario HTML,
//    por eso esta ruta usa express.urlencoded).
router.post('/restablecer-password', express.urlencoded({ extended: false }), async (req, res) => {
  const { token, password, confirmar } = req.body;
  if (typeof token !== 'string' || !/^[a-f0-9]{64}$/.test(token)) {
    return res.status(400).send(mensajeReset('Enlace inválido', 'El enlace no es válido.', '#DC2626'));
  }
  if (typeof password !== 'string' || password.length < 8) {
    return res.status(400).send(formularioReset(token, 'La contraseña debe tener al menos 8 caracteres.'));
  }
  if (password !== confirmar) {
    return res.status(400).send(formularioReset(token, 'Las dos contraseñas no coinciden.'));
  }
  try {
    const ok = await restablecerConToken(token, password);
    if (!ok) {
      return res
        .status(400)
        .send(mensajeReset('El enlace venció', 'Este enlace ya caducó o ya fue usado. Pide uno nuevo desde la app.', '#DC2626'));
    }
    res.send(mensajeReset('¡Contraseña actualizada!', 'Ya puedes volver a TicketIQ e iniciar sesión con tu contraseña nueva.'));
  } catch (error) {
    console.error(error);
    res.status(500).send(mensajeReset('Algo salió mal', 'No se pudo cambiar la contraseña. Intenta de nuevo más tarde.', '#DC2626'));
  }
});

// Devuelve los datos del usuario dueño del token, para restaurar la sesión al recargar la app.
router.get('/me', authenticateToken, async (req, res) => {
  try {
    const result = await pool.query(
      `SELECT u.id, u.nombre, u.email, u.rol, u.activo, e.id AS empresa_id, e.nombre AS empresa_nombre, e.codigo AS empresa_codigo
       FROM usuarios u
       JOIN empresas e ON e.id = u.empresa_id
       WHERE u.id = $1`,
      [req.user.id]
    );
    if (result.rows.length === 0) {
      return res.status(404).json({ error: 'Usuario no encontrado' });
    }
    const usuario = result.rows[0];
    if (!usuario.activo) {
      return res.status(403).json({ error: 'Cuenta desactivada' });
    }

    const empresa = { id: usuario.empresa_id, nombre: usuario.empresa_nombre };
    if (usuario.rol === 'administrador') {
      empresa.codigo = usuario.empresa_codigo;
    }

    res.json({
      usuario: {
        id: usuario.id,
        nombre: usuario.nombre,
        email: usuario.email,
        rol: usuario.rol,
        empresa,
      },
    });
  } catch (error) {
    console.error(error);
    res.status(500).json({ error: 'No se pudo obtener la sesión' });
  }
});

module.exports = router;