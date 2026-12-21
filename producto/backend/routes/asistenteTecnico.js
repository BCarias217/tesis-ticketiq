// ============================================================================
// routes/asistenteTecnico.js — El "Asistente" del técnico
//
// Una sola ruta: el técnico manda un mensaje (más el historial de la
// conversación que ya tenía, para que el chat recuerde lo que se habló
// antes) y recibe la respuesta de la IA. Los datos reales (tickets,
// plazos de SLA) los calcula services/asistenteTecnicoIA.js con código
// normal, SIEMPRE filtrados por el id del técnico autenticado — eso no
// depende en ningún momento de lo que decida la IA, así que un técnico
// nunca puede terminar viendo (ni preguntando por) los tickets de otro.
// ============================================================================

const express = require('express');
const { body, validationResult } = require('express-validator');
const pool = require('../db');
const { authenticateToken, requireRole } = require('../middleware/auth');
const { responderAsistenteTecnico } = require('../services/asistenteTecnicoIA');
const { esErrorTemporal, esErrorDeCuota } = require('../services/geminiUtils');

const router = express.Router();

router.use(authenticateToken, requireRole('tecnico', 'administrador'));

async function obtenerEmpresaNombre(empresaId) {
  const resultado = await pool.query('SELECT nombre FROM empresas WHERE id = $1', [empresaId]);
  return resultado.rows[0]?.nombre || 'la empresa';
}

router.post(
  '/preguntar',
  [
    body('mensaje').trim().isLength({ min: 1, max: 1000 }).withMessage('Escribe un mensaje'),
    // El historial es opcional (la primera pregunta de una conversación
    // nueva no tiene nada que recordar todavía) y, si viene, cada
    // elemento debe traer "rol" y "texto" — se valida la forma, no el
    // contenido exacto: el contenido lo procesa asistenteTecnicoIA.js.
    body('historial').optional().isArray({ max: 40 }).withMessage('Historial inválido'),
  ],
  async (req, res) => {
    const errors = validationResult(req);
    if (!errors.isEmpty()) {
      return res.status(400).json({ error: errors.array()[0].msg });
    }

    // Se filtra/limpia el historial aquí (en vez de confiar ciegamente en
    // lo que mandó el frontend) por si llega algo con una forma rara —
    // asistenteTecnicoIA.js ya vuelve a filtrar internamente, pero doble
    // seguro no está de más al tratarse de algo que viaja directo a la IA.
    const historial = Array.isArray(req.body.historial)
      ? req.body.historial
          .filter((m) => m && typeof m.texto === 'string')
          .map((m) => ({ rol: m.rol === 'asistente' ? 'asistente' : 'usuario', texto: m.texto.slice(0, 2000) }))
      : [];

    try {
      const empresaNombre = await obtenerEmpresaNombre(req.user.empresa_id);
      const respuesta = await responderAsistenteTecnico({
        empresaId: req.user.empresa_id,
        empresaNombre,
        tecnicoId: req.user.id,
        tecnicoNombre: req.user.nombre?.split(' ')[0] || 'Técnico',
        historial,
        mensaje: req.body.mensaje,
      });
      res.json(respuesta);
    } catch (error) {
      console.error('Error generando respuesta del asistente técnico:', error);
      // Mismo manejo de errores "temporales" de Google que ya usa
      // routes/dashboard.js — ver los comentarios ahí para el porqué de
      // cada caso (cuota agotada vs. modelo saturado).
      let mensaje = 'No se pudo generar la respuesta, intenta de nuevo';
      let status = 500;
      if (esErrorDeCuota(error)) {
        mensaje = 'Se alcanzó el límite de solicitudes gratuitas de la IA de Google por ahora. Espera un minuto e intenta de nuevo.';
        status = 429;
      } else if (esErrorTemporal(error)) {
        mensaje = 'El servicio de IA de Google está saturado en este momento. Espera unos segundos e intenta de nuevo.';
        status = 503;
      }
      res.status(status).json({ error: mensaje });
    }
  }
);

module.exports = router;
