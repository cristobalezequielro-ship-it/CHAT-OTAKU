-- ===== Menciones (@nombre), mejores amigos y arreglo del "se ha unido" =====
alter table public.avisos drop constraint if exists avisos_tipo_check;
alter table public.avisos add constraint avisos_tipo_check
  check (tipo in ('estrella', 'nombre', 'foto', 'descripcion', 'privado', 'diario', 'comentario', 'mencion', 'amigo'));
alter table public.ajustes_avisos add column if not exists mencion boolean not null default true;
alter table public.ajustes_avisos add column if not exists amigo boolean not null default true;

create or replace function public.quiere_aviso(u uuid, t text) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select case t when 'estrella' then estrella when 'nombre' then nombre
    when 'foto' then foto when 'privado' then privado when 'comentario' then comentario
    when 'mencion' then mencion when 'amigo' then amigo else descripcion end
    from public.ajustes_avisos where usuario = u), true);
$$;

-- Mejores amigos (maximo 15)
create table if not exists public.mejores_amigos (
  usuario uuid not null default auth.uid() references auth.users on delete cascade,
  amigo uuid not null references auth.users on delete cascade,
  creado timestamptz not null default now(),
  primary key (usuario, amigo),
  check (usuario <> amigo)
);
alter table public.mejores_amigos enable row level security;
drop policy if exists "mis mejores amigos" on public.mejores_amigos;
create policy "mis mejores amigos" on public.mejores_amigos for select to authenticated using (usuario = (select auth.uid()));
drop policy if exists "agregar mejor amigo" on public.mejores_amigos;
create policy "agregar mejor amigo" on public.mejores_amigos for insert to authenticated with check (usuario = (select auth.uid()));
drop policy if exists "quitar mejor amigo" on public.mejores_amigos;
create policy "quitar mejor amigo" on public.mejores_amigos for delete to authenticated using (usuario = (select auth.uid()));
revoke all on public.mejores_amigos from anon, authenticated;
grant select, delete on public.mejores_amigos to authenticated;
grant insert (amigo) on public.mejores_amigos to authenticated;

create or replace function public.limite_mejores_amigos() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if public.bloqueo_entre(new.usuario, new.amigo) then raise exception 'No puedes agregar a esa persona'; end if;
  if (select count(*) from public.mejores_amigos where usuario = new.usuario) >= 15 then
    raise exception 'Máximo 15 mejores amigos';
  end if;
  return new;
end $$;
drop trigger if exists limite_mejores_amigos on public.mejores_amigos;
create trigger limite_mejores_amigos before insert on public.mejores_amigos
  for each row execute function public.limite_mejores_amigos();

-- Avisos en el chat general: menciones y mejores amigos
create or replace function public.avisos_de_mensaje() returns trigger
language plpgsql security definer set search_path = '' as $$
declare m text; u uuid; n text;
begin
  if new.sistema or new.tipo is not null or new.archivo is not null or new.sticker is not null or new.oculto then
    return new;
  end if;
  -- @menciones (hasta 3 personas por mensaje)
  for m in select distinct lower(x[1]) from regexp_matches(new.texto, '@([[:alnum:]_]{2,24})', 'g') as x limit 3 loop
    select p.id into u from public.perfiles p where lower(p.nombre) = m limit 1;
    if u is not null and u <> new.autor and not public.bloqueo_entre(u, new.autor)
       and public.quiere_aviso(u, 'mencion') then
      delete from public.avisos where para = u and de = new.autor and tipo = 'mencion';
      insert into public.avisos (para, de, tipo, nombre) values (u, new.autor, 'mencion', new.nombre);
    end if;
  end loop;
  -- tus mejores amigos: te avisa cuando escriben (como mucho una vez cada 30 minutos por persona)
  for u in select b.usuario from public.mejores_amigos b where b.amigo = new.autor loop
    if not public.bloqueo_entre(u, new.autor) and public.quiere_aviso(u, 'amigo')
       and not exists (select 1 from public.avisos a where a.para = u and a.de = new.autor
                       and a.tipo = 'amigo' and a.creado > now() - interval '30 minutes') then
      delete from public.avisos where para = u and de = new.autor and tipo = 'amigo';
      insert into public.avisos (para, de, tipo, nombre) values (u, new.autor, 'amigo', new.nombre);
    end if;
  end loop;
  return new;
exception when others then
  return new; -- un aviso nunca debe impedir mandar el mensaje
end $$;
drop trigger if exists zz_avisos_de_mensaje on public.mensajes;
create trigger zz_avisos_de_mensaje after insert on public.mensajes
  for each row execute function public.avisos_de_mensaje();

-- "X se ha unido a Chat Anime"
create or replace function public.avisar_nuevo() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.mensajes (autor, nombre, color, texto, sistema)
  values (new.id, new.nombre, new.color, '¡' || new.nombre || ' se ha unido a Chat Anime!', true);
  return new;
exception when others then
  return new;
end $$;
