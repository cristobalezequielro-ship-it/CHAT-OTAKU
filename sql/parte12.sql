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
