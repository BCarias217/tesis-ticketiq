const express = require('express');
const { body, validationResult } = require('express-validator');
const pool = require('../db');
const { authenticateToken, requireRole } = require('../middleware/auth');
const { generarRespuestaBot, resumirConversacionComoTicket } = require('../services/asistenteIA');
const { asignarTecnicoAutomatico } = require('../services/asignacion');
const { crearNotificacion } = require('../services/notificaciones');
const fs = require('fs');
const path = require('path');
const { crearSubidaImagen, mensajeErrorSubida } = require('../services/subidaImagenes');

// Carpeta de las fotos del chat: uploads/chat/<id de conversación>/
const CARPETA_CHAT = path.join(__dirname, '..', 'uploads', 'chat');
const subidaFotoChat = crearSubidaImagen((req) => path.join(CARPETA_CHAT, String(req.params.id)), 10);

const router = express.Router();

router.use(authenticateToken);

async function obtenerConversacionConPermiso(req, res, next) {
  try {
    const result = await pool.query(
      `SELECT * FROM chat_conversaciones WHERE id = $1 AND empresa_id = $2`,
      [req.params.id, req.user.empresa_id]
    );
    if (result.rows.length === 0) {
      return res.status(404).json({ error: 'Conversación no encontrada' });
    }
    const conv = result.rows[0];
    const esDueno = conv.usuario_id === req.user.id;
    const esTecnicoAsignado = conv.tecnico_id === req.user.id;
    const esAdmin = req.user.rol === 'administrador';
    if (!esDueno && !esTecnicoAsignado && !esAdmin) {
      return res.status(403).json({ error: 'No tienes acceso a esta conversación' });
    }
    req.conversacion = conv;
    next();
  } catch (error) {
    console.error(error);
    res.status(500).json({ error: 'No se pudo obtener la conversación' });
  }
}

async function obtenerEmpresaNombre(empresaId) {
  const r = await pool.query('SELECT nombre FROM empresas WHERE id = $1', [empresaId]);
  return r.rows[0]?.nombre || 'la empresa';
}

async function obtenerHistorialClaude(conversacionId) {
  const result = await pool.query(
    `SELECT remitente_tipo, mensaje FROM chat_mensajes
     WHERE conversacion_id = $1 AND remitente_tipo IN ('usuario', 'bot')
     ORDER BY creado_en ASC`,
    [conversacionId]
  );
  return result.rows.map((m) => ({
    role: m.remitente_tipo === 'usuario' ? 'user' : 'assistant',
    content: m.mensaje,
  }));
}

// Obtiene la conversación activa del usuario (o crea una nueva si no tiene ninguna abierta).
router.get('/conversacion', async (req, res) => {
  try {
    let result = await pool.query(
      `SELECT * FROM chat_conversaciones
       WHERE usuario_id = $1 AND empresa_id = $2 AND estado != 'cerrada'
       ORDER BY creado_en DESC LIMIT 1`,
      [req.user.id, req.user.empresa_id]
    );

    let conv;
    if (result.rows.length > 0) {
      conv = result.rows[0];
    } else {
      const nueva = await pool.query(
        `INSERT INTO chat_conversaciones (empresa_id, usuario_id) VALUES ($1, $2) RETURNING *`,
        [req.user.empresa_id, req.user.id]
      );
      conv = nueva.rows[0];
      await pool.query(
        `INSERT INTO chat_mensajes (conversacion_id, remitente_tipo, mensaje) VALUES ($1, 'bot', $2)`,
        [conv.id, `¡Hola ${req.user.nombre.split(' ')[0]}! Cuéntame qué problema tienes o qué necesitas y te ayudo a crear el ticket.`]
      );
    }

    const mensajes = await pool.query(
      `SELECT cm.id, cm.remitente_tipo, cm.mensaje, cm.creado_en, u.nombre AS remitente_nombre, (cm.archivo_nombre IS NOT NULL) AS tiene_foto
       FROM chat_mensajes cm
       LEFT JOIN usuarios u ON u.id = cm.remitente_id
       WHERE cm.conversacion_id = $1
       ORDER BY cm.creado_en ASC`,
      [conv.id]
    );

    res.json({ conversacion: conv, mensajes: mensajes.rows });
  } catch (error) {
    console.error(error);
    res.status(500).json({ error: 'No se pudo iniciar el chat' });
  }
});

router.get('/conversacion/:id/mensajes', obtenerConversacionConPermiso, async (req, res) => {
  try {
    const mensajes = await pool.query(
      `SELECT cm.id, cm.remitente_tipo, cm.mensaje, cm.creado_en, u.nombre AS remitente_nombre, (cm.archivo_nombre IS NOT NULL) AS tiene_foto
       FROM chat_mensajes cm
       LEFT JOIN usuarios u ON u.id = cm.remitente_id
       WHERE cm.conversacion_id = $1
       ORDER BY cm.creado_en ASC`,
      [req.params.id]
    );
    res.json({ conversacion: req.conversacion, mensajes: mensajes.rows });
  } catch (error) {
    console.error(error);
    res.status(500).json({ error: 'No se pudieron obtener los mensajes' });
  }
});

