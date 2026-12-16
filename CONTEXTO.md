# Proyecto: Chat Otaku
Qué hace: app Android de chat para fans del anime y la cultura otaku: chat general, privados, grupos, perfiles personalizables (fondo, animaciones, marcos), diario con contraseña, stickers propios, música compartida, comentarios, fotos y videos en el perfil.
Usuario objetivo: jóvenes otakus hispanohablantes (México). Hay menores de edad, por eso hay reglas de seguridad estrictas (ver abajo).

Dueño: Cristóbal, 19 años, México, programador principiante, inglés básico. REGLA: responder siempre en español, simple y paso a paso, y decirle exactamente qué pegar y dónde.

# Stack
- Repo GitHub: cristobalezequielro-ship-it/CHAT-OTAKU (privado), rama main, se hace push directo a main.
- Frontend: Flutter (Dart, canal stable). Paquetes: supabase_flutter, image_picker, video_player, shared_preferences, path_provider, record, url_launcher, webview_flutter.
- Backend / API: no hay servidor propio. Todo es Supabase: PostgREST, RPC (funciones SQL), Realtime y Storage.
- Base de datos: Supabase, https://ftadildzufairflfofqg.supabase.co (la clave publishable sb_publishable_WrSiiN3Ny4lBPYemUbSNSQ_jlujrQtu es pública por diseño y va en la app).
- Auth: Supabase Auth con Google OAuth abierto en el navegador y regreso por deep link com.chatotaku.app://login.
- Deploy: no hay Flutter local. GitHub Actions (.github/workflows/apk.yml) compila el APK en cada push (~8 min), crea un release vN y publica chat-otaku-vN.apk. Distribución fuera de Play Store. Cada versión nueva requiere desinstalar la anterior (falta llave de firma fija).

# Estructura de carpetas
- todo.sql: TODA la base de datos (tablas, RLS, triggers, funciones). Es idempotente: se pega COMPLETO en Supabase > SQL Editor en cada versión nueva.
- .github/workflows/apk.yml: compila y publica el APK.
- pubspec.yaml: dependencias y assets (assets/stickers/).
- assets/stickers/: 12 stickers PNG integrados. icono/: íconos de la app.
- lib/main.dart: arranque, inicio de sesión, pestañas Chat y Perfil, latido de presencia, observador que baja el teclado.
- lib/estilo.dart: temas, logo tribal, botones, avatar, fondo, barra, función abrir().
- lib/chat.dart: pantalla Chat (General y Privados deslizando), ajustes, campana de avisos.
- lib/conversacion.dart: motor de mensajes compartido por general, privado y grupo (burbujas, responder, stickers, fotos, audio, música, palomitas).
- lib/privados.dart: lista de privados y grupos, ChatPrivado (silenciar, estado).
- lib/grupos.dart: crear grupo, ChatGrupo, InfoGrupo (admins, miembros, foto).
- lib/perfil.dart: ver y editar perfil. lib/muro.dart: fotos, videos y comentarios del perfil.
- lib/diario.dart: diario con PIN de 4 dígitos, compartible. lib/avisos.dart: notificaciones dentro de la app.
- lib/admin.dart: panel de admin. lib/buscar.dart: buscar personas y elegir varias.
- lib/estado.dart: en línea, no molestar, durmiendo. lib/musica.dart: tarjetas y reproductor de música.
- lib/recortar.dart, archivos.dart, adornos.dart, marcos.dart, stickers.dart, apoyo.dart (donaciones).

# Estado actual (v0.1.18)
- Funciona (compila, probado por el dueño hasta v0.1.17): login con Google, chat general, privados con fotos, audio y video, estrellas y rachas, perfiles con fondo recortable y animaciones con color, diario con PIN y compartir, stickers propios, avisos, panel admin, strikes automáticos, ID de 8 números.
- Recién hecho y SIN probar en celular (v0.1.18): música dentro de la app (WebView), grupos eligiendo contactos, búsqueda por nombre, estados con animación, silenciar chats, palomitas enviado/entregado/leído.
- Pendiente: radio (estaciones de anime y por región con Radio Browser), rediseño del diario (ánimo, clima, título, lugar, fotos grandes), minijuegos, anuncios y tienda (Mercado Pago), notificaciones push (Firebase; hoy el admin ve alertas solo dentro de la app), llave de firma fija, login nativo de Google, página de descarga, reproductor de música que siga sonando mientras chateas, revisar el reporte de "perfil de otra persona se ve feo al cambiar de tema".

