-- =====================================================================
-- La base: índices, rangos y permisos por omisión (frente E9 del lote 2b)
-- · pruebas como postgres (CI). Cada bloque va en una transacción que se
-- deshace.
--
-- 1) Las secuencias (D106, migración 20261030170000, docs/02): ninguna
--    secuencia de `public` le da nada a `anon`, ni la que nazca después
--    (privilegios por omisión de postgres), y `anon` no lee una.
-- 2) La lectura de `anon` (D106, F-374): ninguna tabla de `public` le da
--    SELECT sin una policy de lectura para él o para PUBLIC, ni la que nazca
--    después; las 8 que no le abrían filas le dan 42501 y la carta se sigue
--    leyendo; `authenticated` las sigue leyendo (la RLS decide qué filas).
-- 3) El rango (D105, F-359): las 78 columnas de la migración tienen su
--    CHECK `<tabla>_<columna>_range` validado; ninguna otra columna numérica
--    de `public` queda sin CHECK salvo las que D105 lista con su porqué (y
--    las identity); un valor fuera de rango no entra.
-- 4) Los índices (D105, F-358): toda clave foránea de `public` tiene un
--    índice que empieza por sus columnas, salvo `tenant_id → tenants`; una
--    clave foránea nueva sin índice hace fallar la prueba.
-- 5) El despertador de la limpieza diaria (F-367, migración
--    20261030175000, docs/02): una captura que nadie usó en 24 horas o el
--    archivo de una factura de prueba que ya no existe despiertan
--    `receipt-cleanup` aunque no haya nada más que borrar. Sin la clave del
--    despertador (como la base local del dueño), «despertar» se ve en el
--    aviso de F-336 de la tarea `receipt-cleanup-daily`; con pg_net y las
--    dos claves, en la cola de pg_net.
-- =====================================================================
\set ON_ERROR_STOP on

-- ---------------------------------------------------------------------
-- 1) Las secuencias de public: nada para anon (D106)
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_list text;
  v_def  text;
begin
  select string_agg(c.relname, ', ' order by c.relname) into v_list
    from pg_class c join pg_namespace n on n.oid = c.relnamespace
   where n.nspname = 'public' and c.relkind = 'S'
     and not exists (select 1 from pg_depend d where d.objid = c.oid and d.deptype = 'e')
     and (has_sequence_privilege('anon', c.oid, 'USAGE') or has_sequence_privilege('anon', c.oid, 'SELECT')
          or has_sequence_privilege('anon', c.oid, 'UPDATE'));
  if v_list is not null then
    raise exception 'FALLA §1a: anon tiene privilegios sobre secuencias de public: %', v_list;
  end if;
  select string_agg(a.privilege_type, ', ' order by a.privilege_type) into v_def
    from pg_default_acl d cross join lateral aclexplode(d.defaclacl) a
   where d.defaclrole = 'postgres'::regrole and d.defaclobjtype = 'S'
     and (d.defaclnamespace = 0 or d.defaclnamespace = 'public'::regnamespace)
     and a.grantee = 'anon'::regrole;
  if v_def is not null then
    raise exception 'FALLA §1b: los privilegios por omisión de postgres en public le dan % a anon en cada secuencia nueva', v_def;
  end if;
  -- Una secuencia que nace ahora (se deshace) tampoco le da nada.
  create sequence public.w5_prueba_seq;
  if has_sequence_privilege('anon', 'public.w5_prueba_seq', 'USAGE')
     or has_sequence_privilege('anon', 'public.w5_prueba_seq', 'SELECT')
     or has_sequence_privilege('anon', 'public.w5_prueba_seq', 'UPDATE') then
    raise exception 'FALLA §1c: una secuencia nueva de public le da privilegios a anon';
  end if;
  -- Conducta: anon no lee una secuencia (leer no la avanza; nextval sí lo
  -- haría y no se deshace).
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  begin
    perform last_value from public.audit_log_id_seq;
    reset role;
    raise exception 'FALLA §1d: anon leyó la secuencia audit_log_id_seq';
  exception when insufficient_privilege then
    reset role;
  end;
  perform set_config('request.jwt.claims', '', true);
  raise notice 'OK §1: ninguna secuencia de public le da nada a anon, tampoco las nuevas';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 2) anon lee solo donde una policy le abre filas (D106, F-374)
