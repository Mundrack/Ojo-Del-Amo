-- =====================================================================
-- F-49 · La foto de lo borrado no cabía en la bitácora
-- =====================================================================
-- P4d (R6, migración 20261016049500) guarda en audit_log la foto completa
-- de cada fila que se borra en el panel. audit_log.detail admite 2000 bytes
-- (G01): un plato con sus traducciones completas (6 idiomas con
-- descripción) pasa de 3000, el INSERT de la bitácora falla y con él el
-- borrado. Desde el PR #112 no se podía borrar un plato traducido.
--
-- - deleted_rows: la foto COMPLETA, sin tope de tamaño (R6: «siempre quede
--   un registro de todo»). Solo la lee el dueño; nadie escribe por la API.
-- - audit_row_delete v2: escribe la foto completa en deleted_rows y, en la
--   bitácora, una versión que cabe: si no entra, quita primero los campos
--   más grandes y anota cuáles («omitted») y dónde está la completa.
-- Idempotente.
-- =====================================================================

create table if not exists public.deleted_rows (
  id          bigint generated always as identity primary key,
  tenant_id   uuid references public.tenants(id) on delete cascade,
  table_name  text not null check (table_name ~ '^[a-z_]{2,63}$'),
  row_id      text,
  row_data    jsonb not null,
  deleted_by  uuid,
  deleted_at  timestamptz not null default now()
);
create index if not exists deleted_rows_table_idx on public.deleted_rows (tenant_id, table_name, deleted_at desc);
alter table public.deleted_rows enable row level security;
revoke all on public.deleted_rows from anon;
revoke insert, update, delete, truncate on public.deleted_rows from authenticated;
drop policy if exists deleted_rows_admin_select on public.deleted_rows;
create policy deleted_rows_admin_select on public.deleted_rows
  for select to authenticated
  using ((select public.is_admin()) and tenant_id = (select public.current_tenant_id()));
comment on table public.deleted_rows is
  'F-49 (R6): la foto completa de cada fila borrada en el panel (audit_row_delete), sin tope de tamaño. Solo la lee el dueño.';

create or replace function public.audit_row_delete()
returns trigger
language plpgsql security definer
set search_path = public
as $$
declare
  -- audit_log.detail admite 2000 bytes (G01); se deja margen para «omitted».
  c_detail_max constant int := 1800;
  v_row    jsonb := to_jsonb(old);
  v_tenant uuid := coalesce(public.try_uuid(v_row->>'tenant_id'), public.current_tenant_id());
  v_keep   jsonb;
  v_cut    text[] := '{}';
  v_key    text;
  v_saved  bigint;
begin
  insert into public.deleted_rows (tenant_id, table_name, row_id, row_data, deleted_by)
  values (v_tenant, tg_table_name, v_row->>'id', v_row, auth.uid())
  returning id into v_saved;
  -- La bitácora lleva una foto que cabe: sin los campos más grandes, si hace
  -- falta, y la referencia a la completa.
  v_keep := v_row;
  while pg_column_size(jsonb_build_object('row', v_keep, 'omitted', to_jsonb(v_cut))) > c_detail_max loop
    select e.key into v_key from jsonb_each(v_keep) e
     where e.key not in ('id', 'tenant_id', 'name', 'key')
     order by pg_column_size(e.value) desc
     limit 1;
    exit when v_key is null;
    v_keep := v_keep - v_key;
    v_cut := v_cut || v_key;
  end loop;
  insert into public.audit_log (tenant_id, actor, action, target_type, target_id, detail)
  values (v_tenant, auth.uid(), tg_table_name || '.deleted', tg_table_name, coalesce(v_row->>'id', ''),
          jsonb_build_object('row', v_keep, 'deleted_row', v_saved)
          || case when cardinality(v_cut) > 0 then jsonb_build_object('omitted', to_jsonb(v_cut))
                  else '{}'::jsonb end);
  return old;
end $$;
revoke all on function public.audit_row_delete() from public, anon, authenticated;
comment on function public.audit_row_delete() is
  'P4d/F-49 (R6): al borrar una fila de una tabla de negocio guarda su foto completa en deleted_rows y una que cabe en audit_log («<tabla>.deleted», con «omitted» si se quitaron campos grandes).';
