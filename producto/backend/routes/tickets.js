const express = require('express');
const crypto = require('crypto');
const fs = require('fs');
const path = require('path');
const multer = require('multer');
const { body, query, validationResult } = require('express-validator');
const pool = require('../db');
const { authenticateToken, requireRole } = require('../middleware/auth');
const { asignarTecnicoAutomatico } = require('../services/asignacion');
const { crearNotificacion } = require('../services/notificaciones');
const { crearSubidaImagen, mensajeErrorSubida } = require('../services/subidaImagenes');

const router = express.Router();

const UPLOADS_DIR = path.join(__dirname, '..', 'uploads', 'tickets');
const TIPOS_PERMITIDOS = new Set([
  'image/jpeg', 'image/png', 'image/gif', 'image/webp',
  'application/pdf',
  'application/msword',
  'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'application/vnd.ms-excel',
  'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  'text/plain',
]);

const storage = multer.diskStorage({
  destination: (req, file, cb) => {
    const dir = path.join(UPLOADS_DIR, String(req.params.id));
    fs.mkdirSync(dir, { recursive: true });
    cb(null, dir);
  },
  filename: (req, file, cb) => {
    cb(null, `${crypto.randomUUID()}${path.extname(file.originalname).slice(0, 10)}`);
  },
});

const upload = multer({
  storage,
  limits: { fileSize: 10 * 1024 * 1024 },
  fileFilter: (req, file, cb) => {
    if (!TIPOS_PERMITIDOS.has(file.mimetype)) {
      return cb(new Error('Tipo de archivo no permitido'));
    }
    cb(null, true);
  },
});

const CATEGORIAS = ['Incidente', 'Solicitud de servicio'];
const ESTADOS = ['Abierto', 'En progreso', 'Resuelto', 'Cerrado'];
const IMPACTOS = ['Alto', 'Medio', 'Bajo'];
const URGENCIAS = ['Alta', 'Media', 'Baja'];
const PRIORIDADES = ['Crítica', 'Alta', 'Media', 'Baja'];

router.use(authenticateToken);

// Lista tickets aplicando el alcance según el rol y los filtros opcionales de la query string.
router.get(
  '/',
  [
    query('estado').optional().isIn(ESTADOS),
    query('categoria').optional().isIn(CATEGORIAS),
    query('impacto').optional().isIn(IMPACTOS),
    query('urgencia').optional().isIn(URGENCIAS),
    query('prioridad').optional().isIn(PRIORIDADES),
    query('scope').optional().isIn(['asignados', 'todos']),
  ],
  async (req, res) => {
    const errors = validationResult(req);
    if (!errors.isEmpty()) {
      return res.status(400).json({ error: errors.array()[0].msg });
    }

    const condiciones = ['t.empresa_id = $1'];
    const valores = [req.user.empresa_id];

    if (req.user.rol === 'usuario') {
      valores.push(req.user.id);
      condiciones.push(`t.solicitado_por = $${valores.length}`);
    } else if (req.user.rol === 'tecnico') {
      const scope = req.query.scope === 'todos' ? 'todos' : 'asignados';
      if (scope === 'asignados') {
        valores.push(req.user.id);
        // "Mis asignados" ahora incluye también los tickets donde este
        // técnico es COLABORADOR (aceptó una solicitud de ayuda). EXISTS
        // pregunta "¿hay al menos una fila en ticket_colaboradores que
        // cumpla esto?" sin traer datos extra ni duplicar tickets.
        condiciones.push(`(t.tecnico_asignado = $${valores.length} OR EXISTS (
          SELECT 1 FROM ticket_colaboradores c
          WHERE c.ticket_id = t.id AND c.tecnico_id = $${valores.length} AND c.estado = 'aceptada'))`);
      }
    }
    // administrador: sin restricción adicional, ve todos los tickets de su empresa.

    for (const [campo, valor] of [
      ['estado', req.query.estado],
      ['categoria', req.query.categoria],
      ['impacto', req.query.impacto],
      ['urgencia', req.query.urgencia],
      ['prioridad', req.query.prioridad],
    ]) {
      if (valor) {
        valores.push(valor);
        condiciones.push(`t.${campo} = $${valores.length}`);
      }
    }

    try {
      const result = await pool.query(
        `SELECT t.*,
                sol.nombre AS solicitado_por_nombre,
                tec.nombre AS tecnico_asignado_nombre
         FROM tickets t
         JOIN usuarios sol ON sol.id = t.solicitado_por
         LEFT JOIN usuarios tec ON tec.id = t.tecnico_asignado
         WHERE ${condiciones.join(' AND ')}
         ORDER BY t.creado_en DESC`,
        valores
      );
      res.json(result.rows);
    } catch (error) {
      console.error(error);
      res.status(500).json({ error: 'No se pudieron obtener los tickets' });
    }
  }
);

// Lista los técnicos activos de la empresa, para asignar tickets.
router.get('/tecnicos', requireRole('tecnico', 'administrador'), async (req, res) => {
  try {
    const result = await pool.query(
      `SELECT id, nombre, email FROM usuarios
       WHERE empresa_id = $1 AND rol = 'tecnico' AND activo = true
       ORDER BY nombre`,
      [req.user.empresa_id]
    );
    res.json(result.rows);
  } catch (error) {
    console.error(error);
    res.status(500).json({ error: 'No se pudieron obtener los técnicos' });
  }
});

// ---------------------------------------------------------------------------
// Ayudantes del módulo de ayuda entre técnicos (tabla ticket_colaboradores,
// creada por scripts/migrarAyudaTickets.js).
// ---------------------------------------------------------------------------