-- ---------------------------------------------------------------------
begin;
do $$
declare
  -- Las ocho que no le abrían filas el 3-nov (ninguna policy para anon ni
  -- PUBLIC): las lee el panel con sesión.
  c_closed constant text[] := array['expenses', 'inventory_items', 'order_events', 'order_items', 'profiles',
                                    'purchases', 'receipt_cleanup_queue', 'recipes'];
  v_list text;
  v_def  text;
  v_t    text;
  v_n    bigint;
begin
  select string_agg(c.relname, ', ' order by c.relname) into v_list
    from pg_class c join pg_namespace n on n.oid = c.relnamespace
   where n.nspname = 'public' and c.relkind in ('r', 'p', 'f')
     and not exists (select 1 from pg_depend d where d.objid = c.oid and d.deptype = 'e')
     and (has_table_privilege('anon', c.oid, 'SELECT') or has_any_column_privilege('anon', c.oid, 'SELECT'))
     and not exists (select 1 from pg_policy p
                      where p.polrelid = c.oid and p.polpermissive and p.polcmd in ('r', '*')
                        and (p.polroles = '{0}'::oid[] or 'anon'::regrole = any (p.polroles)));
  if v_list is not null then
    raise exception 'FALLA §2a: anon puede leer tablas que ninguna policy le abre: %', v_list;
  end if;
  foreach v_t in array c_closed loop
    if has_table_privilege('anon', ('public.' || v_t)::regclass, 'SELECT')
       or has_any_column_privilege('anon', ('public.' || v_t)::regclass, 'SELECT') then
      raise exception 'FALLA §2b: anon conserva SELECT en %', v_t;
    end if;
    if not has_table_privilege('authenticated', ('public.' || v_t)::regclass, 'SELECT') then
      raise exception 'FALLA §2b: authenticated perdió SELECT en % (el panel la lee con sesión)', v_t;
    end if;
  end loop;
  select string_agg(a.privilege_type, ', ' order by a.privilege_type) into v_def
    from pg_default_acl d cross join lateral aclexplode(d.defaclacl) a
   where d.defaclrole = 'postgres'::regrole and d.defaclobjtype = 'r'
     and (d.defaclnamespace = 0 or d.defaclnamespace = 'public'::regnamespace)
     and a.grantee = 'anon'::regrole and a.privilege_type = 'SELECT';
  if v_def is not null then
    raise exception 'FALLA §2c: los privilegios por omisión de postgres en public le dan SELECT a anon en cada tabla nueva';
  end if;
  -- Una tabla que nace ahora (se deshace) no le da SELECT a anon.
  create table public.w5_prueba (id int);
  if has_table_privilege('anon', 'public.w5_prueba', 'SELECT') then
    raise exception 'FALLA §2c: una tabla nueva de public le da SELECT a anon';
  end if;
  -- Conducta: la cola de comprobantes da 42501 a anon; la carta se sigue leyendo.
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  begin
    perform count(*) from public.receipt_cleanup_queue;
    reset role;
    raise exception 'FALLA §2d: anon leyó receipt_cleanup_queue (debía dar 42501)';
  exception when insufficient_privilege then
    reset role;
  end;
  set local role anon;
  begin
    select count(*) into v_n from public.menu_items;
  exception when insufficient_privilege then
    v_n := null;
  end;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  if v_n is null then
    raise exception 'FALLA §2d: anon dejó de leer la carta (menu_items)';
  end if;
  raise notice 'OK §2: anon lee solo donde una policy le abre filas (la carta); las ocho tablas le dan 42501 y authenticated las sigue leyendo';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) Toda columna numérica con rango tiene su CHECK (D105, F-359)
