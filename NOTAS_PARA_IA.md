# Chat Otaku - notas para quien continúe el proyecto

Dueño: Cristóbal (México, 19, programador principiante, inglés básico). Responder SIEMPRE en español, simple y paso a paso. Siempre decirle exactamente qué pegar y dónde.

## Qué es
App Android (APK, fuera de Play Store) de chat de anime/otaku. Flutter + Supabase. Versión actual: 0.1.16.
- Repo: https://github.com/cristobalezequielro-ship-it/CHAT-OTAKU (privado), rama main.
- No hay Flutter local: el APK se compila en GitHub Actions (.github/workflows/apk.yml) al hacer push (~8 min) y crea un release vN.
- Supabase: https://ftadildzufairflfofqg.supabase.co (la clave publishable va en la app; NUNCA pedir ni guardar la contraseña de la base, el client secret de Google ni las claves secret/service_role).
- Toda la base de datos está en `todo.sql`. Es idempotente: se pega COMPLETO en Supabase > SQL Editor cada vez que hay versión nueva.

## Archivos (lib/)
main.dart (inicio, login Google, pestañas Chat/Perfil), estilo.dart (temas, logo tribal, botones), marcos.dart (marcos de foto), adornos.dart (animaciones de fondo con color), chat.dart (general + privados), conversacion.dart (mensajes, fotos, audio, stickers), privados.dart, stickers.dart, perfil.dart (ver/editar perfil), muro.dart (fotos/videos y comentarios del perfil), recortar.dart (recorte de imágenes), archivos.dart (miniaturas y URLs firmadas), diario.dart (diario con PIN de 4 dígitos, compartible), avisos.dart (notificaciones dentro de la app).

## Hecho hasta v0.1.16
Estilos elegibles (emo neutro por defecto), logo tribal, chat general + privados deslizando, responder deslizando, stickers propios, estrella de seguir, rachas, diario con PIN y compartir, fotos/audio/video en privado con reglas de edad, marcos y animaciones, fondo de perfil recortable, color de animación, 13 animaciones, fotos/videos en perfil (requieren aprobación del admin: Supabase > Table Editor > medios > aprobado = TRUE), comentarios en perfil, avisos, fotos privadas que se ven de una.
Reglas de seguridad: menores de 16 no mandan/reciben archivos privados; sin archivos entre adulto y menor de 18; edad solo visible si 18+; reportes de CP/zoofilia ocultan y suspenden.

## Pendiente
Radio (estaciones de anime + por región, Radio Browser), rediseño del diario (ánimo, clima, título, lugar, fotos grandes, botón flotante), minijuegos, anuncios/tienda/Mercado Pago, panel admin y sistema de 10 reportes = castigo (1 semana, 3 oportunidades, la 3ª permanente), notificaciones push (Firebase), llave de firma fija (hoy hay que desinstalar para actualizar), login nativo de Google, página de descarga.
Lo último (v0.1.16) NO se probó en celular: revisar bugs visuales (recorte, galería, comentarios, animaciones nuevas, transición entre pestañas).

## Cómo trabajar
1. `git pull`, editar, commit, `git push` a main. 2. Esperar el build en la pestaña Actions. 3. Si falla, ver el log (errores típicos de Dart: `num` vs `double`, getters de tema dentro de `const`, casts en ternarios). 4. Si cambia la base, editar todo.sql (idempotente) y avisar al usuario que lo pegue completo.

## v0.1.17 (versión 5)
Agregado: ID público de 8 números (perfiles.codigo, búsqueda por ID), panel de admin dentro de la app (perfiles.admin = true; pendientes de fotos/videos/stickers, alertas, reportes, suspendidos; archivo lib/admin.dart), strikes automáticos (10 personas distintas reportan o bloquean a alguien en 10 min = suspensión de 2 horas + alerta al admin; tablas quejas, strikes, alertas_admin), límites (diario 8 fotos y 2 videos; perfil 4 fotos y 2 videos; archivos máx 15 MB), música compartida por enlace en privados y grupos (lib/musica.dart, oEmbed sin claves), grupos (lib/grupos.dart; tablas grupos, grupo_miembros, grupo_mensajes, reportes_grupo; solo texto/stickers/música; no mezclan mayores y menores de 18; máx 30 personas y 5 grupos creados por persona), pantalla de donaciones (lib/apoyo.dart), teclado se baja al cambiar de pantalla, Fondo reacciona al cambio de tema.
Para hacerse admin: en Supabase SQL Editor: update public.perfiles set admin = true where codigo = 'EL_ID_DE_8_NUMEROS';
Pendiente: aviso al celular del admin (push con Firebase), probar todo en celular.

