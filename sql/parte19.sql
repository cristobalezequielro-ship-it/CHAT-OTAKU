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
