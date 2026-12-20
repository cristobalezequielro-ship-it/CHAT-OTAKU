-- PARTE 7 (version 28). Pegala despues de parte6.

-- ===== version 28: avisos del chat general activados para todos (cada quien puede apagarlos) =====
create table if not exists public.migraciones (nombre text primary key, hecho timestamptz not null default now());
alter table public.migraciones enable row level security;
revoke all on public.migraciones from authenticated;
alter table public.ajustes_push alter column general set default true;
do $$
begin
  if not exists (select 1 from public.migraciones where nombre = 'general_activo') then
    update public.ajustes_push set general = true;
    insert into public.migraciones (nombre) values ('general_activo');
  end if;
end $$;
grant select, insert, update, delete on public.migraciones to service_role;