router.post(
  '/conversacion/:id/mensajes',
  [body('mensaje').trim().isLength({ min: 1, max: 2000 }).withMessage('El mensaje no puede estar vacío')],
  obtenerConversacionConPermiso,
  async (req, res) => {
    const errors = validationResult(req);
    if (!errors.isEmpty()) {
      return res.status(400).json({ error: errors.array()[0].msg });
    }

    const conv = req.conversacion;
    if (conv.estado === 'cerrada') {
      return res.status(400).json({ error: 'Esta conversación ya está cerrada' });
    }

    const esDueno = conv.usuario_id === req.user.id;
    const remitenteTipo = esDueno ? 'usuario' : 'tecnico';

    try {
      await pool.query(
        `INSERT INTO chat_mensajes (conversacion_id, remitente_tipo, remitente_id, mensaje) VALUES ($1, $2, $3, $4)`,
        [conv.id, remitenteTipo, req.user.id, req.body.mensaje]
      );

      // Avisa a "la otra persona" de la conversación: si escribió el
      // dueño, se avisa al técnico que la tomó (si ya hay uno); si
      // escribió el técnico, se avisa al dueño de la conversación. Los
      // mensajes del bot no generan esta notificación porque el usuario
      // ya está viendo el chat en ese momento (por eso el bot le responde).
      try {
        const destinatarioId = esDueno ? conv.tecnico_id : conv.usuario_id;
        if (destinatarioId) {
          await crearNotificacion({
            empresaId: req.user.empresa_id,
            usuarioId: destinatarioId,
            tipo: 'chat_mensaje',
            titulo: 'Nuevo mensaje',
            mensaje: `${req.user.nombre}: ${req.body.mensaje.slice(0, 100)}`,
            conversacionId: conv.id,
          });
        }
      } catch (errorNotificacion) {
        console.error('Error creando notificación de chat:', errorNotificacion);
      }

      // El bot solo responde mientras la conversación sigue en modo automático y quien escribe es el dueño.
      if (conv.estado === 'bot' && esDueno) {
        const empresaNombre = await obtenerEmpresaNombre(req.user.empresa_id);
        const historial = await obtenerHistorialClaude(conv.id);
        const { texto, accion } = await generarRespuestaBot({
          empresaId: req.user.empresa_id,
          empresaNombre,
          historial,
        });

        if (texto) {
          await pool.query(
            `INSERT INTO chat_mensajes (conversacion_id, remitente_tipo, mensaje) VALUES ($1, 'bot', $2)`,
            [conv.id, texto]
          );
        }

        if (accion?.tipo === 'solicitar_tecnico') {
          await pool.query(`UPDATE chat_conversaciones SET estado = 'esperando_tecnico', actualizado_en = now() WHERE id = $1`, [conv.id]);
          await pool.query(
            `INSERT INTO chat_mensajes (conversacion_id, remitente_tipo, mensaje) VALUES ($1, 'bot', $2)`,
            [conv.id, 'Listo, en un momento un técnico se une a esta conversación para ayudarte.']
          );
        } else if (accion?.tipo === 'crear_ticket') {
          const d = accion.datos;
          const tecnicoAsignado = await asignarTecnicoAutomatico(req.user.empresa_id);
          const ticketResult = await pool.query(
            `INSERT INTO tickets (empresa_id, titulo, descripcion, categoria, impacto, urgencia, prioridad, solicitado_por, tecnico_asignado)
             VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9) RETURNING id`,
            [req.user.empresa_id, d.titulo, d.descripcion, d.categoria, d.impacto, d.urgencia, d.prioridad, req.user.id, tecnicoAsignado]
          );
          const ticketId = ticketResult.rows[0].id;
          await pool.query(`UPDATE chat_conversaciones SET estado = 'cerrada', ticket_id = $1, actualizado_en = now() WHERE id = $2`, [ticketId, conv.id]);
          await pool.query(
            `INSERT INTO chat_mensajes (conversacion_id, remitente_tipo, mensaje) VALUES ($1, 'bot', $2)`,
            [conv.id, `Listo, creé el ticket #${ticketId}: "${d.titulo}". Puedes darle seguimiento desde tus tickets.`]
          );

          // ANTES, cuando el asistente de IA creaba el ticket, NO se avisaba
          // a nadie: las notificaciones de "ticket nuevo" solo existían en
          // POST /tickets (routes/tickets.js). Por eso ni el técnico
          // asignado ni el administrador se enteraban de los tickets que
          // nacían en el chat. Ahora se avisa igual que en esa ruta. Va en
          // su propio try/catch para que un fallo de notificación nunca
          // impida que el usuario reciba la respuesta del chat.
          try {
            if (tecnicoAsignado) {
              await crearNotificacion({
                empresaId: req.user.empresa_id,
                usuarioId: tecnicoAsignado,
                tipo: 'ticket_creado',
                titulo: 'Nuevo ticket asignado',
                mensaje: `Se te asignó el ticket "${d.titulo}" (creado desde el asistente).`,
                ticketId,
              });
            }
            const administradores = await pool.query(
              `SELECT id FROM usuarios WHERE empresa_id = $1 AND rol = 'administrador' AND activo = true`,
              [req.user.empresa_id]
            );
            for (const administrador of administradores.rows) {
              await crearNotificacion({
                empresaId: req.user.empresa_id,
                usuarioId: administrador.id,
                tipo: 'ticket_creado',
                titulo: 'Nuevo ticket creado',
                mensaje: `${req.user.nombre} creó el ticket "${d.titulo}" desde el asistente.`,
                ticketId,
              });
            }
          } catch (errorNotificacion) {
            console.error('Error notificando ticket creado por el asistente:', errorNotificacion);
          }
        }
      }

      const mensajes = await pool.query(
        `SELECT cm.id, cm.remitente_tipo, cm.mensaje, cm.creado_en, u.nombre AS remitente_nombre, (cm.archivo_nombre IS NOT NULL) AS tiene_foto
         FROM chat_mensajes cm
         LEFT JOIN usuarios u ON u.id = cm.remitente_id
         WHERE cm.conversacion_id = $1
         ORDER BY cm.creado_en ASC`,
        [conv.id]
      );
      const convActualizada = await pool.query('SELECT * FROM chat_conversaciones WHERE id = $1', [conv.id]);
      res.json({ conversacion: convActualizada.rows[0], mensajes: mensajes.rows });
    } catch (error) {
      console.error(error);
      res.status(500).json({ error: 'No se pudo enviar el mensaje' });
    }
  }
);