-- ---------------------------------------------------------------------
begin;
do $$
declare
  -- Las 78 de la migración 20261030170000 §3 (<tabla>.<columna>): cada una
  -- con su CHECK <tabla>_<columna>_range, validado.
  c_ranged constant text[] := array[
    'electronic_invoices.subtotal', 'electronic_invoices.total_discount', 'electronic_invoices.tax_total',
    'electronic_invoices.tip', 'electronic_invoices.total', 'electronic_invoices.attempts',
    'electronic_invoice_lines.line_no', 'electronic_invoice_lines.modifies_line_no',
    'electronic_invoice_lines.quantity', 'electronic_invoice_lines.unit_price', 'electronic_invoice_lines.discount',
    'electronic_invoice_lines.subtotal', 'electronic_invoice_lines.rate', 'electronic_invoice_lines.tax_base',
    'electronic_invoice_lines.tax_value',
    'payroll_slips.paid_days', 'payroll_slips.gross', 'payroll_slips.taxable', 'payroll_slips.income_tax',
    'payroll_slips.income_total', 'payroll_slips.deduction_total', 'payroll_lines.position', 'payroll_lines.quantity',
    'employee_terminations.reference_remuneration', 'employee_terminations.best_remuneration',
    'employee_terminations.income_total', 'employee_terminations.deduction_total',
    'employee_termination_lines.position', 'employee_termination_lines.base', 'employee_termination_lines.quantity',
    'profit_sharing_runs.participation_total', 'profit_sharing_runs.pool_days', 'profit_sharing_runs.pool_dependents',
    'profit_sharing_runs.total_days', 'profit_sharing_runs.total_days_dependents', 'profit_sharing_runs.dignified_wage',
    'profit_sharing_runs.dignified_cap', 'profit_sharing_runs.dignified_total',
    'profit_sharing_lines.days_worked', 'profit_sharing_lines.days_effective', 'profit_sharing_lines.dependents',
    'profit_sharing_lines.days_x_dependents', 'profit_sharing_lines.share_days', 'profit_sharing_lines.share_dependents',
    'profit_sharing_lines.share_total', 'profit_sharing_lines.sd_months', 'profit_sharing_lines.sd_target',
    'profit_sharing_lines.sd_income', 'profit_sharing_lines.sd_compensation', 'profit_sharing_lines.net_to_pay',
    'cash_alerts.amount', 'order_item_modifiers.price_delta', 'order_adjustments.service_share',
    'rate_limits.hits', 'push_subscriptions.failures', 'push_subscriptions.sent_count',
    'online_payments.reverse_attempts', 'panel_access_signals.version',
    'retention_runs.contact_days', 'retention_runs.billing_years', 'retention_runs.abandoned_cancelled',
    'retention_runs.contact_anonymized', 'retention_runs.billing_anonymized', 'retention_runs.receipts_queued',
    'retention_runs.allergen_profiles_deleted', 'data_disclosures.subjects_count', 'data_disclosures.orders_count',
    'authority_requests.last_export_found', 'authority_requests.last_export_orders',
    'compliance_kinds.sort_order', 'ledger_roles.sort_order', 'menu_categories.sort_order',
    'menu_item_components.sort_order', 'menu_items.sort_order', 'order_action_reasons.sort_order',
    'org_unit_kinds.sort_order', 'permissions.sort_order', 'journal_counters.fiscal_year'];
  -- Las numéricas que no llevan CHECK, con su porqué (D105). Las identity
  -- las genera la base y no se listan.
  c_sin_rango constant text[] := array[
    -- Negativas por diseño: el neto negativo es un estado bloqueado; las
    -- liquidaciones de los décimos son pagado menos provisionado (D68); la
    -- diferencia y el fondo de la caja, el costo de una salida, el total de
    -- un ajuste y quitar un ingrediente llevan signo.
    'payroll_slips.net', 'payroll_slips.employer_cost', 'payroll_lines.amount', 'employee_terminations.net',
    'cash_sessions.difference', 'cash_sessions.float_gap', 'inventory_movements.total_cost', 'order_events.total',
    'order_item_modifiers.quantity_delta',
    -- Un id de PayPhone: sin rango.
    'online_payments.provider_tx_id',
    -- Activos e impuesto diferido: sus funciones las cambia el lote 2a;
    -- entran en el ciclo siguiente (docs/00 B4).
    'asset_counts.found', 'asset_counts.missing',
    'asset_depreciation_lines.book_accumulated', 'asset_depreciation_lines.deductible_accumulated',
    'asset_depreciation_lines.permanent_difference', 'asset_depreciation_lines.temporary_difference',
    'asset_disposals.book_accumulated', 'asset_disposals.book_gain_loss', 'asset_disposals.book_value',
    'asset_disposals.cost', 'asset_disposals.deductible_accumulated', 'asset_disposals.fiscal_gain_loss',
    'asset_disposals.fiscal_value', 'asset_disposals.temporary_reversed',
    'asset_year_closes.assets', 'asset_year_closes.rate', 'asset_year_closes.tax_generated',
    'asset_year_closes.tax_reversed', 'asset_year_closes.temporary_generated', 'asset_year_closes.temporary_reversed',
    'deferred_tax_ledger.fiscal_year', 'deferred_tax_ledger.rate', 'deferred_tax_ledger.tax_generated',
    'deferred_tax_ledger.tax_reversed'];
  v_item text;
  v_tbl  text;
  v_col  text;
  v_expr text;
  v_type text;
  v_def  text;
  v_want text;
  v_list text;
