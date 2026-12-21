// Pruebas automáticas del control de acceso (se corren con: npm test)
const test = require('node:test');
const assert = require('node:assert');
const jwt = require('jsonwebtoken');

process.env.JWT_SECRET = 'secreto-solo-para-pruebas';
const { authenticateToken, requireRole } = require('../middleware/auth');

function resFalsa() {
  return {
    statusCode: 200,
    cuerpo: null,
    status(c) { this.statusCode = c; return this; },
    json(b) { this.cuerpo = b; return this; },
  };
}

test('sin token responde 401', () => {
  const res = resFalsa();
  authenticateToken({ headers: {}, query: {} }, res, () => assert.fail('no debe pasar'));
  assert.strictEqual(res.statusCode, 401);
});

test('con un token falso responde 403', () => {
  const res = resFalsa();
  const req = { headers: { authorization: 'Bearer token.inventado.123' }, query: {} };
  authenticateToken(req, res, () => assert.fail('no debe pasar'));
  assert.strictEqual(res.statusCode, 403);
});

test('con un token válido deja pasar y carga el usuario', () => {
  const token = jwt.sign({ id: 'u1', rol: 'tecnico' }, process.env.JWT_SECRET);
  const req = { headers: { authorization: `Bearer ${token}` }, query: {} };
  let siguio = false;
  authenticateToken(req, resFalsa(), () => { siguio = true; });
  assert.ok(siguio);
  assert.strictEqual(req.user.rol, 'tecnico');
});

test('un usuario normal NO puede entrar a una ruta de administrador (403)', () => {
  const res = resFalsa();
  requireRole('administrador')({ user: { rol: 'usuario' } }, res, () => assert.fail('no debe pasar'));
  assert.strictEqual(res.statusCode, 403);
});

test('un administrador sí puede entrar a una ruta de administrador', () => {
  let siguio = false;
  requireRole('administrador')({ user: { rol: 'administrador' } }, resFalsa(), () => { siguio = true; });
  assert.ok(siguio);
});
