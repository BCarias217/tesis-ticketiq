// ============================================================================
// routes/reportes.js — Descarga de reportes del Dashboard en PDF o Excel.
//
//   GET /reportes/tipos
//       Lista de reportes disponibles (para llenar el selector de la app).
//
//   GET /reportes/:tipo?formato=pdf|xlsx&desde=AAAA-MM-DD&hasta=AAAA-MM-DD&token=...
//       Genera y DESCARGA el archivo.
//
// ¿Por qué el token va en la URL (?token=)? Porque la app abre esta
// dirección en una pestaña nueva del navegador para que se descargue el
// archivo, y en ese caso no se puede mandar el encabezado Authorization.
// middleware/auth.js ya acepta el token por ahí (igual que para ver fotos).
//
// Permisos: administrador -> toda la empresa; técnico -> solo lo suyo.
// Un usuario normal no tiene acceso a reportes.
// ============================================================================

const express = require('express');
const { query, param, validationResult } = require('express-validator');
const pool = require('../db');
const { authenticateToken, requireRole } = require('../middleware/auth');
const { TIPOS_REPORTE, construirReporte } = require('../services/reportes');
const { generarExcel, generarPdf } = require('../services/reportesGeneradores');

const router = express.Router();

router.use(authenticateToken, requireRole('administrador', 'tecnico'));

router.get('/tipos', (req, res) => {
  res.json(Object.entries(TIPOS_REPORTE).map(([clave, nombre]) => ({ clave, nombre })));
});

router.get(
  '/:tipo',
  [
    param('tipo').isIn(Object.keys(TIPOS_REPORTE)).withMessage('Tipo de reporte no válido'),
    query('formato').isIn(['pdf', 'xlsx']).withMessage('El formato debe ser pdf o xlsx'),
    query('desde').optional({ values: 'falsy' }).isISO8601().withMessage('Fecha "desde" no válida'),
    query('hasta').optional({ values: 'falsy' }).isISO8601().withMessage('Fecha "hasta" no válida'),
  ],
  async (req, res) => {
    const errors = validationResult(req);
    if (!errors.isEmpty()) {
      return res.status(400).json({ error: errors.array()[0].msg });
    }
    const { tipo } = req.params;
    const { formato } = req.query;
    // Solo la parte de la fecha (AAAA-MM-DD), por si llega con hora.
    const desde = req.query.desde ? String(req.query.desde).slice(0, 10) : null;
    const hasta = req.query.hasta ? String(req.query.hasta).slice(0, 10) : null;

    try {
      const empresa = await pool.query('SELECT nombre FROM empresas WHERE id = $1', [req.user.empresa_id]);
      const reporte = await construirReporte(tipo, req.user, { desde, hasta }, empresa.rows[0]?.nombre);

      const archivo = formato === 'pdf' ? await generarPdf(reporte) : await generarExcel(reporte);
      const hoy = new Date().toISOString().slice(0, 10);
      const nombre = `TicketIQ_${tipo}_${hoy}.${formato}`;

      // Content-Type le dice al navegador QUÉ es el archivo, y
      // Content-Disposition: attachment le dice que lo DESCARGUE en vez
      // de intentar mostrarlo.
      res.setHeader(
        'Content-Type',
        formato === 'pdf'
          ? 'application/pdf'
          : 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
      );
      res.setHeader('Content-Disposition', `attachment; filename="${nombre}"`);
      res.send(archivo);
    } catch (error) {
      console.error('Error generando reporte:', error);
      res.status(500).json({ error: 'No se pudo generar el reporte' });
    }
  }
);

module.exports = router;
