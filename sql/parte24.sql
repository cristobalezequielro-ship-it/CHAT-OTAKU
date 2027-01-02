-- ===== Nombres brillantes y burbujas personalizadas (se desbloquean como los marcos) =====
alter table public.adorno_catalogo drop constraint if exists adorno_catalogo_tipo_check;
alter table public.adorno_catalogo add constraint adorno_catalogo_tipo_check
  check (tipo in ('anim', 'marco', 'tema', 'nombre', 'burbuja'));

insert into public.adorno_catalogo (clave, tipo, nivel, anuncios, monedas, gemas) values
  ('nombre:neon',  'nombre',  'normal', 5, 300, 0),
  ('nombre:holo',  'nombre',  'mejor', 15, 1000, 0),
  ('nombre:oro',   'nombre',  'epico', 30, 2500, 0),
  ('nombre:cromo', 'nombre',  'exclusivo', 0, 0, 150),
  ('burbuja:neon', 'burbuja', 'normal', 5, 300, 0),
  ('burbuja:holo', 'burbuja', 'mejor', 15, 1000, 0),
  ('burbuja:oro',  'burbuja', 'epico', 30, 2500, 0)
on conflict (clave) do nothing;

alter table public.perfiles add column if not exists nombre_fx text not null default 'ninguno';
alter table public.perfiles add column if not exists burbuja_fx text not null default 'ninguno';
alter table public.mensajes add column if not exists nombre_fx text not null default 'ninguno';
alter table public.mensajes add column if not exists burbuja_fx text not null default 'ninguno';
grant update (nombre_fx, burbuja_fx) on public.perfiles to authenticated;

-- Solo puedes ponerte lo que tienes desbloqueado
create or replace function public.validar_fx() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.nombre_fx is distinct from old.nombre_fx and new.nombre_fx <> 'ninguno'
     and not exists (select 1 from public.adorno_dueno d where d.usuario = new.id and d.clave = 'nombre:' || new.nombre_fx) then
    new.nombre_fx := old.nombre_fx;
  end if;
  if new.burbuja_fx is distinct from old.burbuja_fx and new.burbuja_fx <> 'ninguno'
     and not exists (select 1 from public.adorno_dueno d where d.usuario = new.id and d.clave = 'burbuja:' || new.burbuja_fx) then
    new.burbuja_fx := old.burbuja_fx;
  end if;
  return new;
end $$;
drop trigger if exists validar_fx on public.perfiles;
create trigger validar_fx before update of nombre_fx, burbuja_fx on public.perfiles
  for each row execute function public.validar_fx();

-- Cada mensaje del chat general guarda el estilo que tenias al mandarlo
create or replace function public.poner_fx() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  select p.nombre_fx, p.burbuja_fx into new.nombre_fx, new.burbuja_fx from public.perfiles p where p.id = new.autor;
  new.nombre_fx := coalesce(new.nombre_fx, 'ninguno');
  new.burbuja_fx := coalesce(new.burbuja_fx, 'ninguno');
  return new;
end $$;
drop trigger if exists zz_poner_fx on public.mensajes;
create trigger zz_poner_fx before insert on public.mensajes
  for each row execute function public.poner_fx();
