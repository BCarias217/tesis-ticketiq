# Guion del demo · TicketIQ

Video sin audio de 6:21 en dos actos. Acto 1: de 0:00 a 3:45 (59 %). Acto 2: de 3:45 a 6:21 (41 %).

## Acto 1 · Así lo usa tu cliente

| Tiempo | Se ve | Digo | Demuestra |
|---|---|---|---|
| 0:03 | El técnico inicia sesión con su usuario | Cada persona entra con su propio usuario y TicketIQ le muestra solo lo que le corresponde según su rol | Objetivo 4: prototipo funcional |
| 0:12 | El tablero del técnico con sus tickets, el SLA y los reportes descargables | Al entrar, el técnico ve cuántos tickets tiene abiertos, cuáles están en riesgo de vencer y puede descargar sus informes en PDF o Excel | Objetivo 4: generación de informes |
| 0:44 | El usuario final inicia sesión | Ahora entra el usuario final, la persona de la empresa que necesita ayuda con un problema de tecnología | Objetivo 4: prototipo funcional |
| 0:53 | El usuario conversa con el asistente y reporta su falla | El usuario no llena un formulario largo: le cuenta su problema al asistente con sus palabras y el asistente arma el ticket | Objetivo 4: clasificación inteligente de tickets |
| 1:23 | El técnico registra un ticket con categoría, prioridad, impacto y urgencia, y lo ve en su calendario | El técnico también puede registrar un ticket; queda clasificado según ITIL 4 y aparece en su calendario de actividades | Objetivo 4: calendario de actividades |
| 2:15 | El técnico le pregunta al asistente por sus pendientes | El técnico abre su asistente, que le ofrece preguntas rápidas sobre sus pendientes de hoy, de mañana o de la semana | Objetivo 4: asistente para técnicos |
| 2:29 | El usuario ve su ticket creado en su lista | El ticket que creó el asistente ya aparece en la lista del usuario, con su estado y el técnico que lo atenderá | Objetivo 4: clasificación inteligente de tickets |
| 2:58 | El correo de aviso que recibe el técnico asignado | En cuanto se asigna el ticket, el técnico recibe un correo con el resumen y un botón para abrirlo en TicketIQ | Objetivo 4: notificaciones al técnico |
| 3:09 | El técnico atiende el ticket en la vista de lista y detalle | El técnico trabaja con la lista a la izquierda y el detalle a la derecha, cambia el estado y deja comentarios sin cambiar de pantalla | Objetivo 4: prototipo funcional |

## Acto 2 · Por dentro

| Tiempo | Se ve | Digo | Demuestra |
|---|---|---|---|
| 3:48 | El diagrama de arquitectura cliente-servidor | La aplicación Flutter para web y móvil habla con una API REST en Node.js, que guarda en PostgreSQL y usa IA y correo | Operación: arquitectura y dónde corre |
| 3:55 | El historial de cambios del repositorio público en GitHub | Todo el código del producto está en un repositorio público y cada cambio queda registrado en su historial | Código y entrega: repositorio |
| 4:00 | GitHub Actions con la ejecución del pipeline CI | Cada vez que se sube un cambio, GitHub Actions instala el proyecto y lo revisa de forma automática | Código y entrega: pipeline CI |
| 4:04 | Los pasos del pipeline en verde | El pipeline pasó completo: instaló las dependencias, revisó la sintaxis y corrió las doce pruebas automáticas sin fallar | Código y entrega: pruebas automáticas |
| 4:10 | El código de las pruebas de headers y de fuerza bruta | Estas pruebas comprueban que cada respuesta lleve los headers de seguridad y que al sexto intento se bloquee el acceso | Código y entrega: pruebas automáticas |
| 4:25 | Las pruebas de acceso: sin token 401 y rol sin permiso 403 | Otras pruebas confirman que sin sesión la API responde 401 y que un usuario normal no entra a rutas de administrador | Seguridad: acceso sin permiso bloqueado |
| 4:41 | El middleware que agrega los headers de seguridad | Este middleware agrega HSTS, CSP, X-Content-Type-Options y X-Frame-Options a todas las respuestas de la API | Seguridad: headers |
| 4:49 | El código que limita los intentos de inicio de sesión | Este código cuenta los intentos por dirección y correo, y después de cinco fallos bloquea por quince minutos | Seguridad: ataque de prueba frenado |
| 5:01 | El panel de usuarios del administrador con una cuenta desactivada | El administrador puede desactivar una cuenta; los nombres y correos se ocultaron para proteger los datos | Seguridad: acceso sin permiso bloqueado |
| 5:09 | La cuenta desactivada intenta entrar y el sistema la rechaza | Aunque la contraseña sea correcta, una cuenta desactivada no puede entrar y el sistema le pide contactar al administrador | Seguridad: acceso sin permiso bloqueado |
| 5:25 | Varios intentos con contraseña incorrecta | Simulamos un ataque de fuerza bruta: alguien prueba contraseñas una tras otra sobre la misma cuenta | Seguridad: ataque de prueba frenado |
| 5:41 | El mensaje «Demasiados intentos. Espera 15 minutos» | Al sexto intento el sistema frena el ataque y no deja seguir probando contraseñas durante quince minutos | Seguridad: ataque de prueba frenado |
| 5:53 | Las herramientas del navegador con los headers de la respuesta | En las herramientas del navegador se ve que la respuesta real trae la política CSP, HSTS y los demás headers | Seguridad: headers |
| 6:06 | El archivo .env.example del repositorio | Las claves no están en el código: viven en variables de entorno y el archivo .env real nunca se sube | Seguridad: secretos fuera del código |
| 6:11 | La API publicada en Render responde 401 sin sesión | La API corre en Render con HTTPS y, si alguien la llama sin iniciar sesión, responde que falta el token | Integración y APIs: llamada real a la API |
| 6:16 | La documentación de la API en Swagger | La API está documentada con Swagger, así otro sistema puede conocer sus rutas y conectarse a TicketIQ | Integración y APIs: API documentada |
