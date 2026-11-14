-- =====================================================================
-- La base: `anon` sin privilegios por omisión (D106; F-374 y las
-- secuencias que D55 dejó para E9), los CHECK de rango de B4 y los índices
-- de las claves foráneas de B5 (D105; F-359 y F-358); 3-nov.
--
-- Cada sección es independiente e idempotente: §1 y §2 (D106) aquí abajo,
-- §3 (los CHECK) y §4 (los índices) con su propia cabecera más adelante.
--
-- §1 y §2 · `anon` no recibe nada por omisión (D106).
-- - Las secuencias: los privilegios por omisión de `postgres` en `public`
--   le dan `anon=rwU` a cada secuencia nueva, y las 11 de la base del dueño
--   lo tienen (asset_events_id_seq, audit_log_id_seq,
--   automation_notices_id_seq, customer_consents_id_seq, deleted_rows_id_seq,
--   inventory_movements_id_seq, journal_entries_seq_seq,
--   order_events_id_seq, order_item_modifiers_id_seq,
--   receipt_cleanup_queue_id_seq, retention_runs_id_seq): con ellos `anon`
--   puede avanzar o fijar la secuencia (`nextval`, `setval`) desde cualquier
--   SQL que corra con su rol; PostgREST no expone las secuencias, así que es
--   defensa en profundidad, como D55 con la escritura. Las 11 son de columnas
--   `identity always`, y una columna identity no exige privilegio sobre su
--   secuencia al rol que inserta (sonda con rollback del 3-nov: `anon`
--   insertó dos filas en una tabla identity sin ningún privilegio sobre su
--   secuencia); además `anon` no inserta en ninguna tabla desde D55
--   (20261029170000). No las usa.
-- - La lectura: `anon` tenía SELECT de tabla en 14 tablas; en 6 una policy
--   le abre filas (la carta: `menu_items`, `menu_categories`,
--   `menu_item_allergens`, `menu_item_components`, `menu_item_models` y
--   `component_allergens`) y en las otras 8 ninguna policy incluye a `anon`
--   ni a PUBLIC, así que la RLS le daba cero filas y el privilegio era letra
--   muerta (`expenses`, `inventory_items`, `order_events`, `order_items`,
--   `profiles`, `purchases`, `receipt_cleanup_queue`, `recipes`). Nada las
--   lee con la clave pública: el panel y la cuenta del cliente las leen con
--   sesión, la carta pública no las incluye y el tiempo real escucha otras
--   tablas (`orders`, `panel_access_signals`); las 20 funciones que ejecuta
--   `anon` son SECURITY DEFINER salvo `is_translations`, que no lee tablas;
--   ninguna policy de `storage.objects` para `anon` las mira.
--
-- Qué cambia:
-- §1) Ninguna secuencia de `public` le da nada a `anon` (ni a PUBLIC), y los
--     privilegios por omisión de postgres en `public` ya no se lo dan a las
--     secuencias nuevas. `authenticated` y `service_role` no cambian.
-- §2) `anon` pierde SELECT (de la tabla y de cada columna) en toda tabla de
--     `public` donde ninguna policy permisiva de lectura (SELECT o ALL) lo
--     incluye a él o a PUBLIC: en la base del dueño, justo las 8 de arriba.
--     Las 6 de la carta lo conservan. Los privilegios por omisión de postgres
--     en `public` ya no le dan SELECT a las tablas nuevas: una tabla que lea
--     la web nace con su policy para `anon` y `grant select … to anon`
--     (docs/00 S12, supabase/README.md).
-- `scripts/verificar-privilegios.mjs` vigila las dos cosas desde aquí.
--
-- Idempotente (revocar dos veces no cambia nada) y no destructiva: no cambia
-- datos. Se revierte, en una migración nueva, con `grant usage, select,
-- update on all sequences in schema public to anon`, `grant select on` las
-- 8 tablas `to anon` y los dos `alter default privileges for role postgres
-- in schema public grant … to anon`.
-- =====================================================================

