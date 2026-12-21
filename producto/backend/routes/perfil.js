// ============================================================================
// routes/perfil.js — Foto de perfil (usuarios, técnicos y administradores)
//
//   POST   /perfil/foto              sube o reemplaza MI foto (campo "archivo")
//   DELETE /perfil/foto              quita MI foto
//   GET    /perfil/:usuarioId/foto   muestra la foto de alguien de MI empresa
//
// Cualquier persona con sesión puede usar estas rutas (no hay requireRole):
// la foto es de uno mismo, así que no hace falta un rol especial.
// ============================================================================

const express = require('express');
const fs = require('fs');
const path = require('path');
const pool = require('../db');
const { authenticateToken } = require('../middleware/auth');
const { crearSubidaImagen, mensajeErrorSubida } = require('../services/subidaImagenes');

const router = express.Router();
const CARPETA = path.join(__dirname, '..', 'uploads', 'perfiles');
const MAX_MB = 5;
const subida = crearSubidaImagen(() => CARPETA, MAX_MB);

router.use(authenticateToken);

function borrarArchivoSiExiste(nombre) {
  if (!nombre) return;
  const ruta = path.join(CARPETA, nombre);
  fs.unlink(ruta, () => {}); // si no existe, se ignora el error
}

router.post('/foto', (req, res) => {
  subida.single('archivo')(req, res, async (err) => {
    if (err) return res.status(400).json({ error: mensajeErrorSubida(err, MAX_MB) });
    if (!req.file) return res.status(400).json({ error: 'No se recibió ninguna imagen' });
    try {
      // Se guarda el nombre nuevo y se recupera el anterior para borrarlo
      // del disco (si no, se irían acumulando fotos viejas sin uso).
      const anterior = await pool.query('SELECT foto_archivo FROM usuarios WHERE id = $1', [req.user.id]);
      await pool.query('UPDATE usuarios SET foto_archivo = $1 WHERE id = $2', [req.file.filename, req.user.id]);
      borrarArchivoSiExiste(anterior.rows[0]?.foto_archivo);
      res.json({ ok: true });
    } catch (error) {
      console.error(error);
      borrarArchivoSiExiste(req.file.filename);
      res.status(500).json({ error: 'No se pudo guardar la foto de perfil' });
    }
  });
});

router.delete('/foto', async (req, res) => {
  try {
    const anterior = await pool.query('SELECT foto_archivo FROM usuarios WHERE id = $1', [req.user.id]);
    await pool.query('UPDATE usuarios SET foto_archivo = NULL WHERE id = $1', [req.user.id]);
    borrarArchivoSiExiste(anterior.rows[0]?.foto_archivo);
    res.json({ ok: true });
  } catch (error) {
    console.error(error);
    res.status(500).json({ error: 'No se pudo quitar la foto' });
  }
});

router.get('/:usuarioId/foto', async (req, res) => {
  try {
    // Solo se pueden ver fotos de personas de la MISMA empresa.
    const result = await pool.query(
      'SELECT foto_archivo FROM usuarios WHERE id::text = $1 AND empresa_id = $2',
      [req.params.usuarioId, req.user.empresa_id]
    );
    const nombre = result.rows[0]?.foto_archivo;
    const ruta = nombre ? path.join(CARPETA, nombre) : null;
    if (!ruta || !fs.existsSync(ruta)) {
      return res.status(404).json({ error: 'Sin foto' });
    }
    res.sendFile(ruta);
  } catch (error) {
    console.error(error);
    res.status(500).json({ error: 'No se pudo obtener la foto' });
  }
});

module.exports = router;
