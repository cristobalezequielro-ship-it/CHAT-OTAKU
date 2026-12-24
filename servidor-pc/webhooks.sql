-- Avisos de notificaciones en el servidor de tu PC.
-- ANTES de pegar: cambia TU_SECRETO por la contrasena que pusiste en WEBHOOK_SECRETO
-- (la misma en los dos). No me la mandes ni la subas a GitHub.
-- Se puede pegar varias veces.

drop trigger if exists notificar_privado on public.privados;
create trigger notificar_privado after insert on public.privados
  for each row execute function supabase_functions.http_request(
    'http://functions:9000/enviar-push', 'POST',
    '{"Content-Type":"application/json","x-secreto":"TU_SECRETO"}', '{}', '5000');

drop trigger if exists notificar_general on public.mensajes;
create trigger notificar_general after insert on public.mensajes
  for each row execute function supabase_functions.http_request(
    'http://functions:9000/enviar-push', 'POST',
    '{"Content-Type":"application/json","x-secreto":"TU_SECRETO"}', '{}', '5000');
