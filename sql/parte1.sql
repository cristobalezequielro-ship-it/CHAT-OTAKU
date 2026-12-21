-- PARTE 1 de 2: pega y corre en orden (1, 2, 3...). Es seguro repetirla.
-- ===== version 14: fecha de nacimiento (1 correccion), canciones en privado, fotos en el chat general =====
alter table public.perfiles add column if not exists nacimiento_corregido boolean not null default false;
create or replace function public.corregir_nacimiento(f date) returns void
language plpgsql security definer set search_path = '' as $$
declare viejo date; hecho boolean; a integer; b integer;
begin
  select nacimiento, nacimiento_corregido into viejo, hecho from public.perfiles where id = auth.uid();
  if not found then raise exception 'Primero guarda tu perfil'; end if;
  if hecho then raise exception 'Ya corregiste tu fecha una vez'; end if;
  if f <= date '1920-01-01' or f > current_date - interval '13 years' then
    raise exception 'Fecha no válida';
  end if;
  a := case when viejo <= current_date - interval '18 years' then 2
            when viejo <= current_date - interval '16 years' then 1 else 0 end;
  b := case when f <= current_date - interval '18 years' then 2
            when f <= current_date - interval '16 years' then 1 else 0 end;
  if a <> b then
    raise exception 'Solo se puede corregir dentro de tu mismo grupo de edad (menor de 16, 16-17 o mayor de 18)';
  end if;
  update public.perfiles set nacimiento = f, nacimiento_corregido = true where id = auth.uid();
end $$;
revoke execute on function public.corregir_nacimiento(date) from public;
grant execute on function public.corregir_nacimiento(date) to authenticated;

-- Canciones elegidas con el buscador, en chats privados
alter table public.privados drop constraint if exists privados_tipo_check;
alter table public.privados add constraint privados_tipo_check
  check (tipo in ('foto', 'video', 'audio', 'musica', 'cancion'));
