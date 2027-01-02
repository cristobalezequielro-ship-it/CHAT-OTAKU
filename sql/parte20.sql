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
