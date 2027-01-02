-- ===== base_de_datos =====
create table if not exists public.perfiles (
  id uuid primary key references auth.users on delete cascade,
  nombre text not null check (char_length(trim(nombre)) between 1 and 24),
  nacimiento date not null check (nacimiento > '1920-01-01' and nacimiento <= current_date),
  color bigint not null default 4293455093,
  estrellas integer not null default 0
);

alter table public.perfiles enable row level security;

drop policy if exists "ver mi perfil" on public.perfiles;
create policy "ver mi perfil" on public.perfiles
  for select to authenticated using ((select auth.uid()) = id);
drop policy if exists "crear mi perfil" on public.perfiles;
create policy "crear mi perfil" on public.perfiles
  for insert to authenticated with check ((select auth.uid()) = id);
drop policy if exists "editar mi perfil" on public.perfiles;
create policy "editar mi perfil" on public.perfiles
  for update to authenticated
  using ((select auth.uid()) = id) with check ((select auth.uid()) = id);

-- La fecha de nacimiento y las estrellas no se pueden editar desde la app
grant select on public.perfiles to authenticated;
grant insert (id, nombre, nacimiento, color) on public.perfiles to authenticated;
grant update (nombre, color) on public.perfiles to authenticated;

-- ===== actualizacion_perfil =====
alter table public.perfiles
  add column if not exists descripcion text not null default '' check (char_length(descripcion) <= 200),
  add column if not exists genero text not null default 'Prefiero no decir'
    check (genero in ('Hombre', 'Mujer', 'Otro', 'Prefiero no decir')),
  add column if not exists foto text check (foto is null or starts_with(foto, id::text || '/'));

grant insert (descripcion, genero, foto) on public.perfiles to authenticated;
grant update (descripcion, genero, foto) on public.perfiles to authenticated;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('fotos', 'fotos', true, 2097152, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do nothing;

drop policy if exists "subir mi foto" on storage.objects;
create policy "subir mi foto" on storage.objects for insert to authenticated
  with check (bucket_id = 'fotos' and (storage.foldername(name))[1] = (select auth.uid())::text);
drop policy if exists "ver mi foto" on storage.objects;
create policy "ver mi foto" on storage.objects for select to authenticated
  using (bucket_id = 'fotos' and (storage.foldername(name))[1] = (select auth.uid())::text);
drop policy if exists "borrar mi foto" on storage.objects;
create policy "borrar mi foto" on storage.objects for delete to authenticated
  using (bucket_id = 'fotos' and (storage.foldername(name))[1] = (select auth.uid())::text);

-- ===== chat =====
create table if not exists public.suspensiones (
  usuario uuid primary key references auth.users on delete cascade,
  hasta timestamptz not null default 'infinity',
  motivo text not null default ''
);

create table if not exists public.mensajes (
  id bigint generated always as identity primary key,
  autor uuid not null default auth.uid() references auth.users on delete cascade,
  nombre text not null default '',
  color bigint not null default 4293455093,
  foto text,
  texto text not null check (char_length(texto) <= 500),
  oculto boolean not null default false,
  creado timestamptz not null default now()
);
create index if not exists mensajes_autor_creado_idx on public.mensajes (autor, creado);

create table if not exists public.bloqueos (
  quien uuid not null default auth.uid() references auth.users on delete cascade,
  bloqueado uuid not null references auth.users on delete cascade,
  nombre text not null default '',
  primary key (quien, bloqueado)
);

create table if not exists public.reportes (
  id bigint generated always as identity primary key,
  mensaje bigint not null references public.mensajes on delete cascade,
  quien uuid not null default auth.uid() references auth.users on delete cascade,
  reportado uuid,
  motivo text not null check (motivo in ('Insultos', 'Spam', 'Acoso', 'Contenido sexual', 'Abuso infantil o zoofilia')),
  texto text,
  foto text,
  creado timestamptz not null default now(),
  unique (mensaje, quien)
);

alter table public.suspensiones enable row level security;
alter table public.mensajes enable row level security;
alter table public.bloqueos enable row level security;
alter table public.reportes enable row level security;

-- El servidor pone el nombre, color y foto: nadie puede hacerse pasar por otro
create or replace function public.preparar_mensaje() returns trigger
language plpgsql security definer set search_path = '' as $$
declare p public.perfiles;
begin
  new.autor := auth.uid();
  new.creado := now();
  new.oculto := false;
  new.texto := trim(new.texto);
  if new.texto = '' then raise exception 'Escribe algo'; end if;
  if exists (select 1 from public.suspensiones s where s.usuario = new.autor and s.hasta > now()) then
    raise exception 'Tu cuenta está suspendida';
  end if;
  if exists (select 1 from public.mensajes m where m.autor = new.autor and m.creado > now() - interval '1 second') then
    raise exception 'Vas muy rápido, espera un momento';
  end if;
  select * into p from public.perfiles where id = new.autor;
  if not found then raise exception 'Primero guarda tu perfil'; end if;
  new.nombre := p.nombre;
  new.color := p.color;
  new.foto := p.foto;
  return new;
end $$;
create or replace trigger preparar_mensaje before insert on public.mensajes
  for each row execute function public.preparar_mensaje();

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
  new.creado := now();
  if new.motivo in ('Contenido sexual', 'Abuso infantil o zoofilia') then
    update public.mensajes set oculto = true, texto = '', foto = null where id = m.id;
  end if;
  if new.motivo = 'Abuso infantil o zoofilia' then
    insert into public.suspensiones (usuario, motivo) values (m.autor, 'En revisión')
    on conflict (usuario) do update set hasta = 'infinity', motivo = 'En revisión';
  end if;
  return new;
end $$;
create or replace trigger procesar_reporte before insert on public.reportes
  for each row execute function public.procesar_reporte();

drop policy if exists "leer chat" on public.mensajes;
create policy "leer chat" on public.mensajes for select to authenticated using (
  not exists (select 1 from public.bloqueos b
    where b.quien = (select auth.uid()) and b.bloqueado = mensajes.autor));
drop policy if exists "escribir" on public.mensajes;
create policy "escribir" on public.mensajes for insert to authenticated
  with check (autor = (select auth.uid()));
drop policy if exists "mis bloqueos" on public.bloqueos;
create policy "mis bloqueos" on public.bloqueos for all to authenticated
  using (quien = (select auth.uid()))
  with check (quien = (select auth.uid()) and bloqueado <> (select auth.uid()));
drop policy if exists "reportar" on public.reportes;
create policy "reportar" on public.reportes for insert to authenticated
  with check (quien = (select auth.uid()));

grant select on public.mensajes to authenticated;
grant insert (texto) on public.mensajes to authenticated;
grant select, delete on public.bloqueos to authenticated;
grant insert (bloqueado, nombre) on public.bloqueos to authenticated;
grant insert (mensaje, motivo) on public.reportes to authenticated;

do $$ begin
  alter publication supabase_realtime add table public.mensajes;
exception when duplicate_object then null;
end $$;

-- ===== social =====
alter table public.mensajes
  add column if not exists respuesta_a bigint references public.mensajes on delete set null,
  add column if not exists respuesta_nombre text,
  add column if not exists respuesta_texto text;
grant insert (respuesta_a) on public.mensajes to authenticated;

create table if not exists public.seguidores (
  seguidor uuid not null default auth.uid() references auth.users on delete cascade,
  seguido uuid not null references auth.users on delete cascade,
  primary key (seguidor, seguido),
  check (seguidor <> seguido)
);
create table if not exists public.avisos (
  id bigint generated always as identity primary key,
  para uuid not null references auth.users on delete cascade,
  de uuid not null references auth.users on delete cascade,
  tipo text not null check (tipo in ('estrella', 'nombre', 'foto', 'descripcion')),
  nombre text not null,
  leido boolean not null default false,
  creado timestamptz not null default now()
);
create table if not exists public.ajustes_avisos (
  usuario uuid primary key default auth.uid() references auth.users on delete cascade,
  estrella boolean not null default true,
  nombre boolean not null default true,
  foto boolean not null default true,
  descripcion boolean not null default true
);
alter table public.seguidores enable row level security;
alter table public.avisos enable row level security;
alter table public.ajustes_avisos enable row level security;

create or replace function public.bloqueo_entre(a uuid, b uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.bloqueos
    where (quien = a and bloqueado = b) or (quien = b and bloqueado = a));
$$;
revoke execute on function public.bloqueo_entre(uuid, uuid) from public;
grant execute on function public.bloqueo_entre(uuid, uuid) to authenticated;

create or replace function public.quiere_aviso(u uuid, t text) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select case t when 'estrella' then estrella when 'nombre' then nombre
    when 'foto' then foto else descripcion end
    from public.ajustes_avisos where usuario = u), true);
$$;
revoke execute on function public.quiere_aviso(uuid, text) from public;

drop policy if exists "ver a quien sigo" on public.seguidores;
create policy "ver a quien sigo" on public.seguidores for select to authenticated
  using (seguidor = (select auth.uid()));
drop policy if exists "seguir" on public.seguidores;
create policy "seguir" on public.seguidores for insert to authenticated
  with check (seguidor = (select auth.uid()) and not public.bloqueo_entre(seguidor, seguido));
drop policy if exists "dejar de seguir" on public.seguidores;
create policy "dejar de seguir" on public.seguidores for delete to authenticated
  using (seguidor = (select auth.uid()));
drop policy if exists "ver mis avisos" on public.avisos;
create policy "ver mis avisos" on public.avisos for select to authenticated
  using (para = (select auth.uid()));
drop policy if exists "marcar mis avisos" on public.avisos;
create policy "marcar mis avisos" on public.avisos for update to authenticated
  using (para = (select auth.uid())) with check (para = (select auth.uid()));
drop policy if exists "mis ajustes" on public.ajustes_avisos;
create policy "mis ajustes" on public.ajustes_avisos for all to authenticated
  using (usuario = (select auth.uid())) with check (usuario = (select auth.uid()));

grant select, delete on public.seguidores to authenticated;
grant insert (seguido) on public.seguidores to authenticated;
grant select on public.avisos to authenticated;
grant update (leido) on public.avisos to authenticated;
grant select, insert, update on public.ajustes_avisos to authenticated;

create or replace function public.al_seguir() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'DELETE' then
    update public.perfiles set estrellas = greatest(estrellas - 1, 0) where id = old.seguido;
    return old;
  end if;
  update public.perfiles set estrellas = estrellas + 1 where id = new.seguido;
  delete from public.avisos where para = new.seguido and de = new.seguidor and tipo = 'estrella';
  if public.quiere_aviso(new.seguido, 'estrella') then
    insert into public.avisos (para, de, tipo, nombre)
    select new.seguido, id, 'estrella', nombre from public.perfiles where id = new.seguidor;
  end if;
  return new;
end $$;
create or replace trigger al_seguir after insert or delete on public.seguidores
  for each row execute function public.al_seguir();

create or replace function public.al_cambiar_perfil() returns trigger
language plpgsql security definer set search_path = '' as $$
declare t text;
begin
  foreach t in array array['nombre', 'foto', 'descripcion'] loop
    if (to_jsonb(old) ->> t) is distinct from (to_jsonb(new) ->> t) then
      delete from public.avisos where de = new.id and tipo = t and not leido;
      insert into public.avisos (para, de, tipo, nombre)
      select s.seguidor, new.id, t, new.nombre from public.seguidores s
      where s.seguido = new.id and public.quiere_aviso(s.seguidor, t);
    end if;
  end loop;
  return new;
end $$;
create or replace trigger al_cambiar_perfil after update of nombre, foto, descripcion on public.perfiles
  for each row execute function public.al_cambiar_perfil();

create or replace function public.al_bloquear() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.seguidores where (seguidor = new.quien and seguido = new.bloqueado)
    or (seguidor = new.bloqueado and seguido = new.quien);
  delete from public.avisos where (para = new.quien and de = new.bloqueado)
    or (para = new.bloqueado and de = new.quien);
  return new;
end $$;
create or replace trigger al_bloquear after insert on public.bloqueos
  for each row execute function public.al_bloquear();

create or replace function public.preparar_mensaje() returns trigger
language plpgsql security definer set search_path = '' as $$
declare p public.perfiles; r public.mensajes;
begin
  new.autor := auth.uid();
  new.creado := now();
  new.oculto := false;
  new.texto := trim(new.texto);
  if new.texto = '' then raise exception 'Escribe algo'; end if;
  if exists (select 1 from public.suspensiones s where s.usuario = new.autor and s.hasta > now()) then
    raise exception 'Tu cuenta está suspendida';
  end if;
  if exists (select 1 from public.mensajes m where m.autor = new.autor and m.creado > now() - interval '1 second') then
    raise exception 'Vas muy rápido, espera un momento';
  end if;
  select * into p from public.perfiles where id = new.autor;
  if not found then raise exception 'Primero guarda tu perfil'; end if;
  new.nombre := p.nombre;
  new.color := p.color;
  new.foto := p.foto;
  new.respuesta_nombre := null;
  new.respuesta_texto := null;
  if new.respuesta_a is not null then
    select * into r from public.mensajes where id = new.respuesta_a and not oculto;
    if found and not public.bloqueo_entre(new.autor, r.autor) then
      new.respuesta_nombre := r.nombre;
      new.respuesta_texto := left(r.texto, 90);
    else
      new.respuesta_a := null;
    end if;
  end if;
  return new;
end $$;

create or replace function public.ocultar_citas() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  update public.mensajes set respuesta_texto = 'Mensaje oculto' where respuesta_a = new.id;
  return new;
end $$;
create or replace trigger ocultar_citas after update of oculto on public.mensajes
  for each row when (new.oculto) execute function public.ocultar_citas();

do $$ begin
  alter publication supabase_realtime add table public.avisos;
exception when duplicate_object then null;
end $$;

-- ===== diario =====
create extension if not exists pgcrypto with schema extensions;

-- DIARIO: la contraseña se guarda cifrada y se revisa en el servidor
create table if not exists public.diario_claves (
  usuario uuid primary key references auth.users on delete cascade,
  clave text not null,
  fallos integer not null default 0,
  espera timestamptz,
  abierto_hasta timestamptz
);
create table if not exists public.diario (
  id bigint generated always as identity primary key,
  usuario uuid not null default auth.uid() references auth.users on delete cascade,
  nota text not null default '' check (char_length(nota) <= 2000),
  tipo text not null default 'nota' check (tipo in ('nota', 'foto', 'video')),
  archivo text check (archivo is null or starts_with(archivo, usuario::text || '/')),
  creado timestamptz not null default now()
);
alter table public.diario_claves enable row level security;
alter table public.diario enable row level security;

