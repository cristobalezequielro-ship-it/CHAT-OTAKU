alter table public.mensajes
  add column respuesta_a bigint references public.mensajes on delete set null,
  add column respuesta_nombre text,
  add column respuesta_texto text;
grant insert (respuesta_a) on public.mensajes to authenticated;

create table public.seguidores (
  seguidor uuid not null default auth.uid() references auth.users on delete cascade,
  seguido uuid not null references auth.users on delete cascade,
  primary key (seguidor, seguido),
  check (seguidor <> seguido)
);
create table public.avisos (
  id bigint generated always as identity primary key,
  para uuid not null references auth.users on delete cascade,
  de uuid not null references auth.users on delete cascade,
  tipo text not null check (tipo in ('estrella', 'nombre', 'foto', 'descripcion')),
  nombre text not null,
  leido boolean not null default false,
  creado timestamptz not null default now()
);
create table public.ajustes_avisos (
  usuario uuid primary key default auth.uid() references auth.users on delete cascade,
  estrella boolean not null default true,
  nombre boolean not null default true,
  foto boolean not null default true,
  descripcion boolean not null default true
);
alter table public.seguidores enable row level security;
alter table public.avisos enable row level security;
alter table public.ajustes_avisos enable row level security;

create function public.bloqueo_entre(a uuid, b uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.bloqueos
    where (quien = a and bloqueado = b) or (quien = b and bloqueado = a));
$$;
revoke execute on function public.bloqueo_entre(uuid, uuid) from public;
grant execute on function public.bloqueo_entre(uuid, uuid) to authenticated;

create function public.quiere_aviso(u uuid, t text) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select case t when 'estrella' then estrella when 'nombre' then nombre
    when 'foto' then foto else descripcion end
    from public.ajustes_avisos where usuario = u), true);
$$;
revoke execute on function public.quiere_aviso(uuid, text) from public;

create policy "ver a quien sigo" on public.seguidores for select to authenticated
  using (seguidor = (select auth.uid()));
create policy "seguir" on public.seguidores for insert to authenticated
  with check (seguidor = (select auth.uid()) and not public.bloqueo_entre(seguidor, seguido));
create policy "dejar de seguir" on public.seguidores for delete to authenticated
  using (seguidor = (select auth.uid()));
create policy "ver mis avisos" on public.avisos for select to authenticated
  using (para = (select auth.uid()));
create policy "marcar mis avisos" on public.avisos for update to authenticated
  using (para = (select auth.uid())) with check (para = (select auth.uid()));
create policy "mis ajustes" on public.ajustes_avisos for all to authenticated
  using (usuario = (select auth.uid())) with check (usuario = (select auth.uid()));

grant select, delete on public.seguidores to authenticated;
grant insert (seguido) on public.seguidores to authenticated;
grant select on public.avisos to authenticated;
grant update (leido) on public.avisos to authenticated;
grant select, insert, update on public.ajustes_avisos to authenticated;

create function public.al_seguir() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'DELETE' then
    update public.perfiles set estrellas = greatest(estrellas - 1, 0) where id = old.seguido;
    return old;
  end if;
  update public.perfiles set estrellas = estrellas + 1 where id = new.seguido;
  delete from public.avisos where para = new.seguido and de = new.seguidor and tipo = 'estrella';
  if public.quiere_aviso(new.seguido, 'estrella') then
    insert into public.avisos (para, de, tipo, nombre)
    select new.seguido, id, 'estrella', nombre from public.perfiles where id = new.seguidor;
  end if;
  return new;
end $$;
create trigger al_seguir after insert or delete on public.seguidores
  for each row execute function public.al_seguir();

create function public.al_cambiar_perfil() returns trigger
language plpgsql security definer set search_path = '' as $$
declare t text;
begin
  foreach t in array array['nombre', 'foto', 'descripcion'] loop
    if (to_jsonb(old) ->> t) is distinct from (to_jsonb(new) ->> t) then
      delete from public.avisos where de = new.id and tipo = t and not leido;
      insert into public.avisos (para, de, tipo, nombre)
      select s.seguidor, new.id, t, new.nombre from public.seguidores s
      where s.seguido = new.id and public.quiere_aviso(s.seguidor, t);
    end if;
  end loop;
  return new;
end $$;
create trigger al_cambiar_perfil after update of nombre, foto, descripcion on public.perfiles
  for each row execute function public.al_cambiar_perfil();

create function public.al_bloquear() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.seguidores where (seguidor = new.quien and seguido = new.bloqueado)
    or (seguidor = new.bloqueado and seguido = new.quien);
  delete from public.avisos where (para = new.quien and de = new.bloqueado)
    or (para = new.bloqueado and de = new.quien);
  return new;
end $$;
create trigger al_bloquear after insert on public.bloqueos
  for each row execute function public.al_bloquear();

-- Perfil que ven los demás: nunca incluye la fecha de nacimiento
create function public.perfil_publico(u uuid)
returns table (nombre text, color bigint, foto text, descripcion text, genero text, estrellas integer, la_sigo boolean)
language sql stable security definer set search_path = '' as $$
  select p.nombre, p.color, p.foto, p.descripcion, p.genero, p.estrellas,
    exists (select 1 from public.seguidores s where s.seguidor = auth.uid() and s.seguido = u)
  from public.perfiles p
  where p.id = u and not public.bloqueo_entre(auth.uid(), u);
$$;
revoke execute on function public.perfil_publico(uuid) from public;
grant execute on function public.perfil_publico(uuid) to authenticated;

create or replace function public.preparar_mensaje() returns trigger
language plpgsql security definer set search_path = '' as $$
declare p public.perfiles; r public.mensajes;
begin
  new.autor := auth.uid();
  new.creado := now();
  new.oculto := false;
  new.texto := trim(new.texto);
  if new.texto = '' then raise exception 'Escribe algo'; end if;
  if exists (select 1 from public.suspensiones s where s.usuario = new.autor and s.hasta > now()) then
    raise exception 'Tu cuenta está suspendida';
  end if;
  if exists (select 1 from public.mensajes m where m.autor = new.autor and m.creado > now() - interval '1 second') then
    raise exception 'Vas muy rápido, espera un momento';
  end if;
  select * into p from public.perfiles where id = new.autor;
  if not found then raise exception 'Primero guarda tu perfil'; end if;
  new.nombre := p.nombre;
  new.color := p.color;
  new.foto := p.foto;
  new.respuesta_nombre := null;
  new.respuesta_texto := null;
  if new.respuesta_a is not null then
    select * into r from public.mensajes where id = new.respuesta_a and not oculto;
    if found and not public.bloqueo_entre(new.autor, r.autor) then
      new.respuesta_nombre := r.nombre;
      new.respuesta_texto := left(r.texto, 90);
    else
      new.respuesta_a := null;
    end if;
  end if;
  return new;
end $$;

create function public.ocultar_citas() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  update public.mensajes set respuesta_texto = 'Mensaje oculto' where respuesta_a = new.id;
  return new;
end $$;
create trigger ocultar_citas after update of oculto on public.mensajes
  for each row when (new.oculto) execute function public.ocultar_citas();

alter publication supabase_realtime add table public.avisos;
