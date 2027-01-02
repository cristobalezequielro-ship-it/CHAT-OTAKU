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
