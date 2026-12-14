create table public.suspensiones (
  usuario uuid primary key references auth.users on delete cascade,
  hasta timestamptz not null default 'infinity',
  motivo text not null default ''
);

create table public.mensajes (
  id bigint generated always as identity primary key,
  autor uuid not null default auth.uid() references auth.users on delete cascade,
  nombre text not null default '',
  color bigint not null default 4293455093,
  foto text,
  texto text not null check (char_length(texto) <= 500),
  oculto boolean not null default false,
  creado timestamptz not null default now()
);
create index on public.mensajes (autor, creado);

create table public.bloqueos (
  quien uuid not null default auth.uid() references auth.users on delete cascade,
  bloqueado uuid not null references auth.users on delete cascade,
  nombre text not null default '',
  primary key (quien, bloqueado)
);

create table public.reportes (
  id bigint generated always as identity primary key,
  mensaje bigint not null references public.mensajes on delete cascade,
  quien uuid not null default auth.uid() references auth.users on delete cascade,
  reportado uuid,
  motivo text not null check (motivo in ('Insultos', 'Spam', 'Acoso', 'Contenido sexual', 'Abuso infantil o zoofilia')),
  texto text,
  foto text,
  creado timestamptz not null default now(),
  unique (mensaje, quien)
);

alter table public.suspensiones enable row level security;
alter table public.mensajes enable row level security;
alter table public.bloqueos enable row level security;
alter table public.reportes enable row level security;

-- El servidor pone el nombre, color y foto: nadie puede hacerse pasar por otro
create function public.preparar_mensaje() returns trigger
language plpgsql security definer set search_path = '' as $$
declare p public.perfiles;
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
  return new;
end $$;
create trigger preparar_mensaje before insert on public.mensajes
  for each row execute function public.preparar_mensaje();

create function public.procesar_reporte() returns trigger
language plpgsql security definer set search_path = '' as $$
declare m public.mensajes;
begin
  select * into m from public.mensajes where id = new.mensaje;
  if not found or m.autor = auth.uid() then raise exception 'No se puede reportar'; end if;
  new.quien := auth.uid();
  new.reportado := m.autor;
  new.texto := m.texto;
  new.foto := m.foto;
  new.creado := now();
  if new.motivo in ('Contenido sexual', 'Abuso infantil o zoofilia') then
    update public.mensajes set oculto = true, texto = '', foto = null where id = m.id;
  end if;
  if new.motivo = 'Abuso infantil o zoofilia' then
    insert into public.suspensiones (usuario, motivo) values (m.autor, 'En revisión')
    on conflict (usuario) do update set hasta = 'infinity', motivo = 'En revisión';
  end if;
  return new;
end $$;
create trigger procesar_reporte before insert on public.reportes
  for each row execute function public.procesar_reporte();

create policy "leer chat" on public.mensajes for select to authenticated using (
  not exists (select 1 from public.bloqueos b
    where b.quien = (select auth.uid()) and b.bloqueado = mensajes.autor));
create policy "escribir" on public.mensajes for insert to authenticated
  with check (autor = (select auth.uid()));
create policy "mis bloqueos" on public.bloqueos for all to authenticated
  using (quien = (select auth.uid()))
  with check (quien = (select auth.uid()) and bloqueado <> (select auth.uid()));
create policy "reportar" on public.reportes for insert to authenticated
  with check (quien = (select auth.uid()));

grant select on public.mensajes to authenticated;
grant insert (texto) on public.mensajes to authenticated;
grant select, delete on public.bloqueos to authenticated;
grant insert (bloqueado, nombre) on public.bloqueos to authenticated;
grant insert (mensaje, motivo) on public.reportes to authenticated;

alter publication supabase_realtime add table public.mensajes;
