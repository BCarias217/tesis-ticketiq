// ============================================================================
// services/correo.js — Envío de notificaciones por correo electrónico
//
// Usa Brevo (antes Sendinblue) como servidor SMTP a través de nodemailer.
// Antes se usaba una cuenta de Gmail directamente, pero Google bloqueó esa
// cuenta por detectar el patrón de envíos automatizados — Brevo es un
// servicio pensado justo para esto (correo transaccional desde una app).
//
// Sigue el mismo espíritu que Firebase en server.js: si las credenciales
// no están configuradas en el .env (SMTP_HOST / SMTP_USER / SMTP_PASS), el
// envío de correos se desactiva solo — el resto del backend sigue
// funcionando exactamente igual, solo se pierde este canal de notificación.
//
// El HTML del correo se arma "a mano" (concatenando strings), sin ninguna
// librería de plantillas — para un correo de este tamaño no hace falta
// una, y así se ve exactamente qué HTML se manda sin una capa de más.
// ============================================================================

const path = require('path');
const nodemailer = require('nodemailer');

let transporter = null;

if (process.env.SMTP_HOST && process.env.SMTP_USER && process.env.SMTP_PASS) {
  // A diferencia de Gmail (que tenía el atajo 'service: gmail'), con Brevo
  // hay que indicar host y puerto explícitamente — son los que aparecen en
  // Brevo bajo Settings → SMTP & API → SMTP. El "login" y la "SMTP key" que
  // Brevo genera NO son el correo/contraseña de tu cuenta de Brevo, son
  // credenciales aparte, pensadas solo para esto.
  transporter = nodemailer.createTransport({
    host: process.env.SMTP_HOST,
    port: Number(process.env.SMTP_PORT) || 587,
    secure: false, // false porque el puerto 587 usa STARTTLS, no TLS directo (eso sería el puerto 465)
    auth: {
      user: process.env.SMTP_USER,
      pass: process.env.SMTP_PASS,
    },
  });
  console.log('Correo electrónico inicializado (Brevo): las notificaciones por email están activas.');
} else {
  console.log('SMTP_HOST/SMTP_USER/SMTP_PASS no configurados en el .env: las notificaciones por email están desactivadas (el resto funciona igual).');
}

// Ruta del logo dentro del propio backend, para adjuntarlo al correo con
// un "cid" (content-id): así el logo se ve siempre, incluso si el cliente
// de correo bloquea imágenes cargadas desde internet — porque en vez de
// apuntar a una URL externa, el logo viaja DENTRO del correo mismo.
const RUTA_LOGO = path.join(__dirname, '..', 'assets', 'logo.png');
const CID_LOGO = 'logo-ticketiq';

const COLORES_ESTADO = {
  Abierto: '#A7AFB2',
  'En progreso': '#FE962C',
  Resuelto: '#16A34A',
  Cerrado: '#6B7280',
};

