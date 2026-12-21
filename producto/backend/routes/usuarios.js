// ============================================================================
// routes/usuarios.js — Gestión de empleados (técnicos y usuarios normales)
// TODAS las rutas de este archivo son solo para administradores.
// ============================================================================

const express = require('express');
const bcrypt = require('bcryptjs');
const { body, validationResult } = require('express-validator');
const pool = require('../db');
const { authenticateToken, requireRole } = require('../middleware/auth');
const { enviarVerificacion } = require('../services/verificacionCorreo');

const router = express.Router();

// Esta línea protege TODAS las rutas de este archivo de una sola vez:
// primero deben estar autenticados, y además su rol debe ser 'administrador'.
// Es más limpio que repetir requireRole('administrador') en cada ruta.
router.use(authenticateToken, requireRole('administrador'));

// Lista los usuarios (técnicos y usuarios normales) de la empresa del administrador autenticado.
router.get('/', async (req, res) => {
  try {
    const result = await pool.query(
      `SELECT id, nombre, email, rol, activo, creado_en
       FROM usuarios
       WHERE empresa_id = $1
       ORDER BY creado_en DESC`,
      [req.user.empresa_id]
    );
    res.json(result.rows);
  } catch (error) {
    console.error(error);
    res.status(500).json({ error: 'No se pudieron obtener los usuarios' });
  }
});

// Crea un nuevo usuario técnico o usuario normal dentro de la misma empresa del administrador.
router.post(
  '/',
  [
    body('nombre').trim().isLength({ min: 2, max: 150 }).withMessage('Nombre inválido'),
    body('email').trim().isEmail().normalizeEmail().withMessage('Correo inválido'),
    body('password').isLength({ min: 8 }).withMessage('La contraseña debe tener al menos 8 caracteres'),
    body('rol').isIn(['tecnico', 'usuario']).withMessage('Rol inválido'),
  ],
  async (req, res) => {
    const errors = validationResult(req);
    if (!errors.isEmpty()) {
      return res.status(400).json({ error: errors.array()[0].msg });
    }

    const { nombre, email, password, rol } = req.body;
    try {
      const existente = await pool.query('SELECT id FROM usuarios WHERE email = $1', [email]);
      if (existente.rows.length > 0) {
        return res.status(409).json({ error: 'Ya existe una cuenta con ese correo' });
      }

      // Igual que en el registro de auth.js: nunca se guarda la
      // contraseña en texto plano, siempre pasa por bcrypt.hash primero.
      const passwordHash = await bcrypt.hash(password, 12);
      const result = await pool.query(
        `INSERT INTO usuarios (empresa_id, nombre, email, password_hash, rol)
         VALUES ($1, $2, $3, $4, $5)
         RETURNING id, nombre, email, rol, activo, creado_en`,
        [req.user.empresa_id, nombre, email, passwordHash, rol]
      );

      const nuevoUsuario = result.rows[0];

      // Igual que en el auto-registro: no importa quién haya creado la
      // cuenta (aquí es un administrador, no la propia persona), el correo
      // igual debe confirmarse antes de poder iniciar sesión con él.
      try {
        await enviarVerificacion({ usuarioId: nuevoUsuario.id, nombre: nuevoUsuario.nombre, email: nuevoUsuario.email });
      } catch (errorCorreo) {
        console.error('No se pudo enviar el correo de verificación:', errorCorreo);
      }

      res.status(201).json(nuevoUsuario);
    } catch (error) {
      console.error(error);
      res.status(500).json({ error: 'No se pudo crear el usuario' });
    }
  }
);

// Activa/desactiva un usuario de la empresa (no permite auto-desactivarse).
router.patch(
  '/:id/estado',
  [body('activo').isBoolean().withMessage('Valor de activo inválido')],
  async (req, res) => {
    const errors = validationResult(req);
    if (!errors.isEmpty()) {
      return res.status(400).json({ error: errors.array()[0].msg });
    }

    // Un administrador no puede desactivar su propia cuenta por accidente
    // (se quedaría sin poder volver a entrar a administrar la empresa).
    if (req.params.id === req.user.id) {
      return res.status(400).json({ error: 'No puedes desactivar tu propia cuenta' });
    }

    try {
      const result = await pool.query(
        `UPDATE usuarios SET activo = $1
         WHERE id = $2 AND empresa_id = $3
         RETURNING id, nombre, email, rol, activo`,
        [req.body.activo, req.params.id, req.user.empresa_id]
      );
      if (result.rows.length === 0) {
        return res.status(404).json({ error: 'Usuario no encontrado' });
      }
      res.json(result.rows[0]);
    } catch (error) {
      console.error(error);
      res.status(500).json({ error: 'No se pudo actualizar el usuario' });
    }
  }
);

