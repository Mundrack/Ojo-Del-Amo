-- =====================================================================
-- El vaciado total de producción (decisión del dueño, 27-oct-2026)
--
-- El dueño pidió dejar la base de producción vacía antes de operar: «los
-- tickets, platos, todo lo demás chao, menos el RUC, el tipo de empresa»
-- (27-oct-2026). Eligió además conservar su cuenta, el local y la
-- configuración. Para esta vez reemplaza a limpieza-final.sql, que borraba
-- solo lo de prueba que se reconoce por sus marcas.
--
-- Define, solo para la sesión (pg_temp):
--   pg_temp.vaciado_tablas()           cada tabla de public y lo que se hace
--                                      con ella: conservar · vaciar · solo_dueno
--   pg_temp.vaciado_plan()             (tabla, accion, filas) de hoy; las que
--                                      no están en ninguna lista salen como
--                                      sin_clasificar
--   pg_temp.vaciado_ejecutar(palabra)  vacía si la palabra es LIMPIAR, deja la
--                                      bitácora y comprueba lo que quedó
--
-- Lo usa herramientas-claude/vaciado-prod.mjs dentro de UNA transacción: sin
-- --confirmar corre todo y lo deshace (el ensayo sobre los datos reales); con
-- --confirmar LIMPIAR confirma. Los archivos de Storage no se borran con SQL
-- (storage.protect_objects_delete): los quita el mismo programa por la API.
-- Vault, las tareas de pg_cron y el esquema no se tocan.
--
-- Se niega si una tabla de public no está en ninguna lista: una tabla nueva
-- se clasifica antes de correrlo (lo vigila tests/unit/vaciado-total.test.ts).
-- =====================================================================

create or replace function pg_temp.vaciado_tablas()
returns table (tabla text, accion text)
language sql immutable
as $$
  select t, 'conservar' from unnest(array[
    -- La empresa y el SRI (RUC, régimen, emisor, establecimiento, puntos de emisión y la firma)
    'tenants', 'business_profile', 'legal_entities', 'legal_entity_tax_history',
    'sri_issuer_settings', 'sri_establishments', 'sri_emission_points', 'sri_signing_certificates',
    -- El local: dirección, horario, zonas de domicilio, cajas, permisos de funcionamiento
    'branches', 'business_hours', 'business_hours_exceptions', 'delivery_zones', 'cash_registers', 'branch_permits',
    'org_units', 'org_unit_kinds',
    -- La configuración del sistema
    'app_settings', 'accounting_settings', 'asset_settings', 'payment_settings', 'compliance_settings',
    'module_switches', 'push_vapid', 'integration_secrets', 'tax_rate_periods', 'marketing_profile',
    'ledger_accounts', 'ledger_roles', 'ledger_role_accounts',
    'roles', 'permissions', 'role_permissions', 'order_action_reasons', 'employee_document_types',
    'asset_categories', 'job_positions', 'compliance_kinds', 'compliance_templates',
    -- Las normas y el vigilante: tablas de la ley, no datos del negocio
    'legal_parameters', 'legal_parameter_versions', 'legal_param_notices', 'legal_sources',
    'legal_expected_events', 'legal_change_detections', 'legal_source_snapshots'
  ]) t
  union all
  select t, 'solo_dueno' from unnest(array[
    'profiles', 'platform_admins', 'staff_roles', 'panel_access_signals'
  ]) t
  union all
  select t, 'vaciar' from unnest(array[
    -- Pedidos, cobros, facturas de prueba y reservas
    'orders', 'order_items', 'order_item_modifiers', 'order_events', 'order_delivery',
    'order_adjustments', 'order_refunds', 'refund_requests', 'online_payments', 'uninvoiced_sales',
    'credit_note_requests', 'electronic_invoices', 'electronic_invoice_lines',
    'electronic_invoice_attempts', 'authority_requests', 'reservations', 'reservation_accounts',
    'reservation_payments', 'reservation_refund_requests', 'receipt_cleanup_queue',
    'receipt_upload_slots', 'delivery_drivers',
    -- Caja
    'cash_sessions', 'cash_counts', 'cash_movements', 'cash_alerts',
    -- La carta, el inventario, las compras y los gastos
    'menu_categories', 'menu_items', 'menu_item_components', 'menu_item_allergens',
    'menu_item_models', 'component_allergens', 'recipes', 'inventory_items',
    'inventory_movements', 'inventory_stock', 'purchases', 'purchase_recommendations', 'expenses',
    'finance_budgets', 'translation_jobs',
    -- Contabilidad y activos fijos
    'accounting_periods', 'journal_counters', 'journal_entries', 'journal_lines',
    'journal_source_accounts', 'journal_source_postings', 'deferred_tax_ledger',
    'fixed_assets', 'asset_counts', 'asset_count_items', 'asset_depreciation_lines',
    'asset_disposals', 'asset_documents', 'asset_events', 'asset_year_closes',
    'depreciation_periods',
    -- El personal, la nómina y las obligaciones
    'staff_members', 'employees', 'employee_branch_history', 'employee_dependents',
    'employee_documents', 'employee_leaves', 'employee_payroll', 'employee_requests',
    'employee_sensitive', 'employee_tax_years', 'employee_terminations',
    'employee_termination_lines', 'payroll_runs', 'payroll_slips', 'payroll_lines',
    'payroll_adjustments', 'profit_sharing_runs', 'profit_sharing_lines', 'time_entries',
    'work_shifts', 'temporary_grants', 'branch_assignment_changes',
    'confidentiality_agreements', 'compliance_obligations', 'compliance_filings',
    'compliance_filing_payloads', 'compliance_receipts', 'compliance_reminders_sent',
    -- Clientes y marketing
    'customer_consents', 'loyalty_members', 'profile_allergens', 'push_subscriptions',
    'data_disclosures', 'marketing_proposals', 'proposal_versions', 'proposal_scripts',
    'proposal_media', 'weekly_briefs', 'competitors', 'competitor_posts', 'competitor_profiles',
    'mkt_saved_queries', 'ai_runs', 'ai_run_io',
    -- Registros y bitácoras
    'audit_log', 'deleted_rows', 'automation_notices', 'rate_limits', 'retention_runs',
    'source_runs'
  ]) t;
