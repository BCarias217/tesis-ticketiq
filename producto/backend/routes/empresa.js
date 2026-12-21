// ============================================================================
// routes/empresa.js — Configuración de la empresa (solo administradores)
// El archivo más corto: guarda las reglas propias de cada empresa para
// que el asistente de IA clasifique los tickets a su manera.
// ============================================================================

const express = require('express');
const { body, validationResult } = require('express-validator');
const pool = require('../db');
const { authenticateToken, requireRole } = require('../middleware/auth');

const router = express.Router();

router.use(authenticateToken, requireRole('administrador'));

// Obtiene las reglas de clasificación que el bot de IA debe seguir para esta empresa.
router.get('/criterios', async (req, res) => {
  try {
    const result = await pool.query('SELECT criterios_clasificacion FROM empresas WHERE id = $1', [req.user.empresa_id]);
    // El "?." (optional chaining) evita un error si por alguna razón no
    // se encontró la empresa; en ese caso simplemente devuelve texto vacío.
    res.json({ criterios: result.rows[0]?.criterios_clasificacion || '' });
  } catch (error) {
    console.error(error);
    res.status(500).json({ error: 'No se pudieron obtener los criterios' });
  }
});

router.patch(
  '/criterios',
  [body('criterios').optional({ nullable: true }).isString().isLength({ max: 4000 }).withMessage('Máximo 4000 caracteres')],
  async (req, res) => {
    const errors = validationResult(req);
    if (!errors.isEmpty()) {
      return res.status(400).json({ error: errors.array()[0].msg });
    }
    try {
      await pool.query('UPDATE empresas SET criterios_clasificacion = $1 WHERE id = $2', [
        req.body.criterios?.trim() || null,
        req.user.empresa_id,
      ]);
      res.json({ ok: true });
    } catch (error) {
      console.error(error);
      res.status(500).json({ error: 'No se pudieron guardar los criterios' });
    }
  }
);

module.exports = router;