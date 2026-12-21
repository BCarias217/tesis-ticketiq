// ============================================================================
// services/asignacion.js — Algoritmo de asignación automática de técnicos
// ============================================================================

const pool = require('../db');

/**
 * Elige automáticamente al técnico "menos ocupado" de la empresa: el que tiene menos
 * tickets actualmente Abiertos o En progreso. En caso de empate, se prioriza al que
 * lleva más tiempo sin recibir un ticket nuevo (o nunca ha recibido uno).
 * Devuelve el id del técnico elegido, o null si la empresa no tiene técnicos activos.
 */
async function asignarTecnicoAutomatico(empresaId) {
  const result = await pool.query(
    // Desglose de esta consulta, porque junta varios conceptos de SQL:
    //
    // - LEFT JOIN con condición extra (AND t.estado IN (...)) conecta cada
    //   técnico con SUS tickets activos. Es LEFT JOIN (no JOIN normal)
    //   para que un técnico SIN tickets activos también aparezca en el
    //   resultado, en vez de desaparecer de la lista.
    // - GROUP BY u.id agrupa las filas por técnico, para poder contar.
    // - COUNT(t.id) cuenta cuántos tickets activos tiene cada técnico.
    // - ORDER BY COUNT(t.id) ASC pone primero al que tiene MENOS tickets
    //   activos (el "menos ocupado").
    // - MAX(t.creado_en) ASC NULLS FIRST es el criterio de desempate: si
    //   dos técnicos tienen la misma cantidad de tickets, gana el que
    //   lleva más tiempo sin recibir uno nuevo (o nunca ha recibido
    //   ninguno, por eso NULLS FIRST).
    // - LIMIT 1 se queda solo con el primero de esa lista ordenada: el ganador.
    `SELECT u.id
     FROM usuarios u
     LEFT JOIN tickets t ON t.tecnico_asignado = u.id AND t.estado IN ('Abierto', 'En progreso')
     WHERE u.empresa_id = $1 AND u.rol = 'tecnico' AND u.activo = true
     GROUP BY u.id
     ORDER BY COUNT(t.id) ASC, MAX(t.creado_en) ASC NULLS FIRST
     LIMIT 1`,
    [empresaId]
  );
  return result.rows[0]?.id || null;
}

module.exports = { asignarTecnicoAutomatico };