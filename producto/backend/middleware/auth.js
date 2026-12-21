// ============================================================================
// middleware/auth.js — La "puerta de seguridad" de tu API
// authenticateToken responde "¿quién eres?" y requireRole responde
// "¿tienes permiso para esto?". Son dos capas separadas.
// ============================================================================

const jwt = require('jsonwebtoken');

function authenticateToken(req, res, next) {
  const authHeader = req.headers['authorization'];
  const tokenDeHeader = authHeader && authHeader.startsWith('Bearer ') ? authHeader.slice(7) : null;
  // Se acepta también por query string (?token=) para enlaces directos de imágenes/descargas,
  // donde no se puede mandar el header Authorization (por ejemplo <img src="...">).
  const token = tokenDeHeader || req.query.token || null;

  if (!token) {
    return res.status(401).json({ error: 'Token de autenticación requerido' });
  }

  jwt.verify(token, process.env.JWT_SECRET, (err, payload) => {
    if (err) {
      return res.status(403).json({ error: 'Token inválido o expirado' });
    }
    req.user = payload;
    next();
  });
}

function requireRole(...roles) {
  return (req, res, next) => {
    if (!req.user || !roles.includes(req.user.rol)) {
      return res.status(403).json({ error: 'No tienes permiso para realizar esta acción' });
    }
    next();
  };
}

module.exports = { authenticateToken, requireRole };