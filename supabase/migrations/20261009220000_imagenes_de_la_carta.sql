-- =====================================================================
-- H05b (docs/21, R17) · Imágenes de platos e ingredientes
--
-- El panel carga la foto de un plato o de un ingrediente desde el
-- formulario, en vez de pegar una URL a mano. Las fotos van a un bucket
-- propio, de lectura pública (la carta las muestra a cualquiera), donde solo
-- el admin sube y borra. El navegador las achica a WebP antes de subir.
--
--   · bucket menu-images: público, 2 MB, solo webp/jpeg/png;
--   · policies: subir, listar y borrar solo con is_admin(); sin update
--     (cada foto nueva tiene un nombre nuevo; la anterior se borra);
--   · inventory_items.image_url, igual que menu_items.image_url.
--
-- Idempotente: on conflict, drop policy if exists, add column if not exists.
-- =====================================================================

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('menu-images', 'menu-images', true, 2097152,
        array['image/webp', 'image/jpeg', 'image/png'])
on conflict (id) do update set
  public = excluded.public,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

-- Solo la forma de ruta que genera la app: carpeta y un uuid como nombre.
drop policy if exists "menu_images_insert_admin" on storage.objects;
create policy "menu_images_insert_admin" on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'menu-images'
    and (select public.is_admin())
    and name ~ '^(platos|ingredientes)/[0-9a-f-]{36}\.(webp|jpg|jpeg|png)$'
  );

-- Leer una foto por su URL pública no pasa por RLS; LISTAR el bucket sí.
-- Solo el admin lista (lo necesita también para borrar).
drop policy if exists "menu_images_select_admin" on storage.objects;
create policy "menu_images_select_admin" on storage.objects
  for select to authenticated
  using (bucket_id = 'menu-images' and (select public.is_admin()));

drop policy if exists "menu_images_delete_admin" on storage.objects;
create policy "menu_images_delete_admin" on storage.objects
  for delete to authenticated
  using (bucket_id = 'menu-images' and (select public.is_admin()));

alter table public.inventory_items
  add column if not exists image_url text;

do $$
begin
  if not exists (
    select 1 from pg_constraint where conname = 'inventory_image_len'
  ) then
    alter table public.inventory_items
      add constraint inventory_image_len
      check (image_url is null or char_length(image_url) <= 500);
  end if;
end $$;

comment on column public.inventory_items.image_url is
  'Foto del ingrediente (bucket menu-images, H05b). Se usará en la personalización por ingredientes (H28).';
