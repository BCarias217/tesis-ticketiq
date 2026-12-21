// ============================================================================
// middleware/seguridad.js — Dos protecciones para TODA la API
//
// 1) headersSeguridad: agrega a cada respuesta los encabezados (headers)
//    que le dicen al navegador cómo protegerse:
//      * Strict-Transport-Security (HSTS): "usa siempre HTTPS con este
//        sitio" (evita que alguien fuerce una conexión sin cifrar).
//      * Content-Security-Policy (CSP): de dónde se permite cargar
//        scripts, estilos e imágenes (frena inyecciones tipo XSS).
//      * X-Content-Type-Options: nosniff → el navegador no "adivina" el
//        tipo de archivo (evita que un archivo subido se ejecute como script).
//      * X-Frame-Options: DENY → nadie puede meter TicketIQ dentro de un
//        <iframe> en otra página (evita el "clickjacking").
//    Además, Referrer-Policy y se quita "X-Powered-By: Express" (no hay
//    por qué anunciarle a un atacante qué tecnología usamos).
//
// 2) limitarIntentos: frena los ataques de FUERZA BRUTA (probar miles de
//    contraseñas). Cuenta los intentos por IP + correo en una ventana de
//    tiempo; al pasar el máximo responde 429 "Demasiados intentos" hasta
//    que pase la ventana. Se guarda en memoria: suficiente para un solo
//    servidor (con varios servidores se usaría Redis).
// ============================================================================

function headersSeguridad(req, res, next) {
  res.setHeader('Strict-Transport-Security', 'max-age=31536000; includeSubDomains');
  res.setHeader(
    'Content-Security-Policy',
    [
      "default-src 'self'",
      // 'unsafe-inline' solo porque la página de Swagger (/api-docs) y las
      // páginas de verificación/recuperación usan estilos y scripts en línea.
      "script-src 'self' 'unsafe-inline'",
      "style-src 'self' 'unsafe-inline'",
      "img-src 'self' data: https:",
      "connect-src 'self' https: wss:",
      "frame-ancestors 'none'",
      "form-action 'self'",
    ].join('; ')
  );
  res.setHeader('X-Content-Type-Options', 'nosniff');
  res.setHeader('X-Frame-Options', 'DENY');
  res.setHeader('Referrer-Policy', 'strict-origin-when-cross-origin');
  res.removeHeader('X-Powered-By');
  next();
}

/**
 * Crea un middleware que limita los intentos.
 * @param {object} opciones
 * @param {number} opciones.max        intentos permitidos en la ventana
 * @param {number} opciones.ventanaMs  duración de la ventana en milisegundos
 * @param {(req) => string} [opciones.clave] qué identifica al "intentador"
 */
function limitarIntentos({ max = 5, ventanaMs = 15 * 60 * 1000, clave } = {}) {
  const intentos = new Map(); // clave -> { cuenta, desde }
  const obtenerClave =
    clave || ((req) => `${req.ip}|${String((req.body && req.body.email) || '').toLowerCase()}`);

  const middleware = (req, res, next) => {
    const k = obtenerClave(req);
    const ahora = Date.now();
    let registro = intentos.get(k);
    if (!registro || ahora - registro.desde > ventanaMs) {
      registro = { cuenta: 0, desde: ahora };
    }
    registro.cuenta += 1;
    intentos.set(k, registro);

    if (registro.cuenta > max) {
      const segundos = Math.ceil((registro.desde + ventanaMs - ahora) / 1000);
      res.setHeader('Retry-After', String(segundos));
      return res.status(429).json({
        error: `Demasiados intentos. Espera ${Math.ceil(segundos / 60)} minuto(s) y vuelve a intentarlo.`,
      });
    }
    next();
  };
  // Para las pruebas automáticas: permite reiniciar el contador.
  middleware.reiniciar = () => intentos.clear();
  return middleware;
}

module.exports = { headersSeguridad, limitarIntentos };
