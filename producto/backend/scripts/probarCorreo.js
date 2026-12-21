// ============================================================================
// scripts/probarCorreo.js — Prueba directa del envío de correo (Brevo).
//
// Manda UN correo de prueba con la misma configuración del .env que usa el
// backend y muestra en pantalla el resultado o el error EXACTO del servidor
// SMTP (contraseña mala, remitente no verificado, límite diario, etc.).
//
// Uso (desde la carpeta TicketIQ_Backend):
//   node scripts/probarCorreo.js correo@destino.com
// ============================================================================

require('dotenv').config();
const nodemailer = require('nodemailer');

const destino = process.argv[2];
if (!destino) {
  console.log('Uso: node scripts/probarCorreo.js correo@destino.com');
  process.exit(1);
}

(async () => {
  console.log('SMTP_HOST :', process.env.SMTP_HOST || '(vacío)');
  console.log('SMTP_PORT :', process.env.SMTP_PORT || '(vacío, se usa 587)');
  console.log('SMTP_USER :', process.env.SMTP_USER ? 'configurado' : '(vacío)');
  console.log('SMTP_PASS :', process.env.SMTP_PASS ? 'configurado' : '(vacío)');
  console.log('EMAIL_FROM:', process.env.EMAIL_FROM || '(vacío)');

  const transporter = nodemailer.createTransport({
    host: process.env.SMTP_HOST,
    port: Number(process.env.SMTP_PORT) || 587,
    secure: false,
    auth: { user: process.env.SMTP_USER, pass: process.env.SMTP_PASS },
  });

  try {
    console.log('\n1) Probando conexión e inicio de sesión con el servidor SMTP...');
    await transporter.verify();
    console.log('   OK: el servidor aceptó el usuario y la clave.');

    console.log(`2) Enviando correo de prueba a ${destino}...`);
    const info = await transporter.sendMail({
      from: `"TicketIQ" <${process.env.EMAIL_FROM}>`,
      to: destino,
      subject: 'Prueba de correo de TicketIQ',
      text: 'Si lees esto, el envío de correos de TicketIQ funciona.',
    });
    console.log('   OK: el servidor ACEPTÓ el correo.');
    console.log('   Respuesta:', info.response);
    console.log('   Id del mensaje:', info.messageId);
    console.log('\nSi aun así no llega, revisa Spam y los Logs de Brevo (Transactional → Logs).');
  } catch (error) {
    console.log('\n   ERROR:', error.message);
    if (error.response) console.log('   Respuesta del servidor:', error.response);
    if (error.code) console.log('   Código:', error.code);
  }
})();