# Convenciones
- Dart en español (nombres de variables, clases y textos de la interfaz). Archivos en minúsculas sin guiones.
- Los getters de tema (tema, plata, gris, morado) NO son const: nunca usarlos dentro de una expresión const.
- Errores típicos de CI: `num` asignado a `double`, casts dentro de ternarios (poner paréntesis), const con getters de tema.
- Mensajes de commit terminan con "Co-Authored-By: Claude ..." y "Claude-Session: ..." si lo pide el entorno.
- Variables de entorno: no hay. La URL y la clave publishable están como constantes en lib/main.dart. La versión llega con --dart-define=VERSION.
- NUNCA pedir ni guardar: contraseña de la base, client secret de Google, claves secret o service_role de Supabase.

# Contexto de Supabase
- Tablas: perfiles (nombre, foto, fondo, animacion, color_animacion, marco, color, nacimiento, privados, comentarios, recibos, codigo de 8 números único, admin), mensajes (chat general), privados (de, para, texto, sticker, tipo foto|video|audio|musica, archivo, leido, entregado, visto), grupos, grupo_miembros (rol admin|miembro, leido), grupo_mensajes, seguidores (estrella), bloqueos, silenciados, presencia (visto, modo), avisos y ajustes_avisos, diario, diario_claves, diario_visitas, stickers (aprobado), medios (aprobado), me_gusta, comentarios_perfil, reportes y reportes_privado, reportes_perfil, reportes_medio, reportes_comentario, reportes_grupo, suspensiones, quejas, strikes, alertas_admin.
- Buckets de Storage: fotos (público: avatares, fondos y fotos de grupo), stickers (público), privados (archivos de chats privados), medios (fotos y videos del perfil, privado, solo se ven si están aprobados), diario. Límite de archivo 15 MB.
- RLS: activo en todas las tablas. Las columnas sensibles (codigo, admin, aprobado) no tienen permiso de escritura para usuarios. La mayoría de las escrituras pasan por triggers BEFORE INSERT SECURITY DEFINER que rellenan nombre, color y foto, y validan límites, suspensiones y velocidad. Las acciones de grupo, admin, presencia y búsqueda son funciones RPC SECURITY DEFINER.
- RPC principales: perfil_publico, mis_privados, mis_grupos, miembros_grupo, buscar_personas, contactos, crear_grupo_con, grupo_agregar_usuario, grupo_quitar, grupo_rol, salir_grupo, leer_privado, entregar_privados, latir, poner_modo, estados, medios_de, admin_* (conteo, pendientes, decidir, alertas, reportes, suspendidos, suspender, levantar), soy_admin.
- Reglas de seguridad (NO quitar): menores de 16 no mandan ni reciben fotos o archivos en privado; no hay archivos entre mayores y menores de 18; los grupos no mezclan mayores y menores; la edad solo se muestra si es 18+; reportes de abuso infantil o zoofilia ocultan el contenido y suspenden la cuenta; fotos y videos públicos requieren aprobación del admin; 10 personas distintas que reporten o bloqueen a alguien en 10 min = suspensión automática de 2 horas más alerta al admin.
- Edge Functions: ninguna. Realtime activo en mensajes, privados, grupo_mensajes y avisos.
- Para hacerse admin (en el SQL Editor): update public.perfiles set admin = true where codigo = 'ID_DE_8_NUMEROS';

# Cómo trabajar
1. git pull, editar, commit y push a main. 2. Esperar el build en Actions (o con gh run watch). 3. Si falla, leer el log (gh run view ID --log-failed). 4. Si cambia la base, editar todo.sql (idempotente), probarlo dos veces contra una base local si se puede, y decirle al dueño que lo pegue completo. 5. Decirle siempre el enlace del APK nuevo y que desinstale la versión vieja.

# Código clave
En el repositorio: todo.sql (esquema completo), lib/main.dart (cliente de Supabase y arranque), lib/conversacion.dart (mensajes). Pegar solo el archivo que se vaya a modificar.
