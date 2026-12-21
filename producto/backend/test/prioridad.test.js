// Pruebas de la matriz de prioridad ITIL (impacto x urgencia)
const test = require('node:test');
const assert = require('node:assert');

process.env.GEMINI_API_KEY = process.env.GEMINI_API_KEY || 'clave-falsa-para-pruebas';
const { calcularPrioridad } = require('../services/asistenteIA');

test('impacto Alto + urgencia Alta = Crítica', () => {
  assert.strictEqual(calcularPrioridad('Alto', 'Alta'), 'Crítica');
});

test('impacto Medio + urgencia Media = Media', () => {
  assert.strictEqual(calcularPrioridad('Medio', 'Media'), 'Media');
});

test('impacto Bajo + urgencia Baja = Baja', () => {
  assert.strictEqual(calcularPrioridad('Bajo', 'Baja'), 'Baja');
});

test('valores desconocidos caen en Media (valor seguro)', () => {
  assert.strictEqual(calcularPrioridad('Raro', 'Rara'), 'Media');
});
