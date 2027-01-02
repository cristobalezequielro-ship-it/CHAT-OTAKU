-- ===== version 36: estilos de perfil (temas) tambien se desbloquean =====
-- Se puede pegar mas de una vez.
alter table public.adorno_catalogo drop constraint if exists adorno_catalogo_tipo_check;
alter table public.adorno_catalogo add constraint adorno_catalogo_tipo_check check (tipo in ('anim', 'marco', 'tema', 'nombre', 'burbuja'));

insert into public.adorno_catalogo (clave, tipo, nivel, anuncios, monedas, gemas)
select 'tema:' || k, 'tema', n,
  case n when 'normal' then 5 when 'mejor' then 15 when 'epico' then 30 else 0 end,
  case n when 'normal' then 300 when 'mejor' then 1000 when 'epico' then 2500 else 0 end, 0
from (values
  ('emo','basico'),('lila','basico'),('sangre','basico'),('voca','basico'),
  ('rosa','normal'),('menta','normal'),('lavacielo','normal'),('durazno','normal'),
  ('cromo','mejor'),('matecromo','mejor'),
  ('tornasol','epico')) as t(k, n)
on conflict (clave) do nothing;
insert into public.adorno_catalogo (clave, tipo, nivel, anuncios, monedas, gemas) values
  ('tema:aero', 'tema', 'exclusivo', 0, 0, 350),
  ('tema:vidrio', 'tema', 'exclusivo', 0, 0, 500)
on conflict (clave) do nothing;

-- Quien ya trae un tema puesto se lo queda
insert into public.adorno_dueno (usuario, clave)
select p.id, 'tema:' || p.tema_perfil from public.perfiles p
  join public.adorno_catalogo c on c.clave = 'tema:' || p.tema_perfil
on conflict do nothing;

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
  if new.tema_perfil is not null and (tg_op = 'INSERT' or new.tema_perfil is distinct from old.tema_perfil) then
    k := 'tema:' || new.tema_perfil;
    select nivel into n from public.adorno_catalogo where clave = k;
    if n is not null and n <> 'basico'
       and not exists (select 1 from public.adorno_dueno d where d.usuario = new.id and d.clave = k) then
      raise exception 'Todavía no tienes ese estilo. Desbloquéalo en la tienda';
    end if;
  end if;
  return new;
end $$;

