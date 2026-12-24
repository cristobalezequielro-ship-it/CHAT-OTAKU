-- ===== version 31: audios de una vez, limite diario, videos mas chicos, encuesta y herramientas de admin =====
-- Se puede pegar varias veces. No borra ni renombra datos.

-- 1) Fotos Y audios de una sola vez, maximo 20 al dia por persona
create or replace function public.revisar_una_vez() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  new.abierta_en := null;
  if new.una_vez then
    if new.tipo is null or new.tipo not in ('foto', 'audio') or new.archivo is null then
      raise exception 'Solo las fotos y los audios pueden ser de una sola vez';
    end if;
    if (select count(*) from public.privados p
        where p.de = new.de and p.una_vez and p.creado > now() - interval '24 hours') >= 20 then
      raise exception 'Llegaste al límite de 20 mensajes de una sola vez por día';
    end if;
  end if;
  return new;
end $$;

-- 2) Videos y archivos mas chicos (8 MB) en chats privados y publicaciones
update storage.buckets set file_size_limit = 8388608 where id in ('medios', 'privados');

-- 3) Encuesta de animaciones y adornos
create table if not exists public.encuesta_respuestas (
  usuario uuid not null default auth.uid() references auth.users on delete cascade,
  clave text not null check (char_length(clave) between 1 and 60),
  voto text not null check (voto in ('gusta', 'quitar')),
  creado timestamptz not null default now(),
  primary key (usuario, clave)
);
alter table public.encuesta_respuestas enable row level security;
revoke all on public.encuesta_respuestas from anon, authenticated;
grant select, insert, update, delete on public.encuesta_respuestas to service_role;

create or replace function public.encuesta_votar(c text, v text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then raise exception 'Entra primero'; end if;
  if v is null or v = '' then
    delete from public.encuesta_respuestas where usuario = auth.uid() and clave = c;
  else
    insert into public.encuesta_respuestas (usuario, clave, voto) values (auth.uid(), c, v)
    on conflict (usuario, clave) do update set voto = excluded.voto, creado = now();
  end if;
end $$;

create or replace function public.encuesta_mis_votos() returns table (clave text, voto text)
language sql stable security definer set search_path = '' as $$
  select e.clave, e.voto from public.encuesta_respuestas e where e.usuario = auth.uid();
$$;

-- Solo el mega admin ve los resultados: cuantos la quieren, cuantos la quitarian y cuantos la usan hoy
create or replace function public.encuesta_resultados() returns table (clave text, gustan bigint, quitar bigint, usan bigint)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.soy_mega() then raise exception 'Solo el mega admin'; end if;
  return query
  select k.clave,
    (select count(*) from public.encuesta_respuestas e where e.clave = k.clave and e.voto = 'gusta'),
    (select count(*) from public.encuesta_respuestas e where e.clave = k.clave and e.voto = 'quitar'),
    (select count(*) from public.perfiles p
       where 'anim:' || coalesce(p.animacion, '') = k.clave or 'marco:' || coalesce(p.marco, '') = k.clave)
  from (select distinct e.clave from public.encuesta_respuestas e) k
  order by 3 desc, 2 desc;
end $$;

-- 4) Notas internas de admin y ficha completa de un usuario
create table if not exists public.admin_notas (
  id bigint generated always as identity primary key,
  usuario uuid not null references auth.users on delete cascade,
  admin uuid references auth.users on delete set null,
  texto text not null check (char_length(texto) between 1 and 500),
  creado timestamptz not null default now()
);
create index if not exists admin_notas_usuario_idx on public.admin_notas (usuario, creado desc);
alter table public.admin_notas enable row level security;
revoke all on public.admin_notas from anon, authenticated;
grant select, insert, update, delete on public.admin_notas to service_role;