// Restablece la contraseña de un usuario de la empresa (por ejemplo, si la olvidó).
router.patch(
  '/:id/password',
  [body('password').isLength({ min: 8 }).withMessage('La contraseña debe tener al menos 8 caracteres')],
  async (req, res) => {
    const errors = validationResult(req);
    if (!errors.isEmpty()) {
      return res.status(400).json({ error: errors.array()[0].msg });
    }

    try {
      const passwordHash = await bcrypt.hash(req.body.password, 12);
      const result = await pool.query(
        `UPDATE usuarios SET password_hash = $1
         WHERE id = $2 AND empresa_id = $3
         RETURNING id`,
        [passwordHash, req.params.id, req.user.empresa_id]
      );
      if (result.rows.length === 0) {
        return res.status(404).json({ error: 'Usuario no encontrado' });
      }
      res.json({ ok: true });
    } catch (error) {
      console.error(error);
      res.status(500).json({ error: 'No se pudo cambiar la contraseña' });
    }
  }
);

// Corrige nombre, correo o rol de un usuario de la empresa.
//
// No se puede editar a un administrador desde aquí: es el mismo criterio
// que ya usa el frontend para ocultar el interruptor de activo/inactivo
// en esa fila (ver admin_panel_screen.dart, _buildRow) — esta pantalla es
// para gestionar técnicos y usuarios normales, no para tocar cuentas de
// administrador. Se revisa tanto en el frontend (para que ni aparezcan
// los botones) como aquí en el backend (para que nadie pueda saltarse esa
// regla llamando a la API directamente).
router.patch(
  '/:id',
  [
    body('nombre').trim().isLength({ min: 2, max: 150 }).withMessage('Nombre inválido'),
    body('email').trim().isEmail().normalizeEmail().withMessage('Correo inválido'),
    body('rol').isIn(['tecnico', 'usuario']).withMessage('Rol inválido'),
  ],
  async (req, res) => {
    const errors = validationResult(req);
    if (!errors.isEmpty()) {
      return res.status(400).json({ error: errors.array()[0].msg });
    }

    const { nombre, email, rol } = req.body;
    try {
      const objetivo = await pool.query(`SELECT rol FROM usuarios WHERE id = $1 AND empresa_id = $2`, [
        req.params.id,
        req.user.empresa_id,
      ]);
      if (objetivo.rows.length === 0) {
        return res.status(404).json({ error: 'Usuario no encontrado' });
      }
      if (objetivo.rows[0].rol === 'administrador') {
        return res.status(400).json({ error: 'No se puede editar a un administrador desde aquí' });
      }

      // Antes de guardar el correo nuevo, se revisa que no esté en uso
      // por OTRA cuenta ("id != $2" excluye la propia: si no, la persona
      // nunca podría guardar los cambios sin cambiar también su correo).
      const enUso = await pool.query('SELECT id FROM usuarios WHERE email = $1 AND id != $2', [email, req.params.id]);
      if (enUso.rows.length > 0) {
        return res.status(409).json({ error: 'Ya existe una cuenta con ese correo' });
      }

      const result = await pool.query(
        `UPDATE usuarios SET nombre = $1, email = $2, rol = $3
         WHERE id = $4 AND empresa_id = $5
         RETURNING id, nombre, email, rol, activo, creado_en`,
        [nombre, email, rol, req.params.id, req.user.empresa_id]
      );
      res.json(result.rows[0]);
    } catch (error) {
      console.error(error);
      res.status(500).json({ error: 'No se pudo actualizar el usuario' });
    }
  }
);

