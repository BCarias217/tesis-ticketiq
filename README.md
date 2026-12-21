# Tesis: TicketIQ – Sistema inteligente de clasificación de tickets de soporte

- **Estudiante:** Bryan Aristides Carias Vega
- **Carrera:** Ingeniería en Informática — CEUTEC
- **Ruta:** Proyecto
- **Token de propiedad:** LEARN-CAP-8799746F

## Entregas
- Semana 1: estructura y preliminares (`tesis/documento.docx`)

---

## Producto: TicketIQ

![CI](https://github.com/BCarias217/tesis-ticketiq/actions/workflows/ci.yml/badge.svg)

Sistema de mesa de ayuda con clasificación inteligente de tickets, asistente con IA para técnicos, calendario de SLA, notificaciones (app, push y correo) e informes en PDF y Excel.

| Carpeta | Contenido |
|---|---|
| `producto/backend` | API REST en Node.js + Express + PostgreSQL, Socket.IO, Swagger en `/api-docs` |
| `producto/frontend` | Aplicación Flutter (web y Android) con app shell y vista master-detail |
| `.github/workflows/ci.yml` | Pipeline: instala dependencias, revisa sintaxis y corre las pruebas en cada push |
| `tesis/` | Documento de tesis, presentación final y guion del video demo |

### Cómo correrlo
```bash
# Backend
cd producto/backend
cp .env.example .env      # llenar con tus propios valores
npm ci
npm start                 # http://localhost:4000  ·  documentación: /api-docs

# Pruebas automáticas
npm test

# Frontend
cd producto/frontend
flutter pub get
flutter run -d chrome
```

### Seguridad
- **Secretos fuera del código:** todas las claves van en variables de entorno (`.env`, ignorado por Git). Ver `producto/backend/.env.example`.
- **Headers de seguridad** en todas las respuestas: HSTS, Content-Security-Policy, X-Content-Type-Options y X-Frame-Options (`middleware/seguridad.js`).
- **Control de acceso** con JWT y roles: usuario, técnico y administrador (`middleware/auth.js`).
- **Protección contra fuerza bruta** en el login: máximo 5 intentos por IP y correo cada 15 minutos; después responde 429.
- **Contraseñas** con bcrypt, verificación de correo y recuperación de contraseña con enlace de un solo uso (vence en 1 hora).
- **Consultas parametrizadas** a PostgreSQL (evitan la inyección SQL).
