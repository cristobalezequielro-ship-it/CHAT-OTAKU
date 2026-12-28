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