create or replace function public.admin_nota(c text, t text) returns void
language plpgsql security definer set search_path = '' as $$
declare u uuid;
begin
  if not public.soy_admin() then raise exception 'No eres admin'; end if;
  select id into u from public.perfiles where codigo = trim(c);
  if u is null then raise exception 'No existe ese ID'; end if;
  if char_length(trim(coalesce(t, ''))) = 0 then raise exception 'Escribe la nota'; end if;
  insert into public.admin_notas (usuario, admin, texto) values (u, auth.uid(), left(trim(t), 500));
end $$;

create or replace function public.admin_usuario(c text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare u public.perfiles; s public.suspensiones;
begin
  if not public.soy_admin() then raise exception 'No eres admin'; end if;
  select * into u from public.perfiles where codigo = trim(c);
  if not found then raise exception 'No existe ese ID'; end if;
  select * into s from public.suspensiones where usuario = u.id;
  return jsonb_build_object(
    'id', u.id, 'nombre', u.nombre, 'codigo', u.codigo, 'admin', u.admin, 'mega', u.mega,
    'edad', extract(year from age(u.nacimiento))::integer,
    'cuenta_creada', (select a.created_at from auth.users a where a.id = u.id),
    'suspendido_hasta', case when s.usuario is not null and s.hasta > now() then s.hasta end,
    'motivo_suspension', case when s.usuario is not null and s.hasta > now() then s.motivo end,
    'advertencias', (select count(*) from public.advertencias x where x.usuario = u.id),
    'strikes', (select count(*) from public.strikes x where x.usuario = u.id),
    'reportes_recibidos',
      (select count(*) from public.reportes r where r.reportado = u.id)
      + (select count(*) from public.reportes_privado r where r.reportado = u.id)
      + (select count(*) from public.reportes_grupo r where r.reportado = u.id)
      + (select count(*) from public.reportes_perfil r where r.reportado = u.id),
    'reportes_hechos',
      (select count(*) from public.reportes r where r.quien = u.id)
      + (select count(*) from public.reportes_privado r where r.quien = u.id)
      + (select count(*) from public.reportes_grupo r where r.quien = u.id)
      + (select count(*) from public.reportes_perfil r where r.quien = u.id),
    'reportes_falsos', (select count(*) from public.reportes_revisados f where f.quien = u.id and f.accion = 'falso'),
    'cuentas_mismo_celular', (select count(distinct o.usuario) from public.dispositivos m
       join public.dispositivos o on o.huella = m.huella and o.usuario <> m.usuario where m.usuario = u.id),
    'notas', coalesce((select jsonb_agg(jsonb_build_object('texto', n.texto, 'admin', coalesce(a.nombre, '?'), 'creado', n.creado) order by n.creado desc)
       from (select * from public.admin_notas where usuario = u.id order by creado desc limit 30) n
       left join public.perfiles a on a.id = n.admin), '[]'::jsonb),
    'historial', coalesce((select jsonb_agg(jsonb_build_object('accion', h.accion, 'detalle', h.detalle, 'admin', coalesce(a.nombre, '?'), 'creado', h.creado) order by h.creado desc)
       from (select * from public.admin_registro where objetivo = u.id order by creado desc limit 20) h
       left join public.perfiles a on a.id = h.admin), '[]'::jsonb)
  );
end $$;

-- 5) Ban permanente (solo mega): la cuenta y las otras cuentas del mismo celular
create or replace function public.mega_banear(c text, m text) returns integer
language plpgsql security definer set search_path = '' as $$
declare u public.perfiles; n integer := 0; o uuid; motivo text;
begin
  if not public.soy_mega() then raise exception 'Solo el mega admin puede banear'; end if;
  select * into u from public.perfiles where codigo = trim(c);
  if not found then raise exception 'No existe ese ID'; end if;
  if u.admin or u.mega then raise exception 'No se puede banear a un admin'; end if;
  motivo := coalesce(nullif(trim(m), ''), 'Ban permanente');
  insert into public.suspensiones (usuario, hasta, motivo) values (u.id, 'infinity', motivo)
  on conflict (usuario) do update set hasta = 'infinity', motivo = excluded.motivo;
  n := 1;
  for o in
    select distinct x.usuario from public.dispositivos d
    join public.dispositivos x on x.huella = d.huella and x.usuario <> d.usuario
    join public.perfiles p on p.id = x.usuario and not p.admin and not p.mega
    where d.usuario = u.id
  loop
    insert into public.suspensiones (usuario, hasta, motivo) values (o, 'infinity', 'Mismo celular que una cuenta vetada')
    on conflict (usuario) do update set hasta = 'infinity', motivo = excluded.motivo;
    n := n + 1;
  end loop;
  insert into public.admin_registro (admin, accion, objetivo, detalle)
  values (auth.uid(), 'baneó para siempre', u.id, motivo || ' · cuentas: ' || n);
  return n;