## v0.1.18 (versión 6)
Música se reproduce dentro de la app (WebView con embed de Spotify/YouTube/SoundCloud/Apple Music, lib/musica.dart). Grupos: se eligen personas de contactos (estrellas + chats) o buscando (lib/buscar.dart ElegirPersonas). Búsqueda por nombre o ID (rpc buscar_personas). Estados en línea/desconectado/no molestar/durmiendo con animación (lib/estado.dart, tabla presencia, latido cada 45 s). Silenciar chats privados (tabla silenciados). Palomitas enviado/entregado/leído en privados (columnas privados.entregado y visto; perfiles.recibos apaga la confirmación de lectura).

## v0.1.19 (versión 7)
Lista de estrellas (toca tu estrella: te dieron / les diste, lib/gente.dart), pantalla Personas con filtro conectados/desconectados (icono de gente en Chat), 7 animaciones nuevas de perfil (estrellas, nieve, código, ecualizador, notas, burbujas, aurora), 7 marcos nuevos (neon, hielo, sakura, orbitas, corona, halo, glitch) y fondo animado de TODA la app elegible en Elegir estilo (solo local, shared_preferences fondo_app).

## v0.1.20 (v8)
- Perfil: Scaffold con fondo sólido (no se ve la animación global).
- Stickers nuevos de la mascota "Oti" (20 PNG, assets/stickers/oti_*.png) al inicio de `stickersApp`.
- Estilo de burbujas (limpia/filo/barra/neón) en Ajustes; guardado en shared_preferences 'burbuja_estilo'.
- lib/actualizar.dart: consulta GitHub releases/latest (repo debe ser público) y muestra banner "Actualizar"; también "Buscar actualización" en Ajustes.
- apk.yml: firma con llave fija si existen los secretos ANDROID_KEYSTORE_BASE64 / _PASSWORD / ANDROID_KEY_ALIAS / _KEY_PASSWORD; notas del release = mensaje del commit.
- (v8) No hay cambios de SQL.

## v0.1.21 (v9)
- Diario: "Olvidé mi contraseña" (la clave está cifrada, no se puede ver): pedir_reinicio_diario → espera 24 h → reiniciar_clave_diario. Notas no se borran. Abrir el diario con la clave correcta cancela el reinicio.
- Animación de entrada de mensajes: solo una vez por mensaje (`_yaAnimados`), curva easeOutCubic 280 ms (antes easeOutBack rebotaba y parecía doble).
- textoError: errores de red se muestran como "Sin conexión...".
- Requiere pegar todo todo.sql de nuevo (sección v9).

## v0.1.22 (v10)
- Temas nuevos: cromo, matecromo, tornasol, aero (Frutiger Aero), vidrio (cristal líquido). `Tema` ahora tiene `degradado` y `lustre` opcionales; `Fondo` los pinta. surface del ThemeData se mezcla con el fondo para que diálogos no sean translúcidos.
- Animaciones nuevas (perfil y fondo de app): cromo, tornasol, vidrio, aero. Color especial `colorTornasol = 1` (cambia de tono solo).
- Marcos nuevos: cromado, tornasol, cristal, aqua.
- todo.sql: los checks viejos de animacion/marco ahora solo se quitan; la lista completa se agrega en la sección v10 (así no falla si ya hay valores nuevos). Hay que pegar todo.sql de nuevo.