// ---------------------------------------------------------------------------
// Fotos en el chat con el técnico
// ---------------------------------------------------------------------------

// Envía una foto (campo "archivo") con un texto opcional (campo "mensaje").
// Responde igual que enviar un mensaje: la conversación + todos los mensajes.
router.post('/conversacion/:id/foto', obtenerConversacionConPermiso, (req, res) => {
  subidaFotoChat.single('archivo')(req, res, async (err) => {
    if (err) return res.status(400).json({ error: mensajeErrorSubida(err, 10) });
    if (!req.file) return res.status(400).json({ error: 'No se recibió ninguna imagen' });

    const conv = req.conversacion;
    if (conv.estado === 'cerrada') {
      fs.unlink(req.file.path, () => {});
      return res.status(400).json({ error: 'Esta conversación ya está cerrada' });
    }
    const esDueno = conv.usuario_id === req.user.id;
    const remitenteTipo = esDueno ? 'usuario' : 'tecnico';
    const texto = (req.body.mensaje || '').toString().trim().slice(0, 2000) || '📷 Foto';

    try {
      await pool.query(
        `INSERT INTO chat_mensajes (conversacion_id, remitente_tipo, remitente_id, mensaje, archivo_nombre, archivo_mime)
         VALUES ($1, $2, $3, $4, $5, $6)`,
        [conv.id, remitenteTipo, req.user.id, texto, req.file.filename, req.file.mimetype]
      );
      await pool.query('UPDATE chat_conversaciones SET actualizado_en = now() WHERE id = $1', [conv.id]);

      // Avisa a la otra persona de la conversación (igual que un mensaje).
      try {
        const destinatarioId = esDueno ? conv.tecnico_id : conv.usuario_id;
        if (destinatarioId) {
          await crearNotificacion({
            empresaId: req.user.empresa_id,
            usuarioId: destinatarioId,
            tipo: 'chat_mensaje',
            titulo: 'Nueva foto en el chat',
            mensaje: `${req.user.nombre} envió una foto.`,
            conversacionId: conv.id,
          });
        }
      } catch (errorNotificacion) {
        console.error('Error notificando foto de chat:', errorNotificacion);
      }

      const mensajes = await pool.query(
        `SELECT cm.id, cm.remitente_tipo, cm.mensaje, cm.creado_en, u.nombre AS remitente_nombre,
                (cm.archivo_nombre IS NOT NULL) AS tiene_foto
         FROM chat_mensajes cm
         LEFT JOIN usuarios u ON u.id = cm.remitente_id
         WHERE cm.conversacion_id = $1
         ORDER BY cm.creado_en ASC`,
        [conv.id]
      );
      const convActualizada = await pool.query('SELECT * FROM chat_conversaciones WHERE id = $1', [conv.id]);
      res.json({ conversacion: convActualizada.rows[0], mensajes: mensajes.rows });
    } catch (error) {
      console.error(error);
      res.status(500).json({ error: 'No se pudo enviar la foto' });
    }
  });
});