create or replace function public.diario_abierto() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.diario_claves where usuario = auth.uid() and abierto_hasta > now());
$$;
create or replace function public.diario_tiene_clave() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.diario_claves where usuario = auth.uid());
$$;
create or replace function public.crear_clave_diario(c text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if char_length(c) < 4 then raise exception 'Usa al menos 4 caracteres'; end if;
  insert into public.diario_claves (usuario, clave)
  values (auth.uid(), extensions.crypt(c, extensions.gen_salt('bf')));
end $$;
create or replace function public.abrir_diario(c text) returns text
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
create or replace function public.cerrar_diario() returns void
language sql security definer set search_path = '' as $$
  update public.diario_claves set abierto_hasta = null where usuario = auth.uid();
$$;

drop policy if exists "mi diario" on public.diario;
create policy "mi diario" on public.diario for all to authenticated
  using (usuario = (select auth.uid()) and public.diario_abierto())
  with check (usuario = (select auth.uid()) and public.diario_abierto());
grant select, delete on public.diario to authenticated;
grant insert (nota, tipo, archivo) on public.diario to authenticated;

create or replace function public.limite_diario() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.archivo is not null and (select count(*) from public.diario
      where usuario = new.usuario and archivo is not null) >= 20 then
    raise exception 'Llegaste al límite de 20 fotos o videos';
  end if;
  return new;
end $$;
create or replace trigger limite_diario before insert on public.diario
  for each row execute function public.limite_diario();

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('diario', 'diario', false, 20971520,
  array['image/jpeg', 'image/png', 'image/webp', 'video/mp4', 'video/quicktime', 'video/webm'])
on conflict (id) do nothing;
drop policy if exists "archivos de mi diario" on storage.objects;
create policy "archivos de mi diario" on storage.objects for all to authenticated
  using (bucket_id = 'diario' and (storage.foldername(name))[1] = (select auth.uid())::text and public.diario_abierto())
  with check (bucket_id = 'diario' and (storage.foldername(name))[1] = (select auth.uid())::text and public.diario_abierto());

-- MARCOS: se desbloquean con estrellas y el servidor lo revisa
alter table public.perfiles add column if not exists marco text not null default 'ninguno'
  check (marco in ('ninguno', 'cromo', 'rgb', 'sangre', 'flamas', 'espinas'));
grant insert (marco), update (marco) on public.perfiles to authenticated;
alter table public.mensajes add column if not exists marco text not null default 'ninguno';

create or replace function public.revisar_perfil() returns trigger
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
create or replace trigger revisar_perfil before insert or update on public.perfiles
  for each row execute function public.revisar_perfil();

create or replace function public.poner_marco() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  new.marco := coalesce((select marco from public.perfiles where id = new.autor), 'ninguno');
  return new;
end $$;
create or replace trigger zz_poner_marco before insert on public.mensajes
  for each row execute function public.poner_marco();

drop function if exists public.perfil_publico(uuid);
create or replace function public.perfil_publico(u uuid)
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
create table if not exists public.reportes_perfil (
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
drop policy if exists "reportar perfil" on public.reportes_perfil;
create policy "reportar perfil" on public.reportes_perfil for insert to authenticated
  with check (quien = (select auth.uid()));
grant insert (reportado, motivo) on public.reportes_perfil to authenticated;

create or replace function public.procesar_reporte_perfil() returns trigger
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
create or replace trigger procesar_reporte_perfil before insert on public.reportes_perfil
  for each row execute function public.procesar_reporte_perfil();

-- ===== version 2: privados, stickers y contraseña de 4 numeros =====
alter table public.perfiles add column if not exists privados boolean not null default true;
grant insert (privados), update (privados) on public.perfiles to authenticated;

-- STICKERS PERSONALIZADOS: nadie más los ve hasta que los apruebes
-- (Table Editor > stickers > pon "aprobado" en TRUE)
create table if not exists public.stickers (
  id bigint generated always as identity primary key,
  dueno uuid not null default auth.uid() references auth.users on delete cascade,
  ruta text not null unique check (starts_with(ruta, dueno::text || '/')),
  aprobado boolean not null default false,
  creado timestamptz not null default now()
);
alter table public.stickers enable row level security;
drop policy if exists "ver stickers" on public.stickers;
create policy "ver stickers" on public.stickers for select to authenticated
  using (dueno = (select auth.uid()) or aprobado);
drop policy if exists "crear sticker" on public.stickers;
create policy "crear sticker" on public.stickers for insert to authenticated
  with check (dueno = (select auth.uid()));
drop policy if exists "borrar sticker" on public.stickers;
create policy "borrar sticker" on public.stickers for delete to authenticated
  using (dueno = (select auth.uid()));
grant select, delete on public.stickers to authenticated;
grant insert (ruta) on public.stickers to authenticated;

create or replace function public.limite_stickers() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if (select count(*) from public.stickers where dueno = new.dueno) >= 20 then
    raise exception 'Llegaste al límite de 20 stickers';
  end if;
  return new;
end $$;
create or replace trigger limite_stickers before insert on public.stickers
  for each row execute function public.limite_stickers();

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('stickers', 'stickers', true, 1048576, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do nothing;
-- Solo se puede subir: así nadie cambia la imagen de un sticker ya aprobado
drop policy if exists "subir sticker" on storage.objects;
create policy "subir sticker" on storage.objects for insert to authenticated
  with check (bucket_id = 'stickers' and (storage.foldername(name))[1] = (select auth.uid())::text);

create or replace function public.resolver_sticker(s text, quien uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare r text;
begin
  if s ~ '^b:[a-z0-9_]{1,30}$' then return s; end if;
  if s ~ '^c:[0-9]{1,15}$' then
    select ruta into r from public.stickers
      where id = substr(s, 3)::bigint and dueno = quien and aprobado;
    if found then return 'c:' || r; end if;
  end if;
  raise exception 'Ese sticker todavía no está aprobado';
end $$;
revoke execute on function public.resolver_sticker(text, uuid) from public;

alter table public.mensajes add column if not exists sticker text;
grant insert (sticker) on public.mensajes to authenticated;
alter table public.reportes add column if not exists sticker text;

create or replace function public.preparar_mensaje() returns trigger
language plpgsql security definer set search_path = '' as $$
declare p public.perfiles; r public.mensajes;
begin
  new.autor := auth.uid();
  new.creado := now();
  new.oculto := false;
  new.texto := trim(coalesce(new.texto, ''));
  if new.sticker is not null then
    new.sticker := public.resolver_sticker(new.sticker, new.autor);
    new.texto := '';
  elsif new.texto = '' then
    raise exception 'Escribe algo';
  end if;
  if exists (select 1 from public.suspensiones s where s.usuario = new.autor and s.hasta > now()) then
    raise exception 'Tu cuenta está suspendida';
  end if;
  if exists (select 1 from public.mensajes m where m.autor = new.autor and m.creado > now() - interval '1 second') then
    raise exception 'Vas muy rápido, espera un momento';
  end if;
  select * into p from public.perfiles where id = new.autor;
  if not found then raise exception 'Primero guarda tu perfil'; end if;
  new.nombre := p.nombre;
  new.color := p.color;
  new.foto := p.foto;
  new.respuesta_nombre := null;
  new.respuesta_texto := null;
  if new.respuesta_a is not null then
    select * into r from public.mensajes where id = new.respuesta_a and not oculto;
    if found and not public.bloqueo_entre(new.autor, r.autor) then
      new.respuesta_nombre := r.nombre;
      new.respuesta_texto := case when r.sticker is null then left(r.texto, 90) else 'Sticker' end;
    else
      new.respuesta_a := null;
    end if;
  end if;
  return new;
end $$;
alter table public.mensajes alter column texto set default '';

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

-- CHATS PRIVADOS
create table if not exists public.privados (
  id bigint generated always as identity primary key,
  de uuid not null default auth.uid() references auth.users on delete cascade,
  para uuid not null references auth.users on delete cascade,
  par text not null default '',
  nombre text not null default '',
  color bigint not null default 4293455093,
  foto text,
  marco text not null default 'ninguno',
  texto text not null default '' check (char_length(texto) <= 500),
  sticker text,
  respuesta_a bigint references public.privados on delete set null,
  respuesta_nombre text,
  respuesta_texto text,
  oculto boolean not null default false,
  leido boolean not null default false,
  creado timestamptz not null default now(),
  check (de <> para)
);
create index if not exists privados_par_idx on public.privados (par, id);
create index if not exists privados_para_idx on public.privados (para, id);
create index if not exists privados_de_idx on public.privados (de, creado);
alter table public.privados enable row level security;

create or replace function public.preparar_privado() returns trigger
language plpgsql security definer set search_path = '' as $$
declare p public.perfiles; o public.perfiles; r public.privados;
begin
  new.de := auth.uid();
  new.creado := now();
  new.oculto := false;
  new.leido := false;
  new.par := least(new.de::text, new.para::text) || ':' || greatest(new.de::text, new.para::text);
  new.texto := trim(coalesce(new.texto, ''));
  if exists (select 1 from public.suspensiones s where s.usuario = new.de and s.hasta > now()) then
    raise exception 'Tu cuenta está suspendida';
  end if;
  select * into p from public.perfiles where id = new.de;
  if not found then raise exception 'Primero guarda tu perfil'; end if;
  select * into o from public.perfiles where id = new.para;
  if not found or public.bloqueo_entre(new.de, new.para) then
    raise exception 'No puedes escribirle a esta persona';
  end if;
  if not o.privados and not exists (select 1 from public.privados m where m.de = new.para and m.para = new.de) then
    raise exception 'Esta persona no recibe mensajes privados';
  end if;
  if new.sticker is not null then
    if new.sticker like 'c:%' and greatest(p.nacimiento, o.nacimiento) > current_date - interval '16 years' then
      raise exception 'En privado, los stickers personalizados son solo entre mayores de 16';
    end if;
    new.sticker := public.resolver_sticker(new.sticker, new.de);
    new.texto := '';
  elsif new.texto = '' then
    raise exception 'Escribe algo';
  end if;
  if exists (select 1 from public.privados m where m.de = new.de and m.creado > now() - interval '700 milliseconds') then
    raise exception 'Vas muy rápido, espera un momento';
  end if;
  new.nombre := p.nombre;
  new.color := p.color;
  new.foto := p.foto;
  new.marco := p.marco;
  new.respuesta_nombre := null;
  new.respuesta_texto := null;
  if new.respuesta_a is not null then
    select * into r from public.privados where id = new.respuesta_a and par = new.par and not oculto;
    if found then
      new.respuesta_nombre := r.nombre;
      new.respuesta_texto := case when r.sticker is null then left(r.texto, 90) else 'Sticker' end;
    else
      new.respuesta_a := null;
    end if;
  end if;
  return new;
end $$;
create or replace trigger preparar_privado before insert on public.privados
  for each row execute function public.preparar_privado();

drop policy if exists "leer privados" on public.privados;
create policy "leer privados" on public.privados for select to authenticated using (
  (de = (select auth.uid()) or para = (select auth.uid())) and not public.bloqueo_entre(de, para));
drop policy if exists "escribir privado" on public.privados;
create policy "escribir privado" on public.privados for insert to authenticated
  with check (de = (select auth.uid()));
grant select on public.privados to authenticated;
grant insert (para, texto, sticker, respuesta_a) on public.privados to authenticated;

create or replace function public.leer_privado(otro uuid) returns void
language sql security definer set search_path = '' as $$
  update public.privados set leido = true where para = auth.uid() and de = otro and not leido;
$$;
revoke execute on function public.leer_privado(uuid) from public;
grant execute on function public.leer_privado(uuid) to authenticated;

-- La racha cuenta los días seguidos en que los dos se escribieron
create or replace function public.mis_privados()
returns table (otro uuid, nombre text, color bigint, foto text, ultimo text, creado timestamptz, sin_leer integer, racha integer)
language sql stable security definer set search_path = '' as $$
  with mios as (
    select m.*, case when m.de = auth.uid() then m.para else m.de end as con
    from public.privados m
    where (m.de = auth.uid() or m.para = auth.uid()) and not public.bloqueo_entre(m.de, m.para)
  ),
  ult as (select distinct on (con) * from mios order by con, id desc),
  dias as (
    select con, (mios.creado at time zone 'America/Mexico_City')::date as d
    from mios group by 1, 2 having count(distinct de) = 2
  ),
  grupos as (
    select con, d, d - (row_number() over (partition by con order by d))::integer as g from dias
  ),
  rachas as (
    select con, count(*)::integer as n from grupos group by con, g
    having max(d) >= (now() at time zone 'America/Mexico_City')::date - 1
  )
  select u.con, p.nombre, p.color, p.foto,
    case when u.oculto then 'Mensaje oculto' when u.sticker is not null then 'Sticker' else u.texto end,
    u.creado,
    (select count(*)::integer from mios x where x.con = u.con and x.para = auth.uid() and not x.leido),
    coalesce(r.n, 0)
  from ult u
  join public.perfiles p on p.id = u.con
  left join rachas r on r.con = u.con
  order by u.id desc;
$$;
revoke execute on function public.mis_privados() from public;
grant execute on function public.mis_privados() to authenticated;

create table if not exists public.reportes_privado (
  id bigint generated always as identity primary key,
  mensaje bigint not null references public.privados on delete cascade,
  quien uuid not null default auth.uid() references auth.users on delete cascade,
  reportado uuid,
  motivo text not null check (motivo in ('Insultos', 'Spam', 'Acoso', 'Contenido sexual', 'Abuso infantil o zoofilia')),
  texto text,
  sticker text,
  creado timestamptz not null default now(),
  unique (mensaje, quien)
);
alter table public.reportes_privado enable row level security;
drop policy if exists "reportar privado" on public.reportes_privado;
create policy "reportar privado" on public.reportes_privado for insert to authenticated
  with check (quien = (select auth.uid()));
grant insert (mensaje, motivo) on public.reportes_privado to authenticated;

create or replace function public.procesar_reporte_privado() returns trigger
language plpgsql security definer set search_path = '' as $$
declare m public.privados;
begin
  select * into m from public.privados where id = new.mensaje;
  if not found or m.para is distinct from auth.uid() then raise exception 'No se puede reportar'; end if;
  new.quien := auth.uid();
  new.reportado := m.de;
  new.texto := m.texto;
  new.sticker := m.sticker;
  new.creado := now();
  if new.motivo in ('Contenido sexual', 'Abuso infantil o zoofilia') then
    update public.stickers set aprobado = false where 'c:' || ruta = m.sticker;
    update public.privados set oculto = true, texto = '', sticker = null where id = m.id;
  end if;
  if new.motivo = 'Abuso infantil o zoofilia' then
    insert into public.suspensiones (usuario, motivo) values (m.de, 'En revisión')
    on conflict (usuario) do update set hasta = 'infinity', motivo = 'En revisión';
  end if;
  return new;
end $$;
create or replace trigger procesar_reporte_privado before insert on public.reportes_privado
  for each row execute function public.procesar_reporte_privado();

do $$ begin
  alter publication supabase_realtime add table public.privados;
exception when duplicate_object then null;
end $$;

-- PERFIL: la edad solo se muestra si es de 18 o más
drop function if exists public.perfil_publico(uuid);
create or replace function public.perfil_publico(u uuid)
returns table (nombre text, color bigint, foto text, descripcion text, genero text, estrellas integer, marco text, la_sigo boolean, edad integer)
language sql stable security definer set search_path = '' as $$
  select p.nombre, p.color, p.foto, p.descripcion, p.genero, p.estrellas, p.marco,
    exists (select 1 from public.seguidores s where s.seguidor = auth.uid() and s.seguido = u),
    case when p.nacimiento <= current_date - interval '18 years'
      then extract(year from age(p.nacimiento))::integer end
  from public.perfiles p
  where p.id = u and not public.bloqueo_entre(auth.uid(), u);
$$;
revoke execute on function public.perfil_publico(uuid) from public;
grant execute on function public.perfil_publico(uuid) to authenticated;

-- DIARIO: contraseña de 4 números. Las contraseñas viejas se borran una sola
-- vez para crear una nueva; lo que está escrito en el diario NO se borra.
alter table public.diario_claves add column if not exists es_pin boolean not null default false;
delete from public.diario_claves where not es_pin;
create or replace function public.crear_clave_diario(c text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if c !~ '^[0-9]{4}$' then raise exception 'La contraseña son 4 números'; end if;
  insert into public.diario_claves (usuario, clave, es_pin)
  values (auth.uid(), extensions.crypt(c, extensions.gen_salt('bf')), true);
end $$;

-- ===== version 3 =====
-- Mensajes cortos: máximo 300 letras y 6 renglones
create or replace function public.limite_texto() returns trigger
language plpgsql set search_path = '' as $$
begin
  new.texto := regexp_replace(trim(both E' \n\t\r' from coalesce(new.texto, '')), E'(\r?\n[ \t]*)+', E'\n', 'g');
  if char_length(new.texto) > 300 or char_length(new.texto) - char_length(replace(new.texto, E'\n', '')) > 5 then
    raise exception 'Mensaje muy largo (máximo 300 letras y 6 renglones)';
  end if;
  return new;
end $$;
create or replace trigger limite_texto before insert on public.mensajes
  for each row execute function public.limite_texto();
create or replace trigger limite_texto before insert on public.privados
  for each row execute function public.limite_texto();

-- PERFIL: fondo, animación y marcos libres mientras se prueba
alter table public.perfiles
  add column if not exists fondo text check (fondo is null or starts_with(fondo, id::text || '/')),
  add column if not exists animacion text not null default 'ninguna'
    check (animacion in ('ninguna', 'espinas', 'alas', 'telarana', 'lluvia', 'sigilo'));
grant insert (fondo, animacion), update (fondo, animacion) on public.perfiles to authenticated;
alter table public.perfiles drop constraint if exists perfiles_marco_check;
create or replace function public.revisar_perfil() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() = new.id and exists (select 1 from public.suspensiones s where s.usuario = new.id and s.hasta > now()) then
    raise exception 'Tu cuenta está suspendida';
  end if;
  return new;
end $$;

-- ARCHIVOS EN PRIVADO
alter table public.privados
  add column if not exists tipo text check (tipo in ('foto', 'video', 'audio')),
  add column if not exists archivo text;
grant insert (tipo, archivo) on public.privados to authenticated;
alter table public.reportes_privado add column if not exists archivo text;

create or replace function public.grupo_edad(u uuid) returns integer
language sql stable security definer set search_path = '' as $$
  select case when nacimiento <= current_date - interval '18 years' then 2
              when nacimiento <= current_date - interval '16 years' then 1 else 0 end
  from public.perfiles where id = u;
$$;
revoke execute on function public.grupo_edad(uuid) from public;

-- Devuelve '' si se pueden mandar archivos, o la razón por la que no
create or replace function public.archivos_privado(otro uuid) returns text
language plpgsql stable security definer set search_path = '' as $$
declare a integer; b integer;
begin
  a := public.grupo_edad(auth.uid());
  b := public.grupo_edad(otro);
  if a is null or b is null or public.bloqueo_entre(auth.uid(), otro) then
    return 'No puedes mandar archivos a esta persona';
  end if;
  if a = 0 or b = 0 then return 'Las fotos, videos y audios en privado son desde los 16 años'; end if;
  if a <> b then return 'No se mandan archivos entre un adulto y un menor de 18'; end if;
  if not exists (select 1 from public.seguidores where seguidor = auth.uid() and seguido = otro)
     or not exists (select 1 from public.seguidores where seguidor = otro and seguido = auth.uid()) then
    return 'Para mandar archivos, los dos tienen que darse estrella';
  end if;
  return '';
end $$;
revoke execute on function public.archivos_privado(uuid) from public;
grant execute on function public.archivos_privado(uuid) to authenticated;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('privados', 'privados', false, 20971520,
  array['image/jpeg', 'image/png', 'image/webp', 'video/mp4', 'video/quicktime', 'video/webm', 'audio/mp4'])
on conflict (id) do nothing;
drop policy if exists "subir archivo privado" on storage.objects;
create policy "subir archivo privado" on storage.objects for insert to authenticated
  with check (bucket_id = 'privados' and (storage.foldername(name))[1] = (select auth.uid())::text
    and public.archivos_privado(((storage.foldername(name))[2])::uuid) = '');
-- Solo quien lo mandó y quien lo recibió, y nunca si está oculto o hay bloqueo
drop policy if exists "ver archivo privado" on storage.objects;
create policy "ver archivo privado" on storage.objects for select to authenticated
  using (bucket_id = 'privados' and exists (select 1 from public.privados m
    where m.archivo = storage.objects.name and not m.oculto));

create or replace function public.preparar_privado() returns trigger
language plpgsql security definer set search_path = '' as $$
declare p public.perfiles; o public.perfiles; r public.privados; razon text;
begin
  new.de := auth.uid();
  new.creado := now();
  new.oculto := false;
  new.leido := false;
  new.par := least(new.de::text, new.para::text) || ':' || greatest(new.de::text, new.para::text);
  new.texto := trim(coalesce(new.texto, ''));
  if exists (select 1 from public.suspensiones s where s.usuario = new.de and s.hasta > now()) then
    raise exception 'Tu cuenta está suspendida';
  end if;
  select * into p from public.perfiles where id = new.de;
  if not found then raise exception 'Primero guarda tu perfil'; end if;
  select * into o from public.perfiles where id = new.para;
  if not found or public.bloqueo_entre(new.de, new.para) then
    raise exception 'No puedes escribirle a esta persona';
  end if;
  if not o.privados and not exists (select 1 from public.privados m where m.de = new.para and m.para = new.de) then
    raise exception 'Esta persona no recibe mensajes privados';
  end if;
  if new.archivo is not null then
    razon := public.archivos_privado(new.para);
    if razon <> '' then raise exception '%', razon; end if;
    if new.tipo is null or not starts_with(new.archivo, new.de::text || '/' || new.para::text || '/') then
      raise exception 'Archivo no válido';
    end if;
    new.texto := '';
    new.sticker := null;
  elsif new.sticker is not null then
    if new.sticker like 'c:%' and greatest(p.nacimiento, o.nacimiento) > current_date - interval '16 years' then
      raise exception 'En privado, los stickers personalizados son solo entre mayores de 16';
    end if;
    new.sticker := public.resolver_sticker(new.sticker, new.de);
    new.texto := '';
    new.tipo := null;
  elsif new.texto = '' then
    raise exception 'Escribe algo';
  else
    new.tipo := null;
  end if;
  if exists (select 1 from public.privados m where m.de = new.de and m.creado > now() - interval '700 milliseconds') then
    raise exception 'Vas muy rápido, espera un momento';
  end if;
  new.nombre := p.nombre;
  new.color := p.color;
  new.foto := p.foto;
  new.marco := p.marco;
  new.respuesta_nombre := null;
  new.respuesta_texto := null;
  if new.respuesta_a is not null then
    select * into r from public.privados where id = new.respuesta_a and par = new.par and not oculto;
    if found then
      new.respuesta_nombre := r.nombre;
      new.respuesta_texto := case when r.tipo is not null then initcap(r.tipo)
        when r.sticker is not null then 'Sticker' else left(r.texto, 90) end;
    else
      new.respuesta_a := null;
    end if;
  end if;
  return new;
end $$;

create or replace function public.procesar_reporte_privado() returns trigger
language plpgsql security definer set search_path = '' as $$
declare m public.privados;
begin
  select * into m from public.privados where id = new.mensaje;
  if not found or m.para is distinct from auth.uid() then raise exception 'No se puede reportar'; end if;
  new.quien := auth.uid();
  new.reportado := m.de;
  new.texto := m.texto;
  new.sticker := m.sticker;
  new.archivo := m.archivo;
  new.creado := now();
  if new.motivo in ('Contenido sexual', 'Abuso infantil o zoofilia') then
    update public.stickers set aprobado = false where 'c:' || ruta = m.sticker;
    update public.privados set oculto = true, texto = '', sticker = null, archivo = null where id = m.id;
  end if;
  if new.motivo = 'Abuso infantil o zoofilia' then
    insert into public.suspensiones (usuario, motivo) values (m.de, 'En revisión')
    on conflict (usuario) do update set hasta = 'infinity', motivo = 'En revisión';
  end if;
  return new;
end $$;

create or replace function public.mis_privados()
returns table (otro uuid, nombre text, color bigint, foto text, ultimo text, creado timestamptz, sin_leer integer, racha integer)
language sql stable security definer set search_path = '' as $$
  with mios as (
    select m.*, case when m.de = auth.uid() then m.para else m.de end as con
    from public.privados m
    where (m.de = auth.uid() or m.para = auth.uid()) and not public.bloqueo_entre(m.de, m.para)
  ),
  ult as (select distinct on (con) * from mios order by con, id desc),
  dias as (
    select con, (mios.creado at time zone 'America/Mexico_City')::date as d
    from mios group by 1, 2 having count(distinct de) = 2
  ),
  grupos as (
    select con, d, d - (row_number() over (partition by con order by d))::integer as g from dias
  ),
  rachas as (
    select con, count(*)::integer as n from grupos group by con, g
    having max(d) >= (now() at time zone 'America/Mexico_City')::date - 1
  )
  select u.con, p.nombre, p.color, p.foto,
    case when u.oculto then 'Mensaje oculto' when u.tipo is not null then initcap(u.tipo)
         when u.sticker is not null then 'Sticker' else u.texto end,
    u.creado,
    (select count(*)::integer from mios x where x.con = u.con and x.para = auth.uid() and not x.leido),
    coalesce(r.n, 0)
  from ult u
  join public.perfiles p on p.id = u.con
  left join rachas r on r.con = u.con
  order by u.id desc;
$$;

-- NOTIFICACIONES: mensajes privados y visitas al diario
alter table public.avisos drop constraint if exists avisos_tipo_check;
alter table public.avisos add constraint avisos_tipo_check
  check (tipo in ('estrella', 'nombre', 'foto', 'descripcion', 'privado', 'diario', 'comentario'));
alter table public.ajustes_avisos add column if not exists privado boolean not null default true;

create or replace function public.quiere_aviso(u uuid, t text) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select case t when 'estrella' then estrella when 'nombre' then nombre
    when 'foto' then foto when 'privado' then privado else descripcion end
    from public.ajustes_avisos where usuario = u), true);
$$;

create or replace function public.al_privado() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.avisos where para = new.para and de = new.de and tipo = 'privado';
  if public.quiere_aviso(new.para, 'privado') then
    insert into public.avisos (para, de, tipo, nombre) values (new.para, new.de, 'privado', new.nombre);
  end if;
  return new;
end $$;
create or replace trigger al_privado after insert on public.privados
  for each row execute function public.al_privado();

create or replace function public.leer_privado(otro uuid) returns void
language sql security definer set search_path = '' as $$
  update public.privados set leido = true where para = auth.uid() and de = otro and not leido;
  update public.avisos set leido = true where para = auth.uid() and de = otro and tipo = 'privado' and not leido;
$$;

create or replace function public.mis_avisos()
returns table (id bigint, de uuid, tipo text, nombre text, leido boolean, foto text, color bigint)
language sql stable security definer set search_path = '' as $$
  select a.id, a.de, a.tipo, a.nombre, a.leido, p.foto, p.color
  from public.avisos a left join public.perfiles p on p.id = a.de
  where a.para = auth.uid() and not public.bloqueo_entre(a.para, a.de)
  order by a.id desc limit 50;
$$;
revoke execute on function public.mis_avisos() from public;
grant execute on function public.mis_avisos() to authenticated;

-- DIARIO COMPARTIDO CON CONTRASEÑA (apagado hasta que el dueño lo prenda)
alter table public.diario_claves
  add column if not exists compartir boolean not null default false,
  add column if not exists fallos_ajenos integer not null default 0,
  add column if not exists espera_ajenos timestamptz;
create table if not exists public.diario_visitas (
  dueno uuid not null references auth.users on delete cascade,
  visitante uuid not null references auth.users on delete cascade,
  fallos integer not null default 0,
  espera timestamptz,
  abierto_hasta timestamptz,
  primary key (dueno, visitante)
);
alter table public.diario_visitas enable row level security;

create or replace function public.diario_compartido() returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select compartir from public.diario_claves where usuario = auth.uid()), false);
$$;
create or replace function public.compartir_diario(si boolean) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not public.diario_abierto() then raise exception 'Abre tu diario primero'; end if;
  update public.diario_claves set compartir = si where usuario = auth.uid();
  if not si then delete from public.diario_visitas where dueno = auth.uid(); end if;
end $$;
create or replace function public.cambiar_clave_diario(c text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not public.diario_abierto() then raise exception 'Abre tu diario primero'; end if;
  if c !~ '^[0-9]{4}$' then raise exception 'La contraseña son 4 números'; end if;
  update public.diario_claves set clave = extensions.crypt(c, extensions.gen_salt('bf')),
    fallos_ajenos = 0, espera_ajenos = null where usuario = auth.uid();
  delete from public.diario_visitas where dueno = auth.uid();
end $$;

-- 3 errores: esa persona espera 1 hora. 15 errores entre todos: nadie entra en 1 día.
create or replace function public.abrir_diario_de(u uuid, c text) returns text
language plpgsql security definer set search_path = '' as $$
declare d public.diario_claves; v public.diario_visitas; quien text;
begin
  select * into d from public.diario_claves where usuario = u for update;
  if not found or not d.compartir or u = auth.uid() or public.bloqueo_entre(auth.uid(), u)
     or exists (select 1 from public.suspensiones s where s.usuario in (u, auth.uid()) and s.hasta > now()) then
    return 'no';
  end if;
  select nombre into quien from public.perfiles where id = auth.uid();
  if quien is null then return 'perfil'; end if;
  insert into public.diario_visitas (dueno, visitante) values (u, auth.uid()) on conflict do nothing;
  select * into v from public.diario_visitas where dueno = u and visitante = auth.uid();
  if v.espera > now() or d.espera_ajenos > now() then return 'espera'; end if;
  if extensions.crypt(c, d.clave) = d.clave then
    update public.diario_visitas set fallos = 0, espera = null, abierto_hasta = now() + interval '15 minutes'
      where dueno = u and visitante = auth.uid();
    delete from public.avisos where para = u and de = auth.uid() and tipo = 'diario';
    insert into public.avisos (para, de, tipo, nombre) values (u, auth.uid(), 'diario', quien);
    return 'ok';
  end if;
  update public.diario_visitas set
    fallos = case when v.fallos >= 2 then 0 else v.fallos + 1 end,
    espera = case when v.fallos >= 2 then now() + interval '1 hour' end
  where dueno = u and visitante = auth.uid();
  update public.diario_claves set
    fallos_ajenos = case when d.fallos_ajenos >= 14 then 0 else d.fallos_ajenos + 1 end,
    espera_ajenos = case when d.fallos_ajenos >= 14 then now() + interval '1 day' end
  where usuario = u;
  return 'mal';
end $$;

create or replace function public.visita_abierta(u uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.diario_visitas v join public.diario_claves d on d.usuario = v.dueno
    where v.dueno = u and v.visitante = auth.uid() and v.abierto_hasta > now() and d.compartir)
    and not public.bloqueo_entre(auth.uid(), u);
$$;
-- Las fotos y videos de un diario ajeno solo entre personas del mismo grupo (16-17 o 18+)
create or replace function public.ve_archivos_de(u uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(public.grupo_edad(u) = public.grupo_edad(auth.uid()) and public.grupo_edad(u) > 0, false);
$$;
create or replace function public.leer_diario_de(u uuid)
returns table (id bigint, nota text, tipo text, archivo text, creado timestamptz)
language sql stable security definer set search_path = '' as $$
  select d.id, d.nota, d.tipo, case when public.ve_archivos_de(u) then d.archivo end, d.creado
  from public.diario d where d.usuario = u and public.visita_abierta(u)
  order by d.id desc;
$$;
create or replace function public.puede_ver_archivo_diario(ruta text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.diario d where d.archivo = ruta
    and public.visita_abierta(d.usuario) and public.ve_archivos_de(d.usuario));
$$;
drop policy if exists "archivos de diario compartido" on storage.objects;
create policy "archivos de diario compartido" on storage.objects for select to authenticated
  using (bucket_id = 'diario' and public.puede_ver_archivo_diario(name));

revoke execute on function public.diario_compartido(), public.compartir_diario(boolean),
  public.cambiar_clave_diario(text), public.abrir_diario_de(uuid, text), public.visita_abierta(uuid),
  public.ve_archivos_de(uuid), public.leer_diario_de(uuid), public.puede_ver_archivo_diario(text) from public;
grant execute on function public.diario_compartido(), public.compartir_diario(boolean),
  public.cambiar_clave_diario(text), public.abrir_diario_de(uuid, text), public.leer_diario_de(uuid),
  public.puede_ver_archivo_diario(text) to authenticated;

create or replace function public.procesar_reporte_perfil() returns trigger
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
    update public.perfiles set foto = null, fondo = null, descripcion = '' where id = p.id;
    update public.diario_claves set compartir = false where usuario = p.id;
    delete from public.diario_visitas where dueno = p.id;
  end if;
  return new;
end $$;

drop function if exists public.perfil_publico(uuid);
create or replace function public.perfil_publico(u uuid)
returns table (nombre text, color bigint, foto text, descripcion text, genero text, estrellas integer, marco text, la_sigo boolean, edad integer, fondo text, animacion text, comparte_diario boolean)
language sql stable security definer set search_path = '' as $$
  select p.nombre, p.color, p.foto, p.descripcion, p.genero, p.estrellas, p.marco,
    exists (select 1 from public.seguidores s where s.seguidor = auth.uid() and s.seguido = u),
    case when p.nacimiento <= current_date - interval '18 years'
      then extract(year from age(p.nacimiento))::integer end,
    p.fondo, p.animacion,
    coalesce((select compartir from public.diario_claves where usuario = u), false)
  from public.perfiles p
  where p.id = u and not public.bloqueo_entre(auth.uid(), u);
$$;
revoke execute on function public.perfil_publico(uuid) from public;
grant execute on function public.perfil_publico(uuid) to authenticated;

-- ===== version 4: muro del perfil (fotos, videos, me gusta y comentarios) =====
alter table public.perfiles
  add column if not exists color_animacion bigint not null default 4293455093,
  add column if not exists comentarios boolean not null default true;
grant insert (color_animacion, comentarios), update (color_animacion, comentarios) on public.perfiles to authenticated;
alter table public.perfiles drop constraint if exists perfiles_animacion_check;
update storage.buckets set file_size_limit = 4194304 where id = 'fotos';

-- FOTOS Y VIDEOS DEL PERFIL: nadie más los ve hasta que los apruebes
-- (Table Editor > medios > pon "aprobado" en TRUE)
create table if not exists public.medios (
  id bigint generated always as identity primary key,
  dueno uuid not null default auth.uid() references auth.users on delete cascade,
  tipo text not null check (tipo in ('foto', 'video')),
  ruta text not null unique check (starts_with(ruta, dueno::text || '/')),
  aprobado boolean not null default false,
  creado timestamptz not null default now()
);
create table if not exists public.me_gusta (
  medio bigint not null references public.medios on delete cascade,
  quien uuid not null default auth.uid() references auth.users on delete cascade,
  primary key (medio, quien)
);
create table if not exists public.reportes_medio (
  id bigint generated always as identity primary key,
  medio bigint references public.medios on delete set null,
  quien uuid not null default auth.uid() references auth.users on delete cascade,
  reportado uuid,
  ruta text,
  motivo text not null check (motivo in ('Contenido sexual o porno', 'Abuso infantil o zoofilia', 'Acoso', 'Spam')),
  creado timestamptz not null default now(),
  unique (medio, quien)
);
alter table public.medios enable row level security;
alter table public.me_gusta enable row level security;
alter table public.reportes_medio enable row level security;

drop policy if exists "ver medios" on public.medios;
create policy "ver medios" on public.medios for select to authenticated
  using (dueno = (select auth.uid()) or (aprobado and not public.bloqueo_entre((select auth.uid()), dueno)));
drop policy if exists "subir medio" on public.medios;
create policy "subir medio" on public.medios for insert to authenticated
  with check (dueno = (select auth.uid()));
drop policy if exists "borrar medio" on public.medios;
create policy "borrar medio" on public.medios for delete to authenticated
  using (dueno = (select auth.uid()));
grant select, delete on public.medios to authenticated;
grant insert (tipo, ruta) on public.medios to authenticated;

drop policy if exists "mis me gusta" on public.me_gusta;
create policy "mis me gusta" on public.me_gusta for all to authenticated
  using (quien = (select auth.uid()))
  with check (quien = (select auth.uid()) and exists (select 1 from public.medios m where m.id = medio));
grant select, delete on public.me_gusta to authenticated;
grant insert (medio) on public.me_gusta to authenticated;

create or replace function public.limite_medios() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.suspensiones s where s.usuario = new.dueno and s.hasta > now()) then
    raise exception 'Tu cuenta está suspendida';
  end if;
  if (select count(*) from public.medios where dueno = new.dueno) >= 12 then
    raise exception 'Máximo 12 fotos y videos en el perfil';
  end if;
  return new;
end $$;
create or replace trigger limite_medios before insert on public.medios
  for each row execute function public.limite_medios();

create or replace function public.procesar_reporte_medio() returns trigger
language plpgsql security definer set search_path = '' as $$
declare m public.medios;
begin
  select * into m from public.medios where id = new.medio;
  if not found or m.dueno = auth.uid() then raise exception 'No se puede reportar'; end if;
  new.quien := auth.uid();
  new.reportado := m.dueno;
  new.ruta := m.ruta;
  new.creado := now();
  if new.motivo in ('Contenido sexual o porno', 'Abuso infantil o zoofilia') then
    update public.medios set aprobado = false where id = m.id;
  end if;
  if new.motivo = 'Abuso infantil o zoofilia' then
    insert into public.suspensiones (usuario, motivo) values (m.dueno, 'En revisión')
    on conflict (usuario) do update set hasta = 'infinity', motivo = 'En revisión';
  end if;
  return new;
end $$;
create or replace trigger procesar_reporte_medio before insert on public.reportes_medio
  for each row execute function public.procesar_reporte_medio();
drop policy if exists "reportar medio" on public.reportes_medio;
create policy "reportar medio" on public.reportes_medio for insert to authenticated
  with check (quien = (select auth.uid()));
grant insert (medio, motivo) on public.reportes_medio to authenticated;

create or replace function public.medios_de(u uuid)
returns table (id bigint, tipo text, ruta text, aprobado boolean, gustas integer, me_gusta boolean)
language sql stable security definer set search_path = '' as $$
  select m.id, m.tipo, m.ruta, m.aprobado,
    (select count(*)::integer from public.me_gusta g where g.medio = m.id),
    exists (select 1 from public.me_gusta g where g.medio = m.id and g.quien = auth.uid())
  from public.medios m
  where m.dueno = u and (u = auth.uid() or (m.aprobado and not public.bloqueo_entre(auth.uid(), u)))
  order by m.id desc;
$$;
revoke execute on function public.medios_de(uuid) from public;
grant execute on function public.medios_de(uuid) to authenticated;

create or replace function public.archivo_reportado(r text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.reportes_medio where ruta = r);
$$;
revoke execute on function public.archivo_reportado(text) from public;
grant execute on function public.archivo_reportado(text) to authenticated;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('medios', 'medios', false, 20971520,
  array['image/jpeg', 'image/png', 'image/webp', 'video/mp4', 'video/quicktime', 'video/webm'])
on conflict (id) do nothing;
drop policy if exists "subir a mi muro" on storage.objects;
create policy "subir a mi muro" on storage.objects for insert to authenticated
  with check (bucket_id = 'medios' and (storage.foldername(name))[1] = (select auth.uid())::text);
drop policy if exists "ver muro" on storage.objects;
create policy "ver muro" on storage.objects for select to authenticated
  using (bucket_id = 'medios' and ((storage.foldername(name))[1] = (select auth.uid())::text
    or exists (select 1 from public.medios m where m.ruta = storage.objects.name)));
-- No se puede borrar (ni cambiar) un archivo publicado o reportado
drop policy if exists "borrar de mi muro" on storage.objects;
create policy "borrar de mi muro" on storage.objects for delete to authenticated
  using (bucket_id = 'medios' and (storage.foldername(name))[1] = (select auth.uid())::text
    and not exists (select 1 from public.medios m where m.ruta = storage.objects.name)
    and not public.archivo_reportado(storage.objects.name));

-- COMENTARIOS PÚBLICOS
create table if not exists public.comentarios_perfil (
  id bigint generated always as identity primary key,
  perfil uuid not null references auth.users on delete cascade,
  autor uuid not null default auth.uid() references auth.users on delete cascade,
  nombre text not null default '',
  color bigint not null default 4293455093,
  foto text,
  texto text not null check (char_length(texto) between 1 and 200),
  oculto boolean not null default false,
  creado timestamptz not null default now()
);
create index if not exists comentarios_perfil_idx on public.comentarios_perfil (perfil, id);
create table if not exists public.reportes_comentario (
  id bigint generated always as identity primary key,
  comentario bigint references public.comentarios_perfil on delete set null,
  quien uuid not null default auth.uid() references auth.users on delete cascade,
  reportado uuid,
  texto text,
  motivo text not null check (motivo in ('Insultos', 'Spam', 'Acoso', 'Contenido sexual', 'Abuso infantil o zoofilia')),
  creado timestamptz not null default now(),
  unique (comentario, quien)
);
alter table public.comentarios_perfil enable row level security;
alter table public.reportes_comentario enable row level security;

create or replace function public.preparar_comentario() returns trigger
language plpgsql security definer set search_path = '' as $$
declare p public.perfiles; dueno public.perfiles;
begin
  new.autor := auth.uid();
  new.creado := now();
  new.oculto := false;
  new.texto := regexp_replace(trim(both E' \n\t\r' from coalesce(new.texto, '')), E'(\r?\n[ \t]*)+', ' ', 'g');
  if new.texto = '' then raise exception 'Escribe algo'; end if;
  if exists (select 1 from public.suspensiones s where s.usuario = new.autor and s.hasta > now()) then
    raise exception 'Tu cuenta está suspendida';
  end if;
  select * into p from public.perfiles where id = new.autor;
  if not found then raise exception 'Primero guarda tu perfil'; end if;
  select * into dueno from public.perfiles where id = new.perfil;
  if not found or public.bloqueo_entre(new.autor, new.perfil) then
    raise exception 'No puedes comentar aquí';
  end if;
  if not dueno.comentarios and new.autor <> new.perfil then
    raise exception 'Esta persona no recibe comentarios';
  end if;
  if exists (select 1 from public.comentarios_perfil c where c.autor = new.autor and c.creado > now() - interval '3 seconds') then
    raise exception 'Vas muy rápido, espera un momento';
  end if;
  new.nombre := p.nombre;
  new.color := p.color;
  new.foto := p.foto;
  return new;
end $$;
create or replace trigger preparar_comentario before insert on public.comentarios_perfil
  for each row execute function public.preparar_comentario();

drop policy if exists "leer comentarios" on public.comentarios_perfil;
create policy "leer comentarios" on public.comentarios_perfil for select to authenticated using (
  not public.bloqueo_entre((select auth.uid()), autor) and not public.bloqueo_entre((select auth.uid()), perfil));
drop policy if exists "comentar" on public.comentarios_perfil;
create policy "comentar" on public.comentarios_perfil for insert to authenticated
  with check (autor = (select auth.uid()));
drop policy if exists "borrar comentario" on public.comentarios_perfil;
create policy "borrar comentario" on public.comentarios_perfil for delete to authenticated
  using (autor = (select auth.uid()) or perfil = (select auth.uid()));
grant select, delete on public.comentarios_perfil to authenticated;
grant insert (perfil, texto) on public.comentarios_perfil to authenticated;

create or replace function public.procesar_reporte_comentario() returns trigger
language plpgsql security definer set search_path = '' as $$
declare c public.comentarios_perfil;
begin
  select * into c from public.comentarios_perfil where id = new.comentario;
  if not found or c.autor = auth.uid() then raise exception 'No se puede reportar'; end if;
  new.quien := auth.uid();
  new.reportado := c.autor;
  new.texto := c.texto;
  new.creado := now();
  if new.motivo in ('Contenido sexual', 'Abuso infantil o zoofilia') then
    update public.comentarios_perfil set oculto = true, texto = 'Comentario oculto' where id = c.id;
  end if;
  if new.motivo = 'Abuso infantil o zoofilia' then
    insert into public.suspensiones (usuario, motivo) values (c.autor, 'En revisión')
    on conflict (usuario) do update set hasta = 'infinity', motivo = 'En revisión';
  end if;
  return new;
end $$;
create or replace trigger procesar_reporte_comentario before insert on public.reportes_comentario
  for each row execute function public.procesar_reporte_comentario();
drop policy if exists "reportar comentario" on public.reportes_comentario;
create policy "reportar comentario" on public.reportes_comentario for insert to authenticated
  with check (quien = (select auth.uid()));
grant insert (comentario, motivo) on public.reportes_comentario to authenticated;

alter table public.avisos drop constraint if exists avisos_tipo_check;
alter table public.avisos add constraint avisos_tipo_check
  check (tipo in ('estrella', 'nombre', 'foto', 'descripcion', 'privado', 'diario', 'comentario'));
alter table public.ajustes_avisos add column if not exists comentario boolean not null default true;
create or replace function public.quiere_aviso(u uuid, t text) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select case t when 'estrella' then estrella when 'nombre' then nombre
    when 'foto' then foto when 'privado' then privado when 'comentario' then comentario else descripcion end
    from public.ajustes_avisos where usuario = u), true);
$$;
create or replace function public.al_comentar() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.autor <> new.perfil and public.quiere_aviso(new.perfil, 'comentario') then
    delete from public.avisos where para = new.perfil and de = new.autor and tipo = 'comentario';
    insert into public.avisos (para, de, tipo, nombre) values (new.perfil, new.autor, 'comentario', new.nombre);
  end if;
  return new;
end $$;
create or replace trigger al_comentar after insert on public.comentarios_perfil
  for each row execute function public.al_comentar();

drop function if exists public.perfil_publico(uuid);
create or replace function public.perfil_publico(u uuid)
returns table (nombre text, color bigint, foto text, descripcion text, genero text, estrellas integer, marco text, la_sigo boolean, edad integer, fondo text, animacion text, comparte_diario boolean, color_animacion bigint, comentarios boolean)
language sql stable security definer set search_path = '' as $$
  select p.nombre, p.color, p.foto, p.descripcion, p.genero, p.estrellas, p.marco,
    exists (select 1 from public.seguidores s where s.seguidor = auth.uid() and s.seguido = u),
    case when p.nacimiento <= current_date - interval '18 years'
      then extract(year from age(p.nacimiento))::integer end,
    p.fondo, p.animacion,
    coalesce((select compartir from public.diario_claves where usuario = u), false),
    p.color_animacion, p.comentarios
  from public.perfiles p
  where p.id = u and not public.bloqueo_entre(auth.uid(), u);
$$;
revoke execute on function public.perfil_publico(uuid) from public;
grant execute on function public.perfil_publico(uuid) to authenticated;

-- ===== version 5: ID publico, limites, strikes automaticos, panel admin, musica y grupos =====

-- ID PUBLICO (8 numeros) para encontrarse y para ubicar reportes
alter table public.perfiles add column if not exists codigo text;
create or replace function public.nuevo_codigo() returns text
language plpgsql set search_path = '' as $$
declare c text;
begin
  loop
    c := (10000000 + floor(random() * 90000000))::bigint::text;
    exit when not exists (select 1 from public.perfiles where codigo = c);
  end loop;
  return c;
end $$;
update public.perfiles set codigo = public.nuevo_codigo() where codigo is null;
create unique index if not exists perfiles_codigo_idx on public.perfiles (codigo);
create or replace function public.poner_codigo() returns trigger
language plpgsql set search_path = '' as $$
begin
  new.codigo := public.nuevo_codigo();
  return new;
end $$;
create or replace trigger poner_codigo before insert on public.perfiles
  for each row execute function public.poner_codigo();
-- Nadie puede cambiar su ID ni hacerse admin desde la app
revoke insert (codigo), update (codigo) on public.perfiles from authenticated;

alter table public.perfiles add column if not exists admin boolean not null default false;
revoke insert (admin), update (admin) on public.perfiles from authenticated;

create or replace function public.soy_admin() returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select admin from public.perfiles where id = auth.uid()), false);
$$;
revoke execute on function public.soy_admin() from public;
grant execute on function public.soy_admin() to authenticated;