## v0.1.25 (v11)
- Borrar mensajes: RPC `borrar_mensaje(t, i)` (propios; admin en chat general). Si el mensaje tiene reportes queda `borrado=true` (se muestra "Mensaje eliminado"). Opción en el menú de mantener presionado.
- País: `perfiles.pais` (código ISO 2 letras), lista en lib/paises.dart, banderita junto a edad/género en el perfil; `perfil_publico` devuelve `pais`.
- Reinicio de contraseña del diario: 15 min (antes 24 h).
- Notas de música 24 h (tabla notas_musica, RPC poner_nota/quitar_nota/notas_activas/admin_quitar_nota), barra en lib/notas.dart arriba de la lista de Privados.
- "X se ha unido": trigger `avisar_nuevo` (after insert en perfiles) inserta mensaje con `sistema=true` en mensajes; la UI lo pinta como etiqueta centrada.
- Estilos pastel claros (rosa, menta, lavacielo, durazno) con `Tema.claro`; ThemeData usa brightness según el tema.
- Modo ligero (`modoLigero`, Ajustes): apaga fondos animados, marcos animados y animación de entrada de mensajes; los controladores se detienen.
- RepaintBoundary por mensaje en la lista.
- Requiere pegar todo.sql de nuevo (sección v11).

## v0.1.27 (v12 + v13)
- Chats privados: mensajes de hasta 2000 letras / 40 renglones (`limite_texto` según tabla); "Ver más" (`TextoLargo`) en burbujas largas; eliminar chat solo para mí (`chats_borrados`, `borrar_chat`, `mis_privados` filtra); guardar stickers ajenos (`stickers_guardados`, `guardar_sticker`, `resolver_sticker` acepta guardados); Sugerencias y bugs (`sugerencias`, pantalla lib/sugerencias.dart, pestaña en admin).
- Aviso animado de mensaje privado (lib/aviso_pv.dart): sustituye a la campana para privados (`avisosNuevos` ya no cuenta tipo 'privado'); no sale si el chat está abierto, silenciado o bloqueado.
- Estilo de perfil: `perfiles.tema_perfil`; al ver un perfil ajeno se aplica su estilo con una pila temporal (`temaTemporal`/`quitarTemaTemporal`, `temaBase`); la pestaña Perfil usa `miTemaPerfil`. Se elige en Editar perfil.
- Notas de música ahora en el perfil (chip pequeño sobre el avatar, lib/notas.dart), con buscador de canciones del catálogo público de Apple (iTunes Search API, preview de 30 s con video_player) — sin pegar enlaces. SQL: `poner_nota(t, ti, ar, po, pr, en)`, `nota_de(u)`.
- Firma: llave cifrada en firma/llave.jks.enc; solo falta el secreto ANDROID_KEYSTORE_PASSWORD correcto.
- Hay que pegar todo.sql de nuevo (secciones v12 y v13).
- v0.1.28: build de prueba para comprobar la firma fija.


## v0.1.29
- todo.sql v14: corregir_nacimiento (1 vez, mismo grupo de edad), tipo 'cancion' en privados (buscador estilo notas), fotos en chat general (bucket 'general', aprobacion admin, solo 16+, 5/dia).

## v0.1.30
- Selector de estilo de perfil al final de Editar perfil, cambia el tema al elegir (temaTemporal 'editar').
- admin_reportes devuelve de_nombre/de_codigo y el mensaje; panel lo muestra. todo.sql seccion v15.

## v0.1.32 (Mundo)
- todo.sql v16: monedas (gratis), reclamar_diario, mascotas_dueno/catalogo, abrir_huevo (70/25/5, repetida=+40), poner_mascota, mascota_de, juegos/partidas (iniciar/terminar_partida validan puntaje), top_semanal, mi_puesto.
- lib/mundo.dart: Mascota (CustomPaint), PantallaMundo, JuegoSaltador, MascotaPerfil (en perfil, abajo derecha). Entrada: Ajustes > Mundo.
- Sin dinero real: premium/Play Billing pendiente (solo mayores de 18, sin cajas con azar pagadas).

## v0.1.33
- Supabase 'Salida en cache' paso 100% del plan gratis: las fotos publicas se bajaban de nuevo cada vez. Ahora cached_network_image (cache en disco) en avatares, fondo de perfil y stickers.