/** Evita que texto escrito por un usuario (título, comentario, etc.) rompa el HTML del correo. */
function escaparHtml(texto) {
  return String(texto ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

/** Formatea una fecha en la zona horaria de Honduras, igual que formatFecha() en el frontend. */
function formatearFecha(fecha) {
  if (!fecha) return 'Pendiente';
  return new Date(fecha).toLocaleString('es-HN', {
    timeZone: 'America/Tegucigalpa',
    day: '2-digit',
    month: '2-digit',
    year: 'numeric',
    hour: '2-digit',
    minute: '2-digit',
    hour12: false,
  });
}

/**
 * Arma la tabla con los datos del ticket (técnico, fechas, estado). Se
 * omite por completo si no se manda un ticket (por ejemplo, en un aviso
 * que no está ligado a ningún ticket).
 */
function bloqueTicket(ticket) {
  if (!ticket) return '';
  const colorEstado = COLORES_ESTADO[ticket.estado] || '#6B7280';
  const fila = (etiqueta, valorHtml) => `
    <tr>
      <td style="padding:6px 0; color:#6b7280; font-size:12.5px; width:130px; vertical-align:top;">${etiqueta}</td>
      <td style="padding:6px 0; color:#1f2937; font-size:12.5px; font-weight:600;">${valorHtml}</td>
    </tr>`;

  return `
    <table style="width:100%; border-collapse:collapse; margin-top:18px;" cellpadding="0" cellspacing="0">
      ${fila('Ticket', `#${ticket.id} — ${escaparHtml(ticket.titulo)}`)}
      ${fila('Estado', `<span style="background:${colorEstado}22; color:${colorEstado}; padding:2px 10px; border-radius:10px; font-size:11.5px; font-weight:700;">${escaparHtml(ticket.estado)}</span>`)}
      ${fila('Técnico asignado', escaparHtml(ticket.tecnico_nombre || 'Sin asignar'))}
      ${fila('Apertura', formatearFecha(ticket.creado_en))}
      ${fila('Respuesta', formatearFecha(ticket.tiempo_respuesta))}
      ${fila('Resolución', formatearFecha(ticket.tiempo_resolucion))}
    </table>`;
}

/** El recuadro con el último comentario, solo si se mandó uno. */
function bloqueComentario(comentario, comentarioAutor) {
  if (!comentario) return '';
  return `
    <div style="margin-top:18px; background:#F3F4F6; border-left:3px solid #FE962C; padding:12px 14px; border-radius:6px;">
      <p style="margin:0 0 4px 0; font-size:11.5px; font-weight:700; color:#515E66;">${escaparHtml(comentarioAutor || 'Alguien')} comentó:</p>
      <p style="margin:0; font-size:13px; color:#1f2937; line-height:1.4;">${escaparHtml(comentario)}</p>
    </div>`;
}

/**
 * El botón de acción del correo. Por defecto es "Ver en TicketIQ" apuntando
 * a APP_URL (si está configurada). Pero algunos correos (como el de
 * verificación) necesitan su PROPIO botón con su propia URL de un solo uso
 * — para esos casos se puede pasar `url` y `texto` y ganan sobre el default.
 */
function bloqueBoton(url, texto) {
  const urlFinal = url || process.env.APP_URL;
  if (!urlFinal) return '';
  return `
    <div style="text-align:center; margin-top:22px;">
      <a href="${urlFinal}" style="background:#FE962C; color:#ffffff; text-decoration:none; padding:11px 26px; border-radius:8px; font-size:13.5px; font-weight:700; display:inline-block;">${escaparHtml(texto || 'Ver en TicketIQ')}</a>
    </div>`;
}

function construirHtml({ titulo, mensaje, ticket, comentario, comentarioAutor, botonUrl, botonTexto }) {
  return `
    <div style="font-family: Arial, Helvetica, sans-serif; max-width: 480px; margin: 0 auto; background:#ffffff; border:1px solid #e5e7eb; border-radius:12px; overflow:hidden;">
      <div style="background:#515E66; padding:18px 24px; text-align:center;">
        <img src="cid:${CID_LOGO}" alt="TicketIQ" style="height:36px;">
      </div>
      <div style="padding:24px;">
        <h2 style="color:#2563eb; margin:0 0 6px 0; font-size:17px;">${escaparHtml(titulo)}</h2>
        <p style="font-size:14px; line-height:1.5; color:#1f2937; margin:0;">${escaparHtml(mensaje)}</p>
        ${bloqueTicket(ticket)}
        ${bloqueComentario(comentario, comentarioAutor)}
        ${bloqueBoton(botonUrl, botonTexto)}
        <hr style="border:none; border-top:1px solid #e5e7eb; margin:24px 0 12px 0;">
        <p style="font-size:11px; color:#9ca3af; text-align:center; margin:0;">
          Este es un correo automático de TicketIQ, por favor no responda a este mensaje.
        </p>
      </div>
    </div>`;
}

/**
 * Manda una notificación por correo a un destinatario.
 *
 * `ticket` y `comentario`/`comentarioAutor` son opcionales: si no se
 * mandan, esas secciones simplemente no aparecen en el correo (ver las
 * funciones bloque* de arriba).
 *
 * Si el transporter no está configurado (no hay credenciales en el .env),
 * la función simplemente no hace nada y regresa — así quien la llama
 * (crearNotificacion) no tiene que preguntar primero "¿está disponible el
 * correo?", igual que ya pasa con Firebase.
 */
async function enviarCorreo({
  para,
  asunto,
  mensaje,
  ticket = null,
  comentario = null,
  comentarioAutor = null,
  botonUrl = null,
  botonTexto = null,
}) {
  if (!transporter || !para) return;

  await transporter.sendMail({
    from: `"TicketIQ" <${process.env.EMAIL_FROM}>`,
    to: para,
    subject: asunto,
    html: construirHtml({ titulo: asunto, mensaje, ticket, comentario, comentarioAutor, botonUrl, botonTexto }),
    attachments: [
      {
        filename: 'logo.png',
        path: RUTA_LOGO,
        cid: CID_LOGO,
      },
    ],
  });
}

module.exports = { enviarCorreo };