-- §1) Las secuencias de public: nada para anon (D106).
do $$
declare
  v_seq record;
begin
  for v_seq in
    select c.oid::regclass as rel
      from pg_class c
      join pg_namespace n on n.oid = c.relnamespace
     where n.nspname = 'public'
       and c.relkind = 'S'
       and not exists (select 1 from pg_depend d
                        where d.objid = c.oid and d.deptype = 'e')
  loop
    execute format('revoke all on sequence %s from public, anon', v_seq.rel);
  end loop;
end $$;

alter default privileges for role postgres in schema public
  revoke all on sequences from anon;

-- §2) anon sin SELECT donde ninguna policy le abre filas (D106, F-374).
do $$
declare
  v_rel record;
begin
  for v_rel in
    select c.oid::regclass as rel
      from pg_class c
      join pg_namespace n on n.oid = c.relnamespace
     where n.nspname = 'public'
       and c.relkind in ('r', 'p', 'f')
       and not exists (select 1 from pg_depend d
                        where d.objid = c.oid and d.deptype = 'e')
       and (has_table_privilege('anon', c.oid, 'SELECT')
            or has_any_column_privilege('anon', c.oid, 'SELECT'))
       and not exists (select 1 from pg_policy p
                        where p.polrelid = c.oid
                          and p.polpermissive
                          and p.polcmd in ('r', '*')
                          and (p.polroles = '{0}'::oid[] or 'anon'::regrole = any (p.polroles)))
  loop
    -- Revocar el privilegio de tabla quita también el de cada columna.
    execute format('revoke select on table %s from public, anon', v_rel.rel);
    raise notice 'D106: anon ya no lee %', v_rel.rel;
  end loop;
end $$;

alter default privileges for role postgres in schema public
  revoke select on tables from anon;

-- =====================================================================
-- §3 · CHECK de rango (D105; F-359).
--
-- B4 de docs/00 pide CHECK de rango en toda columna numérica; el 29-oct,
-- 123 de las 295 columnas numéricas no generadas de `public` no lo tenían.
-- Aquí entran las 78 que tienen un rango y cuyo código lo cumple, leído
-- función por función (sql:vigente, 3-nov):
-- - la factura y la nota de crédito y sus líneas: `prepare_invoice`
--   (20261027450000:1809) suma las líneas de `order_tax_lines`
--   (20261016120000:100), que parten de `order_items` (subtotal, precio y
--   cantidad con CHECK) y de tarifas de 0 a 100 (`tax_rate_periods`); la
--   propina es el servicio del pedido (CHECK >= 0); `issue_credit_note`
--   (20261027430000:18) acredita cantidades > 0 de líneas ya emitidas;
-- - la nómina (`payroll_calculate_slip` v2, 20261029270000:60): los días
--   pagados son `greatest(0, least(días, pagados))` y los días del mes
--   comercial no pasan de 30 (`payroll_day_units`); lo ganado, lo que grava,
--   la retención (`greatest(0, …)`), los ingresos y los descuentos son
--   sumas de importes >= 0; la posición y la cantidad de cada línea;
-- - las liquidaciones (`termination_compute`, 20261027610000:466, y
--   `termination_calculate`): las remuneraciones salen de un rol, de la ficha
--   (sueldo > 0) o de una corrección a mano > 0; base, cantidad y posición
--   de cada línea; los totales son sumas de líneas con `amount >= 0`;
-- - las utilidades (`profit_sharing_compute`, 20261029255000:120): días y
--   cargas con `greatest(0, …)`, repartos de una base >= 0, la compensación
--   del salario digno con `greatest(0, …)`; sin utilidad, todo en 0;
-- - la caja (`cash_alert_check`): sumas de anulaciones en efectivo o de
--   faltantes con signo cambiado; los contadores (intentos, envíos, fallas,
--   versiones, corridas de la conservación, entregas a autoridades); el
--   orden de las listas (`sort_order`); el ejercicio de la numeración
--   contable (entre 2000 y 2100, como `asset_counts` y
--   `asset_year_closes`); lo que suma un extra a un plato
--   (`order_item_modifiers.price_delta`: el precio del extra o 0, en
--   `create_order`) y el servicio de un plato devuelto
--   (`order_adjustments.service_share`: `order_service_share` o
--   `greatest(…, 0)` en `order_remove_item`).
-- Quedan fuera, con su porqué (D105): las que admiten negativo por diseño
-- (`payroll_slips.net`, el neto negativo es un estado bloqueado;
-- `payroll_slips.employer_cost` y `payroll_lines.amount`, por las
-- liquidaciones de los décimos, pagado menos provisionado, D68;
-- `employee_terminations.net`; `cash_sessions.difference` y `float_gap`;
-- `inventory_movements.total_cost`; `order_events.total`, los ajustes;
-- `order_item_modifiers.quantity_delta`, quitar un ingrediente), las 11
-- columnas identity, `online_payments.provider_tx_id` (un id de PayPhone,
-- sin rango) y las 24 de activos e impuesto diferido (`asset_*`,
-- `asset_counts`, `deferred_tax_ledger`), cuyas funciones cambia el lote 2a:
-- ciclo siguiente.
--
-- Cada CHECK se llama `<tabla>_<columna>_range`, entra NOT VALID (protege
-- desde ya lo nuevo) y se valida con protección: si una base trae filas
-- fuera de rango (en la del dueño no hay: los mínimos y máximos de cada una
-- se miraron el 3-nov), la restricción queda NOT VALID y la migración avisa
-- con un WARNING en vez de cortar la cadena. Idempotente: no agrega dos
-- veces, y validar una restricción ya validada no hace nada. Se revierte con
-- `alter table … drop constraint if exists <nombre>` en una migración nueva;
-- no cambia datos.
-- =====================================================================
do $$
declare
  v_c    record;
  v_name text;
