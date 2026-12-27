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
