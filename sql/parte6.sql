-- PARTE 6 (version 27). Pegala sola; no depende de las otras.

-- ===== version 27: permisos para la llave de servidor (la usan la funcion de notificaciones y el bot) =====
grant usage on schema public to service_role;
grant select, insert, update, delete on all tables in schema public to service_role;
grant usage, select on all sequences in schema public to service_role;
grant execute on all functions in schema public to service_role;
alter default privileges in schema public grant select, insert, update, delete on tables to service_role;
alter default privileges in schema public grant usage, select on sequences to service_role;
alter default privileges in schema public grant execute on functions to service_role;