## v0.1.34
- cacheControl 1 año al subir fotos de perfil/grupo/stickers. bot/ (revisar.py): corre en la PC del usuario con service key en bot/.env (gitignored); aprueba solo imagenes claramente limpias (Falconsai nsfw), lo dudoso queda para el admin; nunca borra.

## v0.1.36
- todo.sql v17: juego 'atrapa', enviar_monedas(codigo, n) (1-50, max 50/dia). mundo.dart: JuegoAtrapa, selector de juego, boton regalar monedas. Pendiente: tienda mensual de estilos con monedas gratis, cuidar mascota, mas juegos.

## v0.1.37
- Pestana 'Juegos' (3a pagina del PageView en chat.dart: General, Privados, Juegos) = PantallaMundo(incrustado: true).

## v0.1.38 (Play)
- todo.sql v18: borrar_mi_cuenta, sugerencias tipo 'derechos', 7 animales nuevos, juego 'parejas'. lib/cuenta.dart (borrar cuenta, enlaces privacidad/reglas), JuegoParejas, mas mascotas dibujadas.
- docs/ (privacidad, reglas, borrar-cuenta) para GitHub Pages: reemplazar CORREO_DE_CONTACTO. .github/workflows/play.yml (manual): AAB firmado con la llave de subida, artifact 'chat-otaku-play-aab'.

## v0.1.39
- todo.sql v19: gemas (solo premio top3 semanal: reclamar_premios), catalogo de mascotas con precio (comprar_mascota), kitsune (solo gemas), accesorios (comprar_accesorio/poner_accesorio), mascota_completa, juego 'carriles'. mundo.dart: catalogo, personalizador, JuegoCarriles, MascotaPerfil con accesorios.
- Pendiente: notificaciones push (Firebase), intercambio de mascotas (riesgo estafas/menores), monedas premium de pago.

## v0.1.42
- todo.sql v21 (ajustes_push) y v22: dar_comida, dar_mimo, mascota_completa con animo (cara triste/feliz), insignias_de. Perfil muestra insignias; Mundo: tarjeta 'Cuida a tu mascota'. Edge function enviar-push maneja privados y mensajes(general) y marca entregado.

## v0.1.42
- todo.sql v21 (ajustes_push) y v22: mega admin (perfiles.mega, soy_mega; admin_suspender max 1h para admins normales; mega_poner_admin), advertencias (admin_advertir: 3 en 7h = 72h suspension; mis_advertencias_nuevas), star por comentario ('star'/'stars'/estrella sigue al dueno del perfil). App: foto de perfil ampliable, botones Advertir / Nombrar admin en el panel, aviso de advertencias al abrir.
- Mega admin se pone a mano: update public.perfiles set mega = true, admin = true where codigo = 'ID';

## v0.1.44
- todo.sql v23: dispositivos (hash del Android ID), registrar_dispositivo, trigger revisar_dispositivo_nuevo (perfil nuevo bloqueado si en ese celular hay cuenta suspendida). lib/huella.dart (android_id). Privacidad actualizada.

- sql/parte1.sql (v14-v17) y sql/parte2.sql (v18-v23): lo mismo que el final de todo.sql, en trozos chicos porque el editor de Supabase no deja pegar el archivo completo. Al agregar una version nueva a todo.sql, regenerar/anadir a la ultima parte.

## Version 24 (panel mega admin, reportes nuevos)
- SQL: seccion "version 24" al final de todo.sql y copia en sql/parte3.sql (pegar tras parte1 y parte2). Tablas admin_registro y reportes_revisados; funciones admin_reportes2, admin_reporte_revisado/borrar/falso (falso = 1 min de suspension + advertencia), mega_en_linea (ignora modo), mega_admins, mega_registro. Las acciones de admin (decidir, suspender, levantar, advertir, nombrar admin) dejan registro. Marca mega al ID 43543098.
- App: lib/admin.dart, PanelAdmin con 3 pestañas extra (En linea, Admins, Registro) solo si soy_mega(); Reportes rediseñado con acciones. Perfil: boton Desbloquear.

