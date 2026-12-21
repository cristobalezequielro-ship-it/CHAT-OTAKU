-- ===== version 29: canciones de Deezer en notas y privados =====
alter table public.notas_musica drop constraint if exists notas_musica_portada_check;
alter table public.notas_musica drop constraint if exists notas_musica_preview_check;
alter table public.notas_musica add constraint notas_musica_portada_check
  check (portada is null or (char_length(portada) <= 400 and portada ~ $re$^https://[A-Za-z0-9.-]+\.((mzstatic|apple)\.com|dzcdn\.net)/$re$));
alter table public.notas_musica add constraint notas_musica_preview_check
  check (preview is null or (char_length(preview) <= 400 and preview ~ $re$^https://[A-Za-z0-9.-]+\.((mzstatic|apple)\.com|dzcdn\.net)/$re$));
do $$
declare def text;
begin
  select pg_get_functiondef('public.preparar_privado()'::regprocedure) into def;
  if position($a$(mzstatic|apple)\.com/$a$ in def) > 0 then
    def := replace(def, $a$(mzstatic|apple)\.com/$a$, $b$((mzstatic|apple)\.com|dzcdn\.net)/$b$);
    execute def;
  end if;
end $$;
