// ============================================================================
// services/subidaImagenes.js — Configuración reutilizable de multer para
// subir SOLO imágenes (fotos de perfil, fotos en chats).
//
// multer es la librería que recibe archivos enviados desde un formulario
// (multipart/form-data) y los guarda en disco. Aquí se arma una función
// "fábrica": le dices en qué carpeta guardar y te devuelve un multer listo,
// para no repetir esta misma configuración en tres rutas distintas.
// ============================================================================

const crypto = require('crypto');
const fs = require('fs');
const path = require('path');
const multer = require('multer');

const TIPOS_IMAGEN = new Set(['image/jpeg', 'image/png', 'image/gif', 'image/webp']);

/**
 * @param carpeta  función (req) => ruta de la carpeta donde guardar
 * @param maxMb    tamaño máximo permitido en megabytes
 */
function crearSubidaImagen(carpeta, maxMb = 10) {
  const storage = multer.diskStorage({
    destination: (req, file, cb) => {
      const dir = carpeta(req);
      fs.mkdirSync(dir, { recursive: true });
      cb(null, dir);
    },
    // Nombre aleatorio (UUID): evita choques de nombres y que alguien
    // pueda "adivinar" la ruta de la foto de otra persona.
    filename: (req, file, cb) => {
      cb(null, `${crypto.randomUUID()}${path.extname(file.originalname).toLowerCase().slice(0, 10)}`);
    },
  });

  return multer({
    storage,
    limits: { fileSize: maxMb * 1024 * 1024 },
    fileFilter: (req, file, cb) => {
      if (!TIPOS_IMAGEN.has(file.mimetype)) {
        return cb(new Error('Solo se permiten imágenes (JPG, PNG, GIF o WEBP)'));
      }
      cb(null, true);
    },
  });
}

/** Convierte el error de multer en un mensaje entendible para el usuario. */
function mensajeErrorSubida(err, maxMb = 10) {
  if (err?.code === 'LIMIT_FILE_SIZE') return `La imagen es muy grande (máximo ${maxMb} MB)`;
  return err?.message || 'No se pudo subir la imagen';
}

module.exports = { crearSubidaImagen, mensajeErrorSubida };