// ¿Este técnico es colaborador ACEPTADO de este ticket?
async function esColaboradorDe(ticketId, usuarioId) {
  const r = await pool.query(
    `SELECT 1 FROM ticket_colaboradores
     WHERE ticket_id = $1 AND tecnico_id = $2 AND estado = 'aceptada'`,
    [ticketId, usuarioId]
  );
  return r.rows.length > 0;
}

// IDs de todos los colaboradores aceptados de un ticket. Se usa para
// incluirlos en las notificaciones (comentarios, cambios de estado).
async function idsColaboradores(ticketId) {
  const r = await pool.query(
    `SELECT tecnico_id FROM ticket_colaboradores WHERE ticket_id = $1 AND estado = 'aceptada'`,
    [ticketId]
  );
  return r.rows.map((fila) => fila.tecnico_id);
}

async function obtenerTicketConPermiso(req, res, next) {
  try {
    const result = await pool.query(
      `SELECT t.*, sol.nombre AS solicitado_por_nombre, tec.nombre AS tecnico_asignado_nombre
       FROM tickets t
       JOIN usuarios sol ON sol.id = t.solicitado_por
       LEFT JOIN usuarios tec ON tec.id = t.tecnico_asignado
       WHERE t.id = $1 AND t.empresa_id = $2`,
      [req.params.id, req.user.empresa_id]
    );
    if (result.rows.length === 0) {
      return res.status(404).json({ error: 'Ticket no encontrado' });
    }
    const ticket = result.rows[0];

    const esDueno = req.user.rol === 'usuario' && ticket.solicitado_por === req.user.id;
    const esTecnicoAsignado = req.user.rol === 'tecnico' && ticket.tecnico_asignado === req.user.id;
    const esAdmin = req.user.rol === 'administrador';
    const esTecnicoSinAsignar = req.user.rol === 'tecnico' && !ticket.tecnico_asignado;

    // Módulo de ayuda: un técnico que ACEPTÓ ayudar en este ticket tiene
    // los mismos permisos que el técnico asignado (ver, comentar, subir
    // archivos y cambiar el estado). Solo se consulta si hace falta, para
    // no hacer una consulta extra cuando ya se sabe que tiene permiso.
    let esColaborador = false;
    if (req.user.rol === 'tecnico' && !esTecnicoAsignado) {
      esColaborador = await esColaboradorDe(ticket.id, req.user.id);
    }

    if (!esDueno && !esTecnicoAsignado && !esAdmin && !esTecnicoSinAsignar && !esColaborador) {
      return res.status(403).json({ error: 'No tienes permiso para ver este ticket' });
    }

    req.ticket = ticket;
    req.esColaborador = esColaborador;
    next();
  } catch (error) {
    console.error(error);
    res.status(500).json({ error: 'No se pudo obtener el ticket' });
  }
}

router.get('/:id', obtenerTicketConPermiso, (req, res) => {
  res.json(req.ticket);
});

