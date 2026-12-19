-- PARTE 3 de 3 (version 24). Pega esto DESPUES de parte1 y parte2.

-- ===== version 24: registro de lo que hacen los admins, panel del mega admin, reportes nuevos =====
create table if not exists public.admin_registro (
  id bigint generated always as identity primary key,
  admin uuid,
  accion text not null,
  objetivo uuid,
  detalle text not null default '',
  creado timestamptz not null default now()
);
create index if not exists admin_registro_creado_idx on public.admin_registro (creado desc);
alter table public.admin_registro enable row level security;
revoke all on public.admin_registro from authenticated;

create table if not exists public.reportes_revisados (
  tabla text not null,
  id bigint not null,
  quien uuid,
  admin uuid,
  accion text not null,
  creado timestamptz not null default now(),
  primary key (tabla, id)
);
alter table public.reportes_revisados enable row level security;
revoke all on public.reportes_revisados from authenticated;

-- Las acciones de siempre, ahora dejan registro
create or replace function public.admin_decidir(clase text, i bigint, ok boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare d uuid;
begin
  if not public.soy_admin() then raise exception 'No eres admin'; end if;
  if clase = 'medio' then
    select dueno into d from public.medios where id = i;
    if ok then update public.medios set aprobado = true where id = i;
    else delete from public.medios where id = i; end if;
  elsif clase = 'sticker' then
    select dueno into d from public.stickers where id = i;
    if ok then update public.stickers set aprobado = true where id = i;
    else delete from public.stickers where id = i; end if;
  elsif clase = 'general' then
    select autor into d from public.mensajes where id = i;
    if ok then update public.mensajes set aprobado = true where id = i and archivo is not null;
    else delete from public.mensajes where id = i and not aprobado; end if;
  else
    return;
  end if;
  insert into public.admin_registro (admin, accion, objetivo, detalle)
  values (auth.uid(), case when ok then 'aprobó' else 'borró' end, d, clase);
end $$;

create or replace function public.admin_suspender(c text, horas integer, m text) returns text
language plpgsql security definer set search_path = '' as $$
declare u public.perfiles;
begin
  if not public.soy_admin() then raise exception 'No eres admin'; end if;
  if not public.soy_mega() and (horas <= 0 or horas > 1) then
    raise exception 'Los admins solo pueden suspender hasta 1 hora. Para más tiempo, avisa al mega admin';
  end if;
  select * into u from public.perfiles where codigo = trim(c);
  if not found then raise exception 'No existe ese ID'; end if;
  if u.admin then raise exception 'No puedes suspender a otro admin'; end if;
  insert into public.suspensiones (usuario, hasta, motivo)
  values (u.id, case when horas <= 0 then 'infinity'::timestamptz else now() + make_interval(hours => horas) end,
    coalesce(nullif(trim(m), ''), 'Decisión del admin'))
  on conflict (usuario) do update set hasta = excluded.hasta, motivo = excluded.motivo;
  insert into public.admin_registro (admin, accion, objetivo, detalle)
  values (auth.uid(), 'suspendió', u.id,
    case when horas <= 0 then 'para siempre' else horas || ' h' end || ' · ' || coalesce(nullif(trim(m), ''), 'sin motivo'));
  return u.nombre;
end $$;

create or replace function public.admin_levantar(u uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not public.soy_admin() then raise exception 'No eres admin'; end if;
  delete from public.suspensiones where usuario = u;
  insert into public.admin_registro (admin, accion, objetivo, detalle) values (auth.uid(), 'levantó suspensión', u, '');
end $$;

create or replace function public.mega_poner_admin(c text, valor boolean) returns text
language plpgsql security definer set search_path = '' as $$
declare u public.perfiles;
begin
  if not public.soy_mega() then raise exception 'Solo el mega admin puede hacer eso'; end if;
  select * into u from public.perfiles where codigo = trim(c);
  if not found then raise exception 'No existe ese ID'; end if;
  if u.mega then raise exception 'No se puede cambiar al mega admin'; end if;
  update public.perfiles set admin = valor where id = u.id;
  insert into public.admin_registro (admin, accion, objetivo, detalle)
  values (auth.uid(), case when valor then 'nombró admin' else 'quitó admin' end, u.id, '');
  return u.nombre;
end $$;

create or replace function public.admin_advertir(c text, m text) returns text
language plpgsql security definer set search_path = '' as $$
declare u public.perfiles; n integer;
begin
  if not public.soy_admin() then raise exception 'No eres admin'; end if;
  if char_length(trim(coalesce(m, ''))) < 3 then raise exception 'Escribe el motivo'; end if;
  select * into u from public.perfiles where codigo = trim(c);
  if not found then raise exception 'No existe ese ID'; end if;
  if u.admin then raise exception 'No puedes advertir a otro admin'; end if;
  insert into public.advertencias (usuario, admin, motivo) values (u.id, auth.uid(), left(trim(m), 200));
  insert into public.admin_registro (admin, accion, objetivo, detalle) values (auth.uid(), 'advirtió', u.id, left(trim(m), 200));
  select count(*) into n from public.advertencias where usuario = u.id and creado > now() - interval '7 hours';
  if n >= 3 then
    insert into public.suspensiones (usuario, hasta, motivo)
    values (u.id, now() + interval '72 hours', '3 advertencias seguidas')
    on conflict (usuario) do update set hasta = excluded.hasta, motivo = excluded.motivo;
    insert into public.admin_registro (admin, accion, objetivo, detalle)
    values (null, 'suspensión automática', u.id, '3 advertencias en 7 horas · 72 h');
    return u.nombre || ' llegó a ' || n || ' advertencias y quedó suspendido 72 horas';
  end if;
  return u.nombre || ' tiene ' || n || ' de 3 advertencias (se cuentan las de las últimas 7 horas)';
end $$;

-- Reportes: lista nueva con id, quien reporto y cuantos reportes falsos lleva
drop function if exists public.admin_reportes2(boolean);
create or replace function public.admin_reportes2(solo_pendientes boolean default true)
returns table (tabla text, id bigint, clase text, reportado uuid, quien uuid, nombre text, codigo text,
  de_nombre text, de_codigo text, de_falsos integer, motivo text, texto text, creado timestamptz, revision text)
language sql stable security definer set search_path = '' as $$
  select t.tabla, t.id, t.clase, t.reportado, t.quien, p.nombre, p.codigo, q.nombre, q.codigo,
    (select count(*)::integer from public.reportes_revisados f where f.quien = t.quien and f.accion = 'falso'),
    t.motivo, t.texto, t.creado, v.accion
  from (
    select 'general' as tabla, r.id, 'chat general' as clase, r.quien, r.reportado, r.motivo,
      coalesce(nullif(r.texto, ''), case when r.foto is not null then '[foto]' else '[sticker o archivo]' end) as texto, r.creado
      from public.reportes r
    union all select 'privado', r.id, 'privado', r.quien, r.reportado, r.motivo,
      coalesce(nullif(r.texto, ''), '[sticker o archivo]'), r.creado from public.reportes_privado r
    union all select 'perfil', r.id, 'perfil', r.quien, r.reportado, r.motivo, r.descripcion, r.creado from public.reportes_perfil r
    union all select 'medio', r.id, 'foto/video', r.quien, r.reportado, r.motivo, r.ruta, r.creado from public.reportes_medio r
    union all select 'comentario', r.id, 'comentario', r.quien, r.reportado, r.motivo, r.texto, r.creado from public.reportes_comentario r
    union all select 'grupo', r.id, 'grupo', r.quien, r.reportado, r.motivo, r.texto, r.creado from public.reportes_grupo r
  ) t left join public.perfiles p on p.id = t.reportado
  left join public.perfiles q on q.id = t.quien
  left join public.reportes_revisados v on v.tabla = t.tabla and v.id = t.id
  where public.soy_admin() and (not solo_pendientes or v.id is null)
  order by (v.id is null) desc, t.creado desc
  limit 100;
$$;

-- Quien y a quien de un reporte
create or replace function public.reporte_partes(t text, i bigint, out q uuid, out r uuid, out hay boolean)
language plpgsql security definer set search_path = '' as $$
begin
  hay := false;
  if t = 'general' then select quien, reportado into q, r from public.reportes where id = i;
  elsif t = 'privado' then select quien, reportado into q, r from public.reportes_privado where id = i;
  elsif t = 'perfil' then select quien, reportado into q, r from public.reportes_perfil where id = i;
  elsif t = 'medio' then select quien, reportado into q, r from public.reportes_medio where id = i;
  elsif t = 'comentario' then select quien, reportado into q, r from public.reportes_comentario where id = i;
  elsif t = 'grupo' then select quien, reportado into q, r from public.reportes_grupo where id = i;
  else raise exception 'Reporte desconocido';
  end if;
  hay := found;
end $$;
revoke execute on function public.reporte_partes(text, bigint) from public, anon, authenticated;

create or replace function public.reporte_borrar_fila(t text, i bigint) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if t = 'general' then delete from public.reportes where id = i;
  elsif t = 'privado' then delete from public.reportes_privado where id = i;
  elsif t = 'perfil' then delete from public.reportes_perfil where id = i;
  elsif t = 'medio' then delete from public.reportes_medio where id = i;
  elsif t = 'comentario' then delete from public.reportes_comentario where id = i;
  elsif t = 'grupo' then delete from public.reportes_grupo where id = i;
  end if;
end $$;
revoke execute on function public.reporte_borrar_fila(text, bigint) from public, anon, authenticated;

-- Marcar un reporte como ya revisado (queda guardado, solo sale de "Pendientes")
create or replace function public.admin_reporte_revisado(t text, i bigint, a text) returns void
language plpgsql security definer set search_path = '' as $$
declare x record;
begin
  if not public.soy_admin() then raise exception 'No eres admin'; end if;
  select * into x from public.reporte_partes(t, i);
  if not x.hay then raise exception 'Ese reporte ya no existe'; end if;
  insert into public.reportes_revisados (tabla, id, quien, admin, accion)
  values (t, i, x.q, auth.uid(), left(coalesce(nullif(trim(a), ''), 'revisado'), 30))
  on conflict (tabla, id) do update set accion = excluded.accion, admin = excluded.admin, creado = now();
  insert into public.admin_registro (admin, accion, objetivo, detalle)
  values (auth.uid(), 'revisó reporte', x.r, left(coalesce(a, ''), 30));
end $$;

-- Eliminar un reporte (por ejemplo uno falso)
create or replace function public.admin_reporte_borrar(t text, i bigint) returns void
language plpgsql security definer set search_path = '' as $$
declare x record;
begin
  if not public.soy_admin() then raise exception 'No eres admin'; end if;
  select * into x from public.reporte_partes(t, i);
  if not x.hay then raise exception 'Ese reporte ya no existe'; end if;
  perform public.reporte_borrar_fila(t, i);
  delete from public.reportes_revisados where tabla = t and id = i;
  insert into public.admin_registro (admin, accion, objetivo, detalle)
  values (auth.uid(), 'borró reporte', x.r, 'de ' || coalesce((select codigo from public.perfiles where id = x.q), '?'));
end $$;

-- Reporte falso: se elimina y, si se pide, quien lo hizo recibe 1 minuto de suspension + una advertencia
create or replace function public.admin_reporte_falso(t text, i bigint, sancionar boolean) returns text
language plpgsql security definer set search_path = '' as $$
declare x record; p public.perfiles; msg text := 'Reporte eliminado';
begin
  if not public.soy_admin() then raise exception 'No eres admin'; end if;
  select * into x from public.reporte_partes(t, i);
  if not x.hay then raise exception 'Ese reporte ya no existe'; end if;
  select * into p from public.perfiles where id = x.q;
  if sancionar and found and not p.admin then
    insert into public.suspensiones (usuario, hasta, motivo)
    values (p.id, now() + interval '1 minute', 'Reporte falso')
    on conflict (usuario) do update set
      motivo = case when excluded.hasta > public.suspensiones.hasta then excluded.motivo else public.suspensiones.motivo end,
      hasta = greatest(public.suspensiones.hasta, excluded.hasta);
    msg := public.admin_advertir(p.codigo, 'Reporte falso: usa los reportes solo cuando alguien rompa las reglas');
    msg := p.nombre || ' recibió 1 minuto de suspensión. ' || msg;
  end if;
  insert into public.reportes_revisados (tabla, id, quien, admin, accion)
  values ('falso-' || t, i, x.q, auth.uid(), 'falso')
  on conflict (tabla, id) do nothing;
  perform public.reporte_borrar_fila(t, i);
  delete from public.reportes_revisados where tabla = t and id = i;
  insert into public.admin_registro (admin, accion, objetivo, detalle)
  values (auth.uid(), 'reporte falso', x.q, case when sancionar then 'sancionado 1 min' else 'solo borrado' end);
  return msg;
end $$;

-- Solo el mega admin: quien esta en linea (ignora el modo no molestar / invisible), admins y registro
create or replace function public.mega_en_linea()
returns table (usuario uuid, nombre text, codigo text, modo text, visto timestamptz)
language sql stable security definer set search_path = '' as $$
  select p.id, p.nombre, p.codigo, r.modo, r.visto
  from public.presencia r join public.perfiles p on p.id = r.usuario
  where public.soy_mega() and r.visto > now() - interval '2 minutes'
  order by r.visto desc;
$$;

create or replace function public.mega_admins()
returns table (usuario uuid, nombre text, codigo text, mega boolean)
language sql stable security definer set search_path = '' as $$
  select p.id, p.nombre, p.codigo, p.mega from public.perfiles p
  where p.admin and public.soy_mega()
  order by p.mega desc, p.nombre;
$$;

create or replace function public.mega_registro()
returns table (creado timestamptz, admin_nombre text, admin_codigo text, accion text,
  objetivo_nombre text, objetivo_codigo text, detalle text)
language sql stable security definer set search_path = '' as $$
  select r.creado, a.nombre, a.codigo, r.accion, o.nombre, o.codigo, r.detalle
  from public.admin_registro r
  left join public.perfiles a on a.id = r.admin
  left join public.perfiles o on o.id = r.objetivo
  where public.soy_mega()
  order by r.id desc limit 200;
$$;

do $$
declare f text;
begin
  foreach f in array array['admin_decidir(text, bigint, boolean)', 'admin_suspender(text, integer, text)',
      'admin_levantar(uuid)', 'mega_poner_admin(text, boolean)', 'admin_advertir(text, text)',
      'admin_reportes2(boolean)', 'admin_reporte_revisado(text, bigint, text)', 'admin_reporte_borrar(text, bigint)',
      'admin_reporte_falso(text, bigint, boolean)', 'mega_en_linea()', 'mega_admins()', 'mega_registro()'] loop
    execute 'revoke execute on function public.' || f || ' from public';
    execute 'grant execute on function public.' || f || ' to authenticated';
  end loop;
end $$;

-- El mega admin (ID 43543098)
update public.perfiles set mega = true, admin = true where codigo = '43543098';
