// Pruebas automáticas de seguridad (se corren con: npm test)
const test = require('node:test');
const assert = require('node:assert');
const { headersSeguridad, limitarIntentos } = require('../middleware/seguridad');

// Respuesta "falsa" mínima, para probar middlewares sin levantar el servidor.
function resFalsa() {
  return {
    headers: {},
    statusCode: 200,
    cuerpo: null,
    setHeader(k, v) { this.headers[k.toLowerCase()] = v; },
    removeHeader(k) { delete this.headers[k.toLowerCase()]; },
    status(c) { this.statusCode = c; return this; },
    json(b) { this.cuerpo = b; return this; },
  };
}

test('agrega los 4 headers de seguridad obligatorios', () => {
  const res = resFalsa();
  let siguio = false;
  headersSeguridad({}, res, () => { siguio = true; });
  assert.ok(siguio, 'debe llamar a next()');
  assert.match(res.headers['strict-transport-security'], /max-age=\d+/);
  assert.match(res.headers['content-security-policy'], /default-src 'self'/);
  assert.strictEqual(res.headers['x-content-type-options'], 'nosniff');
  assert.strictEqual(res.headers['x-frame-options'], 'DENY');
});

test('frena la fuerza bruta: el 6.º intento recibe 429', () => {
  const limite = limitarIntentos({ max: 5, ventanaMs: 60000 });
  const req = { ip: '1.2.3.4', body: { email: 'atacante@prueba.com' } };
  for (let i = 1; i <= 5; i++) {
    const res = resFalsa();
    let siguio = false;
    limite(req, res, () => { siguio = true; });
    assert.ok(siguio, `el intento ${i} debe pasar`);
  }
  const res = resFalsa();
  let siguio = false;
  limite(req, res, () => { siguio = true; });
  assert.strictEqual(siguio, false);
  assert.strictEqual(res.statusCode, 429);
  assert.ok(res.headers['retry-after']);
});

test('el límite es por correo: otro correo no queda bloqueado', () => {
  const limite = limitarIntentos({ max: 1, ventanaMs: 60000 });
  limite({ ip: '1.1.1.1', body: { email: 'a@x.com' } }, resFalsa(), () => {});
  let siguio = false;
  limite({ ip: '1.1.1.1', body: { email: 'b@x.com' } }, resFalsa(), () => { siguio = true; });
  assert.ok(siguio);
});