// Crea un ticket a nombre del usuario autenticado.
router.post(
  '/',
  [
    body('titulo').trim().isLength({ min: 3, max: 255 }).withMessage('El título es requerido'),
    body('descripcion').optional().trim().isLength({ max: 5000 }),
    body('categoria').isIn(CATEGORIAS).withMessage('Categoría inválida'),
    body('impacto').isIn(IMPACTOS).withMessage('Impacto inválido'),
    body('urgencia').isIn(URGENCIAS).withMessage('Urgencia inválida'),
    body('prioridad').isIn(PRIORIDADES).withMessage('Prioridad inválida'),
    body('tecnico_asignado').optional({ nullable: true }).isUUID(),
    body('solicitado_por').optional({ nullable: true }).isUUID(),
    body('conversacion_id').optional({ nullable: true }).isInt(),
  ],
  async (req, res) => {
    const errors = validationResult(req);
    if (!errors.isEmpty()) {
      return res.status(400).json({ error: errors.array()[0].msg });
    }

    const { titulo, descripcion, categoria, impacto, urgencia, prioridad } = req.body;
    let tecnicoAsignado = req.body.tecnico_asignado || null;
    let solicitadoPor = req.user.id;

    // Solo técnicos y administradores pueden asignar un técnico al crear el ticket.
    // Un técnico solo puede autoasignarse a sí mismo.
    if (tecnicoAsignado) {
      if (req.user.rol === 'usuario') {
        return res.status(403).json({ error: 'No puedes asignar un técnico a tu propio ticket' });
      }
      if (req.user.rol === 'tecnico' && tecnicoAsignado !== req.user.id) {
        return res.status(403).json({ error: 'Un técnico solo puede autoasignarse un ticket' });
      }
      const tecnicoValido = await pool.query(
        `SELECT id FROM usuarios WHERE id = $1 AND empresa_id = $2 AND rol = 'tecnico' AND activo = true`,
        [tecnicoAsignado, req.user.empresa_id]
      );
      if (tecnicoValido.rows.length === 0) {
        return res.status(400).json({ error: 'El técnico seleccionado no es válido' });
      }
    } else {
      // Si no se eligió un técnico manualmente, se asigna automáticamente al menos ocupado.
      tecnicoAsignado = await asignarTecnicoAutomatico(req.user.empresa_id);
    }

    // Un técnico/administrador puede crear el ticket a nombre de otro usuario de la empresa
    // (por ejemplo, al cerrar una conversación de chat con un cliente).
    if (req.body.solicitado_por) {
      if (req.user.rol === 'usuario') {
        return res.status(403).json({ error: 'No puedes crear un ticket a nombre de otro usuario' });
      }
      const solicitanteValido = await pool.query(
        `SELECT id FROM usuarios WHERE id = $1 AND empresa_id = $2`,
        [req.body.solicitado_por, req.user.empresa_id]
      );
      if (solicitanteValido.rows.length === 0) {
        return res.status(400).json({ error: 'El usuario indicado no es válido' });
      }
      solicitadoPor = req.body.solicitado_por;
    }

    // Si viene de una conversación de chat, se valida el acceso a ella para vincularla y cerrarla.
    let conversacion = null;
    if (req.body.conversacion_id) {
      const convResult = await pool.query(
        `SELECT * FROM chat_conversaciones WHERE id = $1 AND empresa_id = $2`,
        [req.body.conversacion_id, req.user.empresa_id]
      );
      if (convResult.rows.length === 0) {
        return res.status(400).json({ error: 'Conversación no válida' });
      }
      conversacion = convResult.rows[0];
      const tieneAcceso = conversacion.tecnico_id === req.user.id || req.user.rol === 'administrador';
      if (!tieneAcceso) {
        return res.status(403).json({ error: 'No tienes acceso a esta conversación' });
      }
    }

    try {
      const result = await pool.query(
        `INSERT INTO tickets (empresa_id, titulo, descripcion, categoria, impacto, urgencia, prioridad, solicitado_por, tecnico_asignado)
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9)
         RETURNING id`,
        [req.user.empresa_id, titulo, descripcion || null, categoria, impacto, urgencia, prioridad, solicitadoPor, tecnicoAsignado]
      );
      const nuevoTicketId = result.rows[0].id;

      if (conversacion) {
        await pool.query(
          `UPDATE chat_conversaciones SET ticket_id = $1, estado = 'cerrada', actualizado_en = now() WHERE id = $2`,
          [nuevoTicketId, conversacion.id]
        );
      }

      const creado = await pool.query(
        `SELECT t.*, sol.nombre AS solicitado_por_nombre, tec.nombre AS tecnico_asignado_nombre
         FROM tickets t
         JOIN usuarios sol ON sol.id = t.solicitado_por
         LEFT JOIN usuarios tec ON tec.id = t.tecnico_asignado
         WHERE t.id = $1`,
        [nuevoTicketId]
      );
      const ticketCreado = creado.rows[0];
      res.status(201).json(ticketCreado);

      // Las notificaciones van DESPUÉS de responder al cliente (res.json ya
      // se mandó arriba): así la persona que creó el ticket no tiene que
      // esperar a que se guarden las notificaciones para ver su respuesta.
      // Si algo falla aquí, no afecta la creación del ticket, que ya quedó
      // guardada — por eso también va en su propio try/catch, separado del
      // try/catch de la creación.
      try {
        // Avisa al técnico asignado (si quedó alguno, manual o automático).
        // No se notifica a sí mismo si el técnico se autoasignó su propio ticket.
        if (tecnicoAsignado && tecnicoAsignado !== solicitadoPor) {
          await crearNotificacion({
            empresaId: req.user.empresa_id,
            usuarioId: tecnicoAsignado,
            tipo: 'ticket_creado',
            titulo: 'Nuevo ticket asignado',
            mensaje: `Se te asignó el ticket "${titulo}".`,
            ticketId: nuevoTicketId,
          });
        }
        // Confirma al usuario que reportó el ticket (si no fue él mismo
        // quien está viendo la respuesta en este momento, como cuando un
        // técnico crea el ticket a nombre de otra persona).
        if (solicitadoPor !== req.user.id) {
          await crearNotificacion({
            empresaId: req.user.empresa_id,
            usuarioId: solicitadoPor,
            tipo: 'ticket_creado',
            titulo: 'Se creó un ticket a tu nombre',
            mensaje: `Se registró el ticket "${titulo}" a tu nombre.`,
            ticketId: nuevoTicketId,
          });
        }
        // Avisa también a los administradores de la empresa. Antes, NINGÚN
        // punto del sistema le mandaba notificaciones a un administrador
        // (solo al técnico asignado y a quien reportó el ticket) — por eso
        // la pestaña de Notificaciones se veía vacía al entrar como
        // administrador: no es que estuviera rota, es que nunca se había
        // guardado ninguna notificación para ese usuario. Se excluye a
        // quien creó el ticket para no notificarse a sí mismo si fue un
        // administrador quien lo creó.
        const administradores = await pool.query(
          `SELECT id FROM usuarios WHERE empresa_id = $1 AND rol = 'administrador' AND activo = true AND id != $2`,
          [req.user.empresa_id, req.user.id]
        );
        for (const administrador of administradores.rows) {
          await crearNotificacion({
            empresaId: req.user.empresa_id,
            usuarioId: administrador.id,
            tipo: 'ticket_creado',
            titulo: 'Nuevo ticket creado',
            mensaje: `Se creó el ticket "${titulo}".`,
            ticketId: nuevoTicketId,
          });
        }
      } catch (errorNotificacion) {
        console.error('Error creando notificaciones de ticket nuevo:', errorNotificacion);
      }
    } catch (error) {
      console.error(error);
      res.status(500).json({ error: 'No se pudo crear el ticket' });
    }
  }
);

