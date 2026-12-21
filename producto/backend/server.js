// ============================================================================
// server.js — Punto de entrada del backend de TicketIQ
// Arma el servidor Express, lo envuelve en un servidor HTTP "de bajo nivel"
// para poder agregarle Socket.IO, inicializa Firebase (si está configurado)
// y arranca el trabajo programado que cierra tickets automáticamente.
// ============================================================================

require('dotenv').config();
const http = require('http');
const express = require('express');
const cors = require('cors');
const jwt = require('jsonwebtoken');
const { Server } = require('socket.io');
const cron = require('node-cron');
const swaggerUi = require('swagger-ui-express');
const swaggerDocument = require('./swagger.json');
const { headersSeguridad } = require('./middleware/seguridad');

const authRoutes = require('./routes/auth');
const usuariosRoutes = require('./routes/usuarios');
const ticketsRoutes = require('./routes/tickets');
const asistenteRoutes = require('./routes/asistente');
const asistenteTecnicoRoutes = require('./routes/asistenteTecnico');
const empresaRoutes = require('./routes/empresa');
const notificacionesRoutes = require('./routes/notificaciones');
const actividadesRoutes = require('./routes/actividades');
const dashboardRoutes = require('./routes/dashboard');
const reportesRoutes = require('./routes/reportes');
const perfilRoutes = require('./routes/perfil');

const notificaciones = require('./services/notificaciones');
const { cerrarTicketsVencidos } = require('./services/cierreAutomatico');
const { avisarProximosAVencer } = require('./services/sla');
const { aplicarMigracionesAutomaticas } = require('./services/migracionesAutomaticas');

const app = express();
// Headers de seguridad (HSTS, CSP, X-Content-Type-Options, X-Frame-Options)
// en TODAS las respuestas. Ver middleware/seguridad.js.
app.disable('x-powered-by');
app.use(headersSeguridad);
app.use(cors());
app.use(express.json());
app.use('/api-docs', swaggerUi.serve, swaggerUi.setup(swaggerDocument));

app.use('/auth', authRoutes);
app.use('/usuarios', usuariosRoutes);
app.use('/tickets', ticketsRoutes);
app.use('/asistente', asistenteRoutes);
app.use('/asistente-tecnico', asistenteTecnicoRoutes);
app.use('/empresa', empresaRoutes);
app.use('/notificaciones', notificacionesRoutes);
app.use('/actividades', actividadesRoutes);
app.use('/dashboard', dashboardRoutes);
// Reportes descargables (PDF / Excel) del Dashboard.
app.use('/reportes', reportesRoutes);
// Foto de perfil de cada usuario.
app.use('/perfil', perfilRoutes);

// Hasta aquí, todo es igual que antes. Lo nuevo empieza aquí abajo:
// en vez de que Express escuche directamente (app.listen), se crea un
// servidor HTTP "de bajo nivel" que envuelve a la app de Express, porque
// Socket.IO necesita ese servidor HTTP crudo para poder "escuchar" además
// las conexiones de WebSocket sobre el mismo puerto.
const httpServer = http.createServer(app);

// Se crea el servidor de Socket.IO sobre ese httpServer. cors aquí es el
// de Socket.IO (independiente del cors() de Express de arriba), porque
// las conexiones de WebSocket pasan por un mecanismo de seguridad del
// navegador distinto al de las peticiones HTTP normales.
const io = new Server(httpServer, {
  cors: { origin: '*' },
});

// Middleware de Socket.IO: se ejecuta ANTES de aceptar cualquier conexión
// nueva, muy parecido en espíritu a authenticateToken de Express, pero
// para WebSockets. El cliente (Flutter) manda su JWT al conectarse
// (socket.io lo permite mandar en "auth"), y aquí se verifica igual que
// en middleware/auth.js.
io.use((socket, next) => {
  const token = socket.handshake.auth?.token;
  if (!token) {
    return next(new Error('Token de autenticación requerido'));
  }
  jwt.verify(token, process.env.JWT_SECRET, (err, payload) => {
    if (err) {
      return next(new Error('Token inválido o expirado'));
    }
    // Igual que req.user en Express, se guarda el usuario decodificado
    // directamente en el objeto socket, para usarlo después.
    socket.user = payload;
    next();
  });
});

