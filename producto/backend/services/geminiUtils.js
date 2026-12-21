// ============================================================================
// services/geminiUtils.js — Ayuda compartida para llamadas a Gemini
//
// Hay dos tipos de error de Google que valen la pena reintentar solos,
// sin molestar al usuario en el primer intento:
//
//   - 503 "Service Unavailable": el modelo está saturado de demanda en
//     ese momento (le pasa a mucha gente al mismo tiempo, no es algo que
//     causemos nosotros). Se resuelve solo en segundos.
//   - 429 "Too Many Requests" con un error de tipo QuotaFailure: la clave
//     de API llegó al límite de solicitudes GRATUITAS por minuto de
//     Google. Este es distinto al 503: aquí Google mismo indica cuánto
//     hay que esperar (viene en errorDetails, como un bloque
//     "RetryInfo" con algo como retryDelay: "35s") — no tiene caso
//     reintentar antes de ese tiempo, porque va a volver a fallar.
//
// Cualquier OTRO error (una API key inválida, un modelo que no existe,
// etc.) se deja pasar de inmediato sin reintentar, porque reintentar no
// lo va a arreglar.
// ============================================================================

/** true si el error es 429 por cuota agotada específicamente (no cualquier 429). */
function esErrorDeCuota(error) {
  if (error?.status !== 429) return false;
  const detalles = error?.errorDetails || [];
  return detalles.some((d) => d['@type']?.includes('QuotaFailure')) || /quota/i.test(error?.message || '');
}

/** true si el error es de los que casi siempre se resuelven solos reintentando (503 o 429). */
function esErrorTemporal(error) {
  return error?.status === 503 || error?.status === 429 || /overloaded|service unavailable|too many requests/i.test(error?.message || '');
}

/**
 * Si Google mandó un bloque "RetryInfo" (pasa típicamente en los 429 de
 * cuota) con algo como retryDelay: "35s", regresa esos segundos como
 * número. Si no viene ese dato, regresa null y se usa un tiempo genérico.
 */
function extraerRetryDelaySegundos(error) {
  const detalles = error?.errorDetails || [];
  const retryInfo = detalles.find((d) => d['@type']?.includes('RetryInfo'));
  const coincidencia = /^(\d+(?:\.\d+)?)s$/.exec(retryInfo?.retryDelay || '');
  return coincidencia ? Number(coincidencia[1]) : null;
}

/**
 * Ejecuta `fn` (una función que regresa una Promise, típicamente una
 * llamada a model.generateContent() o chat.sendMessage()) y, si falla por
 * un error temporal de Google (503 o 429 por cuota), la vuelve a intentar
 * hasta `intentos` veces.
 *
 * El tiempo de espera entre intentos NO es siempre el mismo: si Google
 * mandó su propio "espera tantos segundos" (RetryInfo, típico del 429 por
 * cuota), se respeta ese valor tal cual (topado a 40s, para no dejar la
 * petición HTTP colgada demasiado tiempo); si no vino ese dato (típico
 * del 503 por saturación), se usa un backoff simple que crece con cada
 * intento (1.5s, 3s, 4.5s...).
 */
async function conReintentos(fn, intentos = 3, esperaMs = 1500) {
  for (let intento = 1; intento <= intentos; intento++) {
    try {
      return await fn();
    } catch (error) {
      const esUltimoIntento = intento === intentos;
      if (!esErrorTemporal(error) || esUltimoIntento) throw error;
      const retryDelaySegundos = extraerRetryDelaySegundos(error);
      const espera = retryDelaySegundos ? Math.min(retryDelaySegundos, 40) * 1000 : esperaMs * intento;
      await new Promise((resolve) => setTimeout(resolve, espera));
    }
  }
}

module.exports = { conReintentos, esErrorTemporal, esErrorDeCuota };