create or replace function public.preparar_privado() returns trigger
language plpgsql security definer set search_path = '' as $$
declare p public.perfiles; o public.perfiles; r public.privados; razon text; j jsonb;
begin
  new.de := auth.uid();
  new.creado := now();
  new.oculto := false;
  new.leido := false;
  new.par := least(new.de::text, new.para::text) || ':' || greatest(new.de::text, new.para::text);
  new.texto := trim(coalesce(new.texto, ''));
  if exists (select 1 from public.suspensiones s where s.usuario = new.de and s.hasta > now()) then
    raise exception 'Tu cuenta está suspendida';
  end if;
  select * into p from public.perfiles where id = new.de;
  if not found then raise exception 'Primero guarda tu perfil'; end if;
  select * into o from public.perfiles where id = new.para;
  if not found or public.bloqueo_entre(new.de, new.para) then
    raise exception 'No puedes escribirle a esta persona';
  end if;
  if not o.privados and not exists (select 1 from public.privados m where m.de = new.para and m.para = new.de) then
    raise exception 'Esta persona no recibe mensajes privados';
  end if;
  if new.tipo = 'musica' and new.archivo is null then
    if not public.enlace_musica(new.texto) then
      raise exception 'Ese enlace de música no es válido';
    end if;
    new.sticker := null;
  elsif new.tipo = 'cancion' and new.archivo is null then
    begin
      j := new.texto::jsonb;
    exception when others then
      raise exception 'Esa canción no es válida';
    end;
    if jsonb_typeof(j) <> 'object' or coalesce(j->>'t', '') = '' or char_length(j->>'t') > 120
       or char_length(coalesce(j->>'a', '')) > 120
       or (coalesce(j->>'p', '') <> '' and (char_length(j->>'p') > 400 or j->>'p' !~ '^https://[A-Za-z0-9.-]+\.((mzstatic|apple)\.com|dzcdn\.net)/'))
       or (coalesce(j->>'u', '') <> '' and (char_length(j->>'u') > 400 or j->>'u' !~ '^https://[A-Za-z0-9.-]+\.((mzstatic|apple)\.com|dzcdn\.net)/'))
       or (coalesce(j->>'e', '') <> '' and (char_length(j->>'e') > 400 or j->>'e' !~* '^https://')) then
      raise exception 'Esa canción no es válida';
    end if;
    new.texto := jsonb_build_object('t', j->>'t', 'a', coalesce(j->>'a', ''), 'p', coalesce(j->>'p', ''),
      'u', coalesce(j->>'u', ''), 'e', coalesce(j->>'e', ''))::text;
    new.sticker := null;
  elsif new.archivo is not null then
    razon := public.archivos_privado(new.para);
    if razon <> '' then raise exception '%', razon; end if;
    if new.tipo is null or not starts_with(new.archivo, new.de::text || '/' || new.para::text || '/') then
      raise exception 'Archivo no válido';
    end if;
    new.texto := '';
    new.sticker := null;
  elsif new.sticker is not null then
    if new.sticker like 'c:%' and greatest(p.nacimiento, o.nacimiento) > current_date - interval '16 years' then
      raise exception 'En privado, los stickers personalizados son solo entre mayores de 16';
    end if;
    new.sticker := public.resolver_sticker(new.sticker, new.de);
    new.texto := '';
    new.tipo := null;
  elsif new.texto = '' then
    raise exception 'Escribe algo';
  else
    new.tipo := null;
  end if;
  if exists (select 1 from public.privados m where m.de = new.de and m.creado > now() - interval '700 milliseconds') then
    raise exception 'Vas muy rápido, espera un momento';
  end if;
  new.nombre := p.nombre;
  new.color := p.color;
  new.foto := p.foto;
  new.marco := p.marco;
  new.respuesta_nombre := null;
  new.respuesta_texto := null;
  if new.respuesta_a is not null then
    select * into r from public.privados where id = new.respuesta_a and par = new.par and not oculto;
    if found then
      new.respuesta_nombre := r.nombre;
      new.respuesta_texto := case when r.tipo is not null then case when r.tipo in ('musica', 'cancion') then 'Música' else initcap(r.tipo) end
        when r.sticker is not null then 'Sticker' else left(r.texto, 90) end;
    else
      new.respuesta_a := null;
    end if;
  end if;
  return new;
end $$;

-- Fotos en el chat general (las aprueba el admin antes de que todos las vean)
alter table public.mensajes add column if not exists tipo text check (tipo is null or tipo = 'foto');
alter table public.mensajes add column if not exists archivo text;
alter table public.mensajes add column if not exists aprobado boolean not null default true;
grant insert (tipo, archivo) on public.mensajes to authenticated;
create or replace function public.preparar_mensaje() returns trigger
language plpgsql security definer set search_path = '' as $$
declare p public.perfiles; r public.mensajes;
begin
  new.autor := auth.uid();
  new.creado := now();
  new.oculto := false;
  new.texto := trim(coalesce(new.texto, ''));
  new.aprobado := true;
  if new.archivo is not null then
    if new.tipo is distinct from 'foto' or not starts_with(new.archivo, new.autor::text || '/') then
      raise exception 'Archivo no válido';
    end if;
    if exists (select 1 from public.perfiles q where q.id = new.autor
               and q.nacimiento > current_date - interval '16 years') then
      raise exception 'Las fotos en el chat general son para mayores de 16';
    end if;
    if (select count(*) from public.mensajes m where m.autor = new.autor and m.archivo is not null
          and m.creado > now() - interval '1 day') >= 5 then
      raise exception 'Máximo 5 fotos al día en el chat general';
    end if;
    new.texto := '';
    new.sticker := null;
    new.aprobado := false; -- el admin la revisa antes de que todos la vean
  else
    new.tipo := null;
  end if;
  if new.archivo is not null then
    null;
  elsif new.sticker is not null then
    new.sticker := public.resolver_sticker(new.sticker, new.autor);
    new.texto := '';
  elsif new.texto = '' then
    raise exception 'Escribe algo';
  end if;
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
      new.respuesta_texto := case when r.archivo is not null then 'Foto' when r.sticker is null then left(r.texto, 90) else 'Sticker' end;
    else
      new.respuesta_a := null;
    end if;
  end if;
  return new;