// Actualiza estado y/o asignación de un ticket. Solo técnicos (propio o sin asignar) y administradores.
router.patch(
  '/:id',
  requireRole('tecnico', 'administrador'),
  [
    body('estado').optional().isIn(ESTADOS),
    body('tecnico_asignado').optional({ nullable: true }).isUUID(),
  ],
  obtenerTicketConPermiso,
  async (req, res) => {
    const errors = validationResult(req);
    if (!errors.isEmpty()) {
      return res.status(400).json({ error: errors.array()[0].msg });
    }

    const { estado, tecnico_asignado } = req.body;
    // Se guarda el técnico que tenía el ticket ANTES de este PATCH (viene
    // de obtenerTicketConPermiso, que corrió antes que este handler) para
    // poder comparar "antes vs. después" más abajo y saber si de verdad
    // cambió de técnico, o si tecnico_asignado llegó en el body pero con
    // el mismo valor que ya tenía.
    const tecnicoAnterior = req.ticket.tecnico_asignado;
    const cambios = [];
    const valores = [];

    if (estado) {
      valores.push(estado);
      cambios.push(`estado = $${valores.length}`);
      if (estado === 'En progreso' && !req.ticket.tiempo_respuesta) {
        cambios.push('tiempo_respuesta = now()');
      }
      if (estado === 'Resuelto') {
        cambios.push('tiempo_resolucion = now()');
      }
    }

    if (tecnico_asignado !== undefined) {
      if (req.user.rol === 'tecnico' && tecnico_asignado !== req.user.id) {
        return res.status(403).json({ error: 'Un técnico solo puede autoasignarse un ticket' });
      }
      valores.push(tecnico_asignado);
      cambios.push(`tecnico_asignado = $${valores.length}`);

      // Si el ticket se reasigna ANTES de tener una primera respuesta, el
      // aviso de "SLA por vencer" que ya se le pudo haber mandado al
      // técnico anterior no le sirve de nada al nuevo — se resetea para
      // que, si aplica, el nuevo técnico también reciba su propio aviso
      // (services/sla.js se encarga de mandarlo cuando corresponda).
      if (!req.ticket.tiempo_respuesta) {
        cambios.push('aviso_respuesta_enviado = false');
      }
    }

    if (cambios.length === 0) {
      return res.status(400).json({ error: 'No hay cambios para aplicar' });
    }

    valores.push(req.params.id, req.user.empresa_id);
    try {
      const result = await pool.query(
        `UPDATE tickets SET ${cambios.join(', ')}
         WHERE id = $${valores.length - 1} AND empresa_id = $${valores.length}
         RETURNING *`,
        valores
      );
      const ticketActualizado = result.rows[0];
      res.json(ticketActualizado);

      // ANTES, esta sección solo avisaba a quien reportó el ticket cuando
      // cambiaba de estado, y nunca avisaba a nadie cuando se (re)asignaba
      // un técnico desde aquí (PATCH) — la única notificación de "se te
      // asignó" pasaba en POST / (al crear el ticket), así que un ticket
      // reasignado más tarde nunca le llegaba al nuevo técnico. Esta parte
      // cubre los dos casos que faltaban.
      try {
        // ¿Este PATCH dejó a un técnico DISTINTO del que tenía antes? Si
        // sí, más abajo se le manda a ESE técnico un aviso de "se te
        // asignó" — y por eso, para no mandarle dos avisos por la misma
        // acción, el bloque de "cambió el estado" lo excluye de su propia
        // lista de destinatarios cuando ambas cosas pasan en el mismo PATCH.
        const seAsignoTecnicoNuevo =
          tecnico_asignado !== undefined &&
          ticketActualizado.tecnico_asignado &&
          ticketActualizado.tecnico_asignado !== tecnicoAnterior &&
          ticketActualizado.tecnico_asignado !== req.user.id;

        if (estado) {
          // Un Set en vez de un solo destinatarioId: ahora puede haber
          // HASTA DOS personas interesadas en el cambio de estado (quien
          // reportó el ticket, y el técnico que lo tiene asignado) — un
          // Set evita mandar dos avisos iguales si, por lo que sea,
          // ambos IDs terminaran siendo la misma persona.
          const destinatarios = new Set();
          if (ticketActualizado.solicitado_por !== req.user.id) {
            destinatarios.add(ticketActualizado.solicitado_por);
          }
          if (
            ticketActualizado.tecnico_asignado &&
            ticketActualizado.tecnico_asignado !== req.user.id &&
            !seAsignoTecnicoNuevo
          ) {
            destinatarios.add(ticketActualizado.tecnico_asignado);
          }
          // Los técnicos de apoyo también se enteran del cambio de estado.
          for (const colaboradorId of await idsColaboradores(ticketActualizado.id)) {
            if (colaboradorId !== req.user.id) destinatarios.add(colaboradorId);
          }

          const esResuelto = estado === 'Resuelto';
          for (const usuarioId of destinatarios) {
            await crearNotificacion({
              empresaId: req.user.empresa_id,
              usuarioId,
              tipo: 'ticket_estado',
              titulo: esResuelto ? 'Ticket resuelto' : `El ticket cambió a "${estado}"`,
              mensaje: esResuelto
                ? `El ticket "${ticketActualizado.titulo}" fue marcado como resuelto.`
                : `El ticket "${ticketActualizado.titulo}" ahora está en estado "${estado}".`,
              ticketId: ticketActualizado.id,
            });
          }
        }

        if (seAsignoTecnicoNuevo) {
          await crearNotificacion({
            empresaId: req.user.empresa_id,
            usuarioId: ticketActualizado.tecnico_asignado,
            tipo: 'ticket_creado',
            titulo: 'Se te asignó un ticket',
            mensaje: `Se te asignó el ticket "${ticketActualizado.titulo}".`,
            ticketId: ticketActualizado.id,
          });
        }
      } catch (errorNotificacion) {
        console.error('Error creando notificaciones de actualización de ticket:', errorNotificacion);
      }
    } catch (error) {
      console.error(error);
      res.status(500).json({ error: 'No se pudo actualizar el ticket' });
    }
  }
);

