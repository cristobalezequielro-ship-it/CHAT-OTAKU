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