// Muestra la foto de un mensaje. Se usa con ?token= desde la app
// (Image.network no puede mandar el encabezado Authorization en la web).
router.get('/conversacion/:id/mensajes/:mensajeId/foto', obtenerConversacionConPermiso, async (req, res) => {
  try {
    const result = await pool.query(
      `SELECT archivo_nombre, archivo_mime FROM chat_mensajes WHERE id = $1 AND conversacion_id = $2`,
      [req.params.mensajeId, req.params.id]
    );
    const fila = result.rows[0];
    const ruta = fila?.archivo_nombre ? path.join(CARPETA_CHAT, String(req.params.id), fila.archivo_nombre) : null;
    if (!ruta || !fs.existsSync(ruta)) {
      return res.status(404).json({ error: 'Foto no encontrada' });
    }
    res.setHeader('Content-Type', fila.archivo_mime || 'application/octet-stream');
    res.sendFile(ruta);
  } catch (error) {
    console.error(error);
    res.status(500).json({ error: 'No se pudo obtener la foto' });
  }
});

// Lista las conversaciones esperando a un técnico, para la empresa del técnico/admin autenticado.
router.get('/solicitudes', requireRole('tecnico', 'administrador'), async (req, res) => {
  try {
    const result = await pool.query(
      `SELECT cc.id, cc.creado_en, cc.actualizado_en, u.nombre AS usuario_nombre,
              (SELECT mensaje FROM chat_mensajes WHERE conversacion_id = cc.id ORDER BY creado_en DESC LIMIT 1) AS ultimo_mensaje
       FROM chat_conversaciones cc
       JOIN usuarios u ON u.id = cc.usuario_id
       WHERE cc.empresa_id = $1 AND cc.estado = 'esperando_tecnico'
       ORDER BY cc.actualizado_en ASC`,
      [req.user.empresa_id]
    );
    res.json(result.rows);
  } catch (error) {
    console.error(error);
    res.status(500).json({ error: 'No se pudieron obtener las solicitudes' });
  }
});

// Un técnico toma una conversación en espera.
router.post('/conversacion/:id/tomar', requireRole('tecnico', 'administrador'), async (req, res) => {
  try {
    const result = await pool.query(
      `UPDATE chat_conversaciones SET tecnico_id = $1, estado = 'con_tecnico', actualizado_en = now()
       WHERE id = $2 AND empresa_id = $3 AND estado = 'esperando_tecnico'
       RETURNING *`,
      [req.user.id, req.params.id, req.user.empresa_id]
    );
    if (result.rows.length === 0) {
      return res.status(409).json({ error: 'Esta conversación ya no está disponible' });
    }
    await pool.query(
      `INSERT INTO chat_mensajes (conversacion_id, remitente_tipo, remitente_id, mensaje) VALUES ($1, 'sistema', $2, $3)`,
      [req.params.id, req.user.id, `${req.user.nombre} se unió al chat para ayudarte.`]
    );
    res.json(result.rows[0]);
  } catch (error) {
    console.error(error);
    res.status(500).json({ error: 'No se pudo tomar la conversación' });
  }
});

// Pide a la IA que resuma la charla en los campos de un ticket, para que el técnico los revise antes de crearlo.
router.post('/conversacion/:id/resumen', requireRole('tecnico', 'administrador'), obtenerConversacionConPermiso, async (req, res) => {
  try {
    const empresaNombre = await obtenerEmpresaNombre(req.user.empresa_id);
    const historial = await obtenerHistorialClaude(req.params.id);
    if (historial.length === 0) {
      return res.status(400).json({ error: 'No hay suficiente conversación para resumir' });
    }
    const datos = await resumirConversacionComoTicket({ empresaId: req.user.empresa_id, empresaNombre, historial });
    if (!datos) {
      return res.status(500).json({ error: 'No se pudo generar el resumen' });
    }
    res.json(datos);
  } catch (error) {
    console.error(error);
    res.status(500).json({ error: 'No se pudo generar el resumen' });
  }
});

// Cierra una conversación sin crear ticket (por ejemplo, si el problema se resolvió hablando).
router.post('/conversacion/:id/cerrar', requireRole('tecnico', 'administrador'), obtenerConversacionConPermiso, async (req, res) => {
  try {
    await pool.query(`UPDATE chat_conversaciones SET estado = 'cerrada', actualizado_en = now() WHERE id = $1`, [req.params.id]);
    res.json({ ok: true });
  } catch (error) {
    console.error(error);
    res.status(500).json({ error: 'No se pudo cerrar la conversación' });
  }
});

module.exports = router;
