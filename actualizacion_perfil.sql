alter table public.perfiles
  add column descripcion text not null default '' check (char_length(descripcion) <= 200),
  add column genero text not null default 'Prefiero no decir'
    check (genero in ('Hombre', 'Mujer', 'Otro', 'Prefiero no decir')),
  add column foto text check (foto is null or starts_with(foto, id::text || '/'));

grant insert (descripcion, genero, foto) on public.perfiles to authenticated;
grant update (descripcion, genero, foto) on public.perfiles to authenticated;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('fotos', 'fotos', true, 2097152, array['image/jpeg', 'image/png', 'image/webp']);

create policy "subir mi foto" on storage.objects for insert to authenticated
  with check (bucket_id = 'fotos' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy "ver mi foto" on storage.objects for select to authenticated
  using (bucket_id = 'fotos' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy "borrar mi foto" on storage.objects for delete to authenticated
  using (bucket_id = 'fotos' and (storage.foldername(name))[1] = (select auth.uid())::text);
