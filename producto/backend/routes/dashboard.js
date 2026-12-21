// ============================================================================
// routes/dashboard.js — "Pídele un dashboard a la IA"
//
// Antes esto era solo para administradores. Ahora un técnico también
// puede usarlo, pero con una diferencia importante: al técnico se le
// "obliga" a ver solo SUS PROPIOS tickets (nunca puede pedir ver los de
// otro técnico ni los de toda la empresa) — esa restricción se aplica en
// dashboardIA.js, pasándole el rol y el id de quien pregunta.
// ============================================================================

const express = require('express');
const { body, validationResult } = require('express-validator');
const pool = require('../db');
const { authenticateToken, requireRole } = require('../middleware/auth');
const { generarDashboardChat } = require('../services/dashboardIA');
const { esErrorTemporal, esErrorDeCuota } = require('../services/geminiUtils');

const router = express.Router();

router.use(authenticateToken, requireRole('tecnico', 'administrador'));

async function obtenerEmpresaNombre(empresaId) {
  const resultado = await pool.query('SELECT nombre FROM empresas WHERE id = $1', [empresaId]);
  return resultado.rows[0]?.nombre || 'la empresa';
}

// El administrador (o técnico) manda una pregunta en texto libre (ej.
// "tickets por técnico este mes") y recibe { texto, grafica } — grafica
// trae { titulo, tipo, datos } listo para que el frontend lo dibuje con
// fl_chart.
router.post(
  '/preguntar',
  [body('pregunta').trim().isLength({ min: 3, max: 500 }).withMessage('Escribe una pregunta un poco más específica')],
  async (req, res) => {
    const errors = validationResult(req);
    if (!errors.isEmpty()) {
      return res.status(400).json({ error: errors.array()[0].msg });
    }
    try {
      const empresaNombre = await obtenerEmpresaNombre(req.user.empresa_id);
      const respuesta = await generarDashboardChat({
        empresaId: req.user.empresa_id,
        empresaNombre,
        pregunta: req.body.pregunta,
        // Quien pregunta y con qué permisos — dashboardIA.js usa esto
        // para, si es técnico, forzar el filtro a sus propios tickets
        // sin importar lo que la IA "decida" agrupar o filtrar.
        rol: req.user.rol,
        usuarioId: req.user.id,
      });
      res.json(respuesta);
    } catch (error) {
      console.error('Error generando dashboard con IA:', error);
      // Ya no se expone error.message al frontend: ese mensaje detallado
      // era solo para encontrar el problema del nombre del modelo de
      // Gemini (ya corregido en dashboardIA.js). De vuelta al mensaje
      // genérico — no conviene mostrarle a la persona detalles internos
      // del servidor.
      //
      // Excepción: si generarDashboardChat ya reintentó varias veces (ver
      // geminiUtils.js) y el error sigue siendo uno de estos dos, vale la
      // pena decírselo a la persona tal cual — la solución no es
      // reportar un bug, es esperar y volver a intentar. Se distinguen
      // porque son causas distintas:
      //   - Cuota (429 QuotaFailure): se agotó el límite de solicitudes
      //     GRATUITAS por minuto de la API key. Pasa seguido si se hacen
      //     varias preguntas seguidas en poco tiempo.
      //   - Saturación (503): el modelo de Google está sobrecargado por
      //     demanda de todos sus usuarios, no por esta cuenta en particular.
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
