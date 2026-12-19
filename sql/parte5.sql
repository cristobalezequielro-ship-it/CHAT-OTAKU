-- PARTE 5 (version 26). Pega esto DESPUES de parte4.

-- ===== version 26: fotos en reportes, limites (diario 8 publicaciones, stickers), estado "jugando", acciones desde el chat =====
-- Reportes del chat general: guardar tambien el archivo
alter table public.reportes add column if not exists archivo text;
create or replace function public.procesar_reporte() returns trigger
language plpgsql security definer set search_path = '' as $$
declare m public.mensajes;
begin
  select * into m from public.mensajes where id = new.mensaje;
  if not found or m.autor = auth.uid() then raise exception 'No se puede reportar'; end if;
  new.quien := auth.uid();
  new.reportado := m.autor;
  new.texto := m.texto;
  new.foto := m.foto;
  new.sticker := m.sticker;
  new.archivo := m.archivo;
  new.creado := now();
  if new.motivo in ('Contenido sexual', 'Abuso infantil o zoofilia') then
    update public.stickers set aprobado = false where 'c:' || ruta = m.sticker;
    update public.mensajes set oculto = true, texto = '', foto = null, sticker = null where id = m.id;
  end if;
  if new.motivo = 'Abuso infantil o zoofilia' then
    insert into public.suspensiones (usuario, motivo) values (m.autor, 'En revisión')
    on conflict (usuario) do update set hasta = 'infinity', motivo = 'En revisión';
  end if;
  return new;
end $$;

-- Un admin puede ver el archivo privado SOLO si fue reportado
drop policy if exists "admin ve privados reportados" on storage.objects;
create policy "admin ve privados reportados" on storage.objects for select to authenticated
  using (bucket_id = 'privados' and public.soy_admin()
    and exists (select 1 from public.reportes_privado r where r.archivo = storage.objects.name));

-- Lista de reportes con archivo (foto, video o sticker) para verlo
drop function if exists public.admin_reportes2(boolean);
create or replace function public.admin_reportes2(solo_pendientes boolean default true)
returns table (tabla text, id bigint, clase text, reportado uuid, quien uuid, nombre text, codigo text,
  de_nombre text, de_codigo text, de_falsos integer, motivo text, texto text, creado timestamptz, revision text,
  archivo text, bucket text)
language sql stable security definer set search_path = '' as $$
  select t.tabla, t.id, t.clase, t.reportado, t.quien, p.nombre, p.codigo, q.nombre, q.codigo,
    (select count(*)::integer from public.reportes_revisados f where f.quien = t.quien and f.accion = 'falso'),
    t.motivo, t.texto, t.creado, v.accion, t.archivo, t.bucket
  from (
    select 'general' as tabla, r.id, 'chat general' as clase, r.quien, r.reportado, r.motivo,
      coalesce(nullif(r.texto, ''), case when r.archivo is not null then '[foto]' when r.sticker is not null then '[sticker]' else '[archivo]' end) as texto,
      r.creado,
      coalesce(r.archivo, case when r.sticker like 'c:%' then substring(r.sticker from 3) end) as archivo,
      case when r.archivo is not null then 'general' when r.sticker like 'c:%' then 'stickers' end as bucket
      from public.reportes r
    union all select 'privado', r.id, 'privado', r.quien, r.reportado, r.motivo,
      coalesce(nullif(r.texto, ''), case when r.archivo is not null then '[foto o video]' else '[sticker o archivo]' end), r.creado,
      coalesce(r.archivo, case when r.sticker like 'c:%' then substring(r.sticker from 3) end),
      case when r.archivo is not null then 'privados' when r.sticker like 'c:%' then 'stickers' end
      from public.reportes_privado r
    union all select 'perfil', r.id, 'perfil', r.quien, r.reportado, r.motivo, r.descripcion, r.creado, r.foto,
      case when r.foto is not null then 'fotos' end from public.reportes_perfil r
    union all select 'medio', r.id, 'foto/video', r.quien, r.reportado, r.motivo, r.ruta, r.creado, r.ruta,
      case when r.ruta is not null then 'medios' end from public.reportes_medio r
    union all select 'comentario', r.id, 'comentario', r.quien, r.reportado, r.motivo, r.texto, r.creado, null::text, null::text
      from public.reportes_comentario r
    union all select 'grupo', r.id, 'grupo', r.quien, r.reportado, r.motivo, r.texto, r.creado, null::text, null::text
      from public.reportes_grupo r
  ) t left join public.perfiles p on p.id = t.reportado
  left join public.perfiles q on q.id = t.quien
  left join public.reportes_revisados v on v.tabla = t.tabla and v.id = t.id
  where public.soy_admin() and (not solo_pendientes or v.id is null)
  order by (v.id is null) desc, t.creado desc
  limit 100;
$$;
revoke execute on function public.admin_reportes2(boolean) from public;
grant execute on function public.admin_reportes2(boolean) to authenticated;