$$;

create or replace function pg_temp.vaciado_plan()
returns table (tabla text, accion text, filas bigint)
language plpgsql
as $$
declare
  r record;
begin
  for r in
    select c.relname::text as t, coalesce(v.accion, 'sin_clasificar') as a
      from pg_class c
      join pg_namespace n on n.oid = c.relnamespace
      left join pg_temp.vaciado_tablas() v on v.tabla = c.relname
     where n.nspname = 'public' and c.relkind in ('r', 'p') and not c.relispartition
     order by 2, 1
  loop
    tabla := r.t;
    accion := r.a;
    execute format('select count(*) from public.%I', r.t) into filas;
    return next;
  end loop;
end $$;

-- La cuenta que se queda: la de vaciado.dueno (un uuid, validado antes de
-- castear) o, si no se dice, la única cuenta admin.
create or replace function pg_temp.vaciado_dueno()
returns uuid
language plpgsql stable
as $$
declare
  v_txt text := btrim(coalesce(current_setting('vaciado.dueno', true), ''));
  v_id uuid;
  v_n int;
begin
  if v_txt <> '' then
    if v_txt !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
      raise exception 'vaciado.dueno no es un uuid.';
    end if;
    v_id := v_txt::uuid;
    if not exists (select 1 from public.profiles p where p.id = v_id and p.role = 'admin') then
      raise exception 'vaciado.dueno no es una cuenta admin.';
    end if;
    return v_id;
  end if;
  select count(*), min(p.id::text)::uuid into v_n, v_id from public.profiles p where p.role = 'admin';
  if v_n <> 1 then
    raise exception 'Hay % cuentas admin: di cuál es la del dueño con vaciado.dueno.', v_n;
  end if;
  return v_id;
end $$;

create or replace function pg_temp.vaciado_ejecutar(p_palabra text)
returns jsonb
language plpgsql
as $$
declare
  c_palabra constant text := 'LIMPIAR';
  v_dueno uuid;
  v_sin text;
  v_antes jsonb := '{}'::jsonb;
  v_lista text;
  v_apagados jsonb := '[]'::jsonb;
  v_n bigint;
  v_filas bigint := 0;
  v_cuentas int;
  v_mal text;
  r record;
