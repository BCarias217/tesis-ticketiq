// ============================================================================
// routes/actividades.js — Actividades propias del calendario (NO son tickets).
//
// Cada técnico y cada administrador puede anotar cosas como "reunión con
// proveedor" o "mantenimiento preventivo" en su calendario. Son privadas:
// en TODAS las consultas de aquí abajo se filtra siempre por
// "usuario_id = req.user.id", así que un técnico jamás puede ver, editar
// ni borrar la actividad de otro técnico (ni siquiera un administrador
// puede ver las de los demás — cada quien la suya, tal como se pidió).
// ============================================================================

const express = require('express');
const { body, query, validationResult } = require('express-validator');
const pool = require('../db');
const { authenticateToken, requireRole } = require('../middleware/auth');

const router = express.Router();

// Todas las rutas de aquí abajo requieren estar logueado Y ser técnico o
// administrador — un "usuario" normal no tiene calendario.
router.use(authenticateToken);
router.use(requireRole('tecnico', 'administrador'));

// Lista las actividades del usuario logueado. Acepta opcionalmente
// ?desde=YYYY-MM-DD&hasta=YYYY-MM-DD para traer solo un rango (por
// ejemplo, el mes que se está mostrando en el calendario), pero si no se
// mandan esos parámetros, trae todas.
router.get(
  '/',
  [
    query('desde').optional().isISO8601(),
    query('hasta').optional().isISO8601(),
  ],
  async (req, res) => {
    const errors = validationResult(req);
    if (!errors.isEmpty()) {
      return res.status(400).json({ error: errors.array()[0].msg });
    }

    const condiciones = ['usuario_id = $1'];
    const valores = [req.user.id];

    if (req.query.desde) {
      valores.push(req.query.desde);
      condiciones.push(`fecha_inicio >= $${valores.length}`);
    }
    if (req.query.hasta) {
      valores.push(req.query.hasta);
      condiciones.push(`fecha_inicio <= $${valores.length}`);
    }

    try {
      const result = await pool.query(
        `SELECT * FROM actividades WHERE ${condiciones.join(' AND ')} ORDER BY fecha_inicio ASC`,
        valores
      );
      res.json(result.rows);
    } catch (error) {
      console.error(error);
      res.status(500).json({ error: 'No se pudieron obtener las actividades' });
    }
  }
);

router.post(
  '/',
  [
    body('titulo').trim().isLength({ min: 2, max: 200 }).withMessage('El título es requerido'),
    body('descripcion').optional({ nullable: true }).trim().isLength({ max: 2000 }),
    body('fecha_inicio').isISO8601().withMessage('La fecha de inicio no es válida'),
    body('fecha_fin').optional({ nullable: true }).isISO8601(),
  ],
  async (req, res) => {
    const errors = validationResult(req);
    if (!errors.isEmpty()) {
      return res.status(400).json({ error: errors.array()[0].msg });
    }
    const { titulo, descripcion, fecha_inicio, fecha_fin } = req.body;
    try {
      const result = await pool.query(
        `INSERT INTO actividades (empresa_id, usuario_id, titulo, descripcion, fecha_inicio, fecha_fin)
         VALUES ($1, $2, $3, $4, $5, $6)
         RETURNING *`,
        [req.user.empresa_id, req.user.id, titulo, descripcion || null, fecha_inicio, fecha_fin || null]
      );
      res.status(201).json(result.rows[0]);
    } catch (error) {
      console.error(error);
      res.status(500).json({ error: 'No se pudo crear la actividad' });
    }
  }
);

router.patch(
  '/:id',
  [
    body('titulo').optional().trim().isLength({ min: 2, max: 200 }),
    body('descripcion').optional({ nullable: true }).trim().isLength({ max: 2000 }),
    body('fecha_inicio').optional().isISO8601(),
    body('fecha_fin').optional({ nullable: true }).isISO8601(),
  ],
  async (req, res) => {
    const errors = validationResult(req);
    if (!errors.isEmpty()) {
      return res.status(400).json({ error: errors.array()[0].msg });
    }

    const cambios = [];
    const valores = [];
    for (const [campo, valor] of [
      ['titulo', req.body.titulo],
      ['descripcion', req.body.descripcion],
      ['fecha_inicio', req.body.fecha_inicio],
      ['fecha_fin', req.body.fecha_fin],
    ]) {
      if (valor !== undefined) {
        valores.push(valor);
        cambios.push(`${campo} = $${valores.length}`);
      }
    }
    if (cambios.length === 0) {
      return res.status(400).json({ error: 'No hay cambios para aplicar' });
    }

    // El "AND usuario_id = ..." es lo que impide que alguien edite, a
    // punta de adivinar un id, la actividad de otra persona.
    valores.push(req.params.id, req.user.id);
    try {
      const result = await pool.query(
        `UPDATE actividades SET ${cambios.join(', ')}
         WHERE id = $${valores.length - 1} AND usuario_id = $${valores.length}
         RETURNING *`,
        valores
      );
      if (result.rows.length === 0) {
        return res.status(404).json({ error: 'Actividad no encontrada' });
      }
      res.json(result.rows[0]);
    } catch (error) {
      console.error(error);
      res.status(500).json({ error: 'No se pudo actualizar la actividad' });
    }
  }
);

router.delete('/:id', async (req, res) => {
  try {
    const result = await pool.query(
      `DELETE FROM actividades WHERE id = $1 AND usuario_id = $2 RETURNING id`,
      [req.params.id, req.user.id]
    );
    if (result.rows.length === 0) {
      return res.status(404).json({ error: 'Actividad no encontrada' });
    }
    res.status(204).send();
  } catch (error) {
    console.error(error);
    res.status(500).json({ error: 'No se pudo eliminar la actividad' });
  }
});

module.exports = router;