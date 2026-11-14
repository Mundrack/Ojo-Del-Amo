-- =====================================================================
-- H29 · Visor 3D con vista despiezada, piloto (docs/14, docs/21 H29, R15).
--
--   · menu_item_models: el modelo GLB de un plato (uno por plato), con su
--     ruta en el bucket público menu-models, su peso y los desplazamientos
--     de cada capa para la vista despiezada. La carta lo lee (anon); el
--     dueño lo guarda y lo quita por RPC (o menu.manage).
--   · bucket menu-models: público (solo lectura por URL), 1,5 MB como
--     máximo, solo GLB; sube, lista y borra el dueño con la ruta exacta
--     modelos/<uuid>.glb (como las fotos de H05b).
--   · La personalización (H28) sigue siendo la fuente: cada capa del GLB se
--     llama como layer_key del componente; quitar un ingrediente esconde su
--     capa, agregarlo la muestra. Sin WebGL o con movimiento reducido la
--     información está en HTML (PickerComponents).
-- Idempotente y no destructiva.
-- =====================================================================

create table if not exists public.menu_item_models (
  id            uuid primary key default gen_random_uuid(),
  tenant_id     uuid not null default public.current_tenant_id() references public.tenants(id) on delete cascade,
  menu_item_id  uuid not null unique references public.menu_items(id) on delete cascade,
  path          text not null check (path ~ '^modelos/[0-9a-f-]{36}\.glb$'),
  size_kb       int not null check (size_kb between 1 and 1536),
  -- {"<layer_key>": {"x": 0, "y": 0.4, "z": 0}}: hacia dónde se separa cada capa.
  layer_offsets jsonb not null default '{}'::jsonb check (jsonb_typeof(layer_offsets) = 'object'),
  created_by    uuid,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);
comment on table public.menu_item_models is
  'H29: el modelo 3D (GLB con Draco, una malla por ingrediente) de un plato, en el bucket público menu-models.';

alter table public.menu_item_models enable row level security;
revoke insert, update, delete, truncate on public.menu_item_models from anon, authenticated;
drop policy if exists menu_item_models_select_public on public.menu_item_models;
-- La lectura pública usa current_tenant_id(), que conserva su grant a anon (regla 2).
create policy menu_item_models_select_public on public.menu_item_models
  for select to anon, authenticated using (tenant_id = public.current_tenant_id());

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('menu-models', 'menu-models', true, 1572864,
        array['model/gltf-binary', 'application/octet-stream'])
on conflict (id) do update set
  public = excluded.public,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "menu_models_insert_admin" on storage.objects;
create policy "menu_models_insert_admin" on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'menu-models'
    and ((select public.is_admin()) or (select public.has_tenant_permission('menu.manage')))
    and name ~ '^modelos/[0-9a-f-]{36}\.glb$'
  );
drop policy if exists "menu_models_select_admin" on storage.objects;
create policy "menu_models_select_admin" on storage.objects
  for select to authenticated
  using (bucket_id = 'menu-models'
         and ((select public.is_admin()) or (select public.has_tenant_permission('menu.manage'))));
drop policy if exists "menu_models_delete_admin" on storage.objects;
create policy "menu_models_delete_admin" on storage.objects
  for delete to authenticated
  using (bucket_id = 'menu-models'
         and ((select public.is_admin()) or (select public.has_tenant_permission('menu.manage'))));

-- Guardar (o reemplazar) el modelo de un plato; devuelve la ruta anterior
-- para que el panel la borre del bucket después de guardar.
create or replace function public.save_menu_item_model(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_max_kb constant int := 1536;
  v_item uuid := public.try_uuid(p->>'menu_item_id');
  v_path text := btrim(coalesce(p->>'path', ''));
  v_kb   int := public.try_int(p->>'size_kb');
  v_off  jsonb := coalesce(p->'layer_offsets', '{}'::jsonb);
  v_old  text;
begin
  if not (public.is_admin() or public.has_tenant_permission('menu.manage')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'No tienes permiso para editar la carta.');
  end if;
  if v_item is null or not exists (select 1 from public.menu_items where id = v_item) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese plato no existe.');
  end if;
  if v_path !~ '^modelos/[0-9a-f-]{36}\.glb$' or v_kb is null or v_kb not between 1 and c_max_kb then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El modelo es un GLB de hasta 1,5 MB subido al bucket de modelos.');
  end if;
  if jsonb_typeof(v_off) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Los desplazamientos de las capas no tienen la forma esperada.');
  end if;
  select path into v_old from public.menu_item_models where menu_item_id = v_item;
  insert into public.menu_item_models (menu_item_id, path, size_kb, layer_offsets, created_by)
  values (v_item, v_path, v_kb, v_off, auth.uid())
  on conflict (menu_item_id) do update
    set path = excluded.path, size_kb = excluded.size_kb, layer_offsets = excluded.layer_offsets,
        created_by = excluded.created_by, updated_at = now();
  perform public.log_audit('menu.model_saved', 'menu_item', v_item::text, jsonb_build_object('size_kb', v_kb));
  return jsonb_build_object('ok', true, 'previous_path', case when v_old is distinct from v_path then v_old end);
end $$;
revoke all on function public.save_menu_item_model(jsonb) from public, anon;
grant execute on function public.save_menu_item_model(jsonb) to authenticated;

-- Quitar el modelo de un plato (el panel borra el archivo con la ruta que devuelve).
create or replace function public.delete_menu_item_model(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_item uuid := public.try_uuid(p->>'menu_item_id');
  v_old  text;
begin
  if not (public.is_admin() or public.has_tenant_permission('menu.manage')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'No tienes permiso para editar la carta.');
  end if;
  delete from public.menu_item_models where menu_item_id = v_item returning path into v_old;
  if v_old is null then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese plato no tiene modelo.');
  end if;
  perform public.log_audit('menu.model_removed', 'menu_item', v_item::text, '{}'::jsonb);
  return jsonb_build_object('ok', true, 'previous_path', v_old);
end $$;
revoke all on function public.delete_menu_item_model(jsonb) from public, anon;
grant execute on function public.delete_menu_item_model(jsonb) to authenticated;