begin
  if cardinality(c_ranged) <> 78 then
    raise exception 'FALLA §3: la lista de la prueba tiene % columnas y la migración 78', cardinality(c_ranged);
  end if;
  foreach v_item in array c_ranged loop
    v_tbl := split_part(v_item, '.', 1);
    v_col := split_part(v_item, '.', 2);
    -- El rango de cada una (D105): >= 0, salvo las posiciones y versiones
    -- (desde 1), la tarifa (hasta 100), los días pagados (hasta 31) y el
    -- ejercicio contable (2000 a 2100).
    v_expr := case
      when v_item in ('electronic_invoice_lines.line_no', 'electronic_invoice_lines.modifies_line_no',
                      'payroll_lines.position', 'employee_termination_lines.position',
                      'panel_access_signals.version') then format('%I >= 1', v_col)
      when v_item = 'electronic_invoice_lines.rate' then 'rate >= 0 and rate <= 100'
      when v_item = 'payroll_slips.paid_days' then 'paid_days >= 0 and paid_days <= 31'
      when v_item = 'journal_counters.fiscal_year' then 'fiscal_year >= 2000 and fiscal_year <= 2100'
      else format('%I >= 0', v_col) end;
    select pg_get_constraintdef(k.oid) into v_def
      from pg_constraint k
     where k.conrelid = ('public.' || v_tbl)::regclass and k.contype = 'c'
       and k.conname = v_tbl || '_' || v_col || '_range';
    if v_def is null then
      raise exception 'FALLA §3a: falta el CHECK %_%_range', v_tbl, v_col;
    end if;
    -- El mismo CHECK sobre una columna del mismo tipo en una tabla temporal:
    -- su definición debe ser idéntica (si quedó NOT VALID, no lo es).
    select format_type(a.atttypid, a.atttypmod) into v_type
      from pg_attribute a where a.attrelid = ('public.' || v_tbl)::regclass and a.attname = v_col;
    execute format('create temp table w5_chk (%I %s, constraint w5_chk_c check (%s))', v_col, v_type, v_expr);
    select pg_get_constraintdef(k.oid) into v_want
      from pg_constraint k where k.conrelid = 'pg_temp.w5_chk'::regclass and k.conname = 'w5_chk_c';
    drop table pg_temp.w5_chk;
    if v_def <> v_want then
      raise exception 'FALLA §3a: %_%_range es «%» y D105 pide «%» (validado)', v_tbl, v_col, v_def, v_want;
    end if;
    v_def := null;
  end loop;
  -- Una columna numérica nueva sin CHECK (y sin su porqué en D105) hace
  -- fallar la prueba: B4 sigue diciendo la verdad.
  select string_agg(c.relname || '.' || a.attname, ', ' order by c.relname, a.attname) into v_list
    from pg_attribute a
    join pg_class c on c.oid = a.attrelid
    join pg_namespace n on n.oid = c.relnamespace
   where n.nspname = 'public' and c.relkind in ('r', 'p') and a.attnum > 0 and not a.attisdropped
     and a.attgenerated = '' and a.attidentity = ''
     and a.atttypid in ('numeric'::regtype, 'int2'::regtype, 'int4'::regtype, 'int8'::regtype,
                        'float4'::regtype, 'float8'::regtype)
     and not exists (select 1 from pg_constraint k
                      where k.conrelid = c.oid and k.contype = 'c' and a.attnum = any (k.conkey))
     and not exists (select 1 from pg_depend d where d.objid = c.oid and d.deptype = 'e')
     and not (c.relname || '.' || a.attname = any (c_sin_rango));
  if v_list is not null then
    raise exception 'FALLA §3b: columnas numéricas sin CHECK de rango: % (agrega su CHECK <tabla>_<columna>_range o anótala en D105 con su porqué)',
      v_list;
  end if;
  raise notice 'OK §3a-b: las 78 columnas con rango tienen su CHECK validado y ninguna otra numérica quedó sin él ni sin su porqué';