begin
  if p_palabra is distinct from c_palabra then
    raise exception 'La palabra no es la que escribió el dueño: no se borra nada.';
  end if;

  -- Toda tabla de public, en una sola lista.
  select string_agg(p.tabla, ', ' order by p.tabla) into v_sin
    from pg_temp.vaciado_plan() p where p.accion = 'sin_clasificar';
  if v_sin is not null then
    raise exception 'Tablas sin clasificar: %. Se clasifican antes de vaciar.', v_sin;
  end if;
  select string_agg(v.tabla, ', ') into v_mal
    from (select v.tabla from pg_temp.vaciado_tablas() v group by v.tabla having count(*) > 1) v;
  if v_mal is not null then
    raise exception 'Tablas en dos listas: %.', v_mal;
  end if;

  v_dueno := pg_temp.vaciado_dueno();

  for r in select p.tabla, p.filas from pg_temp.vaciado_plan() p loop
    v_antes := v_antes || jsonb_build_object(r.tabla, r.filas);
  end loop;

  -- 1) Vaciar, en un solo TRUNCATE: si una tabla que se conserva apuntara a
  --    una que se vacía, Postgres lo rechaza y no se borra nada. Los
  --    disparadores que prohíben TRUNCATE (nómina y obligaciones, R6) se
  --    apagan solo dentro de esta transacción.
  for r in
    select c.relname::text as t, tg.tgname::text as g
      from pg_trigger tg
      join pg_class c on c.oid = tg.tgrelid
      join pg_namespace n on n.oid = c.relnamespace
     where n.nspname = 'public' and not tg.tgisinternal and (tg.tgtype & 32) <> 0
       and c.relname in (select v.tabla from pg_temp.vaciado_tablas() v where v.accion = 'vaciar')
  loop
    execute format('alter table public.%I disable trigger %I', r.t, r.g);
    v_apagados := v_apagados || jsonb_build_object('t', r.t, 'g', r.g);
  end loop;

  select string_agg(format('public.%I', v.tabla), ', ' order by v.tabla) into v_lista
    from pg_temp.vaciado_tablas() v where v.accion = 'vaciar';
  execute 'truncate table ' || v_lista || ' restart identity';

  -- 2) Las cuentas: solo la del dueño. Quitar los roles avisa al panel
  --    (panel_access_signals); por eso las señales se borran después.
  delete from public.staff_roles where user_id is distinct from v_dueno;
  delete from public.panel_access_signals where user_id is distinct from v_dueno;
  delete from public.platform_admins where user_id is distinct from v_dueno;
  delete from auth.users where id <> v_dueno;
  get diagnostics v_cuentas = row_count;
  delete from public.profiles where id <> v_dueno;
  -- El registro de entradas de Auth guarda correos e IP de las cuentas que se van.
  delete from auth.audit_log_entries;

  -- 3) Lo que los pasos anteriores hayan escrito en la bitácora se va también,
  --    y los disparadores vuelven a encenderse.
  execute 'truncate table ' || v_lista || ' restart identity';
  for r in select x.t, x.g from jsonb_to_recordset(v_apagados) as x(t text, g text) loop
    execute format('alter table public.%I enable trigger %I', r.t, r.g);
  end loop;

  -- 4) Comprobar lo que quedó.
  for r in select p.tabla, p.accion, p.filas from pg_temp.vaciado_plan() p loop
    if r.accion = 'vaciar' then
      if r.filas <> 0 then
        raise exception 'La tabla % quedó con % filas: no se borra nada.', r.tabla, r.filas;
      end if;
      v_filas := v_filas + (v_antes->>r.tabla)::bigint;
    elsif r.accion = 'conservar' then
      if r.filas <> (v_antes->>r.tabla)::bigint then
        raise exception 'La tabla % cambió (% → %): no se borra nada.', r.tabla, v_antes->>r.tabla, r.filas;
      end if;
    end if;
  end loop;
  execute format(
    'select (select count(*) from public.profiles where id <> $1)'
    || ' + (select count(*) from public.platform_admins where user_id <> $1)'
    || ' + (select count(*) from public.staff_roles where user_id <> $1)'
    || ' + (select count(*) from public.panel_access_signals where user_id <> $1)'
    || ' + (select count(*) from auth.users where id <> $1)') into v_n using v_dueno;
  if v_n <> 0 or not exists (select 1 from auth.users where id = v_dueno) then
    raise exception 'Las cuentas no quedaron solo con la del dueño: no se borra nada.';
  end if;

  perform public.log_audit('database.full_wipe', 'database', null,
    jsonb_build_object(
      'decision', 'Vaciado total pedido por el dueño el 27-oct-2026',
      'tablas_vaciadas', (select count(*) from pg_temp.vaciado_tablas() v where v.accion = 'vaciar'),
      'filas_borradas', v_filas,
      'cuentas_borradas', v_cuentas,
      'disparadores_apagados_y_encendidos', jsonb_array_length(v_apagados)));

  return jsonb_build_object(
    'ok', true,
    'tablas_vaciadas', (select count(*) from pg_temp.vaciado_tablas() v where v.accion = 'vaciar'),
    'filas_borradas', v_filas,
    'cuentas_borradas', v_cuentas,
    'disparadores', jsonb_array_length(v_apagados));
end $$;