// El usuario que reportó el ticket confirma que la solución sí funcionó.
// Solo se puede validar un ticket que esté 'Resuelto' y que sea tuyo.
router.post('/:id/validar', obtenerTicketConPermiso, async (req, res) => {
  const ticket = req.ticket;

  if (ticket.solicitado_por !== req.user.id) {
    return res.status(403).json({ error: 'Solo quien reportó el ticket puede validarlo' });
  }
  if (ticket.estado !== 'Resuelto') {
    return res.status(400).json({ error: 'Solo se puede validar un ticket que esté Resuelto' });
  }

  try {
    const result = await pool.query(
      `UPDATE tickets SET estado = 'Cerrado', validado_en = now()
       WHERE id = $1 AND empresa_id = $2
       RETURNING *`,
      [req.params.id, req.user.empresa_id]
    );
    res.json(result.rows[0]);
  } catch (error) {
    console.error(error);
    res.status(500).json({ error: 'No se pudo validar el ticket' });
  }
});

// ---------------------------------------------------------------------------
// Comentarios (chat interno del ticket)
// ---------------------------------------------------------------------------

router.get('/:id/comentarios', obtenerTicketConPermiso, async (req, res) => {
  try {
    const result = await pool.query(
      // archivo_id / archivo_mime: si el comentario es una FOTO (columna
      // agregada por scripts/migrarFotos.js), la app la muestra en miniatura.
      `SELECT c.id, c.mensaje, c.creado_en, c.usuario_id, u.nombre AS usuario_nombre, u.rol AS usuario_rol,
              c.archivo_id, a.mime_type AS archivo_mime
       FROM ticket_comentarios c
       JOIN usuarios u ON u.id = c.usuario_id
       LEFT JOIN ticket_archivos a ON a.id = c.archivo_id
       WHERE c.ticket_id = $1
       ORDER BY c.creado_en ASC`,
      [req.params.id]
    );
    res.json(result.rows);
  } catch (error) {
    console.error(error);
    res.status(500).json({ error: 'No se pudieron obtener los comentarios' });
  }
});

router.post(
  '/:id/comentarios',
  [body('mensaje').trim().isLength({ min: 1, max: 2000 }).withMessage('El mensaje no puede estar vacío')],
  obtenerTicketConPermiso,
  async (req, res) => {
    const errors = validationResult(req);
    if (!errors.isEmpty()) {
      return res.status(400).json({ error: errors.array()[0].msg });
    }
    try {
      const result = await pool.query(
        `INSERT INTO ticket_comentarios (ticket_id, usuario_id, mensaje)
         VALUES ($1, $2, $3)
         RETURNING id, mensaje, creado_en, usuario_id`,
        [req.params.id, req.user.id, req.body.mensaje]
      );
      res.status(201).json({
        ...result.rows[0],
        usuario_nombre: req.user.nombre,
        usuario_rol: req.user.rol,
      });

      // ANTES esto calculaba UN SOLO "destinatarioId" con un ternario: "si
      // comentó el dueño, avisa al técnico; si no, avisa al dueño" — eso
      // asumía que quien comenta siempre es una de esas dos personas. Pero
      // un administrador también puede comentar sin ser ni el dueño ni el
      // técnico asignado, y en ese caso el ternario caía en el "si no" y
      // solo avisaba al dueño: el técnico asignado nunca se enteraba de un
      // comentario en SU PROPIO ticket. Ahora se arma la lista de "a quién
      // le interesa este ticket" (dueño + técnico asignado, los que
      // existan) y se le avisa a todos MENOS a quien acaba de comentar —
      // así cubre los tres casos (comenta el dueño, comenta el técnico,
      // comenta un administrador) con la misma lógica.
      try {
        const ticket = req.ticket;
        const interesados = new Set();
        if (ticket.solicitado_por) interesados.add(ticket.solicitado_por);
        if (ticket.tecnico_asignado) interesados.add(ticket.tecnico_asignado);
        // Los técnicos de apoyo también reciben aviso de cada comentario.
        for (const colaboradorId of await idsColaboradores(ticket.id)) {
          interesados.add(colaboradorId);
        }
        interesados.delete(req.user.id);

        for (const destinatarioId of interesados) {
          await crearNotificacion({
            empresaId: req.user.empresa_id,
            usuarioId: destinatarioId,
            tipo: 'ticket_comentario',
            titulo: 'Nuevo comentario en un ticket',
            mensaje: `${req.user.nombre} comentó en el ticket "${ticket.titulo}".`,
            ticketId: ticket.id,
            comentario: req.body.mensaje,
            comentarioAutor: req.user.nombre,
          });
        }
      } catch (errorNotificacion) {
        console.error('Error creando notificación de comentario:', errorNotificacion);
      }
    } catch (error) {
      console.error(error);
      res.status(500).json({ error: 'No se pudo enviar el comentario' });
    }
  }
);

// Foto dentro del chat del ticket. Recibe un formulario con el campo
// "archivo" (la imagen) y, opcionalmente, "mensaje" (un texto que la
// acompaña). La foto se guarda como un archivo adjunto más del ticket
// (tabla ticket_archivos) Y como un comentario que apunta a ese archivo,
// así aparece tanto en el chat como en la sección "Archivos adjuntos".
const subidaFotoComentario = crearSubidaImagen((req) => path.join(UPLOADS_DIR, String(req.params.id)), 10);

