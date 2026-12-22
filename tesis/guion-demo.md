# Guion del demo · TicketIQ

Video sin audio de 6:56 en dos actos. Acto 1: de 0:00 a 3:46 (54 %). Acto 2: de 3:46 a 6:56 (46 %).

## Acto 1 · Así lo usa tu cliente

| Tiempo | Se ve | Digo | Demuestra |
|---|---|---|---|
| 0:06 | El usuario final inicia sesión con su cuenta | Cada persona entra con su propio usuario y TicketIQ le muestra solo lo que le corresponde según su rol | Objetivo 4: prototipo funcional |
| 0:15 | El usuario le cuenta su falla al asistente de IA | El usuario no llena un formulario largo: le cuenta su problema al asistente con sus propias palabras | Objetivo 4: clasificación inteligente de tickets |
| 0:42 | El asistente completa los datos y crea el ticket #20 | El asistente le pide los datos que faltan, clasifica la falla y crea el ticket, que aparece en la lista del usuario con su estado | Objetivo 4: clasificación inteligente de tickets |
| 1:14 | El correo de aviso que recibe el técnico asignado | En cuanto se asigna el ticket, el técnico recibe un correo con el resumen y un botón para abrirlo en TicketIQ | Objetivo 4: notificaciones al técnico |
| 1:26 | El técnico inicia sesión | El técnico entra con su usuario y llega directo a su tablero de trabajo | Objetivo 4: prototipo funcional |
| 1:35 | El tablero del técnico con sus tickets, el SLA y los reportes descargables | En el tablero ve cuántos tickets tiene abiertos, cuáles están por vencer y puede descargar sus informes en PDF o Excel | Objetivo 4: generación de informes |
| 2:07 | El técnico atiende el ticket #20 en la vista de lista y detalle | El técnico trabaja con la lista a la izquierda y el detalle a la derecha, cambia el estado y deja comentarios sin cambiar de pantalla | Objetivo 4: prototipo funcional |
| 2:42 | El técnico registra otro ticket con categoría, prioridad, impacto y urgencia, y lo ve en su calendario | El técnico también puede registrar un ticket; queda clasificado según ITIL 4 y aparece en su calendario de actividades | Objetivo 4: calendario de actividades |
| 3:34 | El técnico abre el asistente para consultar sus pendientes | El técnico abre su asistente, que le ofrece preguntas rápidas sobre sus pendientes de hoy, de mañana o de la semana | Objetivo 4: asistente para técnicos |

## Acto 2 · Por dentro


| Tiempo | Se ve | Digo | Demuestra |
|---|---|---|---|
| 3:49 | El diagrama de arquitectura cliente-servidor | La aplicación Flutter para web y móvil habla con una API REST en Node.js, que guarda en PostgreSQL y usa IA y correo | Operación: arquitectura y dónde corre |
| 3:56 | El historial de cambios del repositorio público en GitHub | Todo el código del producto está en un repositorio público y cada cambio queda registrado en su historial | Código y entrega: repositorio |
| 4:01 | GitHub Actions con la ejecución del pipeline CI | Cada vez que se sube un cambio, GitHub Actions instala el proyecto y lo revisa de forma automática | Código y entrega: pipeline CI |
| 4:05 | Los pasos del pipeline en verde | El pipeline pasó completo: instaló las dependencias, revisó la sintaxis y corrió las doce pruebas automáticas sin fallar | Código y entrega: pruebas automáticas |
| 4:11 | El código de las pruebas de headers y de fuerza bruta | Estas pruebas comprueban que cada respuesta lleve los headers de seguridad y que al sexto intento se bloquee el acceso | Código y entrega: pruebas automáticas |
| 4:26 | Las pruebas de acceso: sin token 401 y rol sin permiso 403 | Otras pruebas confirman que sin sesión la API responde 401 y que un usuario normal no entra a rutas de administrador | Seguridad: acceso sin permiso bloqueado |
| 4:42 | El middleware que agrega los headers de seguridad | Este middleware agrega HSTS, CSP, X-Content-Type-Options y X-Frame-Options a todas las respuestas de la API | Seguridad: headers |
| 4:50 | El código que limita los intentos de inicio de sesión | Este código cuenta los intentos por dirección y correo, y después de cinco fallos bloquea por quince minutos | Seguridad: ataque de prueba frenado |
| 5:02 | El panel de usuarios del administrador con una cuenta desactivada | El administrador puede desactivar una cuenta; los nombres y correos se ocultaron para proteger los datos | Seguridad: acceso sin permiso bloqueado |
| 5:10 | La cuenta desactivada intenta entrar y el sistema la rechaza | Aunque la contraseña sea correcta, una cuenta desactivada no puede entrar y el sistema le pide contactar al administrador | Seguridad: acceso sin permiso bloqueado |
| 5:26 | Varios intentos con contraseña incorrecta | Simulamos un ataque de fuerza bruta: alguien prueba contraseñas una tras otra sobre la misma cuenta | Seguridad: ataque de prueba frenado |
| 5:42 | El mensaje «Demasiados intentos. Espera 15 minutos» | Al sexto intento el sistema frena el ataque y no deja seguir probando contraseñas durante quince minutos | Seguridad: ataque de prueba frenado |
| 5:54 | Las herramientas del navegador con los headers de la respuesta | En las herramientas del navegador se ve que la respuesta real trae la política CSP, HSTS y los demás headers | Seguridad: headers |
| 6:07 | El archivo .env.example del repositorio | Las claves no están en el código: viven en variables de entorno y el archivo .env real nunca se sube | Seguridad: secretos fuera del código |
| 6:12 | La API publicada en Render responde 401 sin sesión | La API corre en Render con HTTPS y, si alguien la llama sin iniciar sesión, responde que falta el token | Integración y APIs: llamada real a la API |
| 6:17 | La documentación de la API en Swagger | La API está documentada con Swagger, así otro sistema puede conocer sus rutas y conectarse a TicketIQ | Integración y APIs: API documentada |
| 6:22 | El panel de Render con el servicio ticketiq-api en estado Live | La API corre en Render y se despliega desde la rama main del repositorio público, y su estado Live indica que está en línea | Operación: dónde corre |
| 6:27 | Las bitácoras (Logs) del servicio en Render | Render guarda la bitácora de la aplicación: cada evento y cada error queda registrado con fecha y hora para poder revisarlo | Operación: bitácoras de errores |
| 6:38 | Las métricas (Metrics) del servicio en Render | En las métricas se monitorea el uso del servicio y el tráfico de red, para detectar caídas o picos de carga a tiempo | Operación: monitoreo |
| 6:47 | El script de respaldo en PowerShell y la lista de respaldos con fecha y hora | El script guarda una copia de la base de datos con pg_dump, con fecha y hora, conserva los últimos siete y se ejecuta a diario con el Programador de tareas de Windows | Operación: respaldos |