begin
  for v_c in
    select * from (values
      -- La factura y la nota de crédito.
      ('electronic_invoices', 'subtotal', 'subtotal >= 0'),
      ('electronic_invoices', 'total_discount', 'total_discount >= 0'),
      ('electronic_invoices', 'tax_total', 'tax_total >= 0'),
      ('electronic_invoices', 'tip', 'tip >= 0'),
      ('electronic_invoices', 'total', 'total >= 0'),
      ('electronic_invoices', 'attempts', 'attempts >= 0'),
      ('electronic_invoice_lines', 'line_no', 'line_no >= 1'),
      ('electronic_invoice_lines', 'modifies_line_no', 'modifies_line_no >= 1'),
      ('electronic_invoice_lines', 'quantity', 'quantity >= 0'),
      ('electronic_invoice_lines', 'unit_price', 'unit_price >= 0'),
      ('electronic_invoice_lines', 'discount', 'discount >= 0'),
      ('electronic_invoice_lines', 'subtotal', 'subtotal >= 0'),
      ('electronic_invoice_lines', 'rate', 'rate >= 0 and rate <= 100'),
      ('electronic_invoice_lines', 'tax_base', 'tax_base >= 0'),
      ('electronic_invoice_lines', 'tax_value', 'tax_value >= 0'),
      -- La nómina.
      ('payroll_slips', 'paid_days', 'paid_days >= 0 and paid_days <= 31'),
      ('payroll_slips', 'gross', 'gross >= 0'),
      ('payroll_slips', 'taxable', 'taxable >= 0'),
      ('payroll_slips', 'income_tax', 'income_tax >= 0'),
      ('payroll_slips', 'income_total', 'income_total >= 0'),
      ('payroll_slips', 'deduction_total', 'deduction_total >= 0'),
      ('payroll_lines', 'position', 'position >= 1'),
      ('payroll_lines', 'quantity', 'quantity >= 0'),
      -- Las liquidaciones.
      ('employee_terminations', 'reference_remuneration', 'reference_remuneration >= 0'),
      ('employee_terminations', 'best_remuneration', 'best_remuneration >= 0'),
      ('employee_terminations', 'income_total', 'income_total >= 0'),
      ('employee_terminations', 'deduction_total', 'deduction_total >= 0'),
      ('employee_termination_lines', 'position', 'position >= 1'),
      ('employee_termination_lines', 'base', 'base >= 0'),
      ('employee_termination_lines', 'quantity', 'quantity >= 0'),
      -- Las utilidades y el salario digno.
      ('profit_sharing_runs', 'participation_total', 'participation_total >= 0'),
      ('profit_sharing_runs', 'pool_days', 'pool_days >= 0'),
      ('profit_sharing_runs', 'pool_dependents', 'pool_dependents >= 0'),
      ('profit_sharing_runs', 'total_days', 'total_days >= 0'),
      ('profit_sharing_runs', 'total_days_dependents', 'total_days_dependents >= 0'),
      ('profit_sharing_runs', 'dignified_wage', 'dignified_wage >= 0'),
      ('profit_sharing_runs', 'dignified_cap', 'dignified_cap >= 0'),
      ('profit_sharing_runs', 'dignified_total', 'dignified_total >= 0'),
      ('profit_sharing_lines', 'days_worked', 'days_worked >= 0'),
      ('profit_sharing_lines', 'days_effective', 'days_effective >= 0'),
      ('profit_sharing_lines', 'dependents', 'dependents >= 0'),
      ('profit_sharing_lines', 'days_x_dependents', 'days_x_dependents >= 0'),
      ('profit_sharing_lines', 'share_days', 'share_days >= 0'),
      ('profit_sharing_lines', 'share_dependents', 'share_dependents >= 0'),
      ('profit_sharing_lines', 'share_total', 'share_total >= 0'),
      ('profit_sharing_lines', 'sd_months', 'sd_months >= 0'),
      ('profit_sharing_lines', 'sd_target', 'sd_target >= 0'),
      ('profit_sharing_lines', 'sd_income', 'sd_income >= 0'),
      ('profit_sharing_lines', 'sd_compensation', 'sd_compensation >= 0'),
      ('profit_sharing_lines', 'net_to_pay', 'net_to_pay >= 0'),
      -- La caja y los pedidos.
      ('cash_alerts', 'amount', 'amount >= 0'),
      ('order_item_modifiers', 'price_delta', 'price_delta >= 0'),
      ('order_adjustments', 'service_share', 'service_share >= 0'),
      -- Contadores.
      ('rate_limits', 'hits', 'hits >= 0'),
      ('push_subscriptions', 'failures', 'failures >= 0'),
      ('push_subscriptions', 'sent_count', 'sent_count >= 0'),
      ('online_payments', 'reverse_attempts', 'reverse_attempts >= 0'),
      ('panel_access_signals', 'version', 'version >= 1'),
      ('retention_runs', 'contact_days', 'contact_days >= 0'),
      ('retention_runs', 'billing_years', 'billing_years >= 0'),
      ('retention_runs', 'abandoned_cancelled', 'abandoned_cancelled >= 0'),
      ('retention_runs', 'contact_anonymized', 'contact_anonymized >= 0'),
      ('retention_runs', 'billing_anonymized', 'billing_anonymized >= 0'),
      ('retention_runs', 'receipts_queued', 'receipts_queued >= 0'),
      ('retention_runs', 'allergen_profiles_deleted', 'allergen_profiles_deleted >= 0'),
      ('data_disclosures', 'subjects_count', 'subjects_count >= 0'),
      ('data_disclosures', 'orders_count', 'orders_count >= 0'),
      ('authority_requests', 'last_export_found', 'last_export_found >= 0'),
      ('authority_requests', 'last_export_orders', 'last_export_orders >= 0'),
      -- El orden de las listas.
      ('compliance_kinds', 'sort_order', 'sort_order >= 0'),
      ('ledger_roles', 'sort_order', 'sort_order >= 0'),
      ('menu_categories', 'sort_order', 'sort_order >= 0'),
      ('menu_item_components', 'sort_order', 'sort_order >= 0'),
      ('menu_items', 'sort_order', 'sort_order >= 0'),
      ('order_action_reasons', 'sort_order', 'sort_order >= 0'),
      ('org_unit_kinds', 'sort_order', 'sort_order >= 0'),
      ('permissions', 'sort_order', 'sort_order >= 0'),
      -- El ejercicio de la numeración contable.
      ('journal_counters', 'fiscal_year', 'fiscal_year >= 2000 and fiscal_year <= 2100')
    ) as t(tbl, col, expr)
  loop
    v_name := v_c.tbl || '_' || v_c.col || '_range';
    if not exists (select 1 from pg_constraint k
                    where k.conrelid = ('public.' || v_c.tbl)::regclass and k.conname = v_name) then
      execute format('alter table public.%I add constraint %I check (%s) not valid', v_c.tbl, v_name, v_c.expr);
    end if;
    begin
      execute format('alter table public.%I validate constraint %I', v_c.tbl, v_name);
    exception when check_violation then
      raise warning 'D105: la restricción % no se pudo validar: hay filas fuera de rango. Queda NOT VALID (protege lo nuevo); revisa esas filas y valídala (docs/00 B4).', v_name;
    end;
  end loop;