drop function if exists public.perfil_publico(uuid);
create or replace function public.perfil_publico(u uuid)
returns table (nombre text, color bigint, foto text, descripcion text, genero text, estrellas integer, marco text, la_sigo boolean, edad integer, fondo text, animacion text, comparte_diario boolean, color_animacion bigint, comentarios boolean, codigo text)
language sql stable security definer set search_path = '' as $$
  select p.nombre, p.color, p.foto, p.descripcion, p.genero, p.estrellas, p.marco,
    exists (select 1 from public.seguidores s where s.seguidor = auth.uid() and s.seguido = u),
    case when p.nacimiento <= current_date - interval '18 years'
      then extract(year from age(p.nacimiento))::integer end,
    p.fondo, p.animacion,
    coalesce((select compartir from public.diario_claves where usuario = u), false),
    p.color_animacion, p.comentarios, p.codigo
  from public.perfiles p
  where p.id = u and not public.bloqueo_entre(auth.uid(), u);
$$;
revoke execute on function public.perfil_publico(uuid) from public;
grant execute on function public.perfil_publico(uuid) to authenticated;

create or replace function public.buscar_codigo(c text)
returns table (id uuid, nombre text, foto text)
language sql stable security definer set search_path = '' as $$
  select p.id, p.nombre, p.foto from public.perfiles p
  where p.codigo = trim(c) and not public.bloqueo_entre(auth.uid(), p.id);
$$;
revoke execute on function public.buscar_codigo(text) from public;
grant execute on function public.buscar_codigo(text) to authenticated;

-- LIMITES (el espacio gratis es poco): diario 8 fotos y 2 videos; perfil 4 fotos y 2 videos
create or replace function public.limite_diario() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.archivo is not null then
    if new.tipo = 'video' and (select count(*) from public.diario
        where usuario = new.usuario and tipo = 'video' and archivo is not null) >= 2 then
      raise exception 'Máximo 2 videos en el diario';
    end if;
    if new.tipo <> 'video' and (select count(*) from public.diario
        where usuario = new.usuario and tipo = 'foto' and archivo is not null) >= 8 then
      raise exception 'Máximo 8 fotos en el diario';
    end if;
  end if;
  return new;
end $$;

create or replace function public.limite_medios() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.suspensiones s where s.usuario = new.dueno and s.hasta > now()) then
    raise exception 'Tu cuenta está suspendida';
  end if;
  if new.tipo = 'video' and (select count(*) from public.medios
      where dueno = new.dueno and tipo = 'video') >= 2 then
    raise exception 'Máximo 2 videos en el perfil';
  end if;
  if new.tipo = 'foto' and (select count(*) from public.medios
      where dueno = new.dueno and tipo = 'foto') >= 4 then
    raise exception 'Máximo 4 fotos en el perfil';
  end if;
  return new;
end $$;

update storage.buckets set file_size_limit = 15728640 where id in ('medios', 'diario', 'privados');

-- STRIKES AUTOMATICOS: 10 personas distintas reportan o bloquean a alguien en 10 minutos
create table if not exists public.quejas (
  id bigint generated always as identity primary key,
  reportado uuid not null references auth.users on delete cascade,
  quien uuid not null references auth.users on delete cascade,
  tipo text not null,
  creado timestamptz not null default now(),
  contada boolean not null default false
);
create index if not exists quejas_idx on public.quejas (reportado, creado);
create table if not exists public.strikes (
  id bigint generated always as identity primary key,
  usuario uuid not null references auth.users on delete cascade,
  motivo text not null,
  hasta timestamptz not null,
  creado timestamptz not null default now()
);
create table if not exists public.alertas_admin (
  id bigint generated always as identity primary key,
  usuario uuid not null references auth.users on delete cascade,
  motivo text not null,
  visto boolean not null default false,
  creado timestamptz not null default now()
);
alter table public.quejas enable row level security;
alter table public.strikes enable row level security;
alter table public.alertas_admin enable row level security;

create or replace function public.registrar_queja(r uuid, q uuid, t text) returns void
language plpgsql security definer set search_path = '' as $$
declare n integer; fin timestamptz;
begin
  if r is null or q is null or r = q then return; end if;
  insert into public.quejas (reportado, quien, tipo) values (r, q, t);
  select count(distinct quien) into n from public.quejas
    where reportado = r and not contada and creado > now() - interval '10 minutes';
  if n >= 10 then
    update public.quejas set contada = true where reportado = r and not contada;
    fin := now() + interval '2 hours';
    insert into public.strikes (usuario, motivo, hasta)
      values (r, '10 reportes o bloqueos en 10 minutos', fin);
    insert into public.suspensiones (usuario, hasta, motivo)
      values (r, fin, 'Strike automático por reportes')
    on conflict (usuario) do update set
      motivo = case when public.suspensiones.hasta > excluded.hasta
                    then public.suspensiones.motivo else excluded.motivo end,
      hasta = greatest(public.suspensiones.hasta, excluded.hasta);
    insert into public.alertas_admin (usuario, motivo)
      values (r, 'Strike automático de 2 horas: 10 personas lo reportaron o bloquearon en 10 minutos');
  end if;
end $$;
revoke execute on function public.registrar_queja(uuid, uuid, text) from public;

create or replace function public.queja_trigger() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform public.registrar_queja(
    coalesce(to_jsonb(new)->>'reportado', to_jsonb(new)->>'bloqueado')::uuid,
    (to_jsonb(new)->>'quien')::uuid, tg_table_name);
  return null;
end $$;
create or replace trigger queja_trigger after insert on public.reportes
  for each row execute function public.queja_trigger();
create or replace trigger queja_trigger after insert on public.reportes_privado
  for each row execute function public.queja_trigger();
create or replace trigger queja_trigger after insert on public.reportes_perfil
  for each row execute function public.queja_trigger();
create or replace trigger queja_trigger after insert on public.reportes_medio
  for each row execute function public.queja_trigger();
create or replace trigger queja_trigger after insert on public.reportes_comentario
  for each row execute function public.queja_trigger();
create or replace trigger queja_trigger after insert on public.bloqueos
  for each row execute function public.queja_trigger();

-- MUSICA EN PRIVADOS Y GRUPOS (solo enlaces de servicios conocidos)
create or replace function public.enlace_musica(t text) returns boolean
language sql immutable set search_path = '' as $$
  select char_length(coalesce(t, '')) <= 300 and coalesce(t, '') ~* '^https://(open\.spotify\.com|spotify\.link|music\.youtube\.com|www\.youtube\.com|youtube\.com|m\.youtube\.com|youtu\.be|music\.apple\.com|soundcloud\.com|on\.soundcloud\.com|www\.deezer\.com|deezer\.page\.link)/[^[:space:]]+$';
$$;
do $$ begin
  alter table public.privados drop constraint if exists privados_tipo_check; -- la lista final esta en la version 14
end $$;
create or replace function public.preparar_privado() returns trigger
language plpgsql security definer set search_path = '' as $$
declare p public.perfiles; o public.perfiles; r public.privados; razon text;
begin
  new.de := auth.uid();
  new.creado := now();
  new.oculto := false;
  new.leido := false;
  new.par := least(new.de::text, new.para::text) || ':' || greatest(new.de::text, new.para::text);
  new.texto := trim(coalesce(new.texto, ''));
  if exists (select 1 from public.suspensiones s where s.usuario = new.de and s.hasta > now()) then
    raise exception 'Tu cuenta está suspendida';
  end if;
  select * into p from public.perfiles where id = new.de;
  if not found then raise exception 'Primero guarda tu perfil'; end if;
  select * into o from public.perfiles where id = new.para;
  if not found or public.bloqueo_entre(new.de, new.para) then
    raise exception 'No puedes escribirle a esta persona';
  end if;
  if not o.privados and not exists (select 1 from public.privados m where m.de = new.para and m.para = new.de) then
    raise exception 'Esta persona no recibe mensajes privados';
  end if;
  if new.tipo = 'musica' and new.archivo is null then
    if not public.enlace_musica(new.texto) then
      raise exception 'Ese enlace de música no es válido';
    end if;
    new.sticker := null;
  elsif new.archivo is not null then
    razon := public.archivos_privado(new.para);
    if razon <> '' then raise exception '%', razon; end if;
    if new.tipo is null or not starts_with(new.archivo, new.de::text || '/' || new.para::text || '/') then
      raise exception 'Archivo no válido';
    end if;
    new.texto := '';
    new.sticker := null;
  elsif new.sticker is not null then
    if new.sticker like 'c:%' and greatest(p.nacimiento, o.nacimiento) > current_date - interval '16 years' then
      raise exception 'En privado, los stickers personalizados son solo entre mayores de 16';
    end if;
    new.sticker := public.resolver_sticker(new.sticker, new.de);
    new.texto := '';
    new.tipo := null;
  elsif new.texto = '' then
    raise exception 'Escribe algo';
  else
    new.tipo := null;
  end if;
  if exists (select 1 from public.privados m where m.de = new.de and m.creado > now() - interval '700 milliseconds') then
    raise exception 'Vas muy rápido, espera un momento';
  end if;
  new.nombre := p.nombre;
  new.color := p.color;
  new.foto := p.foto;
  new.marco := p.marco;
  new.respuesta_nombre := null;
  new.respuesta_texto := null;
  if new.respuesta_a is not null then
    select * into r from public.privados where id = new.respuesta_a and par = new.par and not oculto;
    if found then
      new.respuesta_nombre := r.nombre;
      new.respuesta_texto := case when r.tipo is not null then case when r.tipo = 'musica' then 'Música' else initcap(r.tipo) end
        when r.sticker is not null then 'Sticker' else left(r.texto, 90) end;
    else
      new.respuesta_a := null;
    end if;
  end if;
  return new;
end $$;

create or replace function public.procesar_reporte_privado() returns trigger
language plpgsql security definer set search_path = '' as $$
declare m public.privados;
begin
  select * into m from public.privados where id = new.mensaje;
  if not found or m.para is distinct from auth.uid() then raise exception 'No se puede reportar'; end if;
  new.quien := auth.uid();
  new.reportado := m.de;
  new.texto := m.texto;
  new.sticker := m.sticker;
  new.archivo := m.archivo;
  new.creado := now();
  if new.motivo in ('Contenido sexual', 'Abuso infantil o zoofilia') then
    update public.stickers set aprobado = false where 'c:' || ruta = m.sticker;
    update public.privados set oculto = true, texto = '', sticker = null, archivo = null where id = m.id;
  end if;
  if new.motivo = 'Abuso infantil o zoofilia' then
    insert into public.suspensiones (usuario, motivo) values (m.de, 'En revisión')
    on conflict (usuario) do update set hasta = 'infinity', motivo = 'En revisión';
  end if;
  return new;
end $$;

create or replace function public.mis_privados()
returns table (otro uuid, nombre text, color bigint, foto text, ultimo text, creado timestamptz, sin_leer integer, racha integer)
language sql stable security definer set search_path = '' as $$
  with mios as (
    select m.*, case when m.de = auth.uid() then m.para else m.de end as con
    from public.privados m
    where (m.de = auth.uid() or m.para = auth.uid()) and not public.bloqueo_entre(m.de, m.para)
  ),
  ult as (select distinct on (con) * from mios order by con, id desc),
  dias as (
    select con, (mios.creado at time zone 'America/Mexico_City')::date as d
    from mios group by 1, 2 having count(distinct de) = 2
  ),
  grupos as (
    select con, d, d - (row_number() over (partition by con order by d))::integer as g from dias
  ),
  rachas as (
    select con, count(*)::integer as n from grupos group by con, g
    having max(d) >= (now() at time zone 'America/Mexico_City')::date - 1
  )
  select u.con, p.nombre, p.color, p.foto,
    case when u.oculto then 'Mensaje oculto' when u.tipo is not null then initcap(u.tipo)
         when u.sticker is not null then 'Sticker' else u.texto end,
    u.creado,
    (select count(*)::integer from mios x where x.con = u.con and x.para = auth.uid() and not x.leido),
    coalesce(r.n, 0)
  from ult u
  join public.perfiles p on p.id = u.con
  left join rachas r on r.con = u.con
  order by u.id desc;
$$;
create or replace function public.mis_privados()
returns table (otro uuid, nombre text, color bigint, foto text, ultimo text, creado timestamptz, sin_leer integer, racha integer)
language sql stable security definer set search_path = '' as $$
  with mios as (
    select m.*, case when m.de = auth.uid() then m.para else m.de end as con
    from public.privados m
    where (m.de = auth.uid() or m.para = auth.uid()) and not public.bloqueo_entre(m.de, m.para)
  ),
  ult as (select distinct on (con) * from mios order by con, id desc),
  dias as (
    select con, (mios.creado at time zone 'America/Mexico_City')::date as d
    from mios group by 1, 2 having count(distinct de) = 2
  ),
  grupos as (
    select con, d, d - (row_number() over (partition by con order by d))::integer as g from dias
  ),
  rachas as (
    select con, count(*)::integer as n from grupos group by con, g
    having max(d) >= (now() at time zone 'America/Mexico_City')::date - 1
  )
  select u.con, p.nombre, p.color, p.foto,
    case when u.oculto then 'Mensaje oculto' when u.tipo is not null then case when u.tipo = 'musica' then 'Música' else initcap(u.tipo) end
         when u.sticker is not null then 'Sticker' else u.texto end,
    u.creado,
    (select count(*)::integer from mios x where x.con = u.con and x.para = auth.uid() and not x.leido),
    coalesce(r.n, 0)
  from ult u
  join public.perfiles p on p.id = u.con
  left join rachas r on r.con = u.con
  order by u.id desc;
$$;

-- GRUPOS
create table if not exists public.grupos (
  id bigint generated always as identity primary key,
  nombre text not null check (char_length(trim(nombre)) between 1 and 30),
  descripcion text not null default '' check (char_length(descripcion) <= 120),
  foto text,
  creador uuid not null references auth.users on delete cascade,
  creado timestamptz not null default now()
);
create table if not exists public.grupo_miembros (
  grupo bigint not null references public.grupos on delete cascade,
  usuario uuid not null references auth.users on delete cascade,
  rol text not null default 'miembro' check (rol in ('admin', 'miembro')),
  desde timestamptz not null default now(),
  leido timestamptz not null default now(),
  primary key (grupo, usuario)
);
create index if not exists grupo_miembros_usuario_idx on public.grupo_miembros (usuario);
create table if not exists public.grupo_mensajes (
  id bigint generated always as identity primary key,
  grupo bigint not null references public.grupos on delete cascade,
  autor uuid not null default auth.uid() references auth.users on delete cascade,
  nombre text not null default '',
  color bigint not null default 4293455093,
  foto text,
  marco text not null default 'ninguno',
  texto text not null default '' check (char_length(texto) <= 500),
  sticker text,
  tipo text check (tipo in ('musica')),
  archivo text,
  respuesta_a bigint references public.grupo_mensajes on delete set null,
  respuesta_nombre text,
  respuesta_texto text,
  oculto boolean not null default false,
  creado timestamptz not null default now()
);
create index if not exists grupo_mensajes_idx on public.grupo_mensajes (grupo, id);
create table if not exists public.reportes_grupo (
  id bigint generated always as identity primary key,
  mensaje bigint references public.grupo_mensajes on delete set null,
  grupo bigint,
  quien uuid not null default auth.uid() references auth.users on delete cascade,
  reportado uuid,
  motivo text not null check (motivo in ('Insultos', 'Spam', 'Acoso', 'Contenido sexual', 'Abuso infantil o zoofilia')),
  texto text,
  creado timestamptz not null default now(),
  unique (mensaje, quien)
);
alter table public.grupos enable row level security;
alter table public.grupo_miembros enable row level security;
alter table public.grupo_mensajes enable row level security;
alter table public.reportes_grupo enable row level security;

create or replace function public.es_miembro(g bigint) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.grupo_miembros where grupo = g and usuario = auth.uid());
$$;
create or replace function public.es_admin_grupo(g bigint) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.grupo_miembros where grupo = g and usuario = auth.uid() and rol = 'admin');
$$;
revoke execute on function public.es_miembro(bigint) from public;
revoke execute on function public.es_admin_grupo(bigint) from public;
grant execute on function public.es_miembro(bigint) to authenticated;
grant execute on function public.es_admin_grupo(bigint) to authenticated;

drop policy if exists "ver mis grupos" on public.grupos;
create policy "ver mis grupos" on public.grupos for select to authenticated
  using (public.es_miembro(id));
drop policy if exists "ver miembros" on public.grupo_miembros;
create policy "ver miembros" on public.grupo_miembros for select to authenticated
  using (public.es_miembro(grupo));
drop policy if exists "leer grupo" on public.grupo_mensajes;
create policy "leer grupo" on public.grupo_mensajes for select to authenticated
  using (public.es_miembro(grupo) and not public.bloqueo_entre((select auth.uid()), autor));
drop policy if exists "escribir grupo" on public.grupo_mensajes;
create policy "escribir grupo" on public.grupo_mensajes for insert to authenticated
  with check (autor = (select auth.uid()) and public.es_miembro(grupo));
drop policy if exists "reportar grupo" on public.reportes_grupo;
create policy "reportar grupo" on public.reportes_grupo for insert to authenticated
  with check (quien = (select auth.uid()));
grant select on public.grupos, public.grupo_miembros, public.grupo_mensajes to authenticated;
grant insert (grupo, texto, sticker, tipo, respuesta_a) on public.grupo_mensajes to authenticated;
grant insert (mensaje, motivo) on public.reportes_grupo to authenticated;

do $$ begin
  alter publication supabase_realtime add table public.grupo_mensajes;
exception when duplicate_object then null;
end $$;

create or replace function public.preparar_grupo_mensaje() returns trigger
language plpgsql security definer set search_path = '' as $$
declare p public.perfiles; r public.grupo_mensajes;
begin
  new.autor := auth.uid();
  new.creado := now();
  new.oculto := false;
  new.archivo := null;
  new.texto := trim(coalesce(new.texto, ''));
  if exists (select 1 from public.suspensiones s where s.usuario = new.autor and s.hasta > now()) then
    raise exception 'Tu cuenta está suspendida';
  end if;
  if not public.es_miembro(new.grupo) then raise exception 'No eres parte de este grupo'; end if;
  select * into p from public.perfiles where id = new.autor;
  if not found then raise exception 'Primero guarda tu perfil'; end if;
  if new.tipo = 'musica' then
    if not public.enlace_musica(new.texto) then
      raise exception 'Ese enlace de música no es válido';
    end if;
    new.sticker := null;
  elsif new.sticker is not null then
    new.sticker := public.resolver_sticker(new.sticker, new.autor);
    new.texto := '';
    new.tipo := null;
  elsif new.texto = '' then
    raise exception 'Escribe algo';
  else
    new.tipo := null;
  end if;
  if exists (select 1 from public.grupo_mensajes m where m.autor = new.autor and m.creado > now() - interval '700 milliseconds') then
    raise exception 'Vas muy rápido, espera un momento';
  end if;
  new.nombre := p.nombre;
  new.color := p.color;
  new.foto := p.foto;
  new.marco := p.marco;
  new.respuesta_nombre := null;
  new.respuesta_texto := null;
  if new.respuesta_a is not null then
    select * into r from public.grupo_mensajes where id = new.respuesta_a and grupo = new.grupo and not oculto;
    if found then
      new.respuesta_nombre := r.nombre;
      new.respuesta_texto := case when r.tipo = 'musica' then 'Música'
        when r.sticker is not null then 'Sticker' else left(r.texto, 90) end;
    else
      new.respuesta_a := null;
    end if;
  end if;
  return new;
end $$;
create or replace trigger limite_texto before insert on public.grupo_mensajes
  for each row execute function public.limite_texto();
create or replace trigger preparar_grupo_mensaje before insert on public.grupo_mensajes
  for each row execute function public.preparar_grupo_mensaje();

create or replace function public.procesar_reporte_grupo() returns trigger
language plpgsql security definer set search_path = '' as $$
declare m public.grupo_mensajes;
begin
  select * into m from public.grupo_mensajes where id = new.mensaje;
  if not found or m.autor = auth.uid() or not public.es_miembro(m.grupo) then
    raise exception 'No se puede reportar';
  end if;
  new.quien := auth.uid();
  new.reportado := m.autor;
  new.grupo := m.grupo;
  new.texto := m.texto;
  new.creado := now();
  if new.motivo in ('Contenido sexual', 'Abuso infantil o zoofilia') then
    update public.grupo_mensajes set oculto = true, texto = '', sticker = null, tipo = null where id = m.id;
  end if;
  if new.motivo = 'Abuso infantil o zoofilia' then
    insert into public.suspensiones (usuario, motivo) values (m.autor, 'En revisión')
    on conflict (usuario) do update set hasta = 'infinity', motivo = 'En revisión';
  end if;
  return new;
end $$;
create or replace trigger procesar_reporte_grupo before insert on public.reportes_grupo
  for each row execute function public.procesar_reporte_grupo();
create or replace trigger queja_trigger after insert on public.reportes_grupo
  for each row execute function public.queja_trigger();

create or replace function public.crear_grupo(n text, d text default '') returns bigint
language plpgsql security definer set search_path = '' as $$
declare g bigint;
begin
  if auth.uid() is null or not exists (select 1 from public.perfiles where id = auth.uid()) then
    raise exception 'Primero guarda tu perfil';
  end if;
  if exists (select 1 from public.suspensiones s where s.usuario = auth.uid() and s.hasta > now()) then
    raise exception 'Tu cuenta está suspendida';
  end if;
  if (select count(*) from public.grupos where creador = auth.uid()) >= 5 then
    raise exception 'Máximo 5 grupos creados por persona';
  end if;
  insert into public.grupos (nombre, descripcion, creador) values (trim(n), trim(coalesce(d, '')), auth.uid())
    returning id into g;
  insert into public.grupo_miembros (grupo, usuario, rol) values (g, auth.uid(), 'admin');
  return g;
end $$;

create or replace function public.grupo_agregar(g bigint, c text) returns text
language plpgsql security definer set search_path = '' as $$
declare o public.perfiles;
begin
  if not public.es_admin_grupo(g) then raise exception 'Solo los admins pueden agregar gente'; end if;
  select * into o from public.perfiles where codigo = trim(c);
  if not found then raise exception 'No existe ese ID'; end if;
  if public.bloqueo_entre(auth.uid(), o.id) then raise exception 'No puedes agregar a esta persona'; end if;
  if not o.privados then raise exception 'Esta persona no recibe mensajes privados ni invitaciones'; end if;
  if public.grupo_edad(o.id) = 2 and public.grupo_edad(auth.uid()) < 2
     or public.grupo_edad(o.id) < 2 and public.grupo_edad(auth.uid()) = 2 then
    raise exception 'Los grupos no pueden mezclar mayores y menores de 18';
  end if;
  if exists (select 1 from public.grupo_miembros where grupo = g and usuario = o.id) then
    raise exception 'Ya está en el grupo';
  end if;
  if (select count(*) from public.grupo_miembros where grupo = g) >= 30 then
    raise exception 'El grupo ya tiene 30 personas';
  end if;
  insert into public.grupo_miembros (grupo, usuario) values (g, o.id);
  return o.nombre;
end $$;

create or replace function public.grupo_quitar(g bigint, u uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare es_creador boolean; rol_u text;
begin
  if not public.es_admin_grupo(g) then raise exception 'Solo los admins pueden quitar gente'; end if;
  if u = auth.uid() then raise exception 'Para irte usa "Salir del grupo"'; end if;
  select rol into rol_u from public.grupo_miembros where grupo = g and usuario = u;
  es_creador := exists (select 1 from public.grupos where id = g and creador = auth.uid());
  if rol_u = 'admin' and not es_creador then raise exception 'Solo quien creó el grupo puede quitar a otro admin'; end if;
  delete from public.grupo_miembros where grupo = g and usuario = u;
end $$;

create or replace function public.grupo_rol(g bigint, u uuid, es_admin boolean) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not public.es_admin_grupo(g) then raise exception 'Solo los admins pueden hacer esto'; end if;
  if exists (select 1 from public.grupos where id = g and creador = u) then
    raise exception 'Quien creó el grupo siempre es admin';
  end if;
  update public.grupo_miembros set rol = case when es_admin then 'admin' else 'miembro' end
    where grupo = g and usuario = u;
end $$;

create or replace function public.salir_grupo(g bigint) returns void
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.grupo_miembros where grupo = g and usuario = auth.uid();
  if not exists (select 1 from public.grupo_miembros where grupo = g) then
    delete from public.grupos where id = g;
  elsif not exists (select 1 from public.grupo_miembros where grupo = g and rol = 'admin') then
    update public.grupo_miembros set rol = 'admin'
      where grupo = g and usuario = (select usuario from public.grupo_miembros
        where grupo = g order by desde limit 1);
  end if;
end $$;

create or replace function public.grupo_editar(g bigint, n text, d text, f text, cambiar_foto boolean) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not public.es_admin_grupo(g) then raise exception 'Solo los admins pueden editar el grupo'; end if;
  if cambiar_foto and f is not null and not starts_with(f, auth.uid()::text || '/') then
    raise exception 'Foto no válida';
  end if;
  update public.grupos set nombre = trim(n), descripcion = trim(coalesce(d, '')),
    foto = case when cambiar_foto then f else foto end
  where id = g;
end $$;

create or replace function public.borrar_grupo(g bigint) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.grupos where id = g and creador = auth.uid()) then
    raise exception 'Solo quien creó el grupo puede borrarlo';
  end if;
  delete from public.grupos where id = g;
end $$;

create or replace function public.leer_grupo(g bigint) returns void
language sql security definer set search_path = '' as $$
  update public.grupo_miembros set leido = now() where grupo = g and usuario = auth.uid();
$$;

create or replace function public.mis_grupos()
returns table (id bigint, nombre text, foto text, ultimo text, creado timestamptz, sin_leer integer, rol text, miembros integer)
language sql stable security definer set search_path = '' as $$
  select g.id, g.nombre, g.foto,
    coalesce((select case when m.oculto then 'Mensaje oculto' when m.tipo = 'musica' then 'Música'
        when m.sticker is not null then 'Sticker' else m.nombre || ': ' || m.texto end
      from public.grupo_mensajes m where m.grupo = g.id order by m.id desc limit 1), 'Grupo nuevo'),
    coalesce((select max(m.creado) from public.grupo_mensajes m where m.grupo = g.id), g.creado),
    (select count(*)::integer from public.grupo_mensajes m
      where m.grupo = g.id and m.autor <> auth.uid() and m.creado > gm.leido),
    gm.rol,
    (select count(*)::integer from public.grupo_miembros x where x.grupo = g.id)
  from public.grupos g join public.grupo_miembros gm on gm.grupo = g.id and gm.usuario = auth.uid()
  order by 5 desc;
$$;

create or replace function public.miembros_grupo(g bigint)
returns table (usuario uuid, nombre text, foto text, color bigint, rol text, codigo text)
language sql stable security definer set search_path = '' as $$
  select p.id, p.nombre, p.foto, p.color, m.rol, p.codigo
  from public.grupo_miembros m join public.perfiles p on p.id = m.usuario
  where m.grupo = g and public.es_miembro(g)
  order by (m.rol = 'admin') desc, m.desde;
$$;
revoke execute on function public.crear_grupo(text, text) from public;
revoke execute on function public.grupo_agregar(bigint, text) from public;
revoke execute on function public.grupo_quitar(bigint, uuid) from public;
revoke execute on function public.grupo_rol(bigint, uuid, boolean) from public;
revoke execute on function public.salir_grupo(bigint) from public;
revoke execute on function public.grupo_editar(bigint, text, text, text, boolean) from public;
revoke execute on function public.borrar_grupo(bigint) from public;
revoke execute on function public.leer_grupo(bigint) from public;
revoke execute on function public.mis_grupos() from public;
revoke execute on function public.miembros_grupo(bigint) from public;
grant execute on function public.crear_grupo(text, text) to authenticated;
grant execute on function public.grupo_agregar(bigint, text) to authenticated;
grant execute on function public.grupo_quitar(bigint, uuid) to authenticated;
grant execute on function public.grupo_rol(bigint, uuid, boolean) to authenticated;
grant execute on function public.salir_grupo(bigint) to authenticated;
grant execute on function public.grupo_editar(bigint, text, text, text, boolean) to authenticated;
grant execute on function public.borrar_grupo(bigint) to authenticated;
grant execute on function public.leer_grupo(bigint) to authenticated;
grant execute on function public.mis_grupos() to authenticated;
grant execute on function public.miembros_grupo(bigint) to authenticated;

-- PANEL DE ADMIN (solo cuentas con admin = true)
drop policy if exists "admin ve medios" on storage.objects;
create policy "admin ve medios" on storage.objects for select to authenticated
  using (bucket_id = 'medios' and public.soy_admin());

create or replace function public.admin_conteo() returns table (pendientes integer, alertas integer)
language sql stable security definer set search_path = '' as $$
  select
    (select count(*)::integer from public.medios where not aprobado)
      + (select count(*)::integer from public.stickers where not aprobado),
    (select count(*)::integer from public.alertas_admin where not visto)
  where public.soy_admin();
$$;

create or replace function public.admin_pendientes()
returns table (clase text, id bigint, dueno uuid, nombre text, codigo text, tipo text, ruta text, creado timestamptz)
language sql stable security definer set search_path = '' as $$
  select 'medio', m.id, m.dueno, p.nombre, p.codigo, m.tipo, m.ruta, m.creado
  from public.medios m join public.perfiles p on p.id = m.dueno
  where not m.aprobado and public.soy_admin()
  union all
  select 'sticker', s.id, s.dueno, p.nombre, p.codigo, 'sticker', s.ruta, s.creado
  from public.stickers s join public.perfiles p on p.id = s.dueno
  where not s.aprobado and public.soy_admin()
  order by 8;
$$;

create or replace function public.admin_decidir(clase text, i bigint, ok boolean) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not public.soy_admin() then raise exception 'No eres admin'; end if;
  if clase = 'medio' then
    if ok then update public.medios set aprobado = true where id = i;
    else delete from public.medios where id = i; end if;
  elsif clase = 'sticker' then
    if ok then update public.stickers set aprobado = true where id = i;
    else delete from public.stickers where id = i; end if;
  end if;
end $$;

create or replace function public.admin_alertas()
returns table (id bigint, usuario uuid, nombre text, codigo text, motivo text, visto boolean, creado timestamptz, hasta timestamptz, strikes integer)
language sql stable security definer set search_path = '' as $$
  select a.id, a.usuario, p.nombre, p.codigo, a.motivo, a.visto, a.creado, s.hasta,
    (select count(*)::integer from public.strikes x where x.usuario = a.usuario)
  from public.alertas_admin a
  left join public.perfiles p on p.id = a.usuario
  left join public.suspensiones s on s.usuario = a.usuario
  where public.soy_admin()
  order by a.id desc limit 50;
$$;

create or replace function public.admin_visto() returns void
language sql security definer set search_path = '' as $$
  update public.alertas_admin set visto = true where public.soy_admin();
$$;

drop function if exists public.admin_reportes();
create or replace function public.admin_reportes()
returns table (clase text, reportado uuid, nombre text, codigo text, motivo text, texto text, creado timestamptz)
language sql stable security definer set search_path = '' as $$
  select t.clase, t.reportado, p.nombre, p.codigo, t.motivo, t.texto, t.creado from (
    select 'chat general' as clase, r.reportado, r.motivo, r.texto, r.creado from public.reportes r
    union all select 'privado', r.reportado, r.motivo, r.texto, r.creado from public.reportes_privado r
    union all select 'perfil', r.reportado, r.motivo, r.descripcion, r.creado from public.reportes_perfil r
    union all select 'foto/video', r.reportado, r.motivo, r.ruta, r.creado from public.reportes_medio r
    union all select 'comentario', r.reportado, r.motivo, r.texto, r.creado from public.reportes_comentario r
    union all select 'grupo', r.reportado, r.motivo, r.texto, r.creado from public.reportes_grupo r
  ) t left join public.perfiles p on p.id = t.reportado
  where public.soy_admin()
  order by t.creado desc limit 80;