end $$;
rollback;

-- Conducta: un valor fuera de rango no entra, ni como postgres ni sin
-- disparadores (un CHECK no se apaga con session_replication_role). Se prueba
-- en las tablas que tienen filas en esta base (la carta, siempre).
create or replace function pg_temp.w5_tiene_filas(p_table text) returns boolean
language plpgsql as $$
declare v_any boolean;
begin
  execute format('select exists (select 1 from public.%I)', p_table) into v_any;
  return v_any;
end $$;

begin;
do $$
declare
  v_case  record;
  v_rows  int := 0;
begin
  set local session_replication_role = replica;
  for v_case in
    select * from (values
      ('menu_categories', 'sort_order', '-1'),
      ('menu_items', 'sort_order', '-1'),
      ('electronic_invoices', 'total', '-0.01'),
      ('electronic_invoice_lines', 'subtotal', '-1'),
      ('electronic_invoice_lines', 'rate', '101'),
      ('payroll_slips', 'paid_days', '32'),
      ('profit_sharing_lines', 'net_to_pay', '-0.01'),
      ('cash_alerts', 'amount', '-1'),
      ('journal_counters', 'fiscal_year', '1999')
    ) as t(tbl, col, bad)
  loop
    continue when not pg_temp.w5_tiene_filas(v_case.tbl);
    v_rows := v_rows + 1;
    begin
      execute format('update public.%I set %I = %s where ctid = (select ctid from public.%I limit 1)',
                     v_case.tbl, v_case.col, v_case.bad, v_case.tbl);
      raise exception 'FALLA §3c: %.% aceptó %', v_case.tbl, v_case.col, v_case.bad;
    exception when check_violation then
      null;
    end;
  end loop;
  set local session_replication_role = origin;
  if v_rows = 0 then
    raise exception 'FALLA §3c: ninguna tabla de la prueba tiene filas (la carta de la semilla debía estar)';
  end if;
  raise notice 'OK §3c: % columnas probadas con un valor fuera de rango; ninguno entró', v_rows;
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 4) Toda clave foránea tiene un índice que empieza por sus columnas,
--    salvo tenant_id → tenants (D105, F-358)
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_list  text;
  v_named int;
begin
  with fk as (
    select c.conrelid, c.confrelid, c.conkey,
           (select string_agg(a.attname, ', ' order by k.ord)
              from unnest(c.conkey) with ordinality k(attnum, ord)
              join pg_attribute a on a.attrelid = c.conrelid and a.attnum = k.attnum) as cols
      from pg_constraint c
      join pg_namespace n on n.oid = c.connamespace
     where c.contype = 'f' and n.nspname = 'public')
  select string_agg(fk.conrelid::regclass::text || '(' || fk.cols || ')', ', '
                    order by fk.conrelid::regclass::text, fk.cols)
    into v_list
    from fk
   where not exists (select 1 from pg_index i
                      where i.indrelid = fk.conrelid
                        and (i.indkey::int2[])[0:cardinality(fk.conkey) - 1] @> fk.conkey
                        and fk.conkey @> (i.indkey::int2[])[0:cardinality(fk.conkey) - 1])
     and not (fk.cols = 'tenant_id' and fk.confrelid = 'public.tenants'::regclass);
  if v_list is not null then
    raise exception 'FALLA §4a: claves foráneas sin un índice que empiece por sus columnas: % (créale su índice <tabla>_<columnas>_idx; D105)',
      v_list;
  end if;
  -- Los de F-358 que se nombran (las tablas que crecen), con la regla del nombre.
  select count(*) into v_named
    from pg_index i
    join pg_class x on x.oid = i.indexrelid
   where x.relnamespace = 'public'::regnamespace
     and x.relname in ('electronic_invoice_attempts_invoice_id_idx', 'electronic_invoices_legal_entity_id_idx',
                       'electronic_invoices_modifies_invoice_id_idx', 'inventory_movements_inventory_item_id_idx',
                       'journal_lines_cash_register_id_idx', 'journal_lines_role_idx', 'orders_created_by_idx',
                       'staff_roles_role_id_idx', 'staff_roles_branch_id_idx', 'staff_roles_org_unit_id_idx');
  if v_named <> 10 then
    raise exception 'FALLA §4b: faltan índices de F-358 con su nombre (% de 10)', v_named;
  end if;
  raise notice 'OK §4: toda clave foránea de public tiene su índice (salvo tenant_id → tenants), también las que nombra F-358';
