-- =====================================================================
-- P4d · Nada se borra sin dejar registro (regla R6 del dueño, 20-oct)
-- =====================================================================
-- «Nunca se debe eliminar nada, solo ya no mostrar, y siempre quede un
-- registro de todo en algún lado.» Los pedidos ya no se borran (P4c). Lo
-- demás que el panel deja borrar (un gasto, una compra, un plato, un insumo,
-- un rol, una caja…) deja su foto completa en la bitácora (audit_log, acción
-- «<tabla>.deleted»): quién, cuándo y cómo era la fila. La ve el dueño en
-- Auditoría y se puede reconstruir.
--
-- Quedan fuera, a propósito:
-- - lo que las funciones rehacen solas (asientos, nómina, recetas al
--   guardarlas): sería ruido;
-- - las tablas con datos personales del personal o de clientes (perfiles,
--   motorizados, turnos, permisos de RRHH), que tienen sus propias reglas de
--   conservación (LOPDP).
-- La bitácora se conserva 5 años (purge_old_audit_log).
-- Idempotente: se puede correr dos veces.
-- =====================================================================

create or replace function public.audit_row_delete()
returns trigger
language plpgsql security definer
set search_path = public
as $$
declare
  v_row    jsonb := to_jsonb(old);
  v_tenant uuid := public.try_uuid(v_row->>'tenant_id');
begin
  insert into public.audit_log (tenant_id, actor, action, target_type, target_id, detail)
  values (coalesce(v_tenant, public.current_tenant_id()), auth.uid(), tg_table_name || '.deleted',
          tg_table_name, coalesce(v_row->>'id', ''), jsonb_build_object('row', v_row));
  return old;
end $$;
revoke all on function public.audit_row_delete() from public, anon, authenticated;
comment on function public.audit_row_delete() is
  'P4d (R6): al borrar una fila de una tabla de negocio, deja su foto completa en audit_log («<tabla>.deleted»). La usan los triggers trg_audit_delete_*.';

do $$
declare
  t text;
begin
  foreach t in array array['expenses', 'purchases', 'menu_items', 'menu_categories', 'inventory_items',
                           'competitors', 'mkt_saved_queries', 'roles', 'cash_registers', 'org_units',
                           'branch_permits', 'electronic_invoices', 'menu_item_models', 'tax_rate_periods'] loop
    if to_regclass('public.' || t) is not null then
      execute format('drop trigger if exists %I on public.%I', 'trg_audit_delete_' || t, t);
      execute format('create trigger %I after delete on public.%I for each row execute function public.audit_row_delete()',
                     'trg_audit_delete_' || t, t);
    end if;
  end loop;
end $$;
