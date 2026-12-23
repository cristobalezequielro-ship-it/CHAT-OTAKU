-- ===== version 30: solicitudes de mensaje y fotos de una sola vez =====
-- Se puede pegar varias veces. No borra ni renombra datos.

-- 1) SOLICITUDES: maximo 3 mensajes hasta que la otra persona decida
create table if not exists public.solicitudes (
  de uuid not null references auth.users on delete cascade,
  para uuid not null references auth.users on delete cascade,
  estado text not null default 'pendiente' check (estado in ('pendiente', 'aceptada', 'rechazada')),
  enviados integer not null default 0,
  primary key (de, para)
);
alter table public.solicitudes enable row level security;
revoke all on public.solicitudes from anon, authenticated;
grant select, insert, update, delete on public.solicitudes to service_role;

create or replace function public.revisar_solicitud() returns trigger
language plpgsql security definer set search_path = '' as $$
declare s public.solicitudes;
begin
  -- Si la otra persona me escribio primero, al contestar la acepto
  update public.solicitudes set estado = 'aceptada' where de = new.para and para = new.de;
  if found then return new; end if;

  select * into s from public.solicitudes where de = new.de and para = new.para;
  if s.estado = 'rechazada' then raise exception 'Esta persona no aceptó tus mensajes'; end if;
  if s.estado = 'aceptada' then return new; end if;

  -- Chats que ya existian y donde la otra persona ya habia escrito
  if exists (select 1 from public.privados m where m.de = new.para and m.para = new.de) then
    return new;
  end if;

  -- El contador no baja aunque se borren mensajes
  insert into public.solicitudes (de, para, enviados)
  values (new.de, new.para,
    (select count(*) from public.privados m where m.de = new.de and m.para = new.para))
  on conflict (de, para) do nothing;

  update public.solicitudes set enviados = enviados + 1
  where de = new.de and para = new.para and estado = 'pendiente' and enviados < 3;
  if not found then
    raise exception 'Ya mandaste 3 mensajes. Espera a que acepte tu solicitud';
  end if;
  return new;
end $$;
-- Corre despues de preparar_privado (orden alfabetico)
create or replace trigger revisar_solicitud before insert on public.privados
  for each row execute function public.revisar_solicitud();

create or replace function public.estado_solicitud(otro uuid) returns text
language sql stable security definer set search_path = '' as $$
  select case
    when exists (select 1 from public.solicitudes s where s.de = otro and s.para = auth.uid() and s.estado = 'pendiente') then 'recibida'
    when exists (select 1 from public.solicitudes s where s.de = otro and s.para = auth.uid() and s.estado = 'rechazada') then 'rechazaste'
    when exists (select 1 from public.solicitudes s where s.de = auth.uid() and s.para = otro and s.estado = 'pendiente') then 'enviada'
    when exists (select 1 from public.solicitudes s where s.de = auth.uid() and s.para = otro and s.estado = 'rechazada') then 'rechazada'
    else ''
  end;
$$;

create or replace function public.responder_solicitud(otro uuid, aceptar boolean) returns void
language sql security definer set search_path = '' as $$
  update public.solicitudes set estado = case when aceptar then 'aceptada' else 'rechazada' end
  where de = otro and para = auth.uid();
$$;

-- 2) FOTOS DE UNA SOLA VEZ (el archivo se conserva para revisar reportes)
alter table public.privados add column if not exists una_vez boolean not null default false;
alter table public.privados add column if not exists abierta_en timestamptz;
grant insert (una_vez) on public.privados to authenticated;

create or replace function public.revisar_una_vez() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  new.abierta_en := null;
  if new.una_vez and (new.tipo is distinct from 'foto' or new.archivo is null) then
    raise exception 'Solo las fotos pueden ser de una sola vez';
  end if;
  return new;
end $$;
create or replace trigger revisar_una_vez before insert on public.privados
  for each row execute function public.revisar_una_vez();

create or replace function public.abrir_una_vez(i bigint) returns text
language plpgsql security definer set search_path = '' as $$
declare ruta text;
begin
  update public.privados set abierta_en = now()
  where id = i and para = auth.uid() and una_vez and abierta_en is null
    and not oculto and not coalesce(borrado, false) and not public.bloqueo_entre(de, para)
  returning archivo into ruta;
  if ruta is null then raise exception 'Esta foto ya se abrió o ya no está disponible'; end if;
  return ruta;
end $$;

-- Las normales igual que antes. Las de una vez: solo quien la recibe, 60 segundos despues de abrirla
drop policy if exists "ver archivo privado" on storage.objects;
create policy "ver archivo privado" on storage.objects for select to authenticated
  using (bucket_id = 'privados' and exists (select 1 from public.privados m
    where m.archivo = storage.objects.name and not m.oculto
      and (not m.una_vez or (m.para = (select auth.uid()) and not coalesce(m.borrado, false)
           and m.abierta_en > now() - interval '60 seconds'))));

-- El admin solo ve archivos privados que fueron reportados
create or replace function public.archivo_privado_reportado(n text) returns boolean
language sql stable security definer set search_path = '' as $$
  select public.soy_admin() and exists (select 1 from public.reportes_privado r where r.archivo = n);
$$;
drop policy if exists "admin ve privados reportados" on storage.objects;
create policy "admin ve privados reportados" on storage.objects for select to authenticated
  using (bucket_id = 'privados' and public.archivo_privado_reportado(name));

-- Borrar una foto de una vez no elimina el registro: asi todavia se puede reportar
create or replace function public.conservar_una_vez() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if old.una_vez and auth.uid() = old.de and pg_trigger_depth() = 1
     and exists (select 1 from public.perfiles p where p.id = old.de) then
    update public.privados set borrado = true where id = old.id;
    return null;
  end if;
  return old;
end $$;
create or replace trigger conservar_una_vez before delete on public.privados
  for each row execute function public.conservar_una_vez();

do $$
declare f text;
begin
  foreach f in array array['estado_solicitud(uuid)', 'responder_solicitud(uuid, boolean)',
      'abrir_una_vez(bigint)', 'archivo_privado_reportado(text)'] loop
    execute 'revoke execute on function public.' || f || ' from public';
    execute 'grant execute on function public.' || f || ' to authenticated, service_role';
  end loop;
end $$;

-- 3) MINIJUEGO NUEVO: Reflejos
insert into public.juegos (clave, nombre, puntos_por_segundo, max_segundos) values
  ('reflejos', 'Reflejos', 30, 900)
on conflict do nothing;
