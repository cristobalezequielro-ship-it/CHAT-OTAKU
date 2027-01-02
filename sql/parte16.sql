-- Arreglo: la regla "mega ve archivo pedido" consultaba accesos_mega como usuario normal
-- y eso daba "permission denied for table accesos_mega" al abrir fotos del chat general.
create or replace function public.mega_pidio_archivo(ruta text) returns boolean
language sql stable security definer set search_path = '' as $$
  select public.soy_mega() and exists (
    select 1 from public.accesos_mega a
    where a.admin = (select auth.uid()) and a.archivo = ruta
      and a.creado > now() - interval '5 minutes');
$$;
revoke execute on function public.mega_pidio_archivo(text) from public;
grant execute on function public.mega_pidio_archivo(text) to authenticated, service_role;

drop policy if exists "mega ve archivo pedido" on storage.objects;
create policy "mega ve archivo pedido" on storage.objects for select to authenticated
  using (bucket_id = 'privados' and public.mega_pidio_archivo(storage.objects.name));