router.post('/:id/comentarios/foto', obtenerTicketConPermiso, (req, res) => {
  subidaFotoComentario.single('archivo')(req, res, async (err) => {
    if (err) return res.status(400).json({ error: mensajeErrorSubida(err, 10) });
    if (!req.file) return res.status(400).json({ error: 'No se recibió ninguna imagen' });

    const texto = (req.body.mensaje || '').toString().trim().slice(0, 2000) || '📷 Foto';
    try {
      const archivo = await pool.query(
        `INSERT INTO ticket_archivos (ticket_id, usuario_id, nombre_original, nombre_archivo, mime_type, tamanio)
         VALUES ($1, $2, $3, $4, $5, $6) RETURNING id, mime_type`,
        [req.params.id, req.user.id, req.file.originalname, req.file.filename, req.file.mimetype, req.file.size]
      );
      const comentario = await pool.query(
        `INSERT INTO ticket_comentarios (ticket_id, usuario_id, mensaje, archivo_id)
         VALUES ($1, $2, $3, $4)
         RETURNING id, mensaje, creado_en, usuario_id, archivo_id`,
        [req.params.id, req.user.id, texto, archivo.rows[0].id]
      );
      res.status(201).json({
        ...comentario.rows[0],
        archivo_mime: archivo.rows[0].mime_type,
        usuario_nombre: req.user.nombre,
        usuario_rol: req.user.rol,
      });

      // Mismo aviso que un comentario normal (dueño, técnico y colaboradores).
      try {
        const ticket = req.ticket;
        const interesados = new Set();
        if (ticket.solicitado_por) interesados.add(ticket.solicitado_por);
        if (ticket.tecnico_asignado) interesados.add(ticket.tecnico_asignado);
        try {
          for (const id of await idsColaboradores(ticket.id)) interesados.add(id);
        } catch (_) {
          // Si el módulo de ayuda aún no está migrado, se omite sin fallar.
        }
        interesados.delete(req.user.id);
        for (const destinatarioId of interesados) {
          await crearNotificacion({
            empresaId: req.user.empresa_id,
            usuarioId: destinatarioId,
            tipo: 'ticket_comentario',
            titulo: 'Nueva foto en un ticket',
            mensaje: `${req.user.nombre} envió una foto en el ticket "${ticket.titulo}".`,
            ticketId: ticket.id,
            comentario: texto,
            comentarioAutor: req.user.nombre,
          });
        }
      } catch (errorNotificacion) {
        console.error('Error notificando foto de comentario:', errorNotificacion);
      }
    } catch (error) {
      console.error(error);
      res.status(500).json({ error: 'No se pudo enviar la foto' });
    }
  });
});

// ---------------------------------------------------------------------------
// Archivos adjuntos (fotos, documentos)
// ---------------------------------------------------------------------------

router.get('/:id/archivos', obtenerTicketConPermiso, async (req, res) => {
  try {
    const result = await pool.query(
      `SELECT a.id, a.nombre_original, a.mime_type, a.tamanio, a.creado_en, u.nombre AS usuario_nombre
       FROM ticket_archivos a
       JOIN usuarios u ON u.id = a.usuario_id
       WHERE a.ticket_id = $1
       ORDER BY a.creado_en ASC`,
      [req.params.id]
    );
    res.json(result.rows);
  } catch (error) {
    console.error(error);
    res.status(500).json({ error: 'No se pudieron obtener los archivos' });
  }
});

router.post('/:id/archivos', obtenerTicketConPermiso, (req, res) => {
  upload.single('archivo')(req, res, async (err) => {
    if (err) {
      return res.status(400).json({ error: err.message === 'Tipo de archivo no permitido' ? err.message : 'No se pudo subir el archivo (máximo 10 MB)' });
    }
    if (!req.file) {
      return res.status(400).json({ error: 'No se recibió ningún archivo' });
    }
    try {
      const result = await pool.query(
        `INSERT INTO ticket_archivos (ticket_id, usuario_id, nombre_original, nombre_archivo, mime_type, tamanio)
         VALUES ($1, $2, $3, $4, $5, $6)
         RETURNING id, nombre_original, mime_type, tamanio, creado_en`,
        [req.params.id, req.user.id, req.file.originalname, req.file.filename, req.file.mimetype, req.file.size]
      );
      res.status(201).json({ ...result.rows[0], usuario_nombre: req.user.nombre });
    } catch (error) {
      console.error(error);
      res.status(500).json({ error: 'No se pudo registrar el archivo' });
    }
  });
});

router.get('/:id/archivos/:archivoId/descargar', obtenerTicketConPermiso, async (req, res) => {
  try {
    const result = await pool.query(
      `SELECT nombre_original, nombre_archivo, mime_type FROM ticket_archivos WHERE id = $1 AND ticket_id = $2`,
      [req.params.archivoId, req.params.id]
    );
    if (result.rows.length === 0) {
      return res.status(404).json({ error: 'Archivo no encontrado' });
    }
    const archivo = result.rows[0];
    const rutaCompleta = path.join(UPLOADS_DIR, req.params.id, archivo.nombre_archivo);
    if (!fs.existsSync(rutaCompleta)) {
      return res.status(404).json({ error: 'Archivo no encontrado' });
    }
    res.setHeader('Content-Type', archivo.mime_type || 'application/octet-stream');
    res.setHeader('Content-Disposition', `inline; filename="${encodeURIComponent(archivo.nombre_original)}"`);
    res.sendFile(rutaCompleta);
  } catch (error) {
    console.error(error);
    res.status(500).json({ error: 'No se pudo descargar el archivo' });
  }
});