## Version 26
- SQL (todo.sql seccion version 26 y sql/parte5.sql, tras parte4): reportes.archivo, admin_reportes2 con archivo/bucket (ver fotos de reportes; policy admin solo ve privados reportados), limites (diario 8 publicaciones, stickers 10 propios y 20 guardados), presencia.actividad + poner_actividad/actividades (estado "jugando" 5 min), admin_actuar (silenciar/advertir/strike desde el chat; admins max 60 min, strike solo mega).
- App: responder salta al mensaje original (GlobalKeys + ScrollController), tocar sticker abre opciones, long press en general muestra "sancionar" para admins, diario rediseñado, Atrapa con niveles, Parejas con rondas 12/16/24/32 cartas, ResizeImage en avatares y stickers.

## Versiones 27, 28 y 29 (+ cambios de la app hasta v0.1.59)
- v27 (sql/parte6.sql): grants a service_role (la funcion enviar-push usa la llave nueva sb_secret_ y daba "permission denied for table tokens_push"). v28 (parte7): tabla migraciones, ajustes_push.general por defecto true. v29 (parte8): las canciones de Deezer (dominio dzcdn.net) se permiten en notas_musica y en el trigger preparar_privado (tipo 'cancion').
- Push: supabase/functions/enviar-push (Verify JWT apagado). Dos modos: webhook de base de datos (header x-secreto = secreto WEBHOOK_SECRETO; webhooks notificar_privado en privados y notificar_general en mensajes) y modo "celular" (la app llama a la funcion tras enviar). Las notificaciones llevan etiqueta (tag) por mensaje para no duplicarse.
- Buscador de musica (lib/notas.dart): Apple (MX, US, JP) + Deezer mezclados.
- Imagenes: fotos de perfil/portada/grupo se suben como JPEG (lib/recortar.dart, paquete image); PNG solo si hay transparencia. cached_network_image en la app.
- Reglas del proyecto (no romper): nunca pedir ni guardar secretos; menores de 16 sin fotos/archivos en privado; sin archivos entre adulto y menor de 18; premium/dinero real solo mayores de 18 y despues de Google Play; cajas con monedas gratis y probabilidades visibles; no hay intercambio de mascotas todavia.
- Plan hasta el 31 de diciembre de 2026: ver documento "Plan Chat Otaku hasta el 31 de diciembre" (prueba cerrada de Google Play con 12+ testers 14 dias; config.json remoto para poder volver a Supabase; fotos de una vez; encuesta de animaciones; tienda; intercambio de monedas).

## Version 30 (sql/parte9.sql)
- Solicitudes de mensaje: tabla solicitudes (max 3 mensajes hasta que la otra persona acepte/rechace; responder la acepta), estado_solicitud, responder_solicitud, trigger revisar_solicitud. App: BarraSolicitud (lib/extras.dart, consulta cada 20 s) arriba del chat privado.
- Fotos de una sola vez: privados.una_vez/abierta_en, abrir_una_vez (el receptor tiene 60 s para descargar), el archivo se conserva para reportes (borrar solo marca borrado=true). App: BotonUnaVez y FotoUnaVez en lib/extras.dart.
- Funcion nueva archivo_privado_reportado (NO confundir con archivo_reportado, que es de los medios del muro).
- Minijuego Reflejos (lib/juego_reflejos.dart, clave 'reflejos').

## Pendientes anotados (no hechos aun)
- Poder reportar una foto de una vez aunque el que la mando la borre (hoy el receptor deja de ver el mensaje borrado y no puede reportarlo).
- Audios de una sola vez (mismas reglas que las fotos: edad, estrellas, archivo conservado para reportes).
- Borrado automatico a los 30 dias de fotos/audios de una vez sin reporte pendiente (borrar el archivo con la API de storage, no solo la fila) y limite diario (propuesto 20).
- Buscador en el panel de admin (solo mega) de fotos de una vez por codigo de usuario, con registro de quien las vio.