end $$;

-- 6) Fotos y audios de una vez de un usuario (solo mega, con motivo, y queda registrado)
create table if not exists public.accesos_mega (
  id bigint generated always as identity primary key,
  admin uuid references auth.users on delete set null,
  archivo text not null,
  motivo text not null,
  creado timestamptz not null default now()
);
alter table public.accesos_mega enable row level security;
revoke all on public.accesos_mega from anon, authenticated;
grant select, insert, update, delete on public.accesos_mega to service_role;

create or replace function public.mega_una_vez(c text) returns table (
  id bigint, creado timestamptz, de_nombre text, para_nombre text, tipo text, abierta_en timestamptz, borrado boolean, reportada boolean)
language plpgsql stable security definer set search_path = '' as $$
declare u uuid;
begin
  if not public.soy_mega() then raise exception 'Solo el mega admin'; end if;
  select p.id into u from public.perfiles p where p.codigo = trim(c);
  if u is null then raise exception 'No existe ese ID'; end if;
  return query
  select m.id, m.creado, a.nombre, b.nombre, m.tipo, m.abierta_en, coalesce(m.borrado, false),
    exists (select 1 from public.reportes_privado r where r.mensaje = m.id)
  from public.privados m
  left join public.perfiles a on a.id = m.de
  left join public.perfiles b on b.id = m.para
  where m.una_vez and (m.de = u or m.para = u)
  order by m.creado desc limit 50;
end $$;

create or replace function public.mega_pedir_archivo(i bigint, motivo text) returns text
language plpgsql security definer set search_path = '' as $$
declare ruta text; de_ uuid;
begin
  if not public.soy_mega() then raise exception 'Solo el mega admin'; end if;
  if char_length(trim(coalesce(motivo, ''))) < 5 then raise exception 'Escribe por qué la quieres ver (mínimo 5 letras)'; end if;
  select archivo, m.de into ruta, de_ from public.privados m where m.id = i and m.una_vez;
  if ruta is null then raise exception 'No existe esa foto o audio'; end if;
  insert into public.accesos_mega (admin, archivo, motivo) values (auth.uid(), ruta, left(trim(motivo), 300));
  insert into public.admin_registro (admin, accion, objetivo, detalle)
  values (auth.uid(), 'vio un archivo de una vez', de_, left(trim(motivo), 300));
  return ruta;
end $$;

-- El archivo solo se puede abrir unos minutos despues de pedirlo (y queda el registro)
drop policy if exists "mega ve archivo pedido" on storage.objects;
create policy "mega ve archivo pedido" on storage.objects for select to authenticated
  using (bucket_id = 'privados' and public.soy_mega() and exists (
    select 1 from public.accesos_mega a
    where a.admin = (select auth.uid()) and a.archivo = storage.objects.name
      and a.creado > now() - interval '5 minutes'));

do $$
declare f text;
begin
  foreach f in array array['encuesta_votar(text, text)', 'encuesta_mis_votos()', 'encuesta_resultados()',
      'admin_nota(text, text)', 'admin_usuario(text)', 'mega_banear(text, text)',
      'mega_una_vez(text)', 'mega_pedir_archivo(bigint, text)'] loop
    execute 'revoke execute on function public.' || f || ' from public';
    execute 'grant execute on function public.' || f || ' to authenticated, service_role';
  end loop;
end $$;