// ===========================================================================
// MÓDULO DE AYUDA ENTRE TÉCNICOS
//
// Flujo completo:
//   1) El técnico asignado (o un colaborador, o un administrador) llama a
//      POST /tickets/:id/ayuda eligiendo a OTRO técnico. Se guarda una
//      fila "pendiente" en ticket_colaboradores y se le notifica.
//   2) El técnico invitado ve sus invitaciones con GET /tickets/ayuda/pendientes
//      y responde con POST /tickets/ayuda/:solicitudId/responder.
//   3) Si acepta, queda como COLABORADOR: obtenerTicketConPermiso lo deja
//      ver, comentar, subir archivos y cambiar el estado del ticket, igual
//      que al técnico asignado.
//   4) DELETE /tickets/:id/colaboradores/:solicitudId quita a un
//      colaborador (o cancela una invitación pendiente).
// ===========================================================================

// Invitaciones de ayuda PENDIENTES del técnico que hace la petición.
router.get('/ayuda/pendientes', requireRole('tecnico'), async (req, res) => {
  try {
    const result = await pool.query(
      `SELECT c.id, c.ticket_id, c.tecnico_id, c.estado, c.mensaje, c.creado_en,
              u.nombre AS tecnico_nombre,
              sol.nombre AS solicitado_por_nombre,
              t.titulo AS ticket_titulo, t.prioridad AS ticket_prioridad, t.estado AS ticket_estado
       FROM ticket_colaboradores c
       JOIN tickets t ON t.id = c.ticket_id
       JOIN usuarios u ON u.id = c.tecnico_id
       JOIN usuarios sol ON sol.id = c.solicitado_por
       WHERE c.tecnico_id = $1 AND c.estado = 'pendiente' AND t.empresa_id = $2
       ORDER BY c.creado_en DESC`,
      [req.user.id, req.user.empresa_id]
    );
    res.json(result.rows);
  } catch (error) {
    console.error(error);
    res.status(500).json({ error: 'No se pudieron obtener las solicitudes de ayuda' });
  }
});

// El técnico invitado acepta o rechaza la invitación.
router.post(
  '/ayuda/:solicitudId/responder',
  requireRole('tecnico'),
  [body('aceptar').isBoolean().withMessage('Debes indicar si aceptas o rechazas')],
  async (req, res) => {
    const errors = validationResult(req);
    if (!errors.isEmpty()) {
      return res.status(400).json({ error: errors.array()[0].msg });
    }
    const aceptar = req.body.aceptar === true || req.body.aceptar === 'true';

    try {
      // Solo se puede responder una invitación PROPIA y que siga pendiente.
      const result = await pool.query(
        `UPDATE ticket_colaboradores c
         SET estado = $1, respondido_en = now()
         FROM tickets t
         WHERE c.id = $2 AND c.tecnico_id = $3 AND c.estado = 'pendiente'
           AND t.id = c.ticket_id AND t.empresa_id = $4
         RETURNING c.*, t.titulo AS ticket_titulo, t.tecnico_asignado`,
        [aceptar ? 'aceptada' : 'rechazada', req.params.solicitudId, req.user.id, req.user.empresa_id]
      );
      if (result.rows.length === 0) {
        return res.status(404).json({ error: 'La solicitud ya no está disponible' });
      }
      const solicitud = result.rows[0];
      res.json(solicitud);

      try {
        // Deja constancia en el chat del ticket de que se unió un técnico
        // de apoyo, para que todos (incluido el usuario) lo vean.
        if (aceptar) {
          await pool.query(
            `INSERT INTO ticket_comentarios (ticket_id, usuario_id, mensaje) VALUES ($1, $2, $3)`,
            [solicitud.ticket_id, req.user.id, `🤝 ${req.user.nombre} se unió al ticket como técnico de apoyo.`]
          );
        }
        // Avisa a quien pidió la ayuda y al técnico asignado (sin repetir).
        const destinatarios = new Set([solicitud.solicitado_por]);
        if (solicitud.tecnico_asignado) destinatarios.add(solicitud.tecnico_asignado);
        destinatarios.delete(req.user.id);
        for (const usuarioId of destinatarios) {
          await crearNotificacion({
            empresaId: req.user.empresa_id,
            usuarioId,
            tipo: 'ayuda_respuesta',
            titulo: aceptar ? 'Aceptaron tu solicitud de ayuda' : 'Rechazaron tu solicitud de ayuda',
            mensaje: aceptar
              ? `${req.user.nombre} se unió al ticket "${solicitud.ticket_titulo}".`
              : `${req.user.nombre} no puede ayudar con el ticket "${solicitud.ticket_titulo}".`,
            ticketId: solicitud.ticket_id,
          });
        }
      } catch (errorNotificacion) {
        console.error('Error notificando respuesta de ayuda:', errorNotificacion);
      }
    } catch (error) {
      console.error(error);
      res.status(500).json({ error: 'No se pudo responder la solicitud' });
    }
  }
);

// Lista el equipo de apoyo de un ticket (aceptados y pendientes).
router.get('/:id/colaboradores', obtenerTicketConPermiso, async (req, res) => {
  try {
    const result = await pool.query(
      `SELECT c.id, c.ticket_id, c.tecnico_id, c.estado, c.mensaje, c.creado_en,
              u.nombre AS tecnico_nombre, sol.nombre AS solicitado_por_nombre
       FROM ticket_colaboradores c
       JOIN usuarios u ON u.id = c.tecnico_id
       JOIN usuarios sol ON sol.id = c.solicitado_por
       WHERE c.ticket_id = $1 AND c.estado IN ('pendiente', 'aceptada')
       ORDER BY c.estado, u.nombre`,
      [req.params.id]
    );
    res.json(result.rows);
  } catch (error) {
    console.error(error);
    res.status(500).json({ error: 'No se pudo obtener el equipo de apoyo' });
  }
});

