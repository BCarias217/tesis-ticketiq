// ============================================================================
// scripts/probarNotificacionesApi.js — Prueba la ruta GET /notificaciones
// del servidor que está CORRIENDO (npm start), como si cada técnico y
// administrador hubiera iniciado sesión. Así se sabe si el problema está
// en el backend (devuelve vacío) o en la pantalla (el backend sí devuelve).
//
// Requisito: el backend debe estar corriendo en otra terminal.
//   node scripts/probarNotificacionesApi.js
// No modifica nada: solo consulta.
// ============================================================================

require('dotenv').config({ quiet: true });
const jwt = require('jsonwebtoken');
const pool = require('../db');

const PUERTO = process.env.PORT || 4000;

async function main() {
  console.log(`Base de datos usada por este script: ${process.env.DB_NAME} en ${process.env.DB_HOST}:${process.env.DB_PORT}\n`);
  const usuarios = await pool.query(
    `SELECT u.id, u.empresa_id, u.rol, u.nombre, u.email,
            (SELECT COUNT(*)::int FROM notificaciones n WHERE n.usuario_id = u.id) AS en_bd
     FROM usuarios u WHERE u.rol IN ('tecnico', 'administrador') ORDER BY u.rol, u.nombre`
  );

  for (const u of usuarios.rows) {
    // Se firma un token igual al que genera el login (routes/auth.js).
    const token = jwt.sign(
      { id: u.id, empresa_id: u.empresa_id, rol: u.rol, nombre: u.nombre, email: u.email },
      process.env.JWT_SECRET,
      { expiresIn: '5m' }
    );
    try {
      const resp = await fetch(`http://localhost:${PUERTO}/notificaciones`, {
        headers: { Authorization: `Bearer ${token}` },
      });
      const texto = await resp.text();
      let resumen;
      try {
        const datos = JSON.parse(texto);
        resumen = Array.isArray(datos) ? `${datos.length} notificaciones` : texto.slice(0, 150);
      } catch {
        resumen = texto.slice(0, 150);
      }
      console.log(`${u.nombre} (${u.rol}) | en BD: ${u.en_bd} | API respondió ${resp.status}: ${resumen}`);
    } catch (error) {
      console.log(`${u.nombre} (${u.rol}) | No se pudo llamar a la API: ${error.message} (¿está corriendo npm start?)`);
    }
  }
}

main()
  .catch((error) => {
    console.error('Error:', error.message);
    process.exitCode = 1;
  })
  .finally(() => pool.end());