-- Limites para cuidar el espacio: diario 8 publicaciones en total, stickers 10 propios y 20 guardados
create or replace function public.limite_diario() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if (select count(*) from public.diario where usuario = new.usuario) >= 8 then
    raise exception 'Tu diario permite máximo 8 publicaciones. Borra una para escribir otra';
  end if;
  if new.archivo is not null then
    if new.tipo = 'video' and (select count(*) from public.diario
        where usuario = new.usuario and tipo = 'video' and archivo is not null) >= 2 then
      raise exception 'Máximo 2 videos en el diario';
    end if;
  end if;
  return new;
end $$;

create or replace function public.limite_stickers() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if (select count(*) from public.stickers where dueno = new.dueno) >= 10 then
    raise exception 'Llegaste al límite de 10 stickers';
  end if;
  return new;
end $$;

create or replace function public.guardar_sticker(r text) returns void
language plpgsql security definer set search_path = '' as $$
declare i bigint;
begin
  select id into i from public.stickers where ruta = r and aprobado;
  if not found then raise exception 'Ese sticker no se puede guardar'; end if;
  if (select count(*) from public.stickers_guardados where usuario = auth.uid()) >= 20 then
    raise exception 'Ya tienes 20 stickers guardados. Quita uno para guardar otro';
  end if;
  insert into public.stickers_guardados (usuario, sticker) values (auth.uid(), i)
  on conflict do nothing;
end $$;

-- Estado "jugando": se muestra por 5 minutos en el chat general
alter table public.presencia add column if not exists actividad text;
alter table public.presencia add column if not exists actividad_en timestamptz;

create or replace function public.poner_actividad(a text) returns void
language sql security definer set search_path = '' as $$
  insert into public.presencia (usuario, actividad, actividad_en)
  values (auth.uid(), nullif(left(trim(coalesce(a, '')), 30), ''), case when nullif(trim(coalesce(a, '')), '') is null then null else now() end)
  on conflict (usuario) do update set actividad = excluded.actividad, actividad_en = excluded.actividad_en;
$$;

-- Solo se ve de quien esta en modo normal (no invisible, no molestar ni durmiendo) y no esta bloqueado
create or replace function public.actividades(ids uuid[])
returns table (usuario uuid, actividad text)
language sql stable security definer set search_path = '' as $$
  select p.usuario, p.actividad from public.presencia p
  where p.usuario = any (ids[1:100]) and p.actividad is not null
    and p.actividad_en > now() - interval '5 minutes' and p.modo = 'auto'
    and not public.bloqueo_entre(auth.uid(), p.usuario);
$$;

-- Acciones desde el chat (long press): silenciar (suspender), advertir o strike
-- Admins normales: solo silenciar hasta 60 minutos o advertir. Mega admin: todo.
create or replace function public.admin_actuar(u uuid, accion text, minutos integer, m text) returns text
language plpgsql security definer set search_path = '' as $$
declare p public.perfiles; motivo text; fin timestamptz;
begin
  if not public.soy_admin() then raise exception 'No eres admin'; end if;
  select * into p from public.perfiles where id = u;
  if not found then raise exception 'No existe esa persona'; end if;
  if p.admin then raise exception 'No puedes actuar contra otro admin'; end if;
  motivo := coalesce(nullif(trim(m), ''), 'Decisión del admin');
  if accion = 'advertir' then
    return public.admin_advertir(p.codigo, motivo);
  elsif accion = 'silenciar' then
    if not public.soy_mega() and (minutos <= 0 or minutos > 60) then
      raise exception 'Los admins solo pueden silenciar hasta 60 minutos';
    end if;
    fin := case when minutos <= 0 then 'infinity'::timestamptz else now() + make_interval(mins => minutos) end;
    insert into public.suspensiones (usuario, hasta, motivo) values (p.id, fin, motivo)
    on conflict (usuario) do update set hasta = excluded.hasta, motivo = excluded.motivo;
    insert into public.admin_registro (admin, accion, objetivo, detalle)
    values (auth.uid(), 'silenció', p.id, case when minutos <= 0 then 'para siempre' else minutos || ' min' end || ' · ' || motivo);
    return p.nombre || ' silenciado';
  elsif accion = 'strike' then
    if not public.soy_mega() then raise exception 'Solo el mega admin puede dar strikes'; end if;
    fin := now() + interval '2 hours';
    insert into public.strikes (usuario, motivo, hasta) values (p.id, motivo, fin);
    insert into public.suspensiones (usuario, hasta, motivo) values (p.id, fin, 'Strike: ' || motivo)
    on conflict (usuario) do update set
      motivo = case when public.suspensiones.hasta > excluded.hasta then public.suspensiones.motivo else excluded.motivo end,
      hasta = greatest(public.suspensiones.hasta, excluded.hasta);
    insert into public.admin_registro (admin, accion, objetivo, detalle)
    values (auth.uid(), 'strike', p.id, '2 h · ' || motivo);
    return p.nombre || ' recibió un strike (2 horas)';
  else
    raise exception 'Acción desconocida';
  end if;
end $$;
revoke execute on function public.poner_actividad(text) from public;
grant execute on function public.poner_actividad(text) to authenticated;
revoke execute on function public.actividades(uuid[]) from public;
grant execute on function public.actividades(uuid[]) to authenticated;
revoke execute on function public.admin_actuar(uuid, text, integer, text) from public;
grant execute on function public.admin_actuar(uuid, text, integer, text) to authenticated;
