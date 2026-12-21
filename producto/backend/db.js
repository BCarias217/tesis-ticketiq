// ============================================================================
// db.js — Conexión a la base de datos PostgreSQL
// ============================================================================
// test
require('dotenv').config();
const { Pool } = require('pg');

// Un "Pool" es un conjunto de conexiones reutilizables a la base de datos,
// más eficiente que abrir/cerrar una conexión nueva en cada consulta.
const pool = new Pool({
  user: process.env.DB_USER,
  password: process.env.DB_PASSWORD,
  host: process.env.DB_HOST,
  port: process.env.DB_PORT,
  database: process.env.DB_NAME,
});

module.exports = pool;