end $$;
rollback;

-- La premisa de §5: nada más por borrar y sin la clave del despertador.
-- Devuelve false si aun así quedan facturas vencidas (el bloque se omite).
create or replace function pg_temp.w5_nada_por_borrar() returns boolean
language plpgsql as $$
begin
  -- Sin la clave, jobs_post devuelve false y, si había trabajo, jobs_dispatch
  -- deja el aviso de F-336; sin avisos de antes, la cuenta empieza en cero.
  delete from vault.secrets where name = 'jobs_dispatch_token';
  delete from public.automation_notices where message like '%al despertador le falta%';
  -- Las capturas sin usar que ya hubiera, a la cola (y abajo, como borradas).
  loop
    exit when public.receipts_enqueue_orphans() = 0;
  end loop;
  -- Lo demás por borrar, como ya borrado (sin disparadores; se deshace).
  set local session_replication_role = replica;
  update public.receipt_cleanup_queue set processed_at = now() where processed_at is null;
  update public.employee_documents set file_removed_at = now() where file_removed_at is null;
  update public.compliance_receipts set file_removed_at = now() where file_removed_at is null;
  update public.asset_documents set file_removed_at = now() where file_removed_at is null;
  update public.authority_requests set file_removed_at = now() where file_removed_at is null;
  update public.proposal_media set file_removed_at = now() where file_removed_at is null;
  -- D101 (F-372): desde 20261030155000 las facturas de pruebas caducan a su
  -- plazo, así que una base que dura (la del dueño) tiene vencidas y el
  -- bloque se omitía. Dentro de esta transacción pasan a mañana, como en
  -- verificar-sri.sql §4, para que §5 mida solo lo suyo.
  update public.electronic_invoices set keep_until = (now() at time zone 'America/Guayaquil')::date + 1
   where keep_until <= (now() at time zone 'America/Guayaquil')::date;
  -- Los archivos de facturas de prueba sin factura que ya hubiera, como
  -- recién subidos (invoice_orphan_files mira solo los de más de un día).
  loop
    exit when jsonb_array_length(public.invoice_orphan_files(1)) = 0;
    update storage.objects set created_at = now()
     where bucket_id = 'invoices'
       and name in (select jsonb_array_elements_text(public.invoice_orphan_files(200)));
  end loop;
  set local session_replication_role = origin;
  return jsonb_array_length(public.invoices_expired(1)) = 0;
end $$;

-- Los avisos de F-336 de la limpieza diaria.
create or replace function pg_temp.w5_avisos() returns int language sql as $$
  select count(*)::int from public.automation_notices
   where jobname = 'receipt-cleanup-daily' and message like '%al despertador le falta%';
$$;

-- ---------------------------------------------------------------------
-- 5a) jobs_dispatch encola las capturas sin usar y mira los archivos de
--     facturas de prueba (F-367)
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_def text := pg_get_functiondef('public.jobs_dispatch(text)'::regprocedure);
begin
  if position('receipts_enqueue_orphans()' in v_def) = 0
     or position('invoice_orphan_files(1)' in v_def) = 0 then
    raise exception 'FALLA §5a: jobs_dispatch no encola las capturas sin usar ni mira los archivos de facturas de prueba (F-367)';
  end if;
  raise notice 'OK §5a: jobs_dispatch encola las capturas sin usar y mira los archivos de facturas de prueba';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 5b) Una captura que nadie usó en 24 horas despierta la limpieza diaria
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_path   text := '2026-10-20/' || replace(gen_random_uuid()::text, '-', '') || '.png';
  v_n      int;
  v_reason text;
