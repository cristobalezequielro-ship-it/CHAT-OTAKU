-- Muro del perfil: ahora hasta 6 fotos (los videos siguen en 2)
create or replace function public.limite_medios() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.suspensiones s where s.usuario = new.dueno and s.hasta > now()) then
    raise exception 'Tu cuenta está suspendida';
  end if;
  if new.tipo = 'video' and (select count(*) from public.medios
      where dueno = new.dueno and tipo = 'video') >= 2 then
    raise exception 'Máximo 2 videos en el perfil';
  end if;
  if new.tipo = 'foto' and (select count(*) from public.medios
      where dueno = new.dueno and tipo = 'foto') >= 6 then
    raise exception 'Máximo 6 fotos en el perfil';
  end if;
  return new;
end $$;