// Elimina PERMANENTEMENTE a un usuario de la empresa.
//
// A diferencia de PATCH /:id/estado (que solo lo desactiva), esto borra
// la fila de la base de datos y no se puede deshacer. Por eso, antes de
// borrar de verdad, se revisa si esa persona tiene historial ligado a su
// cuenta: tickets que reportó o tiene asignados, comentarios que
// escribió, archivos que subió, o conversaciones de chat en las que
// participó. Si tiene cualquiera de esos, NO se borra — se responde con
// un error explicando que hay que desactivarla en vez de eliminarla. En
// un sistema de soporte ese historial es justo lo que no se debe perder
// (auditoría, reportes, "quién dijo qué en qué ticket"), y por eso ya
// existe PATCH /:id/estado como la forma "segura" de sacar a alguien del
// sistema sin destruir nada.
//
// Solo se puede borrar de verdad a alguien que nunca llegó a usarse de
// verdad (por ejemplo, una cuenta creada por error, sin tickets ni nada).
router.delete('/:id', async (req, res) => {
  // Igual que en PATCH /:id/estado: nadie puede eliminarse a sí mismo por
  // accidente y quedarse sin poder volver a entrar.
  if (req.params.id === req.user.id) {
    return res.status(400).json({ error: 'No puedes eliminar tu propia cuenta' });
  }

  try {
    const objetivo = await pool.query(`SELECT rol FROM usuarios WHERE id = $1 AND empresa_id = $2`, [
      req.params.id,
      req.user.empresa_id,
    ]);
    if (objetivo.rows.length === 0) {
      return res.status(404).json({ error: 'Usuario no encontrado' });
    }
    if (objetivo.rows[0].rol === 'administrador') {
      return res.status(400).json({ error: 'No se puede eliminar a un administrador' });
    }

    // Una sola consulta con varias sub-consultas, en vez de cuatro
    // consultas separadas: cada "(SELECT COUNT(*) ...)" cuenta una tabla
    // distinta, y las cuatro llegan juntas en una sola fila de resultado.
    const actividad = await pool.query(
      `SELECT
         (SELECT COUNT(*) FROM tickets WHERE solicitado_por = $1 OR tecnico_asignado = $1) AS tickets,
         (SELECT COUNT(*) FROM ticket_comentarios WHERE usuario_id = $1) AS comentarios,
         (SELECT COUNT(*) FROM ticket_archivos WHERE usuario_id = $1) AS archivos,
         (SELECT COUNT(*) FROM chat_conversaciones WHERE usuario_id = $1 OR tecnico_id = $1) AS chats`,
      [req.params.id]
    );
    const { tickets, comentarios, archivos, chats } = actividad.rows[0];
    const tieneHistorial = [tickets, comentarios, archivos, chats].some((n) => Number(n) > 0);
    if (tieneHistorial) {
      return res.status(409).json({
        error:
          'No se puede eliminar: esta persona tiene tickets, comentarios, archivos o chats asociados. Desactívala en vez de eliminarla para conservar ese historial.',
      });
    }

    // Estas dos sí se limpian antes de borrar: son solo avisos y tokens
    // de dispositivo, no "historial" que valga la pena conservar. Si no
    // se borran primero, la base de datos podría rechazar el DELETE de
    // más abajo por tener filas que todavía la referencian.
    await pool.query('DELETE FROM notificaciones WHERE usuario_id = $1', [req.params.id]);
    await pool.query('DELETE FROM fcm_tokens WHERE usuario_id = $1', [req.params.id]);

    await pool.query('DELETE FROM usuarios WHERE id = $1 AND empresa_id = $2', [req.params.id, req.user.empresa_id]);
    res.json({ ok: true });
  } catch (error) {
    console.error(error);
    // Por si existiera alguna otra tabla que también apunte a usuarios y
    // que no se cubrió arriba: Postgres avisa un choque de llave foránea
    // con el código '23503'. En vez de mostrar un error 500 genérico, se
    // traduce a un mensaje que la persona sí entiende.
    if (error.code === '23503') {
      return res.status(409).json({
        error: 'No se puede eliminar: esta persona todavía tiene información asociada en el sistema. Desactívala en vez de eliminarla.',
      });
    }
    res.status(500).json({ error: 'No se pudo eliminar el usuario' });
  }
});

module.exports = router;