end $$;
drop policy if exists "leer chat" on public.mensajes;
create policy "leer chat" on public.mensajes for select to authenticated using (
  not exists (select 1 from public.bloqueos b
    where b.quien = (select auth.uid()) and b.bloqueado = mensajes.autor)
  and (aprobado or autor = (select auth.uid()) or public.soy_admin()));
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('general', 'general', false, 8388608, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do nothing;
drop policy if exists "subir foto general" on storage.objects;
create policy "subir foto general" on storage.objects for insert to authenticated
  with check (bucket_id = 'general' and (storage.foldername(name))[1] = (select auth.uid())::text);
drop policy if exists "ver foto general" on storage.objects;
create policy "ver foto general" on storage.objects for select to authenticated
  using (bucket_id = 'general' and (
    (storage.foldername(name))[1] = (select auth.uid())::text
    or public.soy_admin()
    or exists (select 1 from public.mensajes m
      where m.archivo = storage.objects.name and m.aprobado and not m.oculto)));

create or replace function public.admin_conteo() returns table (pendientes integer, alertas integer)
language sql stable security definer set search_path = '' as $$
  select
    (select count(*)::integer from public.medios where not aprobado)
      + (select count(*)::integer from public.stickers where not aprobado)
      + (select count(*)::integer from public.mensajes where not aprobado and archivo is not null),
    (select count(*)::integer from public.alertas_admin where not visto)
  where public.soy_admin();
$$;
create or replace function public.admin_pendientes()
returns table (clase text, id bigint, dueno uuid, nombre text, codigo text, tipo text, ruta text, creado timestamptz)
language sql stable security definer set search_path = '' as $$
  select 'medio', m.id, m.dueno, p.nombre, p.codigo, m.tipo, m.ruta, m.creado
  from public.medios m join public.perfiles p on p.id = m.dueno
  where not m.aprobado and public.soy_admin()
  union all
  select 'sticker', s.id, s.dueno, p.nombre, p.codigo, 'sticker', s.ruta, s.creado
  from public.stickers s join public.perfiles p on p.id = s.dueno
  where not s.aprobado and public.soy_admin()
  union all
  select 'general', g.id, g.autor, p.nombre, p.codigo, 'foto', g.archivo, g.creado
  from public.mensajes g join public.perfiles p on p.id = g.autor
  where not g.aprobado and g.archivo is not null and public.soy_admin()
  order by 8;
$$;
create or replace function public.admin_decidir(clase text, i bigint, ok boolean) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not public.soy_admin() then raise exception 'No eres admin'; end if;
  if clase = 'medio' then
    if ok then update public.medios set aprobado = true where id = i;
    else delete from public.medios where id = i; end if;
  elsif clase = 'sticker' then
    if ok then update public.stickers set aprobado = true where id = i;
    else delete from public.stickers where id = i; end if;
  elsif clase = 'general' then
    if ok then update public.mensajes set aprobado = true where id = i and archivo is not null;
    else delete from public.mensajes where id = i and not aprobado; end if;
  end if;
end $$;
create or replace function public.mis_privados()
returns table (otro uuid, nombre text, color bigint, foto text, ultimo text, creado timestamptz, sin_leer integer, racha integer)
language sql stable security definer set search_path = '' as $$
  with mios as (
    select m.*, case when m.de = auth.uid() then m.para else m.de end as con
    from public.privados m
    where (m.de = auth.uid() or m.para = auth.uid()) and not public.bloqueo_entre(m.de, m.para)
      and m.id > coalesce((select b.hasta from public.chats_borrados b
        where b.usuario = auth.uid() and b.otro = case when m.de = auth.uid() then m.para else m.de end), 0)
  ),
  ult as (select distinct on (con) * from mios order by con, id desc),
  dias as (
    select con, (mios.creado at time zone 'America/Mexico_City')::date as d
    from mios group by 1, 2 having count(distinct de) = 2
  ),
  grupos as (
    select con, d, d - (row_number() over (partition by con order by d))::integer as g from dias
  ),
  rachas as (
    select con, count(*)::integer as n from grupos group by con, g
    having max(d) >= (now() at time zone 'America/Mexico_City')::date - 1
  )
  select u.con, p.nombre, p.color, p.foto,
    case when u.borrado then 'Mensaje eliminado'
         when u.oculto then 'Mensaje oculto'
         when u.tipo is not null then case when u.tipo in ('musica', 'cancion') then 'Música' else initcap(u.tipo) end
         when u.sticker is not null then 'Sticker' else left(u.texto, 120) end,
    u.creado,
    (select count(*)::integer from mios x where x.con = u.con and x.para = auth.uid() and not x.leido),
    coalesce(r.n, 0)
  from ult u
  join public.perfiles p on p.id = u.con
  left join rachas r on r.con = u.con
  order by u.id desc;
$$;
revoke execute on function public.mis_privados() from public;
grant execute on function public.mis_privados() to authenticated;

-- ===== version 15: el admin ve quien reporto y el contenido reportado =====
drop function if exists public.admin_reportes();
create or replace function public.admin_reportes()
returns table (clase text, reportado uuid, nombre text, codigo text, motivo text, texto text, creado timestamptz,
  de_nombre text, de_codigo text)
language sql stable security definer set search_path = '' as $$
  select t.clase, t.reportado, p.nombre, p.codigo, t.motivo, t.texto, t.creado, q.nombre, q.codigo from (
    select 'chat general' as clase, r.quien, r.reportado, r.motivo,
      coalesce(nullif(r.texto, ''), case when r.foto is not null then '[foto]' else '[sticker o archivo]' end) as texto, r.creado
      from public.reportes r
    union all select 'privado', r.quien, r.reportado, r.motivo,
      coalesce(nullif(r.texto, ''), '[sticker o archivo]'), r.creado from public.reportes_privado r
    union all select 'perfil', r.quien, r.reportado, r.motivo, r.descripcion, r.creado from public.reportes_perfil r
    union all select 'foto/video', r.quien, r.reportado, r.motivo, r.ruta, r.creado from public.reportes_medio r
    union all select 'comentario', r.quien, r.reportado, r.motivo, r.texto, r.creado from public.reportes_comentario r
    union all select 'grupo', r.quien, r.reportado, r.motivo, r.texto, r.creado from public.reportes_grupo r
  ) t left join public.perfiles p on p.id = t.reportado
  left join public.perfiles q on q.id = t.quien
  where public.soy_admin()
  order by t.creado desc limit 80;
$$;
revoke execute on function public.admin_reportes() from public;
grant execute on function public.admin_reportes() to authenticated;

-- ===== version 16: mundo (monedas gratis, mascotas, minijuegos con top semanal) =====
-- Las monedas son GRATIS (se ganan entrando y jugando). Nada aqui se compra con dinero real.
alter table public.perfiles add column if not exists monedas integer not null default 0 check (monedas >= 0);
alter table public.perfiles add column if not exists ultimo_diario date;
alter table public.perfiles add column if not exists racha_diaria integer not null default 0;
alter table public.perfiles add column if not exists mascota text check (mascota is null or mascota ~ '^[a-z]{3,20}$');

create table if not exists public.mascotas_dueno (
  usuario uuid not null references auth.users on delete cascade,
  especie text not null check (especie ~ '^[a-z]{3,20}$'),
  creado timestamptz not null default now(),
  primary key (usuario, especie)
);
alter table public.mascotas_dueno enable row level security;
drop policy if exists "mis mascotas" on public.mascotas_dueno;
create policy "mis mascotas" on public.mascotas_dueno for select to authenticated
  using (usuario = (select auth.uid()));
revoke all on public.mascotas_dueno from authenticated;
grant select on public.mascotas_dueno to authenticated;

-- Probabilidades del huevo (la app las muestra tal cual)
create table if not exists public.mascotas_catalogo (
  especie text primary key check (especie ~ '^[a-z]{3,20}$'),
  rareza text not null check (rareza in ('comun', 'rara', 'epica'))
);
insert into public.mascotas_catalogo (especie, rareza) values
  ('gatito', 'comun'), ('conejo', 'comun'), ('slime', 'comun'),
  ('zorro', 'rara'), ('pulpo', 'rara'), ('fantasma', 'rara'),
  ('dragon', 'epica'), ('robot', 'epica')
on conflict do nothing;
alter table public.mascotas_catalogo enable row level security;
drop policy if exists "ver mascotas" on public.mascotas_catalogo;
create policy "ver mascotas" on public.mascotas_catalogo for select to authenticated using (true);
revoke all on public.mascotas_catalogo from authenticated;
grant select on public.mascotas_catalogo to authenticated;

-- Monedas diarias: 20 + 5 por cada dia seguido (hasta 7 dias)
create or replace function public.reclamar_diario() returns integer
language plpgsql security definer set search_path = '' as $$
declare p public.perfiles; hoy date := (now() at time zone 'America/Mexico_City')::date; n integer; premio integer;
begin
  select * into p from public.perfiles where id = auth.uid() for update;
  if not found then raise exception 'Primero guarda tu perfil'; end if;
  if p.ultimo_diario = hoy then raise exception 'Ya reclamaste tus monedas de hoy'; end if;
  n := case when p.ultimo_diario = hoy - 1 then p.racha_diaria + 1 else 1 end;
  premio := 20 + 5 * (least(n, 7) - 1);
  update public.perfiles set monedas = monedas + premio, ultimo_diario = hoy, racha_diaria = n where id = auth.uid();
  return premio;
end $$;

-- Primera mascota gratis (solo una comun)
create or replace function public.mascota_inicial(e text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.mascotas_dueno where usuario = auth.uid()) then
    raise exception 'Ya tienes mascota';
  end if;
  if not exists (select 1 from public.mascotas_catalogo where especie = e and rareza = 'comun') then
    raise exception 'Esa mascota no se puede elegir';
  end if;
  insert into public.mascotas_dueno (usuario, especie) values (auth.uid(), e);
  update public.perfiles set mascota = e where id = auth.uid();
end $$;

-- Huevo sorpresa: 100 monedas gratis. 70% comun, 25% rara, 5% epica. Repetida = te regresan 40.
create or replace function public.abrir_huevo() returns table (especie text, nueva boolean)
language plpgsql security definer set search_path = '' as $$
declare x numeric := random() * 100; r text; e text; es_nueva boolean;
begin
  perform 1 from public.perfiles where id = auth.uid() for update;
  if not found then raise exception 'Primero guarda tu perfil'; end if;
  if (select monedas from public.perfiles where id = auth.uid()) < 100 then
    raise exception 'Te faltan monedas (cuesta 100)';
  end if;
  r := case when x < 70 then 'comun' when x < 95 then 'rara' else 'epica' end;
  select c.especie into e from public.mascotas_catalogo c where c.rareza = r order by random() limit 1;
  update public.perfiles set monedas = monedas - 100 where id = auth.uid();
  insert into public.mascotas_dueno (usuario, especie) values (auth.uid(), e) on conflict do nothing;
  es_nueva := found;
  if not es_nueva then
    update public.perfiles set monedas = monedas + 40 where id = auth.uid();
  end if;
  update public.perfiles set mascota = e where id = auth.uid() and mascota is null;
  return query select e, es_nueva;
end $$;

create or replace function public.poner_mascota(e text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.mascotas_dueno where usuario = auth.uid() and especie = e) then
    raise exception 'No tienes esa mascota';
  end if;
  update public.perfiles set mascota = e where id = auth.uid();
end $$;

create or replace function public.mascota_de(u uuid) returns text
language sql stable security definer set search_path = '' as $$
  select p.mascota from public.perfiles p where p.id = u and not public.bloqueo_entre(auth.uid(), u);
$$;

-- Juegos: la app NO escribe puntajes directo; el servidor revisa que el puntaje sea posible
create table if not exists public.juegos (
  clave text primary key check (clave ~ '^[a-z0-9_]{2,30}$'),
  nombre text not null,
  puntos_por_segundo numeric not null check (puntos_por_segundo > 0),
  max_segundos integer not null default 1800,
  activo boolean not null default true
);
create table if not exists public.partidas (
  id bigint generated always as identity primary key,
  usuario uuid not null default auth.uid() references auth.users on delete cascade,
  juego text not null references public.juegos on delete cascade,
  inicio timestamptz not null default now(),
  fin timestamptz,
  puntos integer check (puntos is null or puntos >= 0),
  monedas integer not null default 0
);
create index if not exists partidas_top_idx on public.partidas (juego, fin, puntos desc) where fin is not null;
create index if not exists partidas_usuario_idx on public.partidas (usuario, inicio);
alter table public.juegos enable row level security;
alter table public.partidas enable row level security;
revoke all on public.juegos, public.partidas from authenticated;
drop policy if exists "ver juegos" on public.juegos;
create policy "ver juegos" on public.juegos for select to authenticated using (activo);
grant select on public.juegos to authenticated;
insert into public.juegos (clave, nombre, puntos_por_segundo, max_segundos) values
  ('saltador', 'Saltador', 30, 900)
on conflict do nothing;

create or replace function public.iniciar_partida(j text) returns bigint
language plpgsql security definer set search_path = '' as $$
declare i bigint;
begin
  if auth.uid() is null then raise exception 'Entra primero'; end if;
  if exists (select 1 from public.suspensiones s where s.usuario = auth.uid() and s.hasta > now()) then
    raise exception 'Tu cuenta está suspendida';
  end if;
  if not exists (select 1 from public.juegos where clave = j and activo) then
    raise exception 'Ese juego no existe';
  end if;
  delete from public.partidas where usuario = auth.uid() and fin is null;
  insert into public.partidas (juego) values (j) returning id into i;
  return i;
end $$;

-- Devuelve el puntaje aceptado (0 si era imposible). Da 1 moneda por cada 100 puntos (max 10 por partida, 60 al dia)
create or replace function public.terminar_partida(p bigint, pts integer) returns integer
language plpgsql security definer set search_path = '' as $$
declare r public.partidas; g public.juegos; seg numeric; tope integer; ganadas integer; hoy integer;
begin
  select * into r from public.partidas where id = p and usuario = auth.uid() and fin is null for update;
  if not found then raise exception 'Esa partida no existe o ya terminó'; end if;
  select * into g from public.juegos where clave = r.juego;
  seg := least(extract(epoch from (now() - r.inicio)), g.max_segundos);
  tope := floor(seg * g.puntos_por_segundo) + 50;
  if pts is null or pts < 0 or pts > tope then
    delete from public.partidas where id = p;
    return 0;
  end if;
  select coalesce(sum(monedas), 0) into hoy from public.partidas
    where usuario = auth.uid() and fin > now() - interval '1 day';
  ganadas := greatest(least(least(pts / 100, 10), 60 - hoy), 0);
  update public.partidas set fin = now(), puntos = pts, monedas = ganadas where id = p;
  if ganadas > 0 then update public.perfiles set monedas = monedas + ganadas where id = auth.uid(); end if;
  return pts;
end $$;

create or replace function public.ranking_semana(j text, semanas_atras integer)
returns table (puesto integer, usuario uuid, puntos integer)
language sql stable security definer set search_path = '' as $$
  with ini as (
    select (date_trunc('week', now() at time zone 'America/Mexico_City')
            - make_interval(weeks => greatest(semanas_atras, 0))) at time zone 'America/Mexico_City' as d
  ),
  mejores as (
    select distinct on (p.usuario) p.usuario, p.puntos, p.fin
    from public.partidas p, ini
    where p.juego = j and p.fin is not null
      and p.fin >= ini.d and p.fin < ini.d + interval '7 days'
      and not exists (select 1 from public.suspensiones s where s.usuario = p.usuario and s.hasta > now())
    order by p.usuario, p.puntos desc, p.fin
  )
  select (row_number() over (order by m.puntos desc, m.fin))::integer, m.usuario, m.puntos from mejores m;
$$;
revoke execute on function public.ranking_semana(text, integer) from public;

create or replace function public.top_semanal(j text, lim integer default 20, semanas_atras integer default 0)
returns table (puesto integer, usuario uuid, nombre text, mascota text, puntos integer)
language sql stable security definer set search_path = '' as $$
  select r.puesto, r.usuario, p.nombre, p.mascota, r.puntos
  from public.ranking_semana(j, semanas_atras) r
  join public.perfiles p on p.id = r.usuario
  where not public.bloqueo_entre(auth.uid(), r.usuario)
  order by r.puesto
  limit least(greatest(lim, 1), 50);
$$;

create or replace function public.mi_puesto(j text, semanas_atras integer default 0)
returns table (puesto integer, puntos integer)
language sql stable security definer set search_path = '' as $$
  select r.puesto, r.puntos from public.ranking_semana(j, semanas_atras) r where r.usuario = auth.uid();
$$;

do $$
declare f text;
begin
  foreach f in array array['reclamar_diario()', 'mascota_inicial(text)', 'abrir_huevo()', 'poner_mascota(text)',
      'mascota_de(uuid)', 'iniciar_partida(text)', 'terminar_partida(bigint, integer)',
      'top_semanal(text, integer, integer)', 'mi_puesto(text, integer)'] loop
    execute 'revoke execute on function public.' || f || ' from public';
    execute 'grant execute on function public.' || f || ' to authenticated';
  end loop;
end $$;

-- ===== version 17: segundo juego (Atrapa) y regalar monedas =====
insert into public.juegos (clave, nombre, puntos_por_segundo, max_segundos) values
  ('atrapa', 'Atrapa', 30, 900)
on conflict do nothing;

create table if not exists public.regalos_monedas (
  id bigint generated always as identity primary key,
  de uuid not null references auth.users on delete cascade,
  para uuid not null references auth.users on delete cascade,
  cantidad integer not null check (cantidad > 0),
  creado timestamptz not null default now()
);
create index if not exists regalos_monedas_de_idx on public.regalos_monedas (de, creado);
alter table public.regalos_monedas enable row level security;
revoke all on public.regalos_monedas from authenticated;

-- Regalar monedas gratis a alguien por su ID de 8 numeros (max 50 al dia, minimo te quedan 0)
create or replace function public.enviar_monedas(c text, n integer) returns text
language plpgsql security definer set search_path = '' as $$
declare u public.perfiles; hoy integer;
begin
  if n is null or n < 1 or n > 50 then raise exception 'Puedes mandar de 1 a 50 monedas'; end if;
  select * into u from public.perfiles where codigo = trim(c);
  if not found then raise exception 'No existe ese ID'; end if;
  if u.id = auth.uid() then raise exception 'No puedes mandarte monedas a ti'; end if;
  if public.bloqueo_entre(auth.uid(), u.id) then raise exception 'No se puede mandar a esa persona'; end if;
  if exists (select 1 from public.suspensiones s where s.usuario = auth.uid() and s.hasta > now()) then
    raise exception 'Tu cuenta está suspendida';
  end if;
  perform 1 from public.perfiles where id = auth.uid() for update;
  select coalesce(sum(cantidad), 0) into hoy from public.regalos_monedas
    where de = auth.uid() and creado > now() - interval '1 day';
  if hoy + n > 50 then raise exception 'Solo puedes regalar 50 monedas al día (hoy llevas %)', hoy; end if;
  if (select monedas from public.perfiles where id = auth.uid()) < n then
    raise exception 'No tienes suficientes monedas';
  end if;
  update public.perfiles set monedas = monedas - n where id = auth.uid();
  update public.perfiles set monedas = monedas + n where id = u.id;
  insert into public.regalos_monedas (de, para, cantidad) values (auth.uid(), u.id, n);
  return u.nombre;
end $$;
revoke execute on function public.enviar_monedas(text, integer) from public;
grant execute on function public.enviar_monedas(text, integer) to authenticated;

