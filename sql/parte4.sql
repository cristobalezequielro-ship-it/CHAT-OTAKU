-- PARTE 4 (version 25). Pega esto DESPUES de parte3.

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