$$;

create or replace function public.admin_suspendidos()
returns table (usuario uuid, nombre text, codigo text, hasta timestamptz, motivo text)
language sql stable security definer set search_path = '' as $$
  select s.usuario, p.nombre, p.codigo, s.hasta, s.motivo
  from public.suspensiones s left join public.perfiles p on p.id = s.usuario
  where s.hasta > now() and public.soy_admin()
  order by s.hasta;
$$;

-- horas = 0 es para siempre
create or replace function public.admin_suspender(c text, horas integer, m text) returns text
language plpgsql security definer set search_path = '' as $$
declare u public.perfiles;
begin
  if not public.soy_admin() then raise exception 'No eres admin'; end if;
  select * into u from public.perfiles where codigo = trim(c);
  if not found then raise exception 'No existe ese ID'; end if;
  if u.admin then raise exception 'No puedes suspender a otro admin'; end if;
  insert into public.suspensiones (usuario, hasta, motivo)
  values (u.id, case when horas <= 0 then 'infinity'::timestamptz else now() + make_interval(hours => horas) end,
    coalesce(nullif(trim(m), ''), 'Decisión del admin'))
  on conflict (usuario) do update set hasta = excluded.hasta, motivo = excluded.motivo;
  return u.nombre;
end $$;

create or replace function public.admin_levantar(u uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not public.soy_admin() then raise exception 'No eres admin'; end if;
  delete from public.suspensiones where usuario = u;
end $$;

do $$
declare f text;
begin
  foreach f in array array['admin_conteo()', 'admin_pendientes()', 'admin_decidir(text, bigint, boolean)',
    'admin_alertas()', 'admin_visto()', 'admin_reportes()', 'admin_suspendidos()',
    'admin_suspender(text, integer, text)', 'admin_levantar(uuid)'] loop
    execute 'revoke execute on function public.' || f || ' from public';
    execute 'grant execute on function public.' || f || ' to authenticated';
  end loop;
end $$;

-- ===== version 6: estado en linea, silenciar, palomitas, grupos desde contactos, busqueda por nombre =====

-- Palomitas: enviado, entregado y leido (visto solo si la persona tiene prendidas las confirmaciones)
alter table public.privados
  add column if not exists entregado boolean not null default false,
  add column if not exists visto boolean not null default false;
update public.privados set entregado = true, visto = true where leido and not entregado;
alter table public.perfiles add column if not exists recibos boolean not null default true;
grant insert (recibos), update (recibos) on public.perfiles to authenticated;

create or replace function public.leer_privado(otro uuid) returns void
language sql security definer set search_path = '' as $$
  update public.privados set leido = true, entregado = true,
    visto = visto or coalesce((select recibos from public.perfiles where id = auth.uid()), true)
  where para = auth.uid() and de = otro and (not leido or not entregado);
  update public.avisos set leido = true where para = auth.uid() and de = otro and tipo = 'privado' and not leido;
$$;
create or replace function public.entregar_privados() returns void
language sql security definer set search_path = '' as $$
  update public.privados set entregado = true where para = auth.uid() and not entregado;
$$;
revoke execute on function public.entregar_privados() from public;
grant execute on function public.entregar_privados() to authenticated;

-- Estado: en linea / desconectado / no molestar / durmiendo
create table if not exists public.presencia (
  usuario uuid primary key references auth.users on delete cascade,
  visto timestamptz not null default now(),
  modo text not null default 'auto' check (modo in ('auto', 'no_molestar', 'durmiendo', 'invisible'))
);
alter table public.presencia enable row level security;

create or replace function public.latir() returns void
language sql security definer set search_path = '' as $$
  insert into public.presencia (usuario, visto) values (auth.uid(), now())
  on conflict (usuario) do update set visto = now();
$$;
create or replace function public.poner_modo(m text) returns void
language sql security definer set search_path = '' as $$
  insert into public.presencia (usuario, modo) values (auth.uid(), m)
  on conflict (usuario) do update set modo = excluded.modo;
$$;
create or replace function public.mi_modo() returns text
language sql stable security definer set search_path = '' as $$
  select coalesce((select modo from public.presencia where usuario = auth.uid()), 'auto');
$$;
create or replace function public.estados(ids uuid[])
returns table (usuario uuid, estado text)
language sql stable security definer set search_path = '' as $$
  select i, case
    when p.modo = 'no_molestar' then 'no_molestar'
    when p.modo = 'durmiendo' then 'durmiendo'
    when p.modo = 'auto' and p.visto > now() - interval '2 minutes' then 'online'
    else 'offline' end
  from unnest(ids[1:100]) i
  left join public.presencia p on p.usuario = i
  where not public.bloqueo_entre(auth.uid(), i);
$$;
do $$
declare f text;
begin
  foreach f in array array['latir()', 'poner_modo(text)', 'mi_modo()', 'estados(uuid[])'] loop
    execute 'revoke execute on function public.' || f || ' from public';
    execute 'grant execute on function public.' || f || ' to authenticated';
  end loop;
end $$;

-- Silenciar chats privados
create table if not exists public.silenciados (
  quien uuid not null default auth.uid() references auth.users on delete cascade,
  otro uuid not null references auth.users on delete cascade,
  primary key (quien, otro)
);
alter table public.silenciados enable row level security;
drop policy if exists "mis silenciados" on public.silenciados;
create policy "mis silenciados" on public.silenciados for all to authenticated
  using (quien = (select auth.uid())) with check (quien = (select auth.uid()));
grant select, delete on public.silenciados to authenticated;
grant insert (otro) on public.silenciados to authenticated;

create or replace function public.al_privado() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.avisos where para = new.para and de = new.de and tipo = 'privado';
  if public.quiere_aviso(new.para, 'privado')
     and not exists (select 1 from public.silenciados where quien = new.para and otro = new.de)
     and coalesce((select modo from public.presencia where usuario = new.para), 'auto') <> 'no_molestar' then
    insert into public.avisos (para, de, tipo, nombre) values (new.para, new.de, 'privado', new.nombre);
  end if;
  return new;
end $$;

-- Buscar por nombre o por ID
create or replace function public.buscar_personas(q text)
returns table (id uuid, nombre text, foto text, color bigint, codigo text, estrellas integer)
language sql stable security definer set search_path = '' as $$
  select p.id, p.nombre, p.foto, p.color, p.codigo, p.estrellas
  from public.perfiles p
  where p.id <> auth.uid() and not public.bloqueo_entre(auth.uid(), p.id)
    and ((trim(q) ~ '^[0-9]{8}$' and p.codigo = trim(q))
      or (char_length(trim(q)) >= 2 and p.nombre ilike
          '%' || replace(replace(replace(trim(q), '\', '\\'), '%', '\%'), '_', '\_') || '%'))
  order by (lower(p.nombre) = lower(trim(q))) desc, p.estrellas desc, p.nombre
  limit 20;
$$;
revoke execute on function public.buscar_personas(text) from public;
grant execute on function public.buscar_personas(text) to authenticated;

-- Contactos para armar grupos: a quien sigues (estrella) y con quien ya hablas
create or replace function public.contactos()
returns table (id uuid, nombre text, foto text, color bigint, codigo text, estrella boolean)
language sql stable security definer set search_path = '' as $$
  select p.id, p.nombre, p.foto, p.color, p.codigo,
    exists (select 1 from public.seguidores s where s.seguidor = auth.uid() and s.seguido = p.id)
  from public.perfiles p
  where p.id <> auth.uid() and not public.bloqueo_entre(auth.uid(), p.id) and p.privados
    and (public.grupo_edad(p.id) = 2) = (public.grupo_edad(auth.uid()) = 2)
    and (exists (select 1 from public.seguidores s where s.seguidor = auth.uid() and s.seguido = p.id)
      or exists (select 1 from public.privados x
                 where (x.de = auth.uid() and x.para = p.id) or (x.para = auth.uid() and x.de = p.id)))
  order by 6 desc, p.nombre;
$$;
revoke execute on function public.contactos() from public;
grant execute on function public.contactos() to authenticated;

-- Grupos: agregar personas elegidas
create or replace function public.grupo_meter(g bigint, u uuid, por uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare o public.perfiles;
begin
  select * into o from public.perfiles where id = u;
  if not found then raise exception 'No existe esa persona'; end if;
  if public.bloqueo_entre(por, o.id) then raise exception 'No puedes agregar a esta persona'; end if;
  if not o.privados then raise exception 'Esta persona no recibe mensajes privados ni invitaciones'; end if;
  if (public.grupo_edad(o.id) = 2) <> (public.grupo_edad(por) = 2) then
    raise exception 'Los grupos no pueden mezclar mayores y menores de 18';
  end if;
  if exists (select 1 from public.grupo_miembros where grupo = g and usuario = o.id) then
    raise exception 'Ya está en el grupo';
  end if;
  if (select count(*) from public.grupo_miembros where grupo = g) >= 30 then
    raise exception 'El grupo ya tiene 30 personas';
  end if;
  insert into public.grupo_miembros (grupo, usuario) values (g, o.id);
  return o.nombre;
end $$;
revoke execute on function public.grupo_meter(bigint, uuid, uuid) from public;

create or replace function public.grupo_agregar_usuario(g bigint, u uuid) returns text
language plpgsql security definer set search_path = '' as $$
begin
  if not public.es_admin_grupo(g) then raise exception 'Solo los admins pueden agregar gente'; end if;
  return public.grupo_meter(g, u, auth.uid());
end $$;
revoke execute on function public.grupo_agregar_usuario(bigint, uuid) from public;
grant execute on function public.grupo_agregar_usuario(bigint, uuid) to authenticated;

create or replace function public.crear_grupo_con(n text, m uuid[]) returns bigint
language plpgsql security definer set search_path = '' as $$
declare g bigint; x uuid;
begin
  g := public.crear_grupo(n, '');
  foreach x in array coalesce(m[1:29], '{}'::uuid[]) loop
    begin
      perform public.grupo_meter(g, x, auth.uid());
    exception when others then null;
    end;
  end loop;
  return g;
end $$;
revoke execute on function public.crear_grupo_con(text, uuid[]) from public;
grant execute on function public.crear_grupo_con(text, uuid[]) to authenticated;

-- ===== version 7: lista de estrellas, gente conectada, mas animaciones y marcos =====
alter table public.perfiles drop constraint if exists perfiles_animacion_check;
alter table public.perfiles drop constraint if exists perfiles_marco_check;

create or replace function public.mis_seguidores()
returns table (id uuid, nombre text, foto text, color bigint, codigo text)
language sql stable security definer set search_path = '' as $$
  select p.id, p.nombre, p.foto, p.color, p.codigo
  from public.seguidores s join public.perfiles p on p.id = s.seguidor
  where s.seguido = auth.uid() and not public.bloqueo_entre(auth.uid(), p.id)
  order by p.nombre limit 300;
$$;
create or replace function public.mis_seguidos()
returns table (id uuid, nombre text, foto text, color bigint, codigo text)
language sql stable security definer set search_path = '' as $$
  select p.id, p.nombre, p.foto, p.color, p.codigo
  from public.seguidores s join public.perfiles p on p.id = s.seguido
  where s.seguidor = auth.uid() and not public.bloqueo_entre(auth.uid(), p.id)
  order by p.nombre limit 300;
$$;
create or replace function public.personas()
returns table (id uuid, nombre text, foto text, color bigint, codigo text, estado text)
language sql stable security definer set search_path = '' as $$
  select p.id, p.nombre, p.foto, p.color, p.codigo,
    case when r.modo = 'no_molestar' then 'no_molestar'
         when r.modo = 'durmiendo' then 'durmiendo'
         when r.modo = 'auto' and r.visto > now() - interval '2 minutes' then 'online'
         else 'offline' end
  from public.perfiles p left join public.presencia r on r.usuario = p.id
  where p.id <> auth.uid() and not public.bloqueo_entre(auth.uid(), p.id)
    and not exists (select 1 from public.suspensiones s where s.usuario = p.id and s.hasta > now())
  order by (case when r.modo = 'auto' and r.visto > now() - interval '2 minutes' then 0
                 when r.modo in ('no_molestar', 'durmiendo') then 1 else 2 end),
           r.visto desc nulls last, p.nombre
  limit 300;
$$;
do $$
declare f text;
begin
  foreach f in array array['mis_seguidores()', 'mis_seguidos()', 'personas()'] loop
    execute 'revoke execute on function public.' || f || ' from public';
    execute 'grant execute on function public.' || f || ' to authenticated';
  end loop;
end $$;

-- ===== version 9: olvidé mi contraseña del diario =====
-- La contraseña está cifrada y no se puede ver. Si se te olvida, pides un
-- reinicio, esperas 24 horas y creas otra. Tus notas NO se borran.
alter table public.diario_claves add column if not exists reinicio timestamptz;
create or replace function public.diario_reinicio() returns timestamptz
language sql stable security definer set search_path = '' as $$
  select reinicio from public.diario_claves where usuario = auth.uid();
$$;
create or replace function public.pedir_reinicio_diario() returns timestamptz
language plpgsql security definer set search_path = '' as $$
declare r timestamptz;
begin
  update public.diario_claves set reinicio = coalesce(reinicio, now() + interval '24 hours')
  where usuario = auth.uid() returning reinicio into r;
  return r;
end $$;
create or replace function public.cancelar_reinicio_diario() returns void
language sql security definer set search_path = '' as $$
  update public.diario_claves set reinicio = null where usuario = auth.uid();
$$;
create or replace function public.reiniciar_clave_diario(c text) returns void
language plpgsql security definer set search_path = '' as $$
declare r timestamptz;
begin
  if c !~ '^[0-9]{4}$' then raise exception 'La contraseña son 4 números'; end if;
  select reinicio into r from public.diario_claves where usuario = auth.uid();
  if r is null or r > now() then raise exception 'Todavía no puedes reiniciarla'; end if;
  update public.diario_claves set clave = extensions.crypt(c, extensions.gen_salt('bf')),
    es_pin = true, fallos = 0, espera = null, fallos_ajenos = 0, espera_ajenos = null,
    reinicio = null, abierto_hasta = null where usuario = auth.uid();
  delete from public.diario_visitas where dueno = auth.uid();
end $$;
do $$
declare f text;
begin
  foreach f in array array['diario_reinicio()', 'pedir_reinicio_diario()',
      'cancelar_reinicio_diario()', 'reiniciar_clave_diario(text)'] loop
    execute 'revoke execute on function public.' || f || ' from public';
    execute 'grant execute on function public.' || f || ' to authenticated';
  end loop;
end $$;

-- ===== version 10: estilos cromo/tornasol/cristal =====
alter table public.perfiles drop constraint if exists perfiles_animacion_check;
alter table public.perfiles add constraint perfiles_animacion_check
  check (animacion in ('ninguna', 'espinas', 'alas', 'telarana', 'lluvia', 'sigilo', 'corazones', 'cruces', 'llamas', 'rayos', 'murcielagos', 'cadenas', 'petalos',
    'estrellas', 'nieve', 'matriz', 'ecualizador', 'notas', 'burbujas', 'aurora',
    'cromo', 'tornasol', 'vidrio', 'aero'));
alter table public.perfiles drop constraint if exists perfiles_marco_check;
alter table public.perfiles add constraint perfiles_marco_check
  check (marco in ('ninguno', 'cromo', 'rgb', 'sangre', 'flamas', 'espinas', 'tribal', 'alas', 'cuernos',
    'neon', 'hielo', 'sakura', 'orbitas', 'corona', 'halo', 'glitch',
    'cromado', 'tornasol', 'cristal', 'aqua'));

-- ===== version 11: borrar mensajes, pais, notas de musica, "se unio", reinicio de 15 min =====
-- Borrar mensajes (solo los tuyos; el admin puede borrar los del chat general).
-- Si el mensaje ya fue reportado se queda guardado pero tapado, para revisarlo.
alter table public.mensajes add column if not exists borrado boolean not null default false;
alter table public.mensajes add column if not exists sistema boolean not null default false;
alter table public.privados add column if not exists borrado boolean not null default false;
alter table public.grupo_mensajes add column if not exists borrado boolean not null default false;
create or replace function public.borrar_mensaje(t text, i bigint) returns void
language plpgsql security definer set search_path = '' as $$
declare puede boolean := false;
begin
  if t = 'mensajes' then
    select (autor = auth.uid() or public.soy_admin()) into puede from public.mensajes where id = i;
    if not coalesce(puede, false) then raise exception 'No puedes borrar ese mensaje'; end if;
    if exists (select 1 from public.reportes where mensaje = i) then
      update public.mensajes set borrado = true where id = i;
    else
      delete from public.mensajes where id = i;
    end if;
  elsif t = 'privados' then
    select (de = auth.uid()) into puede from public.privados where id = i;
    if not coalesce(puede, false) then raise exception 'No puedes borrar ese mensaje'; end if;
    if exists (select 1 from public.reportes_privado where mensaje = i) then
      update public.privados set borrado = true where id = i;
    else
      delete from public.privados where id = i;
    end if;
  elsif t = 'grupo_mensajes' then
    select (autor = auth.uid()) into puede from public.grupo_mensajes where id = i;
    if not coalesce(puede, false) then raise exception 'No puedes borrar ese mensaje'; end if;
    if exists (select 1 from public.reportes_grupo where mensaje = i) then
      update public.grupo_mensajes set borrado = true where id = i;
    else
      delete from public.grupo_mensajes where id = i;
    end if;
  else
    raise exception 'Mensaje no valido';
  end if;
end $$;
revoke execute on function public.borrar_mensaje(text, bigint) from public;
grant execute on function public.borrar_mensaje(text, bigint) to authenticated;

-- De donde eres (bandera discreta en el perfil)
alter table public.perfiles add column if not exists pais text check (pais is null or pais ~ '^[A-Z]{2}$');
grant insert (pais), update (pais) on public.perfiles to authenticated;
drop function if exists public.perfil_publico(uuid);
create or replace function public.perfil_publico(u uuid)
returns table (nombre text, color bigint, foto text, descripcion text, genero text, estrellas integer, marco text, la_sigo boolean, edad integer, fondo text, animacion text, comparte_diario boolean, color_animacion bigint, comentarios boolean, codigo text, pais text)
language sql stable security definer set search_path = '' as $$
  select p.nombre, p.color, p.foto, p.descripcion, p.genero, p.estrellas, p.marco,
    exists (select 1 from public.seguidores s where s.seguidor = auth.uid() and s.seguido = u),
    case when p.nacimiento <= current_date - interval '18 years'
      then extract(year from age(p.nacimiento))::integer end,
    p.fondo, p.animacion,
    coalesce((select compartir from public.diario_claves where usuario = u), false),
    p.color_animacion, p.comentarios, p.codigo, p.pais
  from public.perfiles p
  where p.id = u and not public.bloqueo_entre(auth.uid(), u);
$$;
revoke execute on function public.perfil_publico(uuid) from public;
grant execute on function public.perfil_publico(uuid) to authenticated;

-- Reiniciar la contraseña del diario ahora tarda 15 minutos
create or replace function public.pedir_reinicio_diario() returns timestamptz
language plpgsql security definer set search_path = '' as $$
declare r timestamptz;
begin
  update public.diario_claves set reinicio = coalesce(reinicio, now() + interval '15 minutes')
  where usuario = auth.uid() returning reinicio into r;
  return r;
end $$;

-- Nota de musica: una por persona, dura 24 horas
create table if not exists public.notas_musica (
  usuario uuid primary key default auth.uid() references auth.users on delete cascade,
  enlace text not null check (char_length(enlace) <= 300 and enlace ~* '^https?://'),
  texto text not null default '' check (char_length(texto) <= 40),
  creado timestamptz not null default now()
);
alter table public.notas_musica enable row level security;
revoke all on public.notas_musica from authenticated;
create or replace function public.poner_nota(e text, t text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then raise exception 'Entra primero'; end if;
  if exists (select 1 from public.suspensiones s where s.usuario = auth.uid() and s.hasta > now()) then
    raise exception 'Tu cuenta está suspendida';
  end if;
  insert into public.notas_musica (usuario, enlace, texto, creado)
  values (auth.uid(), trim(e), left(trim(coalesce(t, '')), 40), now())
  on conflict (usuario) do update
    set enlace = excluded.enlace, texto = excluded.texto, creado = now();
end $$;
create or replace function public.quitar_nota() returns void
language sql security definer set search_path = '' as $$
  delete from public.notas_musica where usuario = auth.uid();
$$;
create or replace function public.admin_quitar_nota(u uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not public.soy_admin() then raise exception 'Solo el admin'; end if;
  delete from public.notas_musica where usuario = u;
end $$;
create or replace function public.notas_activas()
returns table (usuario uuid, nombre text, foto text, color bigint, enlace text, texto text, creado timestamptz)
language sql stable security definer set search_path = '' as $$
  select n.usuario, p.nombre, p.foto, p.color, n.enlace, n.texto, n.creado
  from public.notas_musica n join public.perfiles p on p.id = n.usuario
  where n.creado > now() - interval '24 hours'
    and (n.usuario = auth.uid() or not public.bloqueo_entre(auth.uid(), n.usuario))
    and not exists (select 1 from public.suspensiones s where s.usuario = n.usuario and s.hasta > now())
  order by (n.usuario = auth.uid()) desc, n.creado desc
  limit 60;
$$;
do $$
declare f text;
begin
  foreach f in array array['poner_nota(text, text)', 'quitar_nota()',
      'admin_quitar_nota(uuid)', 'notas_activas()'] loop
    execute 'revoke execute on function public.' || f || ' from public';
    execute 'grant execute on function public.' || f || ' to authenticated';
  end loop;
end $$;

-- "X se ha unido": mensaje del sistema en el chat general al crear un perfil
create or replace function public.avisar_nuevo() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.mensajes (autor, nombre, color, texto, sistema)
  values (new.id, new.nombre, new.color, '¡' || new.nombre || ' se ha unido a Chat Otaku!', true);
  return new;
exception when others then
  return new; -- si algo falla, el perfil se crea igual
end $$;
drop trigger if exists avisar_nuevo on public.perfiles;
create trigger avisar_nuevo after insert on public.perfiles
  for each row execute function public.avisar_nuevo();

-- ===== version 12: mensajes largos en privado, eliminar chats, guardar stickers, sugerencias y bugs =====
-- En privado se pueden mensajes de hasta 2000 letras y 40 renglones
alter table public.privados drop constraint if exists privados_texto_check;
alter table public.privados add constraint privados_texto_check check (char_length(texto) <= 2000);
create or replace function public.limite_texto() returns trigger
language plpgsql set search_path = '' as $$
declare tope integer := 300; renglones integer := 5;
begin
  if tg_table_name = 'privados' then tope := 2000; renglones := 39; end if;
  new.texto := regexp_replace(trim(both E' \n\t\r' from coalesce(new.texto, '')), E'(\r?\n[ \t]*)+', E'\n', 'g');
  if char_length(new.texto) > tope or char_length(new.texto) - char_length(replace(new.texto, E'\n', '')) > renglones then
    if tg_table_name = 'privados' then
      raise exception 'Mensaje muy largo (máximo 2000 letras y 40 renglones)';
    end if;
    raise exception 'Mensaje muy largo (máximo 300 letras y 6 renglones)';
  end if;
  return new;
end $$;

-- Eliminar un chat privado (solo para ti; la otra persona lo sigue viendo)
create table if not exists public.chats_borrados (
  usuario uuid not null default auth.uid() references auth.users on delete cascade,
  otro uuid not null references auth.users on delete cascade,
  hasta bigint not null default 0,
  primary key (usuario, otro)
);
alter table public.chats_borrados enable row level security;
drop policy if exists "ver mis chats borrados" on public.chats_borrados;
create policy "ver mis chats borrados" on public.chats_borrados for select to authenticated
  using (usuario = (select auth.uid()));
revoke all on public.chats_borrados from authenticated;
grant select on public.chats_borrados to authenticated;
drop function if exists public.borrar_chat(uuid);
create or replace function public.borrar_chat(con uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare ultimo bigint;
begin
  select coalesce(max(p.id), 0) into ultimo from public.privados p
    where (p.de = auth.uid() and p.para = con) or (p.de = con and p.para = auth.uid());
  insert into public.chats_borrados as b (usuario, otro, hasta) values (auth.uid(), con, ultimo)
  on conflict (usuario, otro) do update set hasta = excluded.hasta;
end $$;
revoke execute on function public.borrar_chat(uuid) from public;
grant execute on function public.borrar_chat(uuid) to authenticated;

create or replace function public.mis_privados()
returns table (otro uuid, nombre text, color bigint, foto text, ultimo text, creado timestamptz, sin_leer integer, racha integer)
language sql stable security definer set search_path = '' as $$
  with mios as (
    select m.*, case when m.de = auth.uid() then m.para else m.de end as con
    from public.privados m
    where (m.de = auth.uid() or m.para = auth.uid()) and not public.bloqueo_entre(m.de, m.para)
      and m.id > coalesce((select b.hasta from public.chats_borrados b
        where b.usuario = auth.uid() and b.otro = case when m.de = auth.uid() then m.para else m.de end), 0)
  ),
  ult as (select distinct on (con) * from mios order by con, id desc),
  dias as (
    select con, (mios.creado at time zone 'America/Mexico_City')::date as d
    from mios group by 1, 2 having count(distinct de) = 2
  ),
  grupos as (
    select con, d, d - (row_number() over (partition by con order by d))::integer as g from dias
  ),
  rachas as (
    select con, count(*)::integer as n from grupos group by con, g
    having max(d) >= (now() at time zone 'America/Mexico_City')::date - 1
  )
  select u.con, p.nombre, p.color, p.foto,
    case when u.borrado then 'Mensaje eliminado'
         when u.oculto then 'Mensaje oculto' when u.tipo is not null then case when u.tipo = 'musica' then 'Música' else initcap(u.tipo) end
         when u.sticker is not null then 'Sticker' else left(u.texto, 120) end,
    u.creado,
    (select count(*)::integer from mios x where x.con = u.con and x.para = auth.uid() and not x.leido),
    coalesce(r.n, 0)
  from ult u
  join public.perfiles p on p.id = u.con
  left join rachas r on r.con = u.con
  order by u.id desc;
$$;
revoke execute on function public.mis_privados() from public;
grant execute on function public.mis_privados() to authenticated;

-- Guardar los stickers que otros mandan
create table if not exists public.stickers_guardados (
  usuario uuid not null default auth.uid() references auth.users on delete cascade,
  sticker bigint not null references public.stickers on delete cascade,
  primary key (usuario, sticker)
);
alter table public.stickers_guardados enable row level security;
revoke all on public.stickers_guardados from authenticated;
create or replace function public.guardar_sticker(r text) returns void
language plpgsql security definer set search_path = '' as $$
declare i bigint;
begin
  select id into i from public.stickers where ruta = r and aprobado;
  if not found then raise exception 'Ese sticker no se puede guardar'; end if;
  if (select count(*) from public.stickers_guardados where usuario = auth.uid()) >= 40 then
    raise exception 'Ya tienes 40 stickers guardados';
  end if;
  insert into public.stickers_guardados (usuario, sticker) values (auth.uid(), i)
  on conflict do nothing;
end $$;
create or replace function public.quitar_sticker_guardado(i bigint) returns void
language sql security definer set search_path = '' as $$
  delete from public.stickers_guardados where usuario = auth.uid() and sticker = i;
$$;
create or replace function public.mis_stickers_guardados()
returns table (id bigint, ruta text)
language sql stable security definer set search_path = '' as $$
  select s.id, s.ruta from public.stickers_guardados g
  join public.stickers s on s.id = g.sticker
  where g.usuario = auth.uid() and s.aprobado
  order by s.id desc;
$$;
create or replace function public.resolver_sticker(s text, quien uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare r text;
begin
  if s ~ '^b:[a-z0-9_]{1,30}$' then return s; end if;
  if s ~ '^c:[0-9]{1,15}$' then
    select ruta into r from public.stickers
      where id = substr(s, 3)::bigint and aprobado
        and (dueno = quien or exists (select 1 from public.stickers_guardados g
              where g.usuario = quien and g.sticker = stickers.id));
    if found then return 'c:' || r; end if;
  end if;
  raise exception 'Ese sticker todavía no está aprobado';
end $$;
revoke execute on function public.resolver_sticker(text, uuid) from public;

-- Sugerencias y bugs
create table if not exists public.sugerencias (
  id bigint generated always as identity primary key,
  usuario uuid not null default auth.uid() references auth.users on delete cascade,
  tipo text not null check (tipo in ('sugerencia', 'bug')),
  texto text not null check (char_length(texto) between 5 and 1000),
  version text not null default '',
  estado text not null default 'nueva' check (estado in ('nueva', 'vista', 'resuelta')),
  creado timestamptz not null default now()
);
alter table public.sugerencias enable row level security;
revoke all on public.sugerencias from authenticated;
create or replace function public.enviar_sugerencia(t text, x text, v text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then raise exception 'Entra primero'; end if;
  if (select count(*) from public.sugerencias where usuario = auth.uid()
        and creado > now() - interval '1 day') >= 5 then
    raise exception 'Ya mandaste 5 hoy. Intenta mañana';
  end if;
  insert into public.sugerencias (tipo, texto, version) values (t, trim(x), left(coalesce(v, ''), 20));
end $$;
create or replace function public.admin_sugerencias()
returns table (id bigint, nombre text, codigo text, tipo text, texto text, version text, estado text, creado timestamptz)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.soy_admin() then raise exception 'Solo el admin'; end if;
  return query
    select s.id, p.nombre, p.codigo, s.tipo, s.texto, s.version, s.estado, s.creado
    from public.sugerencias s left join public.perfiles p on p.id = s.usuario
    order by (s.estado = 'resuelta'), s.id desc limit 200;
end $$;
create or replace function public.admin_sugerencia_estado(i bigint, e text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not public.soy_admin() then raise exception 'Solo el admin'; end if;
  if e not in ('nueva', 'vista', 'resuelta') then raise exception 'Estado no valido'; end if;
  update public.sugerencias set estado = e where id = i;
end $$;
do $$
declare f text;
begin
  foreach f in array array['guardar_sticker(text)', 'quitar_sticker_guardado(bigint)',
      'mis_stickers_guardados()', 'enviar_sugerencia(text, text, text)',
      'admin_sugerencias()', 'admin_sugerencia_estado(bigint, text)'] loop
    execute 'revoke execute on function public.' || f || ' from public';
    execute 'grant execute on function public.' || f || ' to authenticated';
  end loop;
end $$;

-- ===== version 13: estilo de perfil y notas de musica con buscador =====
-- Estilo con el que los demas ven tu perfil (vacio = el estilo de quien te ve)
alter table public.perfiles add column if not exists tema_perfil text
  check (tema_perfil is null or tema_perfil ~ '^[a-z]{2,20}$');
grant insert (tema_perfil), update (tema_perfil) on public.perfiles to authenticated;
drop function if exists public.perfil_publico(uuid);
create or replace function public.perfil_publico(u uuid)
returns table (nombre text, color bigint, foto text, descripcion text, genero text, estrellas integer, marco text, la_sigo boolean, edad integer, fondo text, animacion text, comparte_diario boolean, color_animacion bigint, comentarios boolean, codigo text, pais text, tema_perfil text)
language sql stable security definer set search_path = '' as $$
  select p.nombre, p.color, p.foto, p.descripcion, p.genero, p.estrellas, p.marco,
    exists (select 1 from public.seguidores s where s.seguidor = auth.uid() and s.seguido = u),
    case when p.nacimiento <= current_date - interval '18 years'
      then extract(year from age(p.nacimiento))::integer end,
    p.fondo, p.animacion,
    coalesce((select compartir from public.diario_claves where usuario = u), false),
    p.color_animacion, p.comentarios, p.codigo, p.pais, p.tema_perfil
  from public.perfiles p
  where p.id = u and not public.bloqueo_entre(auth.uid(), u);
$$;
revoke execute on function public.perfil_publico(uuid) from public;
grant execute on function public.perfil_publico(uuid) to authenticated;

-- Notas de musica: se elige la cancion en un buscador (sin pegar enlaces)
alter table public.notas_musica alter column enlace drop not null;
alter table public.notas_musica add column if not exists titulo text
  check (titulo is null or char_length(titulo) between 1 and 120);
alter table public.notas_musica add column if not exists artista text
  check (artista is null or char_length(artista) <= 120);
alter table public.notas_musica add column if not exists portada text
  check (portada is null or (char_length(portada) <= 400 and portada ~ '^https://[A-Za-z0-9.-]+\.((mzstatic|apple)\.com|dzcdn\.net)/'));
alter table public.notas_musica add column if not exists preview text
  check (preview is null or (char_length(preview) <= 400 and preview ~ '^https://[A-Za-z0-9.-]+\.((mzstatic|apple)\.com|dzcdn\.net)/'));
drop function if exists public.poner_nota(text, text);
drop function if exists public.notas_activas();
create or replace function public.poner_nota(t text, ti text, ar text, po text, pr text, en text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then raise exception 'Entra primero'; end if;
  if exists (select 1 from public.suspensiones s where s.usuario = auth.uid() and s.hasta > now()) then
    raise exception 'Tu cuenta está suspendida';
  end if;
  if coalesce(trim(ti), '') = '' then raise exception 'Elige una canción'; end if;
  insert into public.notas_musica (usuario, enlace, texto, titulo, artista, portada, preview, creado)
  values (auth.uid(), nullif(trim(coalesce(en, '')), ''), left(trim(coalesce(t, '')), 40),
    left(trim(ti), 120), left(trim(coalesce(ar, '')), 120),
    nullif(trim(coalesce(po, '')), ''), nullif(trim(coalesce(pr, '')), ''), now())
  on conflict (usuario) do update set enlace = excluded.enlace, texto = excluded.texto,
    titulo = excluded.titulo, artista = excluded.artista, portada = excluded.portada,
    preview = excluded.preview, creado = now();
end $$;
create or replace function public.nota_de(u uuid)
returns table (texto text, titulo text, artista text, portada text, preview text, enlace text, creado timestamptz)
language sql stable security definer set search_path = '' as $$
  select n.texto, n.titulo, n.artista, n.portada, n.preview, n.enlace, n.creado
  from public.notas_musica n
  where n.usuario = u and n.titulo is not null
    and n.creado > now() - interval '24 hours'
    and (u = auth.uid() or not public.bloqueo_entre(auth.uid(), u));
$$;
do $$
declare f text;
begin
  foreach f in array array['poner_nota(text, text, text, text, text, text)', 'nota_de(uuid)'] loop
    execute 'revoke execute on function public.' || f || ' from public';
    execute 'grant execute on function public.' || f || ' to authenticated';
  end loop;
end $$;

-- ===== version 14: fecha de nacimiento (1 correccion), canciones en privado, fotos en el chat general =====
alter table public.perfiles add column if not exists nacimiento_corregido boolean not null default false;
create or replace function public.corregir_nacimiento(f date) returns void
language plpgsql security definer set search_path = '' as $$
declare viejo date; hecho boolean; a integer; b integer;
begin
  select nacimiento, nacimiento_corregido into viejo, hecho from public.perfiles where id = auth.uid();
  if not found then raise exception 'Primero guarda tu perfil'; end if;
  if hecho then raise exception 'Ya corregiste tu fecha una vez'; end if;
  if f <= date '1920-01-01' or f > current_date - interval '13 years' then
    raise exception 'Fecha no válida';
  end if;
  a := case when viejo <= current_date - interval '18 years' then 2
            when viejo <= current_date - interval '16 years' then 1 else 0 end;
  b := case when f <= current_date - interval '18 years' then 2
            when f <= current_date - interval '16 years' then 1 else 0 end;
  if a <> b then
    raise exception 'Solo se puede corregir dentro de tu mismo grupo de edad (menor de 16, 16-17 o mayor de 18)';
  end if;
  update public.perfiles set nacimiento = f, nacimiento_corregido = true where id = auth.uid();
end $$;
revoke execute on function public.corregir_nacimiento(date) from public;
grant execute on function public.corregir_nacimiento(date) to authenticated;

-- Canciones elegidas con el buscador, en chats privados
alter table public.privados drop constraint if exists privados_tipo_check;
alter table public.privados add constraint privados_tipo_check
  check (tipo in ('foto', 'video', 'audio', 'musica', 'cancion'));
create or replace function public.preparar_privado() returns trigger
language plpgsql security definer set search_path = '' as $$
declare p public.perfiles; o public.perfiles; r public.privados; razon text; j jsonb;
begin
  new.de := auth.uid();
  new.creado := now();
  new.oculto := false;
  new.leido := false;
  new.par := least(new.de::text, new.para::text) || ':' || greatest(new.de::text, new.para::text);
  new.texto := trim(coalesce(new.texto, ''));
  if exists (select 1 from public.suspensiones s where s.usuario = new.de and s.hasta > now()) then
    raise exception 'Tu cuenta está suspendida';
  end if;
  select * into p from public.perfiles where id = new.de;
  if not found then raise exception 'Primero guarda tu perfil'; end if;
  select * into o from public.perfiles where id = new.para;
  if not found or public.bloqueo_entre(new.de, new.para) then
    raise exception 'No puedes escribirle a esta persona';
  end if;
  if not o.privados and not exists (select 1 from public.privados m where m.de = new.para and m.para = new.de) then
    raise exception 'Esta persona no recibe mensajes privados';
  end if;
  if new.tipo = 'musica' and new.archivo is null then
    if not public.enlace_musica(new.texto) then
      raise exception 'Ese enlace de música no es válido';
    end if;
    new.sticker := null;
  elsif new.tipo = 'cancion' and new.archivo is null then
    begin
      j := new.texto::jsonb;
    exception when others then
      raise exception 'Esa canción no es válida';
    end;
    if jsonb_typeof(j) <> 'object' or coalesce(j->>'t', '') = '' or char_length(j->>'t') > 120
       or char_length(coalesce(j->>'a', '')) > 120
       or (coalesce(j->>'p', '') <> '' and (char_length(j->>'p') > 400 or j->>'p' !~ '^https://[A-Za-z0-9.-]+\.((mzstatic|apple)\.com|dzcdn\.net)/'))
       or (coalesce(j->>'u', '') <> '' and (char_length(j->>'u') > 400 or j->>'u' !~ '^https://[A-Za-z0-9.-]+\.((mzstatic|apple)\.com|dzcdn\.net)/'))
       or (coalesce(j->>'e', '') <> '' and (char_length(j->>'e') > 400 or j->>'e' !~* '^https://')) then
      raise exception 'Esa canción no es válida';
    end if;
    new.texto := jsonb_build_object('t', j->>'t', 'a', coalesce(j->>'a', ''), 'p', coalesce(j->>'p', ''),
      'u', coalesce(j->>'u', ''), 'e', coalesce(j->>'e', ''))::text;
    new.sticker := null;
  elsif new.archivo is not null then
    razon := public.archivos_privado(new.para);
    if razon <> '' then raise exception '%', razon; end if;
    if new.tipo is null or not starts_with(new.archivo, new.de::text || '/' || new.para::text || '/') then
      raise exception 'Archivo no válido';
    end if;
    new.texto := '';
    new.sticker := null;
  elsif new.sticker is not null then
    if new.sticker like 'c:%' and greatest(p.nacimiento, o.nacimiento) > current_date - interval '16 years' then
      raise exception 'En privado, los stickers personalizados son solo entre mayores de 16';
    end if;
    new.sticker := public.resolver_sticker(new.sticker, new.de);
    new.texto := '';
    new.tipo := null;
  elsif new.texto = '' then
    raise exception 'Escribe algo';
  else
    new.tipo := null;
  end if;
  if exists (select 1 from public.privados m where m.de = new.de and m.creado > now() - interval '700 milliseconds') then
    raise exception 'Vas muy rápido, espera un momento';
  end if;
  new.nombre := p.nombre;
  new.color := p.color;
  new.foto := p.foto;
  new.marco := p.marco;
  new.respuesta_nombre := null;
  new.respuesta_texto := null;
  if new.respuesta_a is not null then
    select * into r from public.privados where id = new.respuesta_a and par = new.par and not oculto;
    if found then
      new.respuesta_nombre := r.nombre;
      new.respuesta_texto := case when r.tipo is not null then case when r.tipo in ('musica', 'cancion') then 'Música' else initcap(r.tipo) end
        when r.sticker is not null then 'Sticker' else left(r.texto, 90) end;
    else
      new.respuesta_a := null;
    end if;
  end if;
  return new;
end $$;

-- Fotos en el chat general (las aprueba el admin antes de que todos las vean)
alter table public.mensajes add column if not exists tipo text check (tipo is null or tipo = 'foto');
alter table public.mensajes add column if not exists archivo text;
alter table public.mensajes add column if not exists aprobado boolean not null default true;
grant insert (tipo, archivo) on public.mensajes to authenticated;
create or replace function public.preparar_mensaje() returns trigger
language plpgsql security definer set search_path = '' as $$
declare p public.perfiles; r public.mensajes;
begin
  new.autor := auth.uid();
  new.creado := now();
  new.oculto := false;
  new.texto := trim(coalesce(new.texto, ''));
  new.aprobado := true;
  if new.archivo is not null then
    if new.tipo is distinct from 'foto' or not starts_with(new.archivo, new.autor::text || '/') then
      raise exception 'Archivo no válido';
    end if;
    if exists (select 1 from public.perfiles q where q.id = new.autor
               and q.nacimiento > current_date - interval '16 years') then
      raise exception 'Las fotos en el chat general son para mayores de 16';
    end if;
    if (select count(*) from public.mensajes m where m.autor = new.autor and m.archivo is not null
          and m.creado > now() - interval '1 day') >= 5 then
      raise exception 'Máximo 5 fotos al día en el chat general';
    end if;
    new.texto := '';
    new.sticker := null;
    new.aprobado := false; -- el admin la revisa antes de que todos la vean
  else
    new.tipo := null;
  end if;
  if new.archivo is not null then
    null;
  elsif new.sticker is not null then
    new.sticker := public.resolver_sticker(new.sticker, new.autor);
    new.texto := '';
  elsif new.texto = '' then
    raise exception 'Escribe algo';
  end if;
  if exists (select 1 from public.suspensiones s where s.usuario = new.autor and s.hasta > now()) then
    raise exception 'Tu cuenta está suspendida';
  end if;
  if exists (select 1 from public.mensajes m where m.autor = new.autor and m.creado > now() - interval '1 second') then
    raise exception 'Vas muy rápido, espera un momento';
  end if;
  select * into p from public.perfiles where id = new.autor;
  if not found then raise exception 'Primero guarda tu perfil'; end if;
  new.nombre := p.nombre;
  new.color := p.color;
  new.foto := p.foto;
  new.respuesta_nombre := null;
  new.respuesta_texto := null;
  if new.respuesta_a is not null then
    select * into r from public.mensajes where id = new.respuesta_a and not oculto;
    if found and not public.bloqueo_entre(new.autor, r.autor) then
      new.respuesta_nombre := r.nombre;
      new.respuesta_texto := case when r.archivo is not null then 'Foto' when r.sticker is null then left(r.texto, 90) else 'Sticker' end;
    else
      new.respuesta_a := null;
    end if;
  end if;
  return new;
end $$;
drop policy if exists "leer chat" on public.mensajes;
create policy "leer chat" on public.mensajes for select to authenticated using (
  not exists (select 1 from public.bloqueos b
    where b.quien = (select auth.uid()) and b.bloqueado = mensajes.autor)
  and (aprobado or autor = (select auth.uid()) or public.soy_admin()));
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('general', 'general', false, 8388608, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do nothing;
drop policy if exists "subir foto general" on storage.objects;
create policy "subir foto general" on storage.objects for insert to authenticated
  with check (bucket_id = 'general' and (storage.foldername(name))[1] = (select auth.uid())::text);
drop policy if exists "ver foto general" on storage.objects;
create policy "ver foto general" on storage.objects for select to authenticated
  using (bucket_id = 'general' and (
    (storage.foldername(name))[1] = (select auth.uid())::text
    or public.soy_admin()
    or exists (select 1 from public.mensajes m
      where m.archivo = storage.objects.name and m.aprobado and not m.oculto)));

create or replace function public.admin_conteo() returns table (pendientes integer, alertas integer)
language sql stable security definer set search_path = '' as $$
  select
    (select count(*)::integer from public.medios where not aprobado)
      + (select count(*)::integer from public.stickers where not aprobado)
      + (select count(*)::integer from public.mensajes where not aprobado and archivo is not null),
    (select count(*)::integer from public.alertas_admin where not visto)
  where public.soy_admin();
$$;
create or replace function public.admin_pendientes()
returns table (clase text, id bigint, dueno uuid, nombre text, codigo text, tipo text, ruta text, creado timestamptz)
language sql stable security definer set search_path = '' as $$
  select 'medio', m.id, m.dueno, p.nombre, p.codigo, m.tipo, m.ruta, m.creado
  from public.medios m join public.perfiles p on p.id = m.dueno
  where not m.aprobado and public.soy_admin()
  union all
  select 'sticker', s.id, s.dueno, p.nombre, p.codigo, 'sticker', s.ruta, s.creado
  from public.stickers s join public.perfiles p on p.id = s.dueno
  where not s.aprobado and public.soy_admin()
  union all
  select 'general', g.id, g.autor, p.nombre, p.codigo, 'foto', g.archivo, g.creado
  from public.mensajes g join public.perfiles p on p.id = g.autor
  where not g.aprobado and g.archivo is not null and public.soy_admin()
  order by 8;
$$;
create or replace function public.admin_decidir(clase text, i bigint, ok boolean) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not public.soy_admin() then raise exception 'No eres admin'; end if;
  if clase = 'medio' then
    if ok then update public.medios set aprobado = true where id = i;
    else delete from public.medios where id = i; end if;
  elsif clase = 'sticker' then
    if ok then update public.stickers set aprobado = true where id = i;
    else delete from public.stickers where id = i; end if;
  elsif clase = 'general' then
    if ok then update public.mensajes set aprobado = true where id = i and archivo is not null;
    else delete from public.mensajes where id = i and not aprobado; end if;
  end if;
end $$;
create or replace function public.mis_privados()
returns table (otro uuid, nombre text, color bigint, foto text, ultimo text, creado timestamptz, sin_leer integer, racha integer)
language sql stable security definer set search_path = '' as $$
  with mios as (
    select m.*, case when m.de = auth.uid() then m.para else m.de end as con
    from public.privados m
    where (m.de = auth.uid() or m.para = auth.uid()) and not public.bloqueo_entre(m.de, m.para)
      and m.id > coalesce((select b.hasta from public.chats_borrados b
        where b.usuario = auth.uid() and b.otro = case when m.de = auth.uid() then m.para else m.de end), 0)
  ),
  ult as (select distinct on (con) * from mios order by con, id desc),
  dias as (
    select con, (mios.creado at time zone 'America/Mexico_City')::date as d
    from mios group by 1, 2 having count(distinct de) = 2
  ),
  grupos as (
    select con, d, d - (row_number() over (partition by con order by d))::integer as g from dias
  ),
  rachas as (
    select con, count(*)::integer as n from grupos group by con, g
    having max(d) >= (now() at time zone 'America/Mexico_City')::date - 1
  )
  select u.con, p.nombre, p.color, p.foto,
    case when u.borrado then 'Mensaje eliminado'
         when u.oculto then 'Mensaje oculto'
         when u.tipo is not null then case when u.tipo in ('musica', 'cancion') then 'Música' else initcap(u.tipo) end
         when u.sticker is not null then 'Sticker' else left(u.texto, 120) end,
    u.creado,
    (select count(*)::integer from mios x where x.con = u.con and x.para = auth.uid() and not x.leido),
    coalesce(r.n, 0)
  from ult u
  join public.perfiles p on p.id = u.con
  left join rachas r on r.con = u.con
  order by u.id desc;
$$;
revoke execute on function public.mis_privados() from public;
grant execute on function public.mis_privados() to authenticated;

-- ===== version 15: el admin ve quien reporto y el contenido reportado =====
drop function if exists public.admin_reportes();
create or replace function public.admin_reportes()
returns table (clase text, reportado uuid, nombre text, codigo text, motivo text, texto text, creado timestamptz,
  de_nombre text, de_codigo text)
language sql stable security definer set search_path = '' as $$
  select t.clase, t.reportado, p.nombre, p.codigo, t.motivo, t.texto, t.creado, q.nombre, q.codigo from (
    select 'chat general' as clase, r.quien, r.reportado, r.motivo,
      coalesce(nullif(r.texto, ''), case when r.foto is not null then '[foto]' else '[sticker o archivo]' end) as texto, r.creado
      from public.reportes r
    union all select 'privado', r.quien, r.reportado, r.motivo,
      coalesce(nullif(r.texto, ''), '[sticker o archivo]'), r.creado from public.reportes_privado r
    union all select 'perfil', r.quien, r.reportado, r.motivo, r.descripcion, r.creado from public.reportes_perfil r
    union all select 'foto/video', r.quien, r.reportado, r.motivo, r.ruta, r.creado from public.reportes_medio r
    union all select 'comentario', r.quien, r.reportado, r.motivo, r.texto, r.creado from public.reportes_comentario r
    union all select 'grupo', r.quien, r.reportado, r.motivo, r.texto, r.creado from public.reportes_grupo r
  ) t left join public.perfiles p on p.id = t.reportado
  left join public.perfiles q on q.id = t.quien
  where public.soy_admin()
  order by t.creado desc limit 80;
$$;
revoke execute on function public.admin_reportes() from public;
grant execute on function public.admin_reportes() to authenticated;

-- ===== version 16: mundo (monedas gratis, mascotas, minijuegos con top semanal) =====
-- Las monedas son GRATIS (se ganan entrando y jugando). Nada aqui se compra con dinero real.
alter table public.perfiles add column if not exists monedas integer not null default 0 check (monedas >= 0);
alter table public.perfiles add column if not exists ultimo_diario date;
alter table public.perfiles add column if not exists racha_diaria integer not null default 0;
alter table public.perfiles add column if not exists mascota text check (mascota is null or mascota ~ '^[a-z]{3,20}$');

create table if not exists public.mascotas_dueno (
  usuario uuid not null references auth.users on delete cascade,
  especie text not null check (especie ~ '^[a-z]{3,20}$'),
  creado timestamptz not null default now(),
  primary key (usuario, especie)
);
alter table public.mascotas_dueno enable row level security;
drop policy if exists "mis mascotas" on public.mascotas_dueno;
create policy "mis mascotas" on public.mascotas_dueno for select to authenticated
  using (usuario = (select auth.uid()));
revoke all on public.mascotas_dueno from authenticated;
grant select on public.mascotas_dueno to authenticated;

-- Probabilidades del huevo (la app las muestra tal cual)
create table if not exists public.mascotas_catalogo (
  especie text primary key check (especie ~ '^[a-z]{3,20}$'),
  rareza text not null check (rareza in ('comun', 'rara', 'epica'))
);
insert into public.mascotas_catalogo (especie, rareza) values
  ('gatito', 'comun'), ('conejo', 'comun'), ('slime', 'comun'),
  ('zorro', 'rara'), ('pulpo', 'rara'), ('fantasma', 'rara'),
  ('dragon', 'epica'), ('robot', 'epica')
on conflict do nothing;
alter table public.mascotas_catalogo enable row level security;
drop policy if exists "ver mascotas" on public.mascotas_catalogo;
create policy "ver mascotas" on public.mascotas_catalogo for select to authenticated using (true);
revoke all on public.mascotas_catalogo from authenticated;
grant select on public.mascotas_catalogo to authenticated;

-- Monedas diarias: 20 + 5 por cada dia seguido (hasta 7 dias)
create or replace function public.reclamar_diario() returns integer
language plpgsql security definer set search_path = '' as $$
declare p public.perfiles; hoy date := (now() at time zone 'America/Mexico_City')::date; n integer; premio integer;
begin
  select * into p from public.perfiles where id = auth.uid() for update;
  if not found then raise exception 'Primero guarda tu perfil'; end if;
  if p.ultimo_diario = hoy then raise exception 'Ya reclamaste tus monedas de hoy'; end if;
  n := case when p.ultimo_diario = hoy - 1 then p.racha_diaria + 1 else 1 end;
  premio := 20 + 5 * (least(n, 7) - 1);
  update public.perfiles set monedas = monedas + premio, ultimo_diario = hoy, racha_diaria = n where id = auth.uid();
  return premio;
end $$;

-- Primera mascota gratis (solo una comun)
create or replace function public.mascota_inicial(e text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.mascotas_dueno where usuario = auth.uid()) then
    raise exception 'Ya tienes mascota';
  end if;
  if not exists (select 1 from public.mascotas_catalogo where especie = e and rareza = 'comun') then
    raise exception 'Esa mascota no se puede elegir';
  end if;
  insert into public.mascotas_dueno (usuario, especie) values (auth.uid(), e);
  update public.perfiles set mascota = e where id = auth.uid();
end $$;

-- Huevo sorpresa: 100 monedas gratis. 70% comun, 25% rara, 5% epica. Repetida = te regresan 40.
create or replace function public.abrir_huevo() returns table (especie text, nueva boolean)
language plpgsql security definer set search_path = '' as $$
declare x numeric := random() * 100; r text; e text; es_nueva boolean;
begin
  perform 1 from public.perfiles where id = auth.uid() for update;
  if not found then raise exception 'Primero guarda tu perfil'; end if;
  if (select monedas from public.perfiles where id = auth.uid()) < 100 then
    raise exception 'Te faltan monedas (cuesta 100)';
  end if;
  r := case when x < 70 then 'comun' when x < 95 then 'rara' else 'epica' end;
  select c.especie into e from public.mascotas_catalogo c where c.rareza = r order by random() limit 1;
  update public.perfiles set monedas = monedas - 100 where id = auth.uid();
  insert into public.mascotas_dueno (usuario, especie) values (auth.uid(), e) on conflict do nothing;
  es_nueva := found;
  if not es_nueva then
    update public.perfiles set monedas = monedas + 40 where id = auth.uid();
  end if;
  update public.perfiles set mascota = e where id = auth.uid() and mascota is null;
  return query select e, es_nueva;
end $$;

create or replace function public.poner_mascota(e text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.mascotas_dueno where usuario = auth.uid() and especie = e) then
    raise exception 'No tienes esa mascota';
  end if;
  update public.perfiles set mascota = e where id = auth.uid();
end $$;

create or replace function public.mascota_de(u uuid) returns text
language sql stable security definer set search_path = '' as $$
  select p.mascota from public.perfiles p where p.id = u and not public.bloqueo_entre(auth.uid(), u);
$$;

-- Juegos: la app NO escribe puntajes directo; el servidor revisa que el puntaje sea posible
create table if not exists public.juegos (
  clave text primary key check (clave ~ '^[a-z0-9_]{2,30}$'),
  nombre text not null,
  puntos_por_segundo numeric not null check (puntos_por_segundo > 0),
  max_segundos integer not null default 1800,
  activo boolean not null default true
);
create table if not exists public.partidas (
  id bigint generated always as identity primary key,
  usuario uuid not null default auth.uid() references auth.users on delete cascade,
  juego text not null references public.juegos on delete cascade,
  inicio timestamptz not null default now(),
  fin timestamptz,
  puntos integer check (puntos is null or puntos >= 0),
  monedas integer not null default 0
);
create index if not exists partidas_top_idx on public.partidas (juego, fin, puntos desc) where fin is not null;
create index if not exists partidas_usuario_idx on public.partidas (usuario, inicio);
alter table public.juegos enable row level security;
alter table public.partidas enable row level security;
revoke all on public.juegos, public.partidas from authenticated;
drop policy if exists "ver juegos" on public.juegos;
create policy "ver juegos" on public.juegos for select to authenticated using (activo);
grant select on public.juegos to authenticated;
insert into public.juegos (clave, nombre, puntos_por_segundo, max_segundos) values
  ('saltador', 'Saltador', 30, 900)
on conflict do nothing;

create or replace function public.iniciar_partida(j text) returns bigint
language plpgsql security definer set search_path = '' as $$
declare i bigint;
begin
  if auth.uid() is null then raise exception 'Entra primero'; end if;
  if exists (select 1 from public.suspensiones s where s.usuario = auth.uid() and s.hasta > now()) then
    raise exception 'Tu cuenta está suspendida';
  end if;
  if not exists (select 1 from public.juegos where clave = j and activo) then
    raise exception 'Ese juego no existe';
  end if;
  delete from public.partidas where usuario = auth.uid() and fin is null;
  insert into public.partidas (juego) values (j) returning id into i;
  return i;
end $$;

-- Devuelve el puntaje aceptado (0 si era imposible). Da 1 moneda por cada 100 puntos (max 10 por partida, 60 al dia)
create or replace function public.terminar_partida(p bigint, pts integer) returns integer
language plpgsql security definer set search_path = '' as $$
declare r public.partidas; g public.juegos; seg numeric; tope integer; ganadas integer; hoy integer;
begin
  select * into r from public.partidas where id = p and usuario = auth.uid() and fin is null for update;
  if not found then raise exception 'Esa partida no existe o ya terminó'; end if;
  select * into g from public.juegos where clave = r.juego;
  seg := least(extract(epoch from (now() - r.inicio)), g.max_segundos);
  tope := floor(seg * g.puntos_por_segundo) + 50;
  if pts is null or pts < 0 or pts > tope then
    delete from public.partidas where id = p;
    return 0;
  end if;
  select coalesce(sum(monedas), 0) into hoy from public.partidas
    where usuario = auth.uid() and fin > now() - interval '1 day';
  ganadas := greatest(least(least(pts / 100, 10), 60 - hoy), 0);
  update public.partidas set fin = now(), puntos = pts, monedas = ganadas where id = p;
  if ganadas > 0 then update public.perfiles set monedas = monedas + ganadas where id = auth.uid(); end if;
  return pts;
end $$;

create or replace function public.ranking_semana(j text, semanas_atras integer)
returns table (puesto integer, usuario uuid, puntos integer)
language sql stable security definer set search_path = '' as $$
  with ini as (
    select (date_trunc('week', now() at time zone 'America/Mexico_City')
            - make_interval(weeks => greatest(semanas_atras, 0))) at time zone 'America/Mexico_City' as d
  ),
  mejores as (
    select distinct on (p.usuario) p.usuario, p.puntos, p.fin
    from public.partidas p, ini
    where p.juego = j and p.fin is not null
      and p.fin >= ini.d and p.fin < ini.d + interval '7 days'
      and not exists (select 1 from public.suspensiones s where s.usuario = p.usuario and s.hasta > now())
    order by p.usuario, p.puntos desc, p.fin
  )
  select (row_number() over (order by m.puntos desc, m.fin))::integer, m.usuario, m.puntos from mejores m;
$$;
revoke execute on function public.ranking_semana(text, integer) from public;

create or replace function public.top_semanal(j text, lim integer default 20, semanas_atras integer default 0)
returns table (puesto integer, usuario uuid, nombre text, mascota text, puntos integer)
language sql stable security definer set search_path = '' as $$
  select r.puesto, r.usuario, p.nombre, p.mascota, r.puntos
  from public.ranking_semana(j, semanas_atras) r
  join public.perfiles p on p.id = r.usuario
  where not public.bloqueo_entre(auth.uid(), r.usuario)
  order by r.puesto
  limit least(greatest(lim, 1), 50);
$$;

create or replace function public.mi_puesto(j text, semanas_atras integer default 0)
returns table (puesto integer, puntos integer)
language sql stable security definer set search_path = '' as $$
  select r.puesto, r.puntos from public.ranking_semana(j, semanas_atras) r where r.usuario = auth.uid();
$$;

do $$
declare f text;
begin
  foreach f in array array['reclamar_diario()', 'mascota_inicial(text)', 'abrir_huevo()', 'poner_mascota(text)',
      'mascota_de(uuid)', 'iniciar_partida(text)', 'terminar_partida(bigint, integer)',
      'top_semanal(text, integer, integer)', 'mi_puesto(text, integer)'] loop
    execute 'revoke execute on function public.' || f || ' from public';
    execute 'grant execute on function public.' || f || ' to authenticated';
  end loop;
end $$;

-- ===== version 17: segundo juego (Atrapa) y regalar monedas =====
insert into public.juegos (clave, nombre, puntos_por_segundo, max_segundos) values
  ('atrapa', 'Atrapa', 30, 900)
on conflict do nothing;

create table if not exists public.regalos_monedas (
  id bigint generated always as identity primary key,
  de uuid not null references auth.users on delete cascade,
  para uuid not null references auth.users on delete cascade,
  cantidad integer not null check (cantidad > 0),
  creado timestamptz not null default now()
);
create index if not exists regalos_monedas_de_idx on public.regalos_monedas (de, creado);
alter table public.regalos_monedas enable row level security;
revoke all on public.regalos_monedas from authenticated;

-- Regalar monedas gratis a alguien por su ID de 8 numeros (max 50 al dia, minimo te quedan 0)
create or replace function public.enviar_monedas(c text, n integer) returns text
language plpgsql security definer set search_path = '' as $$
declare u public.perfiles; hoy integer;
begin
  if n is null or n < 1 or n > 50 then raise exception 'Puedes mandar de 1 a 50 monedas'; end if;
  select * into u from public.perfiles where codigo = trim(c);
  if not found then raise exception 'No existe ese ID'; end if;
  if u.id = auth.uid() then raise exception 'No puedes mandarte monedas a ti'; end if;
  if public.bloqueo_entre(auth.uid(), u.id) then raise exception 'No se puede mandar a esa persona'; end if;
  if exists (select 1 from public.suspensiones s where s.usuario = auth.uid() and s.hasta > now()) then
    raise exception 'Tu cuenta está suspendida';
  end if;
  perform 1 from public.perfiles where id = auth.uid() for update;
  select coalesce(sum(cantidad), 0) into hoy from public.regalos_monedas
    where de = auth.uid() and creado > now() - interval '1 day';
  if hoy + n > 50 then raise exception 'Solo puedes regalar 50 monedas al día (hoy llevas %)', hoy; end if;
  if (select monedas from public.perfiles where id = auth.uid()) < n then
    raise exception 'No tienes suficientes monedas';
  end if;
  update public.perfiles set monedas = monedas - n where id = auth.uid();
  update public.perfiles set monedas = monedas + n where id = u.id;
  insert into public.regalos_monedas (de, para, cantidad) values (auth.uid(), u.id, n);
  return u.nombre;
end $$;
revoke execute on function public.enviar_monedas(text, integer) from public;
grant execute on function public.enviar_monedas(text, integer) to authenticated;

-- ===== version 18: borrar mi cuenta, reportes de derechos de autor, mas animales y juego Parejas =====
alter table public.sugerencias drop constraint if exists sugerencias_tipo_check;
alter table public.sugerencias add constraint sugerencias_tipo_check
  check (tipo in ('sugerencia', 'bug', 'derechos'));

-- Borra la cuenta de quien llama y todo lo que tenga (los archivos los borra la app antes)
create or replace function public.borrar_mi_cuenta() returns void
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then raise exception 'Entra primero'; end if;
  if exists (select 1 from public.perfiles where id = auth.uid() and admin) then
    raise exception 'Una cuenta admin no se puede borrar desde la app';
  end if;
  delete from auth.users where id = auth.uid();
end $$;
revoke execute on function public.borrar_mi_cuenta() from public;
grant execute on function public.borrar_mi_cuenta() to authenticated;

insert into public.mascotas_catalogo (especie, rareza) values
  ('rana', 'comun'), ('pollito', 'comun'),
  ('panda', 'rara'), ('pinguino', 'rara'), ('buho', 'rara'),
  ('unicornio', 'epica'), ('lobo', 'epica')
on conflict do nothing;

insert into public.juegos (clave, nombre, puntos_por_segundo, max_segundos) values
  ('parejas', 'Parejas', 100, 900)
on conflict do nothing;

-- ===== version 19: catalogo de mascotas, accesorios, gemas por premios semanales, juego Carriles =====
-- Gemas: moneda "premium" que SOLO se gana como premio del top semanal (no se vende por ahora).
alter table public.perfiles add column if not exists gemas integer not null default 0 check (gemas >= 0);
alter table public.perfiles add column if not exists mascota_sombrero text check (mascota_sombrero is null or mascota_sombrero ~ '^[a-z]{3,20}$');
alter table public.perfiles add column if not exists mascota_gafas text check (mascota_gafas is null or mascota_gafas ~ '^[a-z]{3,20}$');

alter table public.mascotas_catalogo add column if not exists precio integer not null default 0;
alter table public.mascotas_catalogo add column if not exists gemas boolean not null default false;
alter table public.mascotas_catalogo add column if not exists exclusiva boolean not null default false;
update public.mascotas_catalogo set precio = case rareza when 'comun' then 150 when 'rara' then 400 else 1000 end
  where precio = 0 and not gemas;
insert into public.mascotas_catalogo (especie, rareza, precio, gemas, exclusiva) values
  ('kitsune', 'epica', 10, true, true)
on conflict do nothing;

create table if not exists public.accesorios_catalogo (
  clave text primary key check (clave ~ '^[a-z]{3,20}$'),
  tipo text not null check (tipo in ('sombrero', 'gafas')),
  nombre text not null,
  precio integer not null check (precio > 0),
  gemas boolean not null default false
);
insert into public.accesorios_catalogo (clave, tipo, nombre, precio, gemas) values
  ('gorra', 'sombrero', 'Gorra', 60, false),
  ('lazo', 'sombrero', 'Lazo', 60, false),
  ('mago', 'sombrero', 'Gorro de mago', 150, false),
  ('corona', 'sombrero', 'Corona', 5, true),
  ('sol', 'gafas', 'Gafas de sol', 80, false),
  ('corazon', 'gafas', 'Gafas de corazón', 120, false),
  ('redondas', 'gafas', 'Gafas redondas', 80, false),
  ('estrella', 'gafas', 'Gafas de estrella', 3, true)
on conflict do nothing;
create table if not exists public.accesorios_dueno (
  usuario uuid not null references auth.users on delete cascade,
  clave text not null references public.accesorios_catalogo on delete cascade,
  creado timestamptz not null default now(),
  primary key (usuario, clave)
);
alter table public.accesorios_catalogo enable row level security;
alter table public.accesorios_dueno enable row level security;
drop policy if exists "ver accesorios" on public.accesorios_catalogo;
create policy "ver accesorios" on public.accesorios_catalogo for select to authenticated using (true);
drop policy if exists "mis accesorios" on public.accesorios_dueno;
create policy "mis accesorios" on public.accesorios_dueno for select to authenticated
  using (usuario = (select auth.uid()));
revoke all on public.accesorios_catalogo, public.accesorios_dueno from authenticated;
grant select on public.accesorios_catalogo, public.accesorios_dueno to authenticated;

-- El huevo nunca da mascotas exclusivas
create or replace function public.abrir_huevo() returns table (especie text, nueva boolean)
language plpgsql security definer set search_path = '' as $$
declare x numeric := random() * 100; r text; e text; es_nueva boolean;
begin
  perform 1 from public.perfiles where id = auth.uid() for update;
  if not found then raise exception 'Primero guarda tu perfil'; end if;
  if (select monedas from public.perfiles where id = auth.uid()) < 100 then
    raise exception 'Te faltan monedas (cuesta 100)';
  end if;
  r := case when x < 70 then 'comun' when x < 95 then 'rara' else 'epica' end;
  select c.especie into e from public.mascotas_catalogo c
    where c.rareza = r and not c.exclusiva order by random() limit 1;
  update public.perfiles set monedas = monedas - 100 where id = auth.uid();
  insert into public.mascotas_dueno (usuario, especie) values (auth.uid(), e) on conflict do nothing;
  es_nueva := found;
  if not es_nueva then
    update public.perfiles set monedas = monedas + 40 where id = auth.uid();
  end if;
  update public.perfiles set mascota = e where id = auth.uid() and mascota is null;
  return query select e, es_nueva;
end $$;

-- Compra directa de una mascota del catalogo (sin azar)
create or replace function public.comprar_mascota(e text) returns void
language plpgsql security definer set search_path = '' as $$
declare m public.mascotas_catalogo; p public.perfiles;
begin
  select * into m from public.mascotas_catalogo where especie = e;
  if not found then raise exception 'Esa mascota no existe'; end if;
  select * into p from public.perfiles where id = auth.uid() for update;
  if not found then raise exception 'Primero guarda tu perfil'; end if;
  if exists (select 1 from public.mascotas_dueno where usuario = auth.uid() and especie = e) then
    raise exception 'Ya tienes esa mascota';
  end if;
  if m.gemas then
    if p.gemas < m.precio then raise exception 'Te faltan gemas (cuesta %)', m.precio; end if;
    update public.perfiles set gemas = gemas - m.precio where id = auth.uid();
  else
    if p.monedas < m.precio then raise exception 'Te faltan monedas (cuesta %)', m.precio; end if;
    update public.perfiles set monedas = monedas - m.precio where id = auth.uid();
  end if;
  insert into public.mascotas_dueno (usuario, especie) values (auth.uid(), e);
  update public.perfiles set mascota = e where id = auth.uid() and mascota is null;
end $$;

create or replace function public.comprar_accesorio(c text) returns void
language plpgsql security definer set search_path = '' as $$
declare a public.accesorios_catalogo; p public.perfiles;
begin
  select * into a from public.accesorios_catalogo where clave = c;
  if not found then raise exception 'Ese accesorio no existe'; end if;
  select * into p from public.perfiles where id = auth.uid() for update;
  if not found then raise exception 'Primero guarda tu perfil'; end if;
  if exists (select 1 from public.accesorios_dueno where usuario = auth.uid() and clave = c) then
    raise exception 'Ya tienes ese accesorio';
  end if;
  if a.gemas then
    if p.gemas < a.precio then raise exception 'Te faltan gemas (cuesta %)', a.precio; end if;
    update public.perfiles set gemas = gemas - a.precio where id = auth.uid();
  else
    if p.monedas < a.precio then raise exception 'Te faltan monedas (cuesta %)', a.precio; end if;
    update public.perfiles set monedas = monedas - a.precio where id = auth.uid();
  end if;
  insert into public.accesorios_dueno (usuario, clave) values (auth.uid(), c);
end $$;

-- Poner (o quitar con null) un accesorio: tipo = 'sombrero' o 'gafas'
create or replace function public.poner_accesorio(t text, c text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if t not in ('sombrero', 'gafas') then raise exception 'Tipo no válido'; end if;
  if c is not null and not exists (
      select 1 from public.accesorios_dueno d join public.accesorios_catalogo a on a.clave = d.clave
      where d.usuario = auth.uid() and d.clave = c and a.tipo = t) then
    raise exception 'No tienes ese accesorio';
  end if;
  if t = 'sombrero' then update public.perfiles set mascota_sombrero = c where id = auth.uid();
  else update public.perfiles set mascota_gafas = c where id = auth.uid(); end if;
end $$;

-- Mascota con accesorios, para mostrarla en perfiles
drop function if exists public.mascota_completa(uuid);
create or replace function public.mascota_completa(u uuid)
returns table (especie text, sombrero text, gafas text)
language sql stable security definer set search_path = '' as $$
  select p.mascota, p.mascota_sombrero, p.mascota_gafas from public.perfiles p
  where p.id = u and p.mascota is not null and not public.bloqueo_entre(auth.uid(), u);
$$;

-- Premios del top semanal de la semana pasada: 1o = 3 gemas, 2o = 2, 3o = 1 (una vez por juego y semana)
create table if not exists public.premios_semana (
  usuario uuid not null references auth.users on delete cascade,
  juego text not null,
  semana date not null,
  puesto integer not null,
  gemas integer not null,
  primary key (usuario, juego, semana)
);
alter table public.premios_semana enable row level security;
revoke all on public.premios_semana from authenticated;

create or replace function public.reclamar_premios() returns integer
language plpgsql security definer set search_path = '' as $$
declare j record; r record; sem date; total integer := 0; g integer;
begin
  sem := (date_trunc('week', now() at time zone 'America/Mexico_City') - interval '7 days')::date;
  for j in select clave from public.juegos where activo loop
    for r in select * from public.ranking_semana(j.clave, 1) where usuario = auth.uid() and puesto <= 3 and puntos > 0 loop
      g := case r.puesto when 1 then 3 when 2 then 2 else 1 end;
      insert into public.premios_semana (usuario, juego, semana, puesto, gemas)
      values (auth.uid(), j.clave, sem, r.puesto, g) on conflict do nothing;
      if found then
        update public.perfiles set gemas = gemas + g where id = auth.uid();
        total := total + g;
      end if;
    end loop;
  end loop;
  return total;
end $$;

insert into public.juegos (clave, nombre, puntos_por_segundo, max_segundos) values
  ('carriles', 'Carriles', 30, 900)
on conflict do nothing;

do $$
declare f text;
begin
  foreach f in array array['comprar_mascota(text)', 'comprar_accesorio(text)', 'poner_accesorio(text, text)',
      'mascota_completa(uuid)', 'reclamar_premios()', 'abrir_huevo()'] loop
    execute 'revoke execute on function public.' || f || ' from public';
    execute 'grant execute on function public.' || f || ' to authenticated';
  end loop;
end $$;

-- ===== version 20: notificaciones push (tokens de los celulares) =====
create table if not exists public.tokens_push (
  token text primary key,
  usuario uuid not null references auth.users on delete cascade,
  actualizado timestamptz not null default now()
);
create index if not exists tokens_push_usuario_idx on public.tokens_push (usuario);
alter table public.tokens_push enable row level security;
revoke all on public.tokens_push from authenticated;

-- El celular guarda su token; si el mismo celular entra con otra cuenta, el token pasa a esa cuenta
create or replace function public.guardar_token(t text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then raise exception 'Entra primero'; end if;
  if t is null or char_length(t) < 20 or char_length(t) > 400 then raise exception 'Token no válido'; end if;
  insert into public.tokens_push (token, usuario) values (t, auth.uid())
  on conflict (token) do update set usuario = auth.uid(), actualizado = now();
end $$;
create or replace function public.quitar_token(t text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.tokens_push where token = t and usuario = auth.uid();
end $$;
revoke execute on function public.guardar_token(text), public.quitar_token(text) from public;
grant execute on function public.guardar_token(text), public.quitar_token(text) to authenticated;

-- ===== version 21: que notificaciones del celular quiero =====
create table if not exists public.ajustes_push (
  usuario uuid primary key default auth.uid() references auth.users on delete cascade,
  privados boolean not null default true,
  general boolean not null default false,
  ultimo_general timestamptz
);
alter table public.ajustes_push enable row level security;
drop policy if exists "mis ajustes push" on public.ajustes_push;
create policy "mis ajustes push" on public.ajustes_push for all to authenticated
  using (usuario = (select auth.uid())) with check (usuario = (select auth.uid()));
revoke all on public.ajustes_push from authenticated;
grant select on public.ajustes_push to authenticated;
grant insert (usuario, privados, general), update (privados, general) on public.ajustes_push to authenticated;

-- ===== version 22: cuidar a la mascota e insignias =====
alter table public.perfiles add column if not exists ultima_comida timestamptz;
alter table public.perfiles add column if not exists ultimo_mimo timestamptz;

-- Dar de comer: 5 monedas, una vez por hora
create or replace function public.dar_comida() returns void
language plpgsql security definer set search_path = '' as $$
declare p public.perfiles;
begin
  select * into p from public.perfiles where id = auth.uid() for update;
  if not found or p.mascota is null then raise exception 'Primero elige una mascota'; end if;
  if p.ultima_comida is not null and p.ultima_comida > now() - interval '1 hour' then
    raise exception 'Todavía no tiene hambre (espera un rato)';
  end if;
  if p.monedas < 5 then raise exception 'Te faltan monedas (cuesta 5)'; end if;
  update public.perfiles set monedas = monedas - 5, ultima_comida = now() where id = auth.uid();
end $$;

-- Mimar: gratis, cada 30 minutos
create or replace function public.dar_mimo() returns void
language plpgsql security definer set search_path = '' as $$
declare p public.perfiles;
begin
  select * into p from public.perfiles where id = auth.uid() for update;
  if not found or p.mascota is null then raise exception 'Primero elige una mascota'; end if;
  if p.ultimo_mimo is not null and p.ultimo_mimo > now() - interval '30 minutes' then
    raise exception 'Ya la mimaste hace poco';
  end if;
  update public.perfiles set ultimo_mimo = now() where id = auth.uid();
end $$;

-- La mascota ahora incluye su animo (0 triste a 1 feliz) para que otros la vean
drop function if exists public.mascota_completa(uuid);
create or replace function public.mascota_completa(u uuid)
returns table (especie text, sombrero text, gafas text, animo numeric)
language sql stable security definer set search_path = '' as $$
  select p.mascota, p.mascota_sombrero, p.mascota_gafas,
    round((1 - 0.5 * least(coalesce(extract(epoch from (now() - p.ultima_comida)) / 86400, 1), 1)
             - 0.5 * least(coalesce(extract(epoch from (now() - p.ultimo_mimo)) / 86400, 1), 1))::numeric, 2)
  from public.perfiles p
  where p.id = u and p.mascota is not null and not public.bloqueo_entre(auth.uid(), u);
$$;

-- Insignias que se ganan solas
create or replace function public.insignias_de(u uuid) returns table (clave text, nombre text)
language sql stable security definer set search_path = '' as $$
  select i.clave, i.nombre from (
    select 'pionero' as clave, 'Pionero de la beta' as nombre
      where exists (select 1 from auth.users a where a.id = u and a.created_at < '2027-01-15'::timestamptz)
    union all select 'racha', 'Racha de 7 días'
      where exists (select 1 from public.perfiles p where p.id = u and p.racha_diaria >= 7)
    union all select 'campeon', 'Campeón semanal'
      where exists (select 1 from public.premios_semana s where s.usuario = u and s.puesto = 1)
    union all select 'top3', 'Top 3 semanal'
      where exists (select 1 from public.premios_semana s where s.usuario = u)
    union all select 'coleccion', 'Coleccionista (8+ mascotas)'
      where (select count(*) from public.mascotas_dueno d where d.usuario = u) >= 8
    union all select 'jugador', 'Jugador (50+ partidas)'
      where (select count(*) from public.partidas q where q.usuario = u and q.fin is not null) >= 50
  ) i
  where not public.bloqueo_entre(auth.uid(), u);
$$;

do $$
declare f text;
begin
  foreach f in array array['dar_comida()', 'dar_mimo()', 'mascota_completa(uuid)', 'insignias_de(uuid)'] loop
    execute 'revoke execute on function public.' || f || ' from public';
    execute 'grant execute on function public.' || f || ' to authenticated';
  end loop;
end $$;

-- ===== version 22: mega admin, advertencias (3 en 7 horas = suspension), "star" en comentarios =====
alter table public.perfiles add column if not exists mega boolean not null default false;
revoke insert (mega), update (mega) on public.perfiles from authenticated;

create or replace function public.soy_mega() returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select mega from public.perfiles where id = auth.uid()), false);
$$;
revoke execute on function public.soy_mega() from public;
grant execute on function public.soy_mega() to authenticated;

-- Los admins normales solo pueden suspender hasta 1 hora; el mega admin sin limite (0 = para siempre)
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
  return u.nombre;
end $$;

-- Solo el mega admin nombra o quita admins (por ID de 8 numeros)
create or replace function public.mega_poner_admin(c text, valor boolean) returns text
language plpgsql security definer set search_path = '' as $$
declare u public.perfiles;
begin
  if not public.soy_mega() then raise exception 'Solo el mega admin puede hacer eso'; end if;
  select * into u from public.perfiles where codigo = trim(c);
  if not found then raise exception 'No existe ese ID'; end if;
  if u.mega then raise exception 'No se puede cambiar al mega admin'; end if;
  update public.perfiles set admin = valor where id = u.id;
  return u.nombre;
end $$;

-- Advertencias: 3 en menos de 7 horas = suspension automatica de 72 horas
create table if not exists public.advertencias (
  id bigint generated always as identity primary key,
  usuario uuid not null references auth.users on delete cascade,
  admin uuid,
  motivo text not null,
  visto boolean not null default false,
  creado timestamptz not null default now()
);
create index if not exists advertencias_usuario_idx on public.advertencias (usuario, creado);
alter table public.advertencias enable row level security;
revoke all on public.advertencias from authenticated;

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
  select count(*) into n from public.advertencias where usuario = u.id and creado > now() - interval '7 hours';
  if n >= 3 then
    insert into public.suspensiones (usuario, hasta, motivo)
    values (u.id, now() + interval '72 hours', '3 advertencias seguidas')
    on conflict (usuario) do update set hasta = excluded.hasta, motivo = excluded.motivo;
    return u.nombre || ' llegó a ' || n || ' advertencias y quedó suspendido 72 horas';
  end if;
  return u.nombre || ' tiene ' || n || ' de 3 advertencias (se cuentan las de las últimas 7 horas)';
end $$;

-- La persona ve sus advertencias nuevas al abrir la app
create or replace function public.mis_advertencias_nuevas()
returns table (motivo text, cuantas integer)
language plpgsql security definer set search_path = '' as $$
declare n integer;
begin
  select count(*) into n from public.advertencias where usuario = auth.uid() and creado > now() - interval '7 hours';
  return query
    select a.motivo, n from public.advertencias a where a.usuario = auth.uid() and not a.visto order by a.id;
  update public.advertencias set visto = true where usuario = auth.uid() and not visto;
end $$;

do $$
declare f text;
begin
  foreach f in array array['admin_suspender(text, integer, text)', 'mega_poner_admin(text, boolean)',
      'admin_advertir(text, text)', 'mis_advertencias_nuevas()'] loop
    execute 'revoke execute on function public.' || f || ' from public';
    execute 'grant execute on function public.' || f || ' to authenticated';
  end loop;
end $$;

-- Si comentas en un perfil solo "star" o "stars" (o la estrella), le das estrella (lo sigues)
create or replace function public.star_por_comentario() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.autor <> new.perfil
     and lower(trim(new.texto)) in ('star', 'stars', '⭐', '⭐️', 'estrella')
     and not public.bloqueo_entre(new.autor, new.perfil) then
    insert into public.seguidores (seguidor, seguido) values (new.autor, new.perfil) on conflict do nothing;
  end if;
  return new;
end $$;
drop trigger if exists star_por_comentario on public.comentarios_perfil;
create trigger star_por_comentario after insert on public.comentarios_perfil
  for each row execute function public.star_por_comentario();

-- ===== version 23: un celular con cuenta suspendida no puede crear otra cuenta nueva =====
-- Se guarda solo un resumen (hash) del identificador del celular, nunca el identificador original.
create table if not exists public.dispositivos (
  huella text not null,
  usuario uuid not null references auth.users on delete cascade,
  visto timestamptz not null default now(),
  primary key (huella, usuario)
);
create index if not exists dispositivos_usuario_idx on public.dispositivos (usuario);
alter table public.dispositivos enable row level security;
revoke all on public.dispositivos from authenticated;

create or replace function public.registrar_dispositivo(h text) returns void
language plpgsql security definer set search_path = '' as $$
declare r text;
begin
  if auth.uid() is null then raise exception 'Entra primero'; end if;
  if h is null or char_length(h) < 8 or char_length(h) > 80 then raise exception 'Identificador no válido'; end if;
  r := encode(sha256(convert_to(h, 'utf8')), 'hex');
  insert into public.dispositivos (huella, usuario) values (r, auth.uid())
  on conflict (huella, usuario) do update set visto = now();
end $$;
revoke execute on function public.registrar_dispositivo(text) from public;
grant execute on function public.registrar_dispositivo(text) to authenticated;

-- Al crear un perfil nuevo: si en ese celular hay otra cuenta suspendida (o vetada), no se puede
create or replace function public.revisar_dispositivo_nuevo() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if exists (
    select 1 from public.dispositivos mio
    join public.dispositivos otro on otro.huella = mio.huella and otro.usuario <> mio.usuario
    join public.suspensiones s on s.usuario = otro.usuario and s.hasta > now()
    where mio.usuario = new.id
  ) then
    raise exception 'Este celular tiene una cuenta suspendida. Podrás crear otra cuando termine la suspensión';
  end if;
  return new;
end $$;
drop trigger if exists revisar_dispositivo_nuevo on public.perfiles;
create trigger revisar_dispositivo_nuevo before insert on public.perfiles
  for each row execute function public.revisar_dispositivo_nuevo();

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

-- ===== version 25: mostrar u ocultar la mascota en el perfil =====
alter table public.perfiles add column if not exists mascota_visible boolean not null default true;

create or replace function public.mascota_mostrar(v boolean) returns void
language sql security definer set search_path = '' as $$
  update public.perfiles set mascota_visible = coalesce(v, true) where id = auth.uid();
$$;
revoke execute on function public.mascota_mostrar(boolean) from public;
grant execute on function public.mascota_mostrar(boolean) to authenticated;

-- Si la persona la oculta, no sale en su perfil para nadie
create or replace function public.mascota_completa(u uuid)
returns table (especie text, sombrero text, gafas text, animo numeric)
language sql stable security definer set search_path = '' as $$
  select p.mascota, p.mascota_sombrero, p.mascota_gafas,
    round((1 - 0.5 * least(coalesce(extract(epoch from (now() - p.ultima_comida)) / 86400, 1), 1)
             - 0.5 * least(coalesce(extract(epoch from (now() - p.ultimo_mimo)) / 86400, 1), 1))::numeric, 2)
  from public.perfiles p
  where p.id = u and p.mascota is not null and p.mascota_visible and not public.bloqueo_entre(auth.uid(), u);
$$;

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

-- ===== version 27: permisos para la llave de servidor (la usan la funcion de notificaciones y el bot) =====
grant usage on schema public to service_role;
grant select, insert, update, delete on all tables in schema public to service_role;
grant usage, select on all sequences in schema public to service_role;
grant execute on all functions in schema public to service_role;
alter default privileges in schema public grant select, insert, update, delete on tables to service_role;
alter default privileges in schema public grant usage, select on sequences to service_role;
alter default privileges in schema public grant execute on functions to service_role;

-- ===== version 28: avisos del chat general activados para todos (cada quien puede apagarlos) =====
create table if not exists public.migraciones (nombre text primary key, hecho timestamptz not null default now());
alter table public.migraciones enable row level security;
revoke all on public.migraciones from authenticated;
alter table public.ajustes_push alter column general set default true;
do $$
begin
  if not exists (select 1 from public.migraciones where nombre = 'general_activo') then
    update public.ajustes_push set general = true;
    insert into public.migraciones (nombre) values ('general_activo');
  end if;
end $$;
grant select, insert, update, delete on public.migraciones to service_role;

-- ===== version 29: canciones de Deezer en notas y privados =====
alter table public.notas_musica drop constraint if exists notas_musica_portada_check;
alter table public.notas_musica drop constraint if exists notas_musica_preview_check;
alter table public.notas_musica add constraint notas_musica_portada_check
  check (portada is null or (char_length(portada) <= 400 and portada ~ $re$^https://[A-Za-z0-9.-]+\.((mzstatic|apple)\.com|dzcdn\.net)/$re$));
alter table public.notas_musica add constraint notas_musica_preview_check
  check (preview is null or (char_length(preview) <= 400 and preview ~ $re$^https://[A-Za-z0-9.-]+\.((mzstatic|apple)\.com|dzcdn\.net)/$re$));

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

-- ===== version 32: adornos con niveles (anuncios / monedas / gemas), racha nueva, premios del top =====
-- Se puede pegar mas de una vez.

-- 1) Ajustes de la app (por ahora los anuncios son SIMULADOS)
create table if not exists public.ajustes_app (clave text primary key, valor text not null);
alter table public.ajustes_app enable row level security;
revoke all on public.ajustes_app from anon, authenticated;
insert into public.ajustes_app (clave, valor) values ('anuncios_reales', 'no') on conflict do nothing;

-- 2) Catalogo de adornos (animaciones de perfil y marcos)
create table if not exists public.adorno_catalogo (
  clave text primary key,                       -- 'anim:llamas' / 'marco:neon'
  tipo text not null check (tipo in ('anim', 'marco')),
  nivel text not null check (nivel in ('basico', 'normal', 'mejor', 'epico', 'exclusivo')),
  anuncios integer not null default 0,
  monedas integer not null default 0,
  gemas integer not null default 0
);
alter table public.adorno_catalogo enable row level security;
revoke all on public.adorno_catalogo from anon, authenticated;

create table if not exists public.adorno_dueno (
  usuario uuid not null references auth.users on delete cascade,
  clave text not null references public.adorno_catalogo on delete cascade,
  creado timestamptz not null default now(),
  primary key (usuario, clave)
);
alter table public.adorno_dueno enable row level security;
revoke all on public.adorno_dueno from anon, authenticated;

create table if not exists public.adorno_progreso (
  usuario uuid not null references auth.users on delete cascade,
  clave text not null references public.adorno_catalogo on delete cascade,
  anuncios integer not null default 0,
  primary key (usuario, clave)
);
alter table public.adorno_progreso enable row level security;
revoke all on public.adorno_progreso from anon, authenticated;

create table if not exists public.anuncio_log (
  usuario uuid not null references auth.users on delete cascade,
  creado timestamptz not null default now()
);
create index if not exists anuncio_log_usuario on public.anuncio_log (usuario, creado desc);
alter table public.anuncio_log enable row level security;
revoke all on public.anuncio_log from anon, authenticated;

-- Precios por nivel: basico gratis; normal 5 anuncios / 300; mejor 15 / 1000; epico 30 / 2500; exclusivo solo gemas
insert into public.adorno_catalogo (clave, tipo, nivel, anuncios, monedas, gemas)
select 'anim:' || k, 'anim', n,
  case n when 'normal' then 5 when 'mejor' then 15 when 'epico' then 30 else 0 end,
  case n when 'normal' then 300 when 'mejor' then 1000 when 'epico' then 2500 else 0 end, 0
from (values
  ('espinas','basico'),('alas','basico'),('telarana','basico'),('lluvia','basico'),('sigilo','basico'),('corazones','basico'),('cruces','basico'),
  ('llamas','normal'),('rayos','normal'),('murcielagos','normal'),('cadenas','normal'),('petalos','normal'),('estrellas','normal'),('nieve','normal'),('notas','normal'),
  ('matriz','mejor'),('ecualizador','mejor'),('burbujas','mejor'),('aurora','mejor'),
  ('cromo','epico'),('tornasol','epico')) as t(k, n)
on conflict (clave) do nothing;

insert into public.adorno_catalogo (clave, tipo, nivel, anuncios, monedas, gemas) values
  ('anim:vidrio', 'anim', 'exclusivo', 0, 0, 300),
  ('anim:aero', 'anim', 'exclusivo', 0, 0, 450)
on conflict (clave) do nothing;

insert into public.adorno_catalogo (clave, tipo, nivel, anuncios, monedas, gemas)
select 'marco:' || k, 'marco', n,
  case n when 'normal' then 5 when 'mejor' then 15 when 'epico' then 30 else 0 end,
  case n when 'normal' then 300 when 'mejor' then 1000 when 'epico' then 2500 else 0 end, 0
from (values
  ('cromo','basico'),('sangre','basico'),('espinas','basico'),
  ('rgb','normal'),('flamas','normal'),('tribal','normal'),('alas','normal'),('cuernos','normal'),
  ('neon','mejor'),('hielo','mejor'),('sakura','mejor'),('orbitas','mejor'),
  ('corona','epico'),('halo','epico'),('glitch','epico')) as t(k, n)
on conflict (clave) do nothing;

insert into public.adorno_catalogo (clave, tipo, nivel, anuncios, monedas, gemas) values
  ('marco:cromado', 'marco', 'exclusivo', 0, 0, 200),
  ('marco:tornasol', 'marco', 'exclusivo', 0, 0, 300),
  ('marco:cristal', 'marco', 'exclusivo', 0, 0, 450),
  ('marco:aqua', 'marco', 'exclusivo', 0, 0, 600)
on conflict (clave) do nothing;

-- Quien ya trae un adorno puesto se lo queda
insert into public.adorno_dueno (usuario, clave)
select p.id, 'anim:' || p.animacion from public.perfiles p
  join public.adorno_catalogo c on c.clave = 'anim:' || p.animacion
on conflict do nothing;
insert into public.adorno_dueno (usuario, clave)
select p.id, 'marco:' || p.marco from public.perfiles p
  join public.adorno_catalogo c on c.clave = 'marco:' || p.marco
on conflict do nothing;

-- 3) Para ponerte un adorno tienes que tenerlo (los basicos son de todos). Ya no se piden estrellas para los marcos
create or replace function public.revisar_perfil() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() = new.id and exists (select 1 from public.suspensiones s where s.usuario = new.id and s.hasta > now()) then
    raise exception 'Tu cuenta está suspendida';
  end if;
  return new;
end $$;

create or replace function public.revisar_adorno() returns trigger
language plpgsql security definer set search_path = '' as $$
declare k text; n text;
begin
  if auth.uid() is null or auth.uid() <> new.id or public.soy_mega() then return new; end if;
  if tg_op = 'INSERT' or new.animacion is distinct from old.animacion then
    k := 'anim:' || new.animacion;
    select nivel into n from public.adorno_catalogo where clave = k;
    if n is not null and n <> 'basico'
       and not exists (select 1 from public.adorno_dueno d where d.usuario = new.id and d.clave = k) then
      raise exception 'Todavía no tienes esa animación. Desbloquéala en la tienda';
    end if;
  end if;
  if tg_op = 'INSERT' or new.marco is distinct from old.marco then
    k := 'marco:' || new.marco;
    select nivel into n from public.adorno_catalogo where clave = k;
    if n is not null and n <> 'basico'
       and not exists (select 1 from public.adorno_dueno d where d.usuario = new.id and d.clave = k) then
      raise exception 'Todavía no tienes ese marco. Desbloquéalo en la tienda';
    end if;
  end if;
  return new;
end $$;
drop trigger if exists revisar_adorno on public.perfiles;
create trigger revisar_adorno before insert or update on public.perfiles
  for each row execute function public.revisar_adorno();

-- 4) Lista para la tienda
create or replace function public.adornos_lista()
returns table (clave text, tipo text, nivel text, anuncios integer, monedas integer, gemas integer, tengo boolean, progreso integer)
language sql stable security definer set search_path = '' as $$
  select c.clave, c.tipo, c.nivel, c.anuncios, c.monedas, c.gemas,
    c.nivel = 'basico' or exists (select 1 from public.adorno_dueno d where d.usuario = auth.uid() and d.clave = c.clave),
    coalesce((select g.anuncios from public.adorno_progreso g where g.usuario = auth.uid() and g.clave = c.clave), 0)
  from public.adorno_catalogo c
  order by c.tipo, case c.nivel when 'basico' then 0 when 'normal' then 1 when 'mejor' then 2 when 'epico' then 3 else 4 end, c.clave;
$$;

-- 5) Anuncios (SIMULADOS mientras ajustes_app.anuncios_reales = 'no'). Pasan al menos 20 segundos entre uno y otro.
create or replace function public.anuncio_permitido() returns void
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then raise exception 'Debes iniciar sesión'; end if;
  if exists (select 1 from public.ajustes_app where clave = 'anuncios_reales' and valor = 'si') then
    raise exception 'Los anuncios reales se validan en el servidor';
  end if;
  if exists (select 1 from public.suspensiones s where s.usuario = auth.uid() and s.hasta > now()) then
    raise exception 'Tu cuenta está suspendida';
  end if;
  if exists (select 1 from public.anuncio_log where usuario = auth.uid() and creado > now() - interval '20 seconds') then
    raise exception 'Espera unos segundos para el siguiente anuncio';
  end if;
  delete from public.anuncio_log where usuario = auth.uid() and creado < now() - interval '14 days';
  insert into public.anuncio_log (usuario) values (auth.uid());
end $$;

create or replace function public.adorno_anuncio(c text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare a public.adorno_catalogo; v integer;
begin
  select * into a from public.adorno_catalogo where clave = c;
  if not found then raise exception 'Ese adorno no existe'; end if;
  if a.nivel in ('basico', 'exclusivo') then raise exception 'Ese adorno no se desbloquea con anuncios'; end if;
  if exists (select 1 from public.adorno_dueno where usuario = auth.uid() and clave = c) then
    raise exception 'Ya lo tienes';
  end if;
  perform public.anuncio_permitido();
  insert into public.adorno_progreso (usuario, clave, anuncios) values (auth.uid(), c, 1)
  on conflict (usuario, clave) do update set anuncios = public.adorno_progreso.anuncios + 1
  returning anuncios into v;
  if v >= a.anuncios then
    insert into public.adorno_dueno (usuario, clave) values (auth.uid(), c) on conflict do nothing;
    delete from public.adorno_progreso where usuario = auth.uid() and clave = c;
    return jsonb_build_object('progreso', a.anuncios, 'necesita', a.anuncios, 'desbloqueado', true);
  end if;
  return jsonb_build_object('progreso', v, 'necesita', a.anuncios, 'desbloqueado', false);
end $$;

create or replace function public.adorno_comprar(c text) returns void
language plpgsql security definer set search_path = '' as $$
declare a public.adorno_catalogo; p public.perfiles;
begin
  select * into a from public.adorno_catalogo where clave = c;
  if not found then raise exception 'Ese adorno no existe'; end if;
  if a.nivel = 'basico' or exists (select 1 from public.adorno_dueno where usuario = auth.uid() and clave = c) then
    raise exception 'Ya lo tienes';
  end if;
  select * into p from public.perfiles where id = auth.uid() for update;
  if not found then raise exception 'Primero guarda tu perfil'; end if;
  if a.nivel = 'exclusivo' then
    if p.gemas < a.gemas then raise exception 'Te faltan % gemas', a.gemas - p.gemas; end if;
    update public.perfiles set gemas = gemas - a.gemas where id = auth.uid();
  else
    if p.monedas < a.monedas then raise exception 'Te faltan % monedas', a.monedas - p.monedas; end if;
    update public.perfiles set monedas = monedas - a.monedas where id = auth.uid();
  end if;
  insert into public.adorno_dueno (usuario, clave) values (auth.uid(), c);
  delete from public.adorno_progreso where usuario = auth.uid() and clave = c;
end $$;

-- Un anuncio = 10 monedas
create or replace function public.anuncio_monedas() returns integer
language plpgsql security definer set search_path = '' as $$
begin
  perform public.anuncio_permitido();
  update public.perfiles set monedas = monedas + 10 where id = auth.uid();
  if not found then raise exception 'Primero guarda tu perfil'; end if;
  return 10;
end $$;

-- 6) Racha de 7 dias: 10, 15, 20, 25, 30, 40, 100 (y se repite). Un anuncio despues duplica el premio de hoy
alter table public.perfiles add column if not exists diario_doble date;

create or replace function public.premio_racha(n integer) returns integer
language sql immutable set search_path = '' as $$
  select (array[10, 15, 20, 25, 30, 40, 100])[((greatest(n, 1) - 1) % 7) + 1];
$$;

create or replace function public.reclamar_diario() returns integer
language plpgsql security definer set search_path = '' as $$
declare p public.perfiles; hoy date := (now() at time zone 'America/Mexico_City')::date; n integer; premio integer;
begin
  select * into p from public.perfiles where id = auth.uid() for update;
  if not found then raise exception 'Primero guarda tu perfil'; end if;
  if p.ultimo_diario = hoy then raise exception 'Ya reclamaste tus monedas de hoy'; end if;
  n := case when p.ultimo_diario = hoy - 1 then p.racha_diaria + 1 else 1 end;
  premio := public.premio_racha(n);
  update public.perfiles set monedas = monedas + premio, ultimo_diario = hoy, racha_diaria = n where id = auth.uid();
  return premio;
end $$;

create or replace function public.duplicar_diario() returns integer
language plpgsql security definer set search_path = '' as $$
declare p public.perfiles; hoy date := (now() at time zone 'America/Mexico_City')::date; premio integer;
begin
  select * into p from public.perfiles where id = auth.uid() for update;
  if not found then raise exception 'Primero guarda tu perfil'; end if;
  if p.ultimo_diario is distinct from hoy then raise exception 'Primero reclama tu premio de hoy'; end if;
  if p.diario_doble = hoy then raise exception 'Ya duplicaste tu premio de hoy'; end if;
  perform public.anuncio_permitido();
  premio := public.premio_racha(p.racha_diaria);
  update public.perfiles set monedas = monedas + premio, diario_doble = hoy where id = auth.uid();
  return premio;
end $$;

-- 7) Premios del top semanal: 1o 300 monedas + 3 gemas, 2o 200, 3o 100 (una vez por juego y semana)
alter table public.premios_semana add column if not exists monedas integer not null default 0;

create or replace function public.reclamar_premios2() returns table (monedas integer, gemas integer)
language plpgsql security definer set search_path = '' as $$
declare j record; r record; sem date; tm integer := 0; tg integer := 0; m integer; g integer;
begin
  sem := (date_trunc('week', now() at time zone 'America/Mexico_City') - interval '7 days')::date;
  for j in select clave from public.juegos where activo loop
    for r in select * from public.ranking_semana(j.clave, 1) where usuario = auth.uid() and puesto <= 3 and puntos > 0 loop
      m := case r.puesto when 1 then 300 when 2 then 200 else 100 end;
      g := case r.puesto when 1 then 3 else 0 end;
      insert into public.premios_semana (usuario, juego, semana, puesto, gemas, monedas)
      values (auth.uid(), j.clave, sem, r.puesto, g, m) on conflict do nothing;
      if found then
        update public.perfiles set monedas = monedas + m, gemas = gemas + g where id = auth.uid();
        tm := tm + m; tg := tg + g;
      end if;
    end loop;
  end loop;
  return query select tm, tg;
end $$;

do $$
declare f text;
begin
  foreach f in array array['adornos_lista()', 'adorno_anuncio(text)', 'adorno_comprar(text)',
      'anuncio_monedas()', 'duplicar_diario()', 'reclamar_diario()', 'reclamar_premios2()'] loop
    execute 'revoke execute on function public.' || f || ' from public';
    execute 'grant execute on function public.' || f || ' to authenticated';
  end loop;
  foreach f in array array['anuncio_permitido()', 'revisar_adorno()', 'premio_racha(integer)'] loop
    execute 'revoke execute on function public.' || f || ' from public';
  end loop;
end $$;

-- ===== version 33: precios mas altos de mascotas, accesorios y huevo =====
-- Se puede pegar mas de una vez.
update public.mascotas_catalogo set precio = case rareza when 'comun' then 300 when 'rara' then 900 else 2500 end
  where not gemas;
update public.accesorios_catalogo set precio = case clave
  when 'gorra' then 180 when 'lazo' then 180 when 'mago' then 450
  when 'sol' then 240 when 'corazon' then 360 when 'redondas' then 240
  else precio end
  where not gemas;

-- Huevo sorpresa: ahora cuesta 600. Repetida = te regresan 150
create or replace function public.abrir_huevo() returns table (especie text, nueva boolean)
language plpgsql security definer set search_path = '' as $$
declare x numeric := random() * 100; r text; e text; es_nueva boolean;
begin
  perform 1 from public.perfiles where id = auth.uid() for update;
  if not found then raise exception 'Primero guarda tu perfil'; end if;
  if (select monedas from public.perfiles where id = auth.uid()) < 600 then
    raise exception 'Te faltan monedas (cuesta 600)';
  end if;
  r := case when x < 70 then 'comun' when x < 95 then 'rara' else 'epica' end;
  select c.especie into e from public.mascotas_catalogo c
    where c.rareza = r and not c.exclusiva order by random() limit 1;
  update public.perfiles set monedas = monedas - 600 where id = auth.uid();
  insert into public.mascotas_dueno (usuario, especie) values (auth.uid(), e) on conflict do nothing;
  es_nueva := found;
  if not es_nueva then
    update public.perfiles set monedas = monedas + 150 where id = auth.uid();
  end if;
  update public.perfiles set mascota = e where id = auth.uid() and mascota is null;
  return query select e, es_nueva;
end $$;
revoke execute on function public.abrir_huevo() from public;
grant execute on function public.abrir_huevo() to authenticated;

-- ===== version 35: intercambios en privado (estilo Adopt Me) =====
-- Los dos ponen cosas, se reinicia un contador de 5 s cada vez que algo cambia, y los dos aceptan.
-- Solo entre personas del mismo grupo de edad, con estrella mutua, y no se intercambian gemas ni exclusivos.
-- Se puede pegar mas de una vez.

create table if not exists public.intercambios (
  id bigint generated always as identity primary key,
  de uuid not null references auth.users on delete cascade,
  para uuid not null references auth.users on delete cascade,
  estado text not null default 'abierto' check (estado in ('abierto', 'aceptado', 'cancelado')),
  acepta_de boolean not null default false,
  acepta_para boolean not null default false,
  cambiado_en timestamptz not null default now(),
  creado timestamptz not null default now(),
  check (de <> para)
);
create index if not exists intercambios_de on public.intercambios (de, estado);
create index if not exists intercambios_para on public.intercambios (para, estado);
create table if not exists public.intercambio_items (
  intercambio bigint not null references public.intercambios on delete cascade,
  dueno uuid not null references auth.users on delete cascade,
  tipo text not null check (tipo in ('monedas', 'mascota', 'accesorio', 'adorno')),
  clave text not null,
  cantidad integer not null default 1 check (cantidad > 0),
  primary key (intercambio, dueno, tipo, clave)
);
alter table public.intercambios enable row level security;
alter table public.intercambio_items enable row level security;
revoke all on public.intercambios from anon, authenticated;
revoke all on public.intercambio_items from anon, authenticated;

-- '' si pueden intercambiar, o la razon
create or replace function public.ic_puede(a uuid, b uuid) returns text
language plpgsql stable security definer set search_path = '' as $$
begin
  if a is null or b is null or a = b then return 'Persona no válida'; end if;
  if public.bloqueo_entre(a, b) then return 'No puedes intercambiar con esta persona'; end if;
  if exists (select 1 from public.suspensiones s where s.usuario in (a, b) and s.hasta > now()) then
    return 'Una de las cuentas está suspendida';
  end if;
  if public.grupo_edad(a) is distinct from public.grupo_edad(b) then
    return 'Solo se intercambia entre personas del mismo grupo de edad';
  end if;
  if not exists (select 1 from public.seguidores where seguidor = a and seguido = b)
     or not exists (select 1 from public.seguidores where seguidor = b and seguido = a) then
    return 'Para intercambiar, los dos tienen que darse estrella';
  end if;
  if exists (select 1 from auth.users u where u.id in (a, b) and u.created_at > now() - interval '3 days') then
    return 'Las cuentas nuevas pueden intercambiar después de 3 días';
  end if;
  return '';
end $$;

create or replace function public.ic_caducar() returns void
language sql security definer set search_path = '' as $$
  update public.intercambios set estado = 'cancelado'
  where estado = 'abierto' and cambiado_en < now() - interval '30 minutes';
$$;

create or replace function public.intercambio_abrir(otro uuid) returns bigint
language plpgsql security definer set search_path = '' as $$
declare r text; i bigint;
begin
  if auth.uid() is null then raise exception 'Debes iniciar sesión'; end if;
  r := public.ic_puede(auth.uid(), otro);
  if r <> '' then raise exception '%', r; end if;
  perform public.ic_caducar();
  select id into i from public.intercambios
    where estado = 'abierto' and ((de = auth.uid() and para = otro) or (de = otro and para = auth.uid()));
  if i is not null then return i; end if;
  insert into public.intercambios (de, para) values (auth.uid(), otro) returning id into i;
  return i;
end $$;

create or replace function public.intercambio_abierto(otro uuid) returns bigint
language plpgsql security definer set search_path = '' as $$
declare i bigint;
begin
  perform public.ic_caducar();
  select id into i from public.intercambios
    where estado = 'abierto' and ((de = auth.uid() and para = otro) or (de = otro and para = auth.uid()));
  return i;
end $$;

create or replace function public.intercambio_estado(i bigint) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare x public.intercambios; otro uuid; yo_acepto boolean; otro_acepto boolean;
begin
  select * into x from public.intercambios where id = i;
  if not found or auth.uid() not in (x.de, x.para) then raise exception 'Intercambio no encontrado'; end if;
  if x.estado = 'abierto' and x.cambiado_en < now() - interval '30 minutes' then
    update public.intercambios set estado = 'cancelado' where id = i;
    x.estado := 'cancelado';
  end if;
  otro := case when auth.uid() = x.de then x.para else x.de end;
  yo_acepto := case when auth.uid() = x.de then x.acepta_de else x.acepta_para end;
  otro_acepto := case when auth.uid() = x.de then x.acepta_para else x.acepta_de end;
  return jsonb_build_object(
    'id', x.id, 'estado', x.estado, 'yo_acepto', yo_acepto, 'otro_acepto', otro_acepto,
    'segundos', floor(extract(epoch from (now() - x.cambiado_en)))::integer,
    'otro_nombre', (select nombre from public.perfiles where id = otro),
    'mis_items', coalesce((select jsonb_agg(jsonb_build_object('tipo', t.tipo, 'clave', t.clave, 'cantidad', t.cantidad))
        from public.intercambio_items t where t.intercambio = i and t.dueno = auth.uid()), '[]'::jsonb),
    'sus_items', coalesce((select jsonb_agg(jsonb_build_object('tipo', t.tipo, 'clave', t.clave, 'cantidad', t.cantidad))
        from public.intercambio_items t where t.intercambio = i and t.dueno = otro), '[]'::jsonb));
end $$;

-- Lo que tengo y se puede intercambiar
create or replace function public.intercambio_mis_cosas()
returns table (tipo text, clave text, cantidad integer)
language sql stable security definer set search_path = '' as $$
  select 'monedas', 'monedas', p.monedas from public.perfiles p where p.id = auth.uid() and p.monedas > 0
  union all
  select 'mascota', d.especie, 1 from public.mascotas_dueno d
    join public.mascotas_catalogo c on c.especie = d.especie
    where d.usuario = auth.uid() and not c.exclusiva and not c.gemas
  union all
  select 'accesorio', d.clave, 1 from public.accesorios_dueno d
    join public.accesorios_catalogo c on c.clave = d.clave
    where d.usuario = auth.uid() and not c.gemas
  union all
  select 'adorno', d.clave, 1 from public.adorno_dueno d
    join public.adorno_catalogo c on c.clave = d.clave
    where d.usuario = auth.uid() and c.nivel in ('normal', 'mejor', 'epico');
$$;

-- Revisa que 'quien' tenga el objeto, que se pueda intercambiar y que 'recibe' no lo tenga ya
create or replace function public.ic_objeto_ok(quien uuid, recibe uuid, t text, c text, n integer) returns text
language plpgsql stable security definer set search_path = '' as $$
begin
  if t = 'monedas' then
    if n < 1 or n > 5000 then return 'Puedes intercambiar de 1 a 5000 monedas'; end if;
    if (select monedas from public.perfiles where id = quien) < n then return 'No tienes tantas monedas'; end if;
  elsif t = 'mascota' then
    if not exists (select 1 from public.mascotas_dueno d join public.mascotas_catalogo m on m.especie = d.especie
        where d.usuario = quien and d.especie = c and not m.exclusiva and not m.gemas) then
      return 'Esa mascota no se puede intercambiar';
    end if;
    if exists (select 1 from public.mascotas_dueno where usuario = recibe and especie = c) then
      return 'La otra persona ya tiene esa mascota';
    end if;
  elsif t = 'accesorio' then
    if not exists (select 1 from public.accesorios_dueno d join public.accesorios_catalogo a on a.clave = d.clave
        where d.usuario = quien and d.clave = c and not a.gemas) then
      return 'Ese accesorio no se puede intercambiar';
    end if;
    if exists (select 1 from public.accesorios_dueno where usuario = recibe and clave = c) then
      return 'La otra persona ya tiene ese accesorio';
    end if;
  elsif t = 'adorno' then
    if not exists (select 1 from public.adorno_dueno d join public.adorno_catalogo a on a.clave = d.clave
        where d.usuario = quien and d.clave = c and a.nivel in ('normal', 'mejor', 'epico')) then
      return 'Ese adorno no se puede intercambiar';
    end if;
    if exists (select 1 from public.adorno_dueno where usuario = recibe and clave = c) then
      return 'La otra persona ya tiene ese adorno';
    end if;
  else
    return 'Tipo no válido';
  end if;
  return '';
end $$;

create or replace function public.intercambio_poner(i bigint, t text, c text, n integer default 1) returns void
language plpgsql security definer set search_path = '' as $$
declare x public.intercambios; otro uuid; r text;
begin
  select * into x from public.intercambios where id = i for update;
  if not found or auth.uid() not in (x.de, x.para) then raise exception 'Intercambio no encontrado'; end if;
  if x.estado <> 'abierto' or x.cambiado_en < now() - interval '30 minutes' then
    raise exception 'Este intercambio ya terminó';
  end if;
  otro := case when auth.uid() = x.de then x.para else x.de end;
  r := public.ic_puede(auth.uid(), otro);
  if r <> '' then raise exception '%', r; end if;
  if (select count(*) from public.intercambio_items where intercambio = i and dueno = auth.uid()
      and not (tipo = t and clave = c)) >= 6 then
    raise exception 'Máximo 6 cosas por persona';
  end if;
  r := public.ic_objeto_ok(auth.uid(), otro, t, c, case when t = 'monedas' then n else 1 end);
  if r <> '' then raise exception '%', r; end if;
  insert into public.intercambio_items (intercambio, dueno, tipo, clave, cantidad)
  values (i, auth.uid(), t, c, case when t = 'monedas' then n else 1 end)
  on conflict (intercambio, dueno, tipo, clave) do update set cantidad = excluded.cantidad;
  update public.intercambios set acepta_de = false, acepta_para = false, cambiado_en = now() where id = i;
end $$;

create or replace function public.intercambio_quitar(i bigint, t text, c text) returns void
language plpgsql security definer set search_path = '' as $$
declare x public.intercambios;
begin
  select * into x from public.intercambios where id = i for update;
  if not found or auth.uid() not in (x.de, x.para) or x.estado <> 'abierto' then
    raise exception 'Este intercambio ya terminó';
  end if;
  delete from public.intercambio_items where intercambio = i and dueno = auth.uid() and tipo = t and clave = c;
  update public.intercambios set acepta_de = false, acepta_para = false, cambiado_en = now() where id = i;
end $$;

create or replace function public.intercambio_cancelar(i bigint) returns void
language plpgsql security definer set search_path = '' as $$
begin
  update public.intercambios set estado = 'cancelado'
  where id = i and estado = 'abierto' and auth.uid() in (de, para);
end $$;

-- Pasa las cosas de uno al otro (todo o nada)
create or replace function public.ic_ejecutar(i bigint) returns void
language plpgsql security definer set search_path = '' as $$
declare x public.intercambios; f record; quien uuid; recibe uuid; r text;
begin
  select * into x from public.intercambios where id = i;
  perform 1 from public.perfiles where id in (x.de, x.para) order by id for update;
  if (select count(*) from public.intercambios where estado = 'aceptado' and cambiado_en > now() - interval '24 hours'
      and (de = x.de or para = x.de)) >= 10
     or (select count(*) from public.intercambios where estado = 'aceptado' and cambiado_en > now() - interval '24 hours'
      and (de = x.para or para = x.para)) >= 10 then
    raise exception 'Llegaron al límite de 10 intercambios por día';
  end if;
  for f in select * from public.intercambio_items where intercambio = i loop
    quien := f.dueno;
    recibe := case when f.dueno = x.de then x.para else x.de end;
    r := public.ic_objeto_ok(quien, recibe, f.tipo, f.clave, f.cantidad);
    if r <> '' then raise exception '%', r; end if;
  end loop;
  for f in select * from public.intercambio_items where intercambio = i loop
    quien := f.dueno;
    recibe := case when f.dueno = x.de then x.para else x.de end;
    if f.tipo = 'monedas' then
      update public.perfiles set monedas = monedas - f.cantidad where id = quien;
      update public.perfiles set monedas = monedas + f.cantidad where id = recibe;
    elsif f.tipo = 'mascota' then
      delete from public.mascotas_dueno where usuario = quien and especie = f.clave;
      insert into public.mascotas_dueno (usuario, especie) values (recibe, f.clave);
      update public.perfiles set mascota = null where id = quien and mascota = f.clave;
    elsif f.tipo = 'accesorio' then
      delete from public.accesorios_dueno where usuario = quien and clave = f.clave;
      insert into public.accesorios_dueno (usuario, clave) values (recibe, f.clave);
      update public.perfiles set mascota_sombrero = null where id = quien and mascota_sombrero = f.clave;
      update public.perfiles set mascota_gafas = null where id = quien and mascota_gafas = f.clave;
    else
      delete from public.adorno_dueno where usuario = quien and clave = f.clave;
      insert into public.adorno_dueno (usuario, clave) values (recibe, f.clave);
      update public.perfiles set animacion = 'ninguna' where id = quien and 'anim:' || animacion = f.clave;
      update public.perfiles set marco = 'ninguno' where id = quien and 'marco:' || marco = f.clave;
      update public.perfiles set tema_perfil = null where id = quien and 'tema:' || tema_perfil = f.clave;
    end if;
  end loop;
  update public.intercambios set estado = 'aceptado', cambiado_en = now() where id = i;
end $$;

create or replace function public.intercambio_aceptar(i bigint) returns boolean
language plpgsql security definer set search_path = '' as $$
declare x public.intercambios; otro uuid; r text;
begin
  select * into x from public.intercambios where id = i for update;
  if not found or auth.uid() not in (x.de, x.para) then raise exception 'Intercambio no encontrado'; end if;
  if x.estado <> 'abierto' or x.cambiado_en < now() - interval '30 minutes' then
    raise exception 'Este intercambio ya terminó';
  end if;
  otro := case when auth.uid() = x.de then x.para else x.de end;
  r := public.ic_puede(auth.uid(), otro);
  if r <> '' then raise exception '%', r; end if;
  if x.cambiado_en > now() - interval '5 seconds' then
    raise exception 'Espera 5 segundos desde el último cambio para aceptar';
  end if;
  if not exists (select 1 from public.intercambio_items where intercambio = i) then
    raise exception 'Pongan algo para intercambiar';
  end if;
  if auth.uid() = x.de then update public.intercambios set acepta_de = true where id = i;
  else update public.intercambios set acepta_para = true where id = i; end if;
  select * into x from public.intercambios where id = i;
  if x.acepta_de and x.acepta_para then
    perform public.ic_ejecutar(i);
    return true;
  end if;
  return false;
end $$;

do $$
declare f text;
begin
  foreach f in array array['intercambio_abrir(uuid)', 'intercambio_abierto(uuid)', 'intercambio_estado(bigint)',
      'intercambio_mis_cosas()', 'intercambio_poner(bigint,text,text,integer)', 'intercambio_quitar(bigint,text,text)',
      'intercambio_cancelar(bigint)', 'intercambio_aceptar(bigint)'] loop
    execute 'revoke execute on function public.' || f || ' from public';
    execute 'grant execute on function public.' || f || ' to authenticated';
  end loop;
  foreach f in array array['ic_puede(uuid,uuid)', 'ic_caducar()', 'ic_objeto_ok(uuid,uuid,text,text,integer)', 'ic_ejecutar(bigint)'] loop
    execute 'revoke execute on function public.' || f || ' from public';
  end loop;
end $$;

-- ===== version 36: estilos de perfil (temas) tambien se desbloquean =====
-- Se puede pegar mas de una vez.
alter table public.adorno_catalogo drop constraint if exists adorno_catalogo_tipo_check;
alter table public.adorno_catalogo add constraint adorno_catalogo_tipo_check check (tipo in ('anim', 'marco', 'tema', 'nombre', 'burbuja'));

insert into public.adorno_catalogo (clave, tipo, nivel, anuncios, monedas, gemas)
select 'tema:' || k, 'tema', n,
  case n when 'normal' then 5 when 'mejor' then 15 when 'epico' then 30 else 0 end,
  case n when 'normal' then 300 when 'mejor' then 1000 when 'epico' then 2500 else 0 end, 0
from (values
  ('emo','basico'),('lila','basico'),('sangre','basico'),('voca','basico'),
  ('rosa','normal'),('menta','normal'),('lavacielo','normal'),('durazno','normal'),
  ('cromo','mejor'),('matecromo','mejor'),
  ('tornasol','epico')) as t(k, n)
on conflict (clave) do nothing;
insert into public.adorno_catalogo (clave, tipo, nivel, anuncios, monedas, gemas) values
  ('tema:aero', 'tema', 'exclusivo', 0, 0, 350),
  ('tema:vidrio', 'tema', 'exclusivo', 0, 0, 500)
on conflict (clave) do nothing;

-- Quien ya trae un tema puesto se lo queda
insert into public.adorno_dueno (usuario, clave)
select p.id, 'tema:' || p.tema_perfil from public.perfiles p
  join public.adorno_catalogo c on c.clave = 'tema:' || p.tema_perfil
on conflict do nothing;

create or replace function public.revisar_adorno() returns trigger
language plpgsql security definer set search_path = '' as $$
declare k text; n text;
begin
  if auth.uid() is null or auth.uid() <> new.id or public.soy_mega() then return new; end if;
  if tg_op = 'INSERT' or new.animacion is distinct from old.animacion then
    k := 'anim:' || new.animacion;
    select nivel into n from public.adorno_catalogo where clave = k;
    if n is not null and n <> 'basico'
       and not exists (select 1 from public.adorno_dueno d where d.usuario = new.id and d.clave = k) then
      raise exception 'Todavía no tienes esa animación. Desbloquéala en la tienda';
    end if;
  end if;
  if tg_op = 'INSERT' or new.marco is distinct from old.marco then
    k := 'marco:' || new.marco;
    select nivel into n from public.adorno_catalogo where clave = k;
    if n is not null and n <> 'basico'
       and not exists (select 1 from public.adorno_dueno d where d.usuario = new.id and d.clave = k) then
      raise exception 'Todavía no tienes ese marco. Desbloquéalo en la tienda';
    end if;
  end if;
  if new.tema_perfil is not null and (tg_op = 'INSERT' or new.tema_perfil is distinct from old.tema_perfil) then
    k := 'tema:' || new.tema_perfil;
    select nivel into n from public.adorno_catalogo where clave = k;
    if n is not null and n <> 'basico'
       and not exists (select 1 from public.adorno_dueno d where d.usuario = new.id and d.clave = k) then
      raise exception 'Todavía no tienes ese estilo. Desbloquéalo en la tienda';
    end if;
  end if;
  return new;
end $$;


-- ===== version 37: regalo de beta (dragon negro o angel blanco), pases y regalos del mega admin =====
-- Se puede pegar mas de una vez.

insert into public.mascotas_catalogo (especie, rareza, precio, gemas, exclusiva) values
  ('dragonnegro', 'epica', 0, false, true),
  ('angel', 'epica', 0, false, true)
on conflict (especie) do update set exclusiva = true;

-- Hasta cuando cuenta como "beta" (quien se registre antes de esta fecha recibe el regalo)
insert into public.ajustes_app (clave, valor) values ('beta_hasta', '2027-02-28') on conflict do nothing;

create table if not exists public.pases (
  id bigint generated always as identity primary key,
  usuario uuid not null references auth.users on delete cascade,
  tipo text not null default 'beta' check (tipo in ('beta')),
  automatico boolean not null default false,   -- true = el regalo normal por ser de la beta
  otorgado_por uuid references auth.users on delete set null,
  usado_en timestamptz,
  elegido text,
  creado timestamptz not null default now()
);
create index if not exists pases_usuario on public.pases (usuario);
alter table public.pases enable row level security;
revoke all on public.pases from anon, authenticated;

-- true si todavia puedo reclamar mi mascota de beta
create or replace function public.pase_beta_disponible() returns boolean
language plpgsql stable security definer set search_path = '' as $$
declare lim date;
begin
  if auth.uid() is null then return false; end if;
  if exists (select 1 from public.pases where usuario = auth.uid() and tipo = 'beta' and usado_en is null) then
    return true;
  end if;
  select valor::date into lim from public.ajustes_app where clave = 'beta_hasta';
  return lim is not null
    and (select created_at from auth.users where id = auth.uid()) < (lim + 1)
    and not exists (select 1 from public.pases where usuario = auth.uid() and automatico);
end $$;

create or replace function public.reclamar_pase_beta(e text) returns void
language plpgsql security definer set search_path = '' as $$
declare pase bigint;
begin
  if e not in ('dragonnegro', 'angel') then raise exception 'Esa mascota no es parte del regalo'; end if;
  if not public.pase_beta_disponible() then raise exception 'Ya no tienes un regalo de beta por reclamar'; end if;
  if exists (select 1 from public.mascotas_dueno where usuario = auth.uid() and especie = e) then
    raise exception 'Ya tienes esa mascota';
  end if;
  select id into pase from public.pases where usuario = auth.uid() and tipo = 'beta' and usado_en is null
    order by id limit 1 for update;
  if pase is null then
    insert into public.pases (usuario, automatico, usado_en, elegido) values (auth.uid(), true, now(), e);
  else
    update public.pases set usado_en = now(), elegido = e where id = pase;
  end if;
  insert into public.mascotas_dueno (usuario, especie) values (auth.uid(), e);
  update public.perfiles set mascota = e where id = auth.uid() and mascota is null;
end $$;

-- Mega admin: regalar pases de beta (para quien llegó tarde o por premio)
create or replace function public.mega_regalar_pase(c text, n integer default 1) returns void
language plpgsql security definer set search_path = '' as $$
declare u uuid;
begin
  if not public.soy_mega() then raise exception 'Solo el mega admin'; end if;
  if n < 1 or n > 5 then raise exception 'De 1 a 5 pases'; end if;
  select id into u from public.perfiles where codigo = c;
  if u is null then raise exception 'No existe esa persona'; end if;
  for i in 1..n loop
    insert into public.pases (usuario, otorgado_por) values (u, auth.uid());
  end loop;
  insert into public.admin_registro (admin, accion, objetivo, detalle)
  values (auth.uid(), 'regalo_pase', u, n || ' pase(s) de beta');
end $$;

-- Mega admin: regalar monedas, gemas, mascotas, accesorios o adornos
create or replace function public.mega_regalar(c text, t text, k text default null, n integer default 1) returns void
language plpgsql security definer set search_path = '' as $$
declare u uuid;
begin
  if not public.soy_mega() then raise exception 'Solo el mega admin'; end if;
  select id into u from public.perfiles where codigo = c;
  if u is null then raise exception 'No existe esa persona'; end if;
  if t = 'monedas' then
    if n < 1 or n > 100000 then raise exception 'Cantidad no válida'; end if;
    update public.perfiles set monedas = monedas + n where id = u;
  elsif t = 'gemas' then
    if n < 1 or n > 10000 then raise exception 'Cantidad no válida'; end if;
    update public.perfiles set gemas = gemas + n where id = u;
  elsif t = 'mascota' then
    if not exists (select 1 from public.mascotas_catalogo where especie = k) then raise exception 'No existe esa mascota'; end if;
    insert into public.mascotas_dueno (usuario, especie) values (u, k) on conflict do nothing;
  elsif t = 'accesorio' then
    if not exists (select 1 from public.accesorios_catalogo where clave = k) then raise exception 'No existe ese accesorio'; end if;
    insert into public.accesorios_dueno (usuario, clave) values (u, k) on conflict do nothing;
  elsif t = 'adorno' then
    if not exists (select 1 from public.adorno_catalogo where clave = k) then raise exception 'No existe ese adorno'; end if;
    insert into public.adorno_dueno (usuario, clave) values (u, k) on conflict do nothing;
  else
    raise exception 'Tipo no válido';
  end if;
  insert into public.admin_registro (admin, accion, objetivo, detalle)
  values (auth.uid(), 'regalo', u, t || ' ' || coalesce(k, '') || ' ' || n);
end $$;

do $$
declare f text;
begin
  foreach f in array array['pase_beta_disponible()', 'reclamar_pase_beta(text)', 'mega_regalar_pase(text,integer)',
      'mega_regalar(text,text,text,integer)'] loop
    execute 'revoke execute on function public.' || f || ' from public';
    execute 'grant execute on function public.' || f || ' to authenticated';
  end loop;
end $$;
-- Arreglo: la regla "mega ve archivo pedido" consultaba accesos_mega como usuario normal
-- y eso daba "permission denied for table accesos_mega" al abrir fotos del chat general.
create or replace function public.mega_pidio_archivo(ruta text) returns boolean
language sql stable security definer set search_path = '' as $$
  select public.soy_mega() and exists (
    select 1 from public.accesos_mega a
    where a.admin = (select auth.uid()) and a.archivo = ruta
      and a.creado > now() - interval '5 minutes');
$$;
revoke execute on function public.mega_pidio_archivo(text) from public;
grant execute on function public.mega_pidio_archivo(text) to authenticated, service_role;

drop policy if exists "mega ve archivo pedido" on storage.objects;
create policy "mega ve archivo pedido" on storage.objects for select to authenticated
  using (bucket_id = 'privados' and public.mega_pidio_archivo(storage.objects.name));
-- Muro del perfil: ahora hasta 6 fotos (los videos siguen en 2)
create or replace function public.limite_medios() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.suspensiones s where s.usuario = new.dueno and s.hasta > now()) then
    raise exception 'Tu cuenta está suspendida';
  end if;
  if new.tipo = 'video' and (select count(*) from public.medios
      where dueno = new.dueno and tipo = 'video') >= 2 then
    raise exception 'Máximo 2 videos en el perfil';
  end if;
  if new.tipo = 'foto' and (select count(*) from public.medios
      where dueno = new.dueno and tipo = 'foto') >= 6 then
    raise exception 'Máximo 6 fotos en el perfil';
  end if;
  return new;
end $$;
-- "star" dentro de una frase ("star porfa", "dame star ⭐") tambien cuenta como estrella
create or replace function public.star_por_comentario() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.autor <> new.perfil
     and (new.texto ~* '\m(stars?|estrellas?)\M' or new.texto like '%⭐%')
     and not public.bloqueo_entre(new.autor, new.perfil) then
    insert into public.seguidores (seguidor, seguido) values (new.autor, new.perfil) on conflict do nothing;
  end if;
  return new;
end $$;
-- Bonus por racha larga: dia 14 = +200 monedas, dia 28 = +500 (luego se repite cada 28 dias). Solo monedas.
create or replace function public.bono_racha(n integer) returns integer
language sql immutable set search_path = '' as $$
  select case when n > 0 and n % 28 = 0 then 500 when n > 0 and n % 14 = 0 then 200 else 0 end;
$$;
revoke execute on function public.bono_racha(integer) from public;
grant execute on function public.bono_racha(integer) to authenticated, service_role;

create or replace function public.reclamar_diario() returns integer
language plpgsql security definer set search_path = '' as $$
declare p public.perfiles; hoy date := (now() at time zone 'America/Mexico_City')::date; n integer; premio integer;
begin
  select * into p from public.perfiles where id = auth.uid() for update;
  if not found then raise exception 'Primero guarda tu perfil'; end if;
  if p.ultimo_diario = hoy then raise exception 'Ya reclamaste tus monedas de hoy'; end if;
  n := case when p.ultimo_diario = hoy - 1 then p.racha_diaria + 1 else 1 end;
  premio := public.premio_racha(n) + public.bono_racha(n);
  update public.perfiles set monedas = monedas + premio, ultimo_diario = hoy, racha_diaria = n where id = auth.uid();
  return premio;
end $$;

-- Al duplicar con anuncio solo se duplica el premio normal del dia (no el bono)
create or replace function public.duplicar_diario() returns integer
language plpgsql security definer set search_path = '' as $$
declare p public.perfiles; hoy date := (now() at time zone 'America/Mexico_City')::date; premio integer;
begin
  select * into p from public.perfiles where id = auth.uid() for update;
  if not found then raise exception 'Primero guarda tu perfil'; end if;
  if p.ultimo_diario is distinct from hoy then raise exception 'Primero reclama tu premio de hoy'; end if;
  if p.diario_doble = hoy then raise exception 'Ya duplicaste tu premio de hoy'; end if;
  perform public.anuncio_permitido();
  premio := public.premio_racha(p.racha_diaria);
  update public.perfiles set monedas = monedas + premio, diario_doble = hoy where id = auth.uid();
  return premio;
end $$;
-- ===== Retos en el chat general: Gato (tres en raya) entre dos personas =====
-- Todo se valida en el servidor: turnos, casillas y quien gana.
create table if not exists public.retos (
  id bigint generated always as identity primary key,
  juego text not null default 'gato' check (juego in ('gato')),
  creador uuid not null references auth.users on delete cascade,
  creador_nombre text not null default '',
  rival uuid references auth.users on delete cascade,
  rival_nombre text,
  estado text not null default 'abierto' check (estado in ('abierto', 'jugando', 'fin')),
  tablero text not null default '---------',
  turno uuid,
  ganador uuid,
  resultado text,
  creado timestamptz not null default now(),
  actualizado timestamptz not null default now()
);
create index if not exists retos_estado_idx on public.retos (estado, actualizado);
alter table public.retos enable row level security;
drop policy if exists "ver retos" on public.retos;
create policy "ver retos" on public.retos for select to authenticated using (true);
revoke all on public.retos from anon, authenticated;
grant select on public.retos to authenticated;

do $$ begin
  alter publication supabase_realtime add table public.retos;
exception when duplicate_object then null; when undefined_object then null; end $$;

create or replace function public.reto_limpiar() returns void
language sql security definer set search_path = '' as $$
  delete from public.retos
  where (estado = 'abierto' and actualizado < now() - interval '10 minutes')
     or (estado = 'jugando' and actualizado < now() - interval '30 minutes')
     or (estado = 'fin' and actualizado < now() - interval '10 minutes');
$$;

create or replace function public.reto_crear() returns bigint
language plpgsql security definer set search_path = '' as $$
declare n text; nuevo bigint;
begin
  if exists (select 1 from public.suspensiones s where s.usuario = auth.uid() and s.hasta > now()) then
    raise exception 'Tu cuenta está suspendida';
  end if;
  select nombre into n from public.perfiles where id = auth.uid();
  if n is null then raise exception 'Primero guarda tu perfil'; end if;
  perform public.reto_limpiar();
  if exists (select 1 from public.retos r where r.estado <> 'fin' and (r.creador = auth.uid() or r.rival = auth.uid())) then
    raise exception 'Ya tienes un reto en curso';
  end if;
  if (select count(*) from public.retos r where r.estado = 'abierto') >= 20 then
    raise exception 'Hay muchos retos abiertos, únete a uno';
  end if;
  insert into public.retos (creador, creador_nombre) values (auth.uid(), n) returning id into nuevo;
  return nuevo;
end $$;

create or replace function public.reto_unirse(i bigint) returns void
language plpgsql security definer set search_path = '' as $$
declare r public.retos; n text;
begin
  if exists (select 1 from public.suspensiones s where s.usuario = auth.uid() and s.hasta > now()) then
    raise exception 'Tu cuenta está suspendida';
  end if;
  select nombre into n from public.perfiles where id = auth.uid();
  if n is null then raise exception 'Primero guarda tu perfil'; end if;
  select * into r from public.retos where id = i for update;
  if not found or r.estado <> 'abierto' then raise exception 'Ese reto ya no está disponible'; end if;
  if r.creador = auth.uid() then raise exception 'No puedes aceptar tu propio reto'; end if;
  if public.bloqueo_entre(auth.uid(), r.creador) then raise exception 'No puedes jugar con esa persona'; end if;
  if exists (select 1 from public.retos x where x.estado <> 'fin' and (x.creador = auth.uid() or x.rival = auth.uid())) then
    raise exception 'Ya tienes un reto en curso';
  end if;
  update public.retos set rival = auth.uid(), rival_nombre = n, estado = 'jugando',
    turno = r.creador, actualizado = now() where id = i;
end $$;

create or replace function public.reto_mover(i bigint, c integer) returns void
language plpgsql security definer set search_path = '' as $$
declare r public.retos; marca text; t text; linea integer[]; gano boolean := false;
  lineas integer[][] := array[[1,2,3],[4,5,6],[7,8,9],[1,4,7],[2,5,8],[3,6,9],[1,5,9],[3,5,7]];
  k integer;
begin
  select * into r from public.retos where id = i for update;
  if not found then raise exception 'Ese reto ya no existe'; end if;
  if r.estado <> 'jugando' then raise exception 'La partida no está en juego'; end if;
  if r.turno is distinct from auth.uid() then raise exception 'No es tu turno'; end if;
  if c < 0 or c > 8 then raise exception 'Casilla no válida'; end if;
  if substr(r.tablero, c + 1, 1) <> '-' then raise exception 'Esa casilla ya está ocupada'; end if;
  marca := case when auth.uid() = r.creador then 'X' else 'O' end;
  t := overlay(r.tablero placing marca from c + 1 for 1);
  for k in 1..8 loop
    if substr(t, lineas[k][1], 1) = marca and substr(t, lineas[k][2], 1) = marca and substr(t, lineas[k][3], 1) = marca then
      gano := true;
    end if;
  end loop;
  if gano then
    update public.retos set tablero = t, estado = 'fin', ganador = auth.uid(), turno = null,
      resultado = 'gano', actualizado = now() where id = i;
  elsif position('-' in t) = 0 then
    update public.retos set tablero = t, estado = 'fin', turno = null, resultado = 'empate', actualizado = now() where id = i;
  else
    update public.retos set tablero = t, turno = case when auth.uid() = r.creador then r.rival else r.creador end,
      actualizado = now() where id = i;
  end if;
end $$;

-- Cancelar (si nadie se ha unido) o abandonar (gana la otra persona)
create or replace function public.reto_salir(i bigint) returns void
language plpgsql security definer set search_path = '' as $$
declare r public.retos;
begin
  select * into r from public.retos where id = i for update;
  if not found then return; end if;
  if auth.uid() not in (r.creador, coalesce(r.rival, r.creador)) then raise exception 'Ese reto no es tuyo'; end if;
  if r.estado = 'abierto' then
    delete from public.retos where id = i;
  elsif r.estado = 'jugando' then
    update public.retos set estado = 'fin', turno = null, resultado = 'abandono',
      ganador = case when auth.uid() = r.creador then r.rival else r.creador end,
      actualizado = now() where id = i;
  end if;
end $$;

do $$
declare f text;
begin
  foreach f in array array['reto_crear()', 'reto_unirse(bigint)', 'reto_mover(bigint, integer)', 'reto_salir(bigint)'] loop
    execute 'revoke execute on function public.' || f || ' from public';
    execute 'grant execute on function public.' || f || ' to authenticated';
  end loop;
  revoke execute on function public.reto_limpiar() from public;
end $$;
-- ===== Retos: juego de letras (ABC) =====
-- Por turnos: dices una palabra de la categoria que empiece con la letra de la ronda.
-- Cada ronda tiene menos segundos. Quien no responde a tiempo, pierde.
alter table public.retos drop constraint if exists retos_juego_check;
alter table public.retos add constraint retos_juego_check check (juego in ('gato', 'letras'));
alter table public.retos add column if not exists categoria text;
alter table public.retos add column if not exists ronda integer not null default 0;
alter table public.retos add column if not exists turno_desde timestamptz;
alter table public.retos add column if not exists tiempo_seg integer not null default 15;
alter table public.retos add column if not exists palabras text[] not null default '{}';
alter table public.retos add column if not exists letra text;

create or replace function public.reto_letra(n integer) returns text
language sql immutable set search_path = '' as $$
  select substr('abcdefghijlmnoprstuv', (n % 20) + 1, 1);
$$;

create or replace function public.reto_tiempo_de(n integer) returns integer
language sql immutable set search_path = '' as $$
  select greatest(4, 15 - n);
$$;

create or replace function public.reto_crear_juego(j text, cat text default null) returns bigint
language plpgsql security definer set search_path = '' as $$
declare nuevo bigint; c text;
begin
  if j not in ('gato', 'letras') then raise exception 'Ese juego no existe'; end if;
  if j = 'gato' then return public.reto_crear(); end if;
  c := left(trim(coalesce(cat, '')), 30);
  if char_length(c) < 3 then raise exception 'Elige una categoría'; end if;
  nuevo := public.reto_crear();
  update public.retos set juego = 'letras', categoria = c, letra = public.reto_letra(0) where id = nuevo;
  return nuevo;
end $$;

-- reto_unirse: al empezar letras arranca el reloj
create or replace function public.reto_unirse(i bigint) returns void
language plpgsql security definer set search_path = '' as $$
declare r public.retos; n text;
begin
  if exists (select 1 from public.suspensiones s where s.usuario = auth.uid() and s.hasta > now()) then
    raise exception 'Tu cuenta está suspendida';
  end if;
  select nombre into n from public.perfiles where id = auth.uid();
  if n is null then raise exception 'Primero guarda tu perfil'; end if;
  select * into r from public.retos where id = i for update;
  if not found or r.estado <> 'abierto' then raise exception 'Ese reto ya no está disponible'; end if;
  if r.creador = auth.uid() then raise exception 'No puedes aceptar tu propio reto'; end if;
  if public.bloqueo_entre(auth.uid(), r.creador) then raise exception 'No puedes jugar con esa persona'; end if;
  if exists (select 1 from public.retos x where x.estado <> 'fin' and (x.creador = auth.uid() or x.rival = auth.uid())) then
    raise exception 'Ya tienes un reto en curso';
  end if;
  update public.retos set rival = auth.uid(), rival_nombre = n, estado = 'jugando',
    turno = r.creador, actualizado = now(), turno_desde = now(),
    tiempo_seg = public.reto_tiempo_de(0) where id = i;
end $$;

-- Decir una palabra. Si ya se acabo tu tiempo, pierdes (no es un error: queda guardado).
create or replace function public.reto_palabra(i bigint, w text) returns text
language plpgsql security definer set search_path = '' as $$
declare r public.retos; p text; otro uuid;
begin
  select * into r from public.retos where id = i for update;
  if not found then raise exception 'Ese reto ya no existe'; end if;
  if r.juego <> 'letras' or r.estado <> 'jugando' then raise exception 'La partida no está en juego'; end if;
  if r.turno is distinct from auth.uid() then raise exception 'No es tu turno'; end if;
  otro := case when auth.uid() = r.creador then r.rival else r.creador end;
  if now() > r.turno_desde + make_interval(secs => r.tiempo_seg + 1) then
    update public.retos set estado = 'fin', ganador = otro, turno = null, resultado = 'tiempo', actualizado = now() where id = i;
    return 'tiempo';
  end if;
  p := translate(lower(trim(coalesce(w, ''))), 'áéíóúü', 'aeiouu');
  if p !~ '^[a-zñ0-9 ]{2,30}$' then raise exception 'Escribe una palabra (2 a 30 letras)'; end if;
  if left(p, 1) <> r.letra then raise exception 'Tiene que empezar con la letra %', upper(r.letra); end if;
  if p = any (r.palabras) then raise exception 'Esa ya se dijo'; end if;
  update public.retos set palabras = palabras || p, ronda = ronda + 1,
    letra = public.reto_letra(ronda + 1), tiempo_seg = public.reto_tiempo_de(ronda + 1),
    turno = otro, turno_desde = now(), actualizado = now() where id = i;
  return 'ok';
end $$;

-- Cualquiera de los dos puede avisar que se acabo el tiempo del turno actual
create or replace function public.reto_tiempo(i bigint) returns text
language plpgsql security definer set search_path = '' as $$
declare r public.retos;
begin
  select * into r from public.retos where id = i for update;
  if not found or r.juego <> 'letras' or r.estado <> 'jugando' then return 'nada'; end if;
  if auth.uid() not in (r.creador, r.rival) then raise exception 'Ese reto no es tuyo'; end if;
  if now() > r.turno_desde + make_interval(secs => r.tiempo_seg + 1) then
    update public.retos set estado = 'fin', turno = null, resultado = 'tiempo', actualizado = now(),
      ganador = case when r.turno = r.creador then r.rival else r.creador end where id = i;
    return 'fin';
  end if;
  return 'aun';
end $$;

-- El gato sigue igual: que reto_mover no toque partidas de letras
create or replace function public.reto_mover(i bigint, c integer) returns void
language plpgsql security definer set search_path = '' as $$
declare r public.retos; marca text; t text; gano boolean := false;
  lineas integer[][] := array[[1,2,3],[4,5,6],[7,8,9],[1,4,7],[2,5,8],[3,6,9],[1,5,9],[3,5,7]];
  k integer;
begin
  select * into r from public.retos where id = i for update;
  if not found then raise exception 'Ese reto ya no existe'; end if;
  if r.juego <> 'gato' then raise exception 'Este reto no es de Gato'; end if;
  if r.estado <> 'jugando' then raise exception 'La partida no está en juego'; end if;
  if r.turno is distinct from auth.uid() then raise exception 'No es tu turno'; end if;
  if c < 0 or c > 8 then raise exception 'Casilla no válida'; end if;
  if substr(r.tablero, c + 1, 1) <> '-' then raise exception 'Esa casilla ya está ocupada'; end if;
  marca := case when auth.uid() = r.creador then 'X' else 'O' end;
  t := overlay(r.tablero placing marca from c + 1 for 1);
  for k in 1..8 loop
    if substr(t, lineas[k][1], 1) = marca and substr(t, lineas[k][2], 1) = marca and substr(t, lineas[k][3], 1) = marca then
      gano := true;
    end if;
  end loop;
  if gano then
    update public.retos set tablero = t, estado = 'fin', ganador = auth.uid(), turno = null,
      resultado = 'gano', actualizado = now() where id = i;
  elsif position('-' in t) = 0 then
    update public.retos set tablero = t, estado = 'fin', turno = null, resultado = 'empate', actualizado = now() where id = i;
  else
    update public.retos set tablero = t, turno = case when auth.uid() = r.creador then r.rival else r.creador end,
      actualizado = now() where id = i;
  end if;
end $$;

do $$
declare f text;
begin
  foreach f in array array['reto_crear_juego(text, text)', 'reto_palabra(bigint, text)', 'reto_tiempo(bigint)'] loop
    execute 'revoke execute on function public.' || f || ' from public';
    execute 'grant execute on function public.' || f || ' to authenticated';
  end loop;
end $$;
-- ===== Cosas chicas: gustos musicales en el perfil + premio semanal de mensajes =====
alter table public.perfiles add column if not exists gustos text not null default '' check (char_length(gustos) <= 100);
grant update (gustos) on public.perfiles to authenticated;

create or replace function public.ver_gustos(u uuid) returns text
language sql stable security definer set search_path = '' as $$
  select case when auth.uid() is null or public.bloqueo_entre(auth.uid(), u) then ''
              else coalesce((select gustos from public.perfiles where id = u), '') end;
$$;
revoke execute on function public.ver_gustos(uuid) from public;
grant execute on function public.ver_gustos(uuid) to authenticated;

-- Top 3 de la semana pasada en el chat general. Para que no cuente el spam:
-- solo cuentan los MINUTOS distintos en los que escribiste un mensaje de texto de 4+ letras,
-- y hay que tener al menos 30 minutos activos.
create table if not exists public.premios_mensajes (
  usuario uuid not null references auth.users on delete cascade,
  semana date not null,
  puesto integer not null,
  monedas integer not null,
  primary key (usuario, semana)
);
alter table public.premios_mensajes enable row level security;
revoke all on public.premios_mensajes from anon, authenticated;

create or replace function public.top_mensajes_semana(sem date) returns table (usuario uuid, minutos integer, puesto integer)
language sql stable security definer set search_path = '' as $$
  with c as (
    select m.autor, count(distinct date_trunc('minute', m.creado))::integer as minutos
    from public.mensajes m
    where m.creado >= (sem::timestamp at time zone 'America/Mexico_City')
      and m.creado < ((sem + 7)::timestamp at time zone 'America/Mexico_City')
      and m.tipo is null and m.archivo is null and m.sticker is null
      and not m.oculto and not m.sistema and char_length(trim(m.texto)) >= 4
      and not exists (select 1 from public.suspensiones s where s.usuario = m.autor and s.hasta > now())
    group by m.autor
  )
  select c.autor, c.minutos, (row_number() over (order by c.minutos desc, c.autor))::integer
  from c where c.minutos >= 30
  order by 3 limit 3;
$$;
revoke execute on function public.top_mensajes_semana(date) from public;

create or replace function public.reclamar_premio_mensajes() returns integer
language plpgsql security definer set search_path = '' as $$
declare sem date; r record; m integer;
begin
  sem := (date_trunc('week', now() at time zone 'America/Mexico_City') - interval '7 days')::date;
  select * into r from public.top_mensajes_semana(sem) t where t.usuario = auth.uid();
  if not found then return 0; end if;
  m := case r.puesto when 1 then 150 when 2 then 100 else 50 end;
  insert into public.premios_mensajes (usuario, semana, puesto, monedas) values (auth.uid(), sem, r.puesto, m)
  on conflict do nothing;
  if not found then return 0; end if;
  update public.perfiles set monedas = monedas + m where id = auth.uid();
  return m;
end $$;
revoke execute on function public.reclamar_premio_mensajes() from public;
grant execute on function public.reclamar_premio_mensajes() to authenticated;
-- ===== Menciones (@nombre), mejores amigos y arreglo del "se ha unido" =====
alter table public.avisos drop constraint if exists avisos_tipo_check;
alter table public.avisos add constraint avisos_tipo_check
  check (tipo in ('estrella', 'nombre', 'foto', 'descripcion', 'privado', 'diario', 'comentario', 'mencion', 'amigo'));
alter table public.ajustes_avisos add column if not exists mencion boolean not null default true;
alter table public.ajustes_avisos add column if not exists amigo boolean not null default true;

create or replace function public.quiere_aviso(u uuid, t text) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select case t when 'estrella' then estrella when 'nombre' then nombre
    when 'foto' then foto when 'privado' then privado when 'comentario' then comentario
    when 'mencion' then mencion when 'amigo' then amigo else descripcion end
    from public.ajustes_avisos where usuario = u), true);
$$;

-- Mejores amigos (maximo 15)
create table if not exists public.mejores_amigos (
  usuario uuid not null default auth.uid() references auth.users on delete cascade,
  amigo uuid not null references auth.users on delete cascade,
  creado timestamptz not null default now(),
  primary key (usuario, amigo),
  check (usuario <> amigo)
);
alter table public.mejores_amigos enable row level security;
drop policy if exists "mis mejores amigos" on public.mejores_amigos;
create policy "mis mejores amigos" on public.mejores_amigos for select to authenticated using (usuario = (select auth.uid()));
drop policy if exists "agregar mejor amigo" on public.mejores_amigos;
create policy "agregar mejor amigo" on public.mejores_amigos for insert to authenticated with check (usuario = (select auth.uid()));
drop policy if exists "quitar mejor amigo" on public.mejores_amigos;
create policy "quitar mejor amigo" on public.mejores_amigos for delete to authenticated using (usuario = (select auth.uid()));
revoke all on public.mejores_amigos from anon, authenticated;
grant select, delete on public.mejores_amigos to authenticated;
grant insert (amigo) on public.mejores_amigos to authenticated;

create or replace function public.limite_mejores_amigos() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if public.bloqueo_entre(new.usuario, new.amigo) then raise exception 'No puedes agregar a esa persona'; end if;
  if (select count(*) from public.mejores_amigos where usuario = new.usuario) >= 15 then
    raise exception 'Máximo 15 mejores amigos';
  end if;
  return new;
end $$;
drop trigger if exists limite_mejores_amigos on public.mejores_amigos;
create trigger limite_mejores_amigos before insert on public.mejores_amigos
  for each row execute function public.limite_mejores_amigos();

-- Avisos en el chat general: menciones y mejores amigos
create or replace function public.avisos_de_mensaje() returns trigger
language plpgsql security definer set search_path = '' as $$
declare m text; u uuid; n text;
begin
  if new.sistema or new.tipo is not null or new.archivo is not null or new.sticker is not null or new.oculto then
    return new;
  end if;
  -- @menciones (hasta 3 personas por mensaje)
  for m in select distinct lower(x[1]) from regexp_matches(new.texto, '@([[:alnum:]_]{2,24})', 'g') as x limit 3 loop
    select p.id into u from public.perfiles p where lower(p.nombre) = m limit 1;
    if u is not null and u <> new.autor and not public.bloqueo_entre(u, new.autor)
       and public.quiere_aviso(u, 'mencion') then
      delete from public.avisos where para = u and de = new.autor and tipo = 'mencion';
      insert into public.avisos (para, de, tipo, nombre) values (u, new.autor, 'mencion', new.nombre);
    end if;
  end loop;
  -- tus mejores amigos: te avisa cuando escriben (como mucho una vez cada 30 minutos por persona)
  for u in select b.usuario from public.mejores_amigos b where b.amigo = new.autor loop
    if not public.bloqueo_entre(u, new.autor) and public.quiere_aviso(u, 'amigo')
       and not exists (select 1 from public.avisos a where a.para = u and a.de = new.autor
                       and a.tipo = 'amigo' and a.creado > now() - interval '30 minutes') then
      delete from public.avisos where para = u and de = new.autor and tipo = 'amigo';
      insert into public.avisos (para, de, tipo, nombre) values (u, new.autor, 'amigo', new.nombre);
    end if;
  end loop;
  return new;
exception when others then
  return new; -- un aviso nunca debe impedir mandar el mensaje
end $$;
drop trigger if exists zz_avisos_de_mensaje on public.mensajes;
create trigger zz_avisos_de_mensaje after insert on public.mensajes
  for each row execute function public.avisos_de_mensaje();

-- "X se ha unido a Chat Anime"
create or replace function public.avisar_nuevo() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.mensajes (autor, nombre, color, texto, sistema)
  values (new.id, new.nombre, new.color, '¡' || new.nombre || ' se ha unido a Chat Anime!', true);
  return new;
exception when others then
  return new;
end $$;
-- ===== Nombres brillantes y burbujas personalizadas (se desbloquean como los marcos) =====
alter table public.adorno_catalogo drop constraint if exists adorno_catalogo_tipo_check;
alter table public.adorno_catalogo add constraint adorno_catalogo_tipo_check
  check (tipo in ('anim', 'marco', 'tema', 'nombre', 'burbuja'));

insert into public.adorno_catalogo (clave, tipo, nivel, anuncios, monedas, gemas) values
  ('nombre:neon',  'nombre',  'normal', 5, 300, 0),
  ('nombre:holo',  'nombre',  'mejor', 15, 1000, 0),
  ('nombre:oro',   'nombre',  'epico', 30, 2500, 0),
  ('nombre:cromo', 'nombre',  'exclusivo', 0, 0, 150),
  ('burbuja:neon', 'burbuja', 'normal', 5, 300, 0),
  ('burbuja:holo', 'burbuja', 'mejor', 15, 1000, 0),
  ('burbuja:oro',  'burbuja', 'epico', 30, 2500, 0)
on conflict (clave) do nothing;

alter table public.perfiles add column if not exists nombre_fx text not null default 'ninguno';
alter table public.perfiles add column if not exists burbuja_fx text not null default 'ninguno';
alter table public.mensajes add column if not exists nombre_fx text not null default 'ninguno';
alter table public.mensajes add column if not exists burbuja_fx text not null default 'ninguno';
grant update (nombre_fx, burbuja_fx) on public.perfiles to authenticated;

-- Solo puedes ponerte lo que tienes desbloqueado
create or replace function public.validar_fx() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.nombre_fx is distinct from old.nombre_fx and new.nombre_fx <> 'ninguno'
     and not exists (select 1 from public.adorno_dueno d where d.usuario = new.id and d.clave = 'nombre:' || new.nombre_fx) then
    new.nombre_fx := old.nombre_fx;
  end if;
  if new.burbuja_fx is distinct from old.burbuja_fx and new.burbuja_fx <> 'ninguno'
     and not exists (select 1 from public.adorno_dueno d where d.usuario = new.id and d.clave = 'burbuja:' || new.burbuja_fx) then
    new.burbuja_fx := old.burbuja_fx;
  end if;
  return new;
end $$;
drop trigger if exists validar_fx on public.perfiles;
create trigger validar_fx before update of nombre_fx, burbuja_fx on public.perfiles
  for each row execute function public.validar_fx();

-- Cada mensaje del chat general guarda el estilo que tenias al mandarlo
create or replace function public.poner_fx() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  select p.nombre_fx, p.burbuja_fx into new.nombre_fx, new.burbuja_fx from public.perfiles p where p.id = new.autor;
  new.nombre_fx := coalesce(new.nombre_fx, 'ninguno');
  new.burbuja_fx := coalesce(new.burbuja_fx, 'ninguno');
  return new;
end $$;
drop trigger if exists zz_poner_fx on public.mensajes;
create trigger zz_poner_fx before insert on public.mensajes
  for each row execute function public.poner_fx();