end $$;

-- =====================================================================
-- §4 · Índices de las claves foráneas (D105; F-358).
--
-- B5 de docs/00 pide un índice por clave foránea; el 3-nov, 158 de las 334
-- claves foráneas de `public` no tenían un índice que empezara por sus
-- columnas (ninguna es de varias columnas). Sin él, borrar o cambiar la
-- fila madre (un usuario de Auth que se retira, una factura, un turno de
-- caja, un rol del personal) recorre entera la tabla hija para revisar la
-- clave, y una búsqueda por esa columna también.
--
-- Qué cambia: cada clave foránea de `public` sin un índice que empiece por
-- sus columnas recibe `create index if not exists <tabla>_<columnas>_idx`,
-- salvo las `tenant_id → tenants`: hay un solo negocio por base y nadie lo
-- borra ni le cambia el id, así que ese índice no filtra nada y costaría en
-- cada escritura (las 56 de hoy; donde una consulta lo necesita, los
-- índices compuestos ya empiezan por `tenant_id`). La regla se aplica sobre
-- el catálogo, no sobre una lista: así también alcanza las claves que trae
-- el lote 2a (aplicado antes) y no se rompe la cadena si una columna cambió.
-- En la base del dueño del 3-nov crea justo estos 102:
--   asset_count_items (asset_id); asset_counts (branch_id);
--   asset_depreciation_lines (branch_id);
--   asset_disposals (branch_id, counterpart_account_id, legal_entity_id);
--   branch_assignment_changes (legal_entity_id);
--   branch_permits (branch_id); branches (legal_entity_id, org_unit_id);
--   competitor_posts (created_by);
--   compliance_filings (kind, legal_entity_id, obligation_id, receipt_id, supersedes_id);
--   compliance_obligations (kind, legal_entity_id, receipt_id);
--   compliance_templates (kind); confidentiality_agreements (user_id);
--   credit_note_requests (credit_note_id, order_id, refund_request_id);
--   customer_consents (recorded_by); deferred_tax_ledger (legal_entity_id);
--   delivery_drivers (created_by);
--   electronic_invoice_attempts (invoice_id);
--   electronic_invoices (legal_entity_id, modifies_invoice_id);
--   employee_branch_history (branch_id, legal_entity_id);
--   employee_documents (type_id); employee_leaves (document_id);
--   employee_requests (employee_id); employees (position_id);
--   fixed_assets (parent_asset_id, responsible_employee_id);
--   inventory_movements (inventory_item_id); journal_entries (branch_id);
--   journal_lines (cash_register_id, role); ledger_role_accounts (role);
--   legal_change_detections (snapshot_id, source_id, version_id);
--   legal_expected_events (source_id); legal_param_notices (version_id);
--   legal_parameter_versions (detection_id); loyalty_members (recorded_by);
--   marketing_profile (updated_by);
--   marketing_proposals (chosen_by, decided_by, edited_by, menu_item_id, run_id, variant_of);
--   menu_item_components (inventory_item_id);
--   mkt_saved_queries (created_by); module_switches (updated_by);
--   order_adjustments (order_item_id, refund_request_id);
--   order_item_modifiers (component_id);
--   order_refunds (cash_movement_id, cash_session_id); orders (created_by);
--   org_units (kind_id); payroll_adjustments (employee_id);
--   payroll_slips (branch_id); profit_sharing_lines (employee_id);
--   profit_sharing_runs (legal_entity_id);
--   proposal_media (discarded_by, looks_real_by, requested_by, run_id);
--   proposal_scripts (edited_by); proposal_versions (created_by);
--   purchase_recommendations (inventory_item_id);
--   refund_requests (branch_id, cash_session_id, order_item_id, refund_id);
--   reservation_payments (cash_session_id, created_by, verified_by);
--   reservation_refund_requests (branch_id, cash_movement_id, cash_session_id, decided_by, requested_by);
--   reservations (cancelled_by, created_by, customer_id, seen_by);
--   role_permissions (permission_key);
--   staff_roles (branch_id, org_unit_id, role_id);
--   temporary_grants (branch_id, permission_key); time_entries (branch_id);
--   work_shifts (branch_id).
-- Sin `concurrently`: va dentro de la transacción de la migración (tablas
-- chicas; la mayor, `inventory_movements`, con unas 7 400 filas). Un nombre
-- de más de 63 caracteres (hoy el mayor tiene 48) se acorta con un trozo de
-- su md5. Idempotente (`if not exists`) y no destructiva. Se revierte con
-- `drop index if exists <nombre>` en una migración nueva.
-- =====================================================================
do $$
declare
  -- El largo máximo de un nombre en Postgres (NAMEDATALEN - 1).
  c_max_name  constant int := 63;
  -- Lo que se deja del nombre largo antes de su md5 (8) y de «_idx».
  c_name_keep constant int := 50;
  c_hash_len  constant int := 8;
  v_fk   record;
  v_name text;
  v_n    int := 0;
