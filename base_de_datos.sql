create table public.perfiles (
  id uuid primary key references auth.users on delete cascade,
  nombre text not null check (char_length(trim(nombre)) between 1 and 24),
  nacimiento date not null check (nacimiento > '1920-01-01' and nacimiento <= current_date),
  color bigint not null default 4293455093,
  estrellas integer not null default 0
);

alter table public.perfiles enable row level security;

create policy "ver mi perfil" on public.perfiles
  for select to authenticated using ((select auth.uid()) = id);
create policy "crear mi perfil" on public.perfiles
  for insert to authenticated with check ((select auth.uid()) = id);
create policy "editar mi perfil" on public.perfiles
  for update to authenticated
  using ((select auth.uid()) = id) with check ((select auth.uid()) = id);

-- La fecha de nacimiento y las estrellas no se pueden editar desde la app
grant select on public.perfiles to authenticated;
grant insert (id, nombre, nacimiento, color) on public.perfiles to authenticated;
grant update (nombre, color) on public.perfiles to authenticated;