## v31 (parte10.sql)
- Fotos Y audios de una vez (límite 20/día), reportar mensaje de una vez borrado (botón "Reportar" en el "Mensaje eliminado").
- Límite de archivos 8 MB y videos de 60 s (bucket medios/privados en SQL; cliente en conversacion/muro/diario).
- Encuesta de animaciones/marcos: `lib/encuesta.dart`, RPC encuesta_votar/encuesta_mis_votos/encuesta_resultados (solo mega).
- Admin: pestaña "Usuarios" (`lib/admin_usuarios.dart`): ficha, notas internas, suspender, mega_banear, mega_una_vez + mega_pedir_archivo (motivo obligatorio, queda registrado).
- Pendiente: borrado automático a los 30 días de archivos de una vez; texto de privacidad sobre revisión en casos serios.

## v32 (parte11.sql) economia
- Adornos (animaciones/marcos) con niveles basico/normal/mejor/epico/exclusivo: `adorno_catalogo`, `adorno_dueno`, `adorno_progreso`; RPC adornos_lista, adorno_anuncio, adorno_comprar. Trigger `revisar_adorno` exige tenerlos (mega exento). Ya no se piden estrellas para marcos.
- Anuncios SIMULADOS (`lib/anuncios.dart`, `anunciosReales=false`; `ajustes_app.anuncios_reales='no'`). Al conectar AdMob: poner 'si' y validar en servidor (SSV); entonces los RPC de cliente se bloquean.
- Racha 10,15,20,25,30,40,100 (ciclo de 7); `duplicar_diario()` tras anuncio; anuncio=10 monedas; top semanal `reclamar_premios2()` (300/200/100 monedas, 3 gemas al 1o).
- Pendiente: probar 10 min antes de desbloquear, avisos in-app 2-3/dia, precios de mascotas/accesorios, intercambios, suscripcion escalonada (fase 2, solo >=18 y Play Billing).

## v34+ bot (bot/revisar.py v2)
- Limpieza de archivos con la API de Storage (llave de servicio, solo en la PC): una_vez 7 d, videos 3 d (privados y muro), fotos del chat general fuera de los ultimos 60 mensajes. Lo reportado no se borra.
- Fotos/portadas de perfil sin aprobacion previa; el bot las revisa (>=0.85 quita, >=0.30 avisa en alertas_admin). Falta: lo mismo para fotos de grupo.
- Miniaturas de avatar `<ruta>_s.jpg` (estilo.dart: rutaMini/subirMini/migrarMiMini).

## v35 (parte13.sql) intercambios
- Tablas intercambios/intercambio_items; RPC intercambio_abrir/abierto/estado/mis_cosas/poner/quitar/aceptar/cancelar. Reglas: estrella mutua, mismo grupo de edad, cuentas >3 dias, 5 s desde el ultimo cambio (se reinicia al cambiar), 6 cosas por lado, 5000 monedas max, 10 intercambios/dia, caduca a los 30 min. No se intercambian gemas ni exclusivos ni basicos. UI: lib/intercambio.dart (BarraIntercambio en chat privado).

## v36 (parte14.sql)
- Estilos de perfil (tema_perfil) en adorno_catalogo con tipo 'tema' (clave 'tema:<id>'); trigger revisar_adorno ampliado. perfil.dart muestra candado en animaciones, marcos y estilos no desbloqueados. Si se regala un tema puesto (ic_ejecutar) vuelve a null.

## v37 (0.1.80) regalo de beta, pases, regalos mega, vista previa de bloqueados
- `sql/parte15.sql`: mascotas exclusivas `dragonnegro` y `angel`; `ajustes_app.beta_hasta` (2027-02-28); tabla `pases`; RPC `pase_beta_disponible`, `reclamar_pase_beta(e)`, `mega_regalar_pase(c,n)`, `mega_regalar(c,t,k,n)` (solo mega, c = codigo de 8 digitos, registra en admin_registro).
- `lib/mundo.dart`: especies nuevas + dialogo `regaloBeta()` al abrir Mundo. `lib/admin_usuarios.dart`: boton "Regalar" en la ficha (mega).
- `lib/perfil.dart`: tocar algo con candado abre `bloqueado(clave,...)`: vista previa aplicada localmente + hoja con saldo, barra de anuncios, comprar. `guardar()` ignora lo no desbloqueado (usa orig*).