// Cuando un cliente se conecta exitosamente (ya pasó el middleware de
// arriba), se le mete a una "sala" con su propio id de usuario. Así,
// para mandarle algo SOLO a él, basta con hacer
// io.to(`usuario:<su-id>`).emit(...) sin importar cuántos otros usuarios
// estén conectados al mismo tiempo — es como su buzón personal.
io.on('connection', (socket) => {
  socket.join(`usuario:${socket.user.id}`);

  socket.on('disconnect', () => {
    // No hace falta hacer nada especial aquí: Socket.IO limpia la sala
    // automáticamente cuando el socket se desconecta.
  });
});

// Se "inyecta" la instancia de io en el servicio de notificaciones, para
// que crearNotificacion() (llamado desde tickets.js, asistente.js, etc.)
// pueda emitir eventos sin que este archivo tenga que saber CUÁNDO se
// crea cada notificación — esa responsabilidad es de cada ruta.
notificaciones.setIO(io);

// Firebase es OPCIONAL: si no configuraste las credenciales todavía
// (FIREBASE_SERVICE_ACCOUNT en el .env), el backend sigue funcionando
// normal, simplemente sin mandar notificaciones push — solo se pierde
// esa parte, nunca se cae el servidor por esto.
if (process.env.FIREBASE_SERVICE_ACCOUNT) {
  try {
    const admin = require('firebase-admin');
    // Desde la versión moderna del SDK, el servicio de mensajería (push)
    // vive en su propio módulo aparte, no colgado del objeto admin.
    const { getMessaging } = require('firebase-admin/messaging');
    // La variable de entorno guarda el JSON completo de la cuenta de
    // servicio de Firebase como texto; aquí se convierte de vuelta a objeto.
    const credenciales = JSON.parse(process.env.FIREBASE_SERVICE_ACCOUNT);
    admin.initializeApp({ credential: admin.cert(credenciales) });
    notificaciones.setFirebaseAdmin(getMessaging());
    console.log('Firebase inicializado: las notificaciones push están activas.');
  } catch (error) {
    console.error('No se pudo inicializar Firebase (revisa FIREBASE_SERVICE_ACCOUNT en tu .env):', error.message);
  }
} else {
  console.log('FIREBASE_SERVICE_ACCOUNT no está configurado: las notificaciones push están desactivadas (el resto funciona igual).');
}

// node-cron programa una tarea que se repite sola, con la misma sintaxis
// que el "cron" de Linux: los 5 campos son minuto, hora, día del mes, mes
// y día de la semana. '*/15 * * * *' significa "cada 15 minutos, sin
// importar la hora/día" (el asterisco significa "cualquier valor").
cron.schedule('*/15 * * * *', () => {
  cerrarTicketsVencidos().catch((error) => {
    console.error('Error en el cierre automático de tickets:', error);
  });
});

// Chequeo del SLA de primera respuesta: cada 5 minutos (más seguido que
// el cierre automático de arriba, porque un ticket Crítico solo da 1 hora
// de plazo — con un chequeo cada 15 minutos el aviso podría salir más
// tarde de lo ideal dentro de esa hora).
cron.schedule('*/5 * * * *', () => {
  avisarProximosAVencer().catch((error) => {
    console.error('Error en el aviso automático de SLA:', error);
  });
});

const port = process.env.PORT || 3000;
// Antes de empezar a recibir peticiones, se asegura de que existan las
// tablas/columnas nuevas (ver services/migracionesAutomaticas.js).
aplicarMigracionesAutomaticas().finally(() => {
  httpServer.listen(port, () => {
    console.log(`Servidor de TicketIQ corriendo en http://localhost:${port}`);
  });
});