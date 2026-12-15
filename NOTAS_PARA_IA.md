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