begin
  if not pg_temp.w5_nada_por_borrar() then
    raise notice 'OMITIDO §5b: hay facturas vencidas por borrar en esta base';
    return;
  end if;
  -- Control: sin nada por borrar, la tarea no avisa (la premisa quedó fija).
  perform public.jobs_dispatch('receipt-cleanup');
  if pg_temp.w5_avisos() <> 0 then
    raise exception 'FALLA §5b: sin nada por borrar, la limpieza diaria avisó (%)', pg_temp.w5_avisos();
  end if;
  insert into storage.objects (bucket_id, name, created_at)
  values ('payment-receipts', v_path, now() - interval '2 days');
  perform public.jobs_dispatch('receipt-cleanup');
  v_n := pg_temp.w5_avisos();
  select reason into v_reason from public.receipt_cleanup_queue where path = v_path and processed_at is null;
  if v_n <> 1 or v_reason is distinct from 'sin_usar' then
    raise exception 'FALLA §5b: una captura sin usar de hace 2 días no despertó la limpieza (avisos: %, en la cola: %)',
      v_n, coalesce(v_reason, 'no');
  end if;
  raise notice 'OK §5b: la captura sin usar entra a la cola (sin_usar) y la limpieza diaria tiene trabajo';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 5c) El archivo de una factura de prueba que ya no existe también
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_name text := '1/' || lpad((floor(random() * 1e15))::bigint::text, 49, '9') || '.xml';
begin
  if not pg_temp.w5_nada_por_borrar() then
    raise notice 'OMITIDO §5c: hay facturas vencidas por borrar en esta base';
    return;
  end if;
  perform public.jobs_dispatch('receipt-cleanup');
  if pg_temp.w5_avisos() <> 0 then
    raise exception 'FALLA §5c: sin nada por borrar, la limpieza diaria avisó (%)', pg_temp.w5_avisos();
  end if;
  if exists (select 1 from public.electronic_invoices
              where environment = 1 and access_key = substring(v_name from '^1/([0-9]{49})')) then
    raise exception 'FALLA §5c: la clave de prueba coincide con una factura (repite la suite)';
  end if;
  insert into storage.objects (bucket_id, name, created_at)
  values ('invoices', v_name, now() - interval '2 days');
  perform public.jobs_dispatch('receipt-cleanup');
  if pg_temp.w5_avisos() <> 1 then
    raise exception 'FALLA §5c: el archivo de una factura de prueba borrada no despertó la limpieza (avisos: %)',
      pg_temp.w5_avisos();
  end if;
  raise notice 'OK §5c: el archivo de una factura de prueba sin factura despierta la limpieza diaria';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 5d) Con pg_net y las dos claves, la captura despierta de verdad a
--     receipt-cleanup y no queda aviso
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_path   text := '2026-10-20/' || replace(gen_random_uuid()::text, '-', '') || '.png';
  v_before bigint;
begin
  if to_regclass('net.http_request_queue') is null then
    raise notice 'OMITIDO §5d: sin pg_net en esta base';
    return;
  end if;
  if not pg_temp.w5_nada_por_borrar() then
    raise notice 'OMITIDO §5d: hay facturas vencidas por borrar en esta base';
    return;
  end if;
  if not exists (select 1 from vault.secrets where name = 'jobs_base_url') then
    perform vault.create_secret('http://kong:8000/functions/v1', 'jobs_base_url');
  end if;
  perform vault.create_secret('token-de-prueba-f367', 'jobs_dispatch_token');
  select count(*) into v_before from net.http_request_queue;
  perform public.jobs_dispatch('receipt-cleanup');
  if (select count(*) from net.http_request_queue) <> v_before then
    raise exception 'FALLA §5d: sin nada por borrar, la limpieza diaria se despertó';
  end if;
  insert into storage.objects (bucket_id, name, created_at)
  values ('payment-receipts', v_path, now() - interval '2 days');
  perform public.jobs_dispatch('receipt-cleanup');
  if (select count(*) from net.http_request_queue) <> v_before + 1
     or (select url from net.http_request_queue order by id desc limit 1) not like '%/receipt-cleanup'
     or pg_temp.w5_avisos() <> 0 then
    raise exception 'FALLA §5d: con las claves, la captura sin usar debía despertar a receipt-cleanup sin avisar';
  end if;
  raise notice 'OK §5d: con pg_net y las claves, la captura sin usar despierta a receipt-cleanup';
end $$;
rollback;
