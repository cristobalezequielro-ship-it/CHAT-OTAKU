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