// Pide ayuda a otro técnico.
router.post(
  '/:id/ayuda',
  requireRole('tecnico', 'administrador'),
  [
    body('tecnico_id').isUUID().withMessage('Debes elegir un técnico'),
    body('mensaje').optional({ nullable: true }).trim().isLength({ max: 500 }).withMessage('El mensaje es muy largo (máximo 500)'),
  ],
  obtenerTicketConPermiso,
  async (req, res) => {
    const errors = validationResult(req);
    if (!errors.isEmpty()) {
      return res.status(400).json({ error: errors.array()[0].msg });
    }
    const ticket = req.ticket;
    const { tecnico_id: tecnicoId } = req.body;
    const mensaje = req.body.mensaje || null;

    // ¿Quién puede pedir ayuda? El técnico asignado, un colaborador ya
    // aceptado o un administrador. Un técnico cualquiera no.
    const puedePedir =
      req.user.rol === 'administrador' || ticket.tecnico_asignado === req.user.id || req.esColaborador;
    if (!puedePedir) {
      return res.status(403).json({ error: 'Solo el técnico asignado o un colaborador puede pedir ayuda' });
    }
    if (['Resuelto', 'Cerrado'].includes(ticket.estado)) {
      return res.status(400).json({ error: 'No se puede pedir ayuda en un ticket resuelto o cerrado' });
    }
    if (tecnicoId === req.user.id) {
      return res.status(400).json({ error: 'No puedes pedirte ayuda a ti mismo' });
    }
    if (tecnicoId === ticket.tecnico_asignado) {
      return res.status(400).json({ error: 'Ese técnico ya es el asignado del ticket' });
    }

    try {
      const tecnicoValido = await pool.query(
        `SELECT id, nombre FROM usuarios WHERE id = $1 AND empresa_id = $2 AND rol = 'tecnico' AND activo = true`,
        [tecnicoId, req.user.empresa_id]
      );
      if (tecnicoValido.rows.length === 0) {
        return res.status(400).json({ error: 'El técnico seleccionado no es válido' });
      }

      const existente = await pool.query(
        `SELECT estado FROM ticket_colaboradores WHERE ticket_id = $1 AND tecnico_id = $2`,
        [ticket.id, tecnicoId]
      );
      const estadoPrevio = existente.rows[0]?.estado;
      if (estadoPrevio === 'pendiente') {
        return res.status(409).json({ error: 'Ese técnico ya tiene una solicitud pendiente en este ticket' });
      }
      if (estadoPrevio === 'aceptada') {
        return res.status(409).json({ error: 'Ese técnico ya colabora en este ticket' });
      }

      // "UPSERT": si ya existía una fila (rechazada o cancelada), se
      // reutiliza volviéndola a 'pendiente'; si no existía, se crea.
      const result = await pool.query(
        `INSERT INTO ticket_colaboradores (ticket_id, tecnico_id, solicitado_por, mensaje)
         VALUES ($1, $2, $3, $4)
         ON CONFLICT (ticket_id, tecnico_id) DO UPDATE
           SET solicitado_por = EXCLUDED.solicitado_por,
               mensaje = EXCLUDED.mensaje,
               estado = 'pendiente',
               creado_en = now(),
               respondido_en = NULL
         RETURNING *`,
        [ticket.id, tecnicoId, req.user.id, mensaje]
      );
      res.status(201).json({
        ...result.rows[0],
        tecnico_nombre: tecnicoValido.rows[0].nombre,
        solicitado_por_nombre: req.user.nombre,
      });

      try {
        await crearNotificacion({
          empresaId: req.user.empresa_id,
          usuarioId: tecnicoId,
          tipo: 'ayuda_solicitada',
          titulo: 'Te pidieron ayuda en un ticket',
          mensaje: `${req.user.nombre} te pide apoyo con el ticket #${ticket.id} "${ticket.titulo}". Respóndele desde la pestaña Tickets.`,
          ticketId: ticket.id,
          comentario: mensaje,
          comentarioAutor: mensaje ? req.user.nombre : null,
        });
      } catch (errorNotificacion) {
        console.error('Error notificando solicitud de ayuda:', errorNotificacion);
      }
    } catch (error) {
      console.error(error);
      res.status(500).json({ error: 'No se pudo enviar la solicitud de ayuda' });
    }
  }
);

// Quita a un colaborador del ticket o cancela una invitación pendiente.
// Puede hacerlo: el técnico asignado, un administrador, quien envió la
// invitación, o el propio colaborador (para "salirse" del ticket).
router.delete('/:id/colaboradores/:solicitudId', obtenerTicketConPermiso, async (req, res) => {
  try {
    const actual = await pool.query(
      `SELECT * FROM ticket_colaboradores WHERE id = $1 AND ticket_id = $2 AND estado IN ('pendiente', 'aceptada')`,
      [req.params.solicitudId, req.params.id]
    );
    if (actual.rows.length === 0) {
      return res.status(404).json({ error: 'Colaborador no encontrado' });
    }
    const fila = actual.rows[0];
    const puedeQuitar =
      req.user.rol === 'administrador' ||
      req.ticket.tecnico_asignado === req.user.id ||
      fila.solicitado_por === req.user.id ||
      fila.tecnico_id === req.user.id;
    if (!puedeQuitar) {
      return res.status(403).json({ error: 'No tienes permiso para quitar a este colaborador' });
    }

    await pool.query(
      `UPDATE ticket_colaboradores SET estado = 'cancelada', respondido_en = now() WHERE id = $1`,
      [fila.id]
    );
    res.json({ ok: true });
  } catch (error) {
    console.error(error);
    res.status(500).json({ error: 'No se pudo quitar al colaborador' });
  }
});

module.exports = router;
