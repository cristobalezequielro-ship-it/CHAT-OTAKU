create extension if not exists pgcrypto with schema extensions;

-- DIARIO: la contraseña se guarda cifrada y se revisa en el servidor
create table public.diario_claves (
  usuario uuid primary key references auth.users on delete cascade,
  clave text not null,
  fallos integer not null default 0,
  espera timestamptz,
  abierto_hasta timestamptz
);
create table public.diario (
  id bigint generated always as identity primary key,
  usuario uuid not null default auth.uid() references auth.users on delete cascade,
  nota text not null default '' check (char_length(nota) <= 2000),
  tipo text not null default 'nota' check (tipo in ('nota', 'foto', 'video')),
  archivo text check (archivo is null or starts_with(archivo, usuario::text || '/')),
  creado timestamptz not null default now()
);
alter table public.diario_claves enable row level security;
alter table public.diario enable row level security;

create function public.diario_abierto() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.diario_claves where usuario = auth.uid() and abierto_hasta > now());
$$;
create function public.diario_tiene_clave() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.diario_claves where usuario = auth.uid());
$$;
create function public.crear_clave_diario(c text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if char_length(c) < 4 then raise exception 'Usa al menos 4 caracteres'; end if;
  insert into public.diario_claves (usuario, clave)
  values (auth.uid(), extensions.crypt(c, extensions.gen_salt('bf')));
end $$;
create function public.abrir_diario(c text) returns text
language plpgsql security definer set search_path = '' as $$
declare d public.diario_claves;
begin
  select * into d from public.diario_claves where usuario = auth.uid() for update;
  if not found then return 'mal'; end if;
  if d.espera > now() then return 'espera'; end if;
  if extensions.crypt(c, d.clave) = d.clave then
    update public.diario_claves set fallos = 0, espera = null,
      abierto_hasta = now() + interval '15 minutes' where usuario = auth.uid();
    return 'ok';
  end if;
  update public.diario_claves set
    fallos = case when d.fallos >= 4 then 0 else d.fallos + 1 end,
    espera = case when d.fallos >= 4 then now() + interval '5 minutes' end
  where usuario = auth.uid();
  return 'mal';
end $$;
create function public.cerrar_diario() returns void
language sql security definer set search_path = '' as $$
  update public.diario_claves set abierto_hasta = null where usuario = auth.uid();
$$;

create policy "mi diario" on public.diario for all to authenticated
  using (usuario = (select auth.uid()) and public.diario_abierto())
  with check (usuario = (select auth.uid()) and public.diario_abierto());
grant select, delete on public.diario to authenticated;
grant insert (nota, tipo, archivo) on public.diario to authenticated;

create function public.limite_diario() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.archivo is not null and (select count(*) from public.diario
      where usuario = new.usuario and archivo is not null) >= 20 then
    raise exception 'Llegaste al límite de 20 fotos o videos';
  end if;
  return new;
end $$;
create trigger limite_diario before insert on public.diario
  for each row execute function public.limite_diario();

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('diario', 'diario', false, 20971520,
  array['image/jpeg', 'image/png', 'image/webp', 'video/mp4', 'video/quicktime', 'video/webm']);
create policy "archivos de mi diario" on storage.objects for all to authenticated
  using (bucket_id = 'diario' and (storage.foldername(name))[1] = (select auth.uid())::text and public.diario_abierto())
  with check (bucket_id = 'diario' and (storage.foldername(name))[1] = (select auth.uid())::text and public.diario_abierto());

-- MARCOS: se desbloquean con estrellas y el servidor lo revisa
alter table public.perfiles add column marco text not null default 'ninguno'
  check (marco in ('ninguno', 'cromo', 'rgb', 'sangre', 'flamas', 'espinas'));
grant insert (marco), update (marco) on public.perfiles to authenticated;
alter table public.mensajes add column marco text not null default 'ninguno';

create function public.revisar_perfil() returns trigger
language plpgsql security definer set search_path = '' as $$
declare necesita integer;
begin
  if auth.uid() = new.id and exists (select 1 from public.suspensiones s where s.usuario = new.id and s.hasta > now()) then
    raise exception 'Tu cuenta está suspendida';
  end if;
  if tg_op = 'INSERT' or new.marco is distinct from old.marco then
    necesita := case new.marco when 'rgb' then 1 when 'sangre' then 3 when 'flamas' then 5 when 'espinas' then 10 else 0 end;
    if (case when tg_op = 'INSERT' then 0 else new.estrellas end) < necesita then
      raise exception 'Necesitas % estrellas para ese marco', necesita;
    end if;
  end if;
  return new;
end $$;
create trigger revisar_perfil before insert or update on public.perfiles
  for each row execute function public.revisar_perfil();

create function public.poner_marco() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  new.marco := coalesce((select marco from public.perfiles where id = new.autor), 'ninguno');
  return new;
end $$;
create trigger zz_poner_marco before insert on public.mensajes
  for each row execute function public.poner_marco();

drop function public.perfil_publico(uuid);
create function public.perfil_publico(u uuid)
returns table (nombre text, color bigint, foto text, descripcion text, genero text, estrellas integer, marco text, la_sigo boolean)
language sql stable security definer set search_path = '' as $$
  select p.nombre, p.color, p.foto, p.descripcion, p.genero, p.estrellas, p.marco,
    exists (select 1 from public.seguidores s where s.seguidor = auth.uid() and s.seguido = u)
  from public.perfiles p
  where p.id = u and not public.bloqueo_entre(auth.uid(), u);
$$;
revoke execute on function public.perfil_publico(uuid) from public;
grant execute on function public.perfil_publico(uuid) to authenticated;

-- REPORTES DE PERFIL
create table public.reportes_perfil (
  id bigint generated always as identity primary key,
  quien uuid not null default auth.uid() references auth.users on delete cascade,
  reportado uuid not null references auth.users on delete cascade,
  motivo text not null check (motivo in ('Acoso', 'Contenido sexual o porno', 'Insultos', 'Spam', 'Nombre o foto ofensiva', 'Abuso infantil o zoofilia')),
  nombre text,
  foto text,
  descripcion text,
  creado timestamptz not null default now(),
  unique (quien, reportado),
  check (quien <> reportado)
);
alter table public.reportes_perfil enable row level security;
create policy "reportar perfil" on public.reportes_perfil for insert to authenticated
  with check (quien = (select auth.uid()));
grant insert (reportado, motivo) on public.reportes_perfil to authenticated;

create function public.procesar_reporte_perfil() returns trigger
language plpgsql security definer set search_path = '' as $$
declare p public.perfiles;
begin
  select * into p from public.perfiles where id = new.reportado;
  if not found then raise exception 'No se puede reportar'; end if;
  new.quien := auth.uid();
  new.nombre := p.nombre;
  new.foto := p.foto;
  new.descripcion := p.descripcion;
  if new.motivo = 'Abuso infantil o zoofilia' then
    insert into public.suspensiones (usuario, motivo) values (p.id, 'En revisión')
    on conflict (usuario) do update set hasta = 'infinity', motivo = 'En revisión';
  end if;
  if new.motivo in ('Contenido sexual o porno', 'Abuso infantil o zoofilia') then
    update public.perfiles set foto = null, descripcion = '' where id = p.id;
  end if;
  return new;
end $$;
create trigger procesar_reporte_perfil before insert on public.reportes_perfil
  for each row execute function public.procesar_reporte_perfil();
