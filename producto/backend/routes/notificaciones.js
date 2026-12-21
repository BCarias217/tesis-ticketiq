// ============================================================================
// routes/notificaciones.js — Consultar notificaciones y registrar dispositivos
// La creación de notificaciones NO pasa por aquí (eso lo hace
// services/notificaciones.js, llamado desde otras rutas cuando ocurre algo
// digno de avisar). Este archivo solo expone lo que el usuario necesita:
// ver sus notificaciones, marcarlas como leídas, y registrar su dispositivo
// para recibir notificaciones push.
// ============================================================================

const express = require('express');
const { body, validationResult } = require('express-validator');
const pool = require('../db');
const { authenticateToken } = require('../middleware/auth');
const { registrarTokenFCM, eliminarTokenFCM } = require('../services/notificaciones');

const router = express.Router();

router.use(authenticateToken);

// Lista las notificaciones del usuario autenticado, más recientes primero.
//
// Además de las columnas propias de "notificaciones" (n.*, que ya incluye
// comentario/comentario_autor desde la migración migrarComentarioNotifi-
// caciones.js), se trae con un LEFT JOIN el estado del ticket y el nombre
// del técnico asignado — exactamente los mismos datos que ya arma
// services/notificaciones.js para el correo (ver bloqueTicket en
// services/correo.js). Así el frontend no tiene que pedir el ticket
// completo aparte solo para mostrar ese resumen en la lista.
//
// Es LEFT JOIN (no INNER JOIN) porque no todas las notificaciones están
// ligadas a un ticket: cuando ticket_id es null, t y tec también salen en
// null, y esas columnas simplemente no aparecen en esa fila.
router.get('/', async (req, res) => {
  try {
    const result = await pool.query(
      `SELECT n.*, t.estado AS ticket_estado, tec.nombre AS ticket_tecnico
       FROM notificaciones n
       LEFT JOIN tickets t ON t.id = n.ticket_id
       LEFT JOIN usuarios tec ON tec.id = t.tecnico_asignado
       WHERE n.usuario_id = $1
       ORDER BY n.creado_en DESC
       LIMIT 50`,
      [req.user.id]
    );
    res.json(result.rows);
  } catch (error) {
    console.error(error);
    res.status(500).json({ error: 'No se pudieron obtener las notificaciones' });
  }
});

// Cuántas notificaciones sin leer tiene el usuario — útil para el
// numerito rojo del ícono de campana, sin tener que traer la lista completa.
router.get('/no-leidas/contador', async (req, res) => {
  try {
    const result = await pool.query(
      `SELECT COUNT(*)::int AS total FROM notificaciones WHERE usuario_id = $1 AND leida = false`,
      [req.user.id]
    );
    res.json({ total: result.rows[0].total });
  } catch (error) {
    console.error(error);
    res.status(500).json({ error: 'No se pudo obtener el contador' });
  }
});

// Marca una notificación puntual como leída.
router.patch('/:id/leida', async (req, res) => {
  try {
    const result = await pool.query(
      `UPDATE notificaciones SET leida = true WHERE id = $1 AND usuario_id = $2 RETURNING *`,
      [req.params.id, req.user.id]
    );
    if (result.rows.length === 0) {
      return res.status(404).json({ error: 'Notificación no encontrada' });
    }
    res.json(result.rows[0]);
  } catch (error) {
    console.error(error);
    res.status(500).json({ error: 'No se pudo actualizar la notificación' });
  }
});

// Marca TODAS las notificaciones del usuario como leídas de una vez
// (el típico botón "marcar todo como leído").
router.patch('/leidas/todas', async (req, res) => {
  try {
    await pool.query(`UPDATE notificaciones SET leida = true WHERE usuario_id = $1 AND leida = false`, [req.user.id]);
    res.json({ ok: true });
  } catch (error) {
    console.error(error);
    res.status(500).json({ error: 'No se pudieron actualizar las notificaciones' });
  }
});

// El frontend llama esto una vez que Firebase le da el token del
// dispositivo (celular o navegador), para que el backend sepa a dónde
// mandarle los push a este usuario.
router.post(
  '/fcm-token',
  [
    body('token').trim().notEmpty().withMessage('El token es requerido'),
    body('plataforma').optional().isIn(['android', 'ios', 'web']),
  ],
  async (req, res) => {
    const errors = validationResult(req);
    if (!errors.isEmpty()) {
      return res.status(400).json({ error: errors.array()[0].msg });
    }
    try {
      await registrarTokenFCM(req.user.id, req.body.token, req.body.plataforma);
      res.json({ ok: true });
    } catch (error) {
      console.error(error);
      res.status(500).json({ error: 'No se pudo registrar el dispositivo' });
    }
  }
);

// El frontend llama esto al cerrar sesión, para dejar de recibir push
// en ese dispositivo (por ejemplo, si es un dispositivo compartido).
router.delete('/fcm-token', [body('token').trim().notEmpty()], async (req, res) => {
  const errors = validationResult(req);
  if (!errors.isEmpty()) {
    return res.status(400).json({ error: errors.array()[0].msg });
  }
  try {
    await eliminarTokenFCM(req.body.token);
    res.json({ ok: true });
  } catch (error) {
    console.error(error);
    res.status(500).json({ error: 'No se pudo eliminar el dispositivo' });
  }
});

module.exports = router;
