-- PARTE 2 de 2: pega y corre en orden (1, 2, 3...). Es seguro repetirla.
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