begin
  for v_fk in
    with fk as (
      select c.conrelid, c.confrelid, c.conkey,
             (select string_agg(a.attname, '_' order by k.ord)
                from unnest(c.conkey) with ordinality k(attnum, ord)
                join pg_attribute a on a.attrelid = c.conrelid and a.attnum = k.attnum) as cols,
             (select string_agg(quote_ident(a.attname), ', ' order by k.ord)
                from unnest(c.conkey) with ordinality k(attnum, ord)
                join pg_attribute a on a.attrelid = c.conrelid and a.attnum = k.attnum) as collist
        from pg_constraint c
        join pg_namespace n on n.oid = c.connamespace
       where c.contype = 'f' and n.nspname = 'public')
    select fk.conrelid::regclass as rel, r.relname, fk.cols, fk.collist
      from fk
      join pg_class r on r.oid = fk.conrelid
     where not exists (select 1 from pg_index i
                        where i.indrelid = fk.conrelid
                          and (i.indkey::int2[])[0:cardinality(fk.conkey) - 1] @> fk.conkey
                          and fk.conkey @> (i.indkey::int2[])[0:cardinality(fk.conkey) - 1])
       and not (fk.cols = 'tenant_id' and fk.confrelid = 'public.tenants'::regclass)
     order by r.relname, fk.cols
  loop
    v_name := v_fk.relname || '_' || v_fk.cols || '_idx';
    if length(v_name) > c_max_name then
      v_name := left(v_fk.relname || '_' || v_fk.cols, c_name_keep) || '_' || left(md5(v_name), c_hash_len) || '_idx';
    end if;
    execute format('create index if not exists %I on %s (%s)', v_name, v_fk.rel, v_fk.collist);
    v_n := v_n + 1;
  end loop;
  raise notice 'D105: % índices nuevos de claves foráneas', v_n;
end $$;
