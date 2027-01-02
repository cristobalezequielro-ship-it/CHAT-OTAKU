-- "star" dentro de una frase ("star porfa", "dame star ⭐") tambien cuenta como estrella
create or replace function public.star_por_comentario() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.autor <> new.perfil
     and (new.texto ~* '\m(stars?|estrellas?)\M' or new.texto like '%⭐%')
     and not public.bloqueo_entre(new.autor, new.perfil) then
    insert into public.seguidores (seguidor, seguido) values (new.autor, new.perfil) on conflict do nothing;
  end if;
  return new;
end $$;
