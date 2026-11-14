-- =====================================================================
-- Lote 4 de los arreglos, frente p3 («Finanzas, Contabilidad y Activos:
-- cifras que cuadran y estados claros»), sobre la revisión visual del
-- 3-nov-2026. Solo cambia lo que se lee: ningún asiento, ninguna línea de
-- depreciación ni ningún monto guardado.
--
-- 1) Activos → Reportes en el primer ejercicio. El sistema deprecia desde
--    asset_settings.start_period (julio de 2026 en la base del dueño): la
--    pantalla pedía doce meses cerrados para cerrar el ejercicio, pero en
--    2026 solo puede haber seis, y la base solo pide diciembre; y la columna
--    «Dep. inicial» era el saldo de apertura al primer mes del sistema
--    (incluye enero a junio de 2026), no el del 31 de diciembre.
--    a) asset_year_ready(año) (interna): diciembre del ejercicio cerrado en
--       la depreciación, con el primer mes del sistema puesto. Es la regla
--       de asset_close_year, ahora en un solo lugar.
--    b) asset_reports v2 = v1 (20261013140000:651) más:
--       - months_expected: los meses del ejercicio desde el primer mes del
--         sistema (6 si empezó en julio, 12 si empezó antes del ejercicio;
--         0 si el ejercicio es anterior o el primer mes no está puesto);
--       - first_period: el primer mes del ejercicio con depreciación del
--         sistema (null si no tiene ninguno);
--       - year_ready: asset_year_ready del ejercicio;
--       - opening_at: la fecha del saldo inicial de la depreciación, el 31
--         de diciembre anterior o, en el ejercicio en que empieza el
--         sistema, el día antes de su primer mes.
--       Y «Dep. inicial» se toma a opening_at: cuenta también el saldo de
--       apertura de los bienes que entraron entre el 1 de enero y ese día
--       (su costo ya iba en «Altas»). La v1 los dejaba fuera de las dos
--       columnas y la depreciación final de su clase no daba la acumulada
--       de asset_balances al 31 de diciembre (ni el neto, el de la base
--       municipal de la misma pantalla). Un bien dado de baja entre el 1 de
--       enero y ese día (una baja de antes de D91, que hoy asset_dispose
--       rechaza) sigue en «Dep. inicial», como en la v1: su costo va en el
--       inicio y en «Bajas», y la acumulada que congeló la baja (el saldo de
--       apertura más los meses que el sistema le llegó a cerrar, que van en
--       el cargo del año) sale en «Bajas». Sin él, la depreciación final de
--       su clase quedaba restada de más.
--    c) asset_close_year v2 = v1 (20261013140000:557) con asset_year_ready
--       y el mensaje «hasta diciembre» (la v1 decía «los doce meses»).
-- 2) Contabilidad → Plan de cuentas: acct_classification_list v3 pone
--    primero los movimientos de caja y las compras sin cuenta (la v2 los
--    dejaba al final).
--
-- Idempotente (create or replace) y no destructiva: no toca datos.
-- Reversible con las versiones anteriores citadas.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1a) ¿Se puede cerrar el ejercicio? Diciembre cerrado en la depreciación.
-- ---------------------------------------------------------------------
create or replace function public.asset_year_ready(p_year int)
returns boolean
language sql stable
set search_path = public
as $$
  -- El año se valida antes de armar la fecha (make_date no acepta cualquiera).
  select case when p_year is null or p_year not between 2000 and 2100 then false
              else exists (select 1 from public.asset_settings s
                            where s.tenant_id = public.current_tenant_id() and s.start_period is not null)
                   and exists (select 1 from public.depreciation_periods dp
                                where dp.tenant_id = public.current_tenant_id()
                                  and dp.period = make_date(p_year, 12, 1))
         end;
$$;
revoke all on function public.asset_year_ready(int) from public, anon, authenticated;
comment on function public.asset_year_ready(int) is
  'Lote 4 (p3): el ejercicio de Activos se puede cerrar cuando diciembre está cerrado en la depreciación y el primer mes del sistema está puesto. Interna: la usan asset_close_year y asset_reports.';

-- ---------------------------------------------------------------------
-- 1b) Los reportes del ejercicio.
-- ---------------------------------------------------------------------
create or replace function public.asset_reports(p jsonb)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_guard  jsonb := public.asset_guard('assets.view');
  v_t      uuid := public.current_tenant_id();
  v_year   int := coalesce(public.try_int(p->>'fiscal_year'),
                           extract(year from (now() at time zone 'America/Guayaquil'))::int);
  v_entity uuid := public.acct_entity(public.try_uuid(p->>'legal_entity_id'));
  v_from   date;
  v_to     date;
  v_prev   date;
  v_open   date;
  v_first  date;
  v_s      public.asset_settings%rowtype;
begin
  if v_guard is not null then return v_guard; end if;
  if v_year is null or v_year not between 2000 and 2100 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige el ejercicio.');
  end if;
  v_from := make_date(v_year, 1, 1);
  v_to := make_date(v_year, 12, 31);
  v_prev := v_from - 1;
  select * into v_s from public.asset_settings where tenant_id = v_t;
  -- El primer mes del ejercicio con depreciación del sistema (null: el
  -- ejercicio es anterior o el primer mes no está puesto) y la fecha del
  -- saldo inicial: en el ejercicio en que empieza el sistema, lo anterior a
  -- su primer mes es saldo de apertura (docs/37 §4).
  v_first := case when v_s.start_period is null or v_s.start_period > v_to then null
                  else greatest(v_s.start_period, v_from) end;
  v_open := case when v_s.start_period > v_from and v_s.start_period <= v_to then v_s.start_period - 1
                 else v_prev end;
  return jsonb_build_object('ok', true, 'fiscal_year', v_year, 'legal_entity_id', v_entity,
    'entities', (select coalesce(jsonb_agg(jsonb_build_object('id', le.id, 'legal_name', le.legal_name)
                   order by le.is_default desc, le.legal_name), '[]'::jsonb)
                   from public.legal_entities le where le.tenant_id = v_t),
    'months_closed', (select count(*) from public.depreciation_periods dp
                       where dp.tenant_id = v_t and dp.legal_entity_id = v_entity and dp.period between v_from and v_to),
    'months_expected', case when v_first is null then 0 else 13 - extract(month from v_first)::int end,
    'first_period', v_first,
    'year_ready', public.asset_year_ready(v_year),
    'opening_at', v_open,
    -- El movimiento del año por clase fiscal: costo al inicio del ejercicio
    -- y depreciación acumulada a opening_at, altas, bajas, el cargo del año
    -- y el cierre. «Dep. inicial» lleva los bienes disponibles hasta
    -- opening_at que no se habían dado de baja al inicio del ejercicio
    -- (v_prev): uno dado de baja antes de opening_at también sale en «Bajas».
    'movement', (select coalesce(jsonb_agg(jsonb_build_object('fiscal_class', x.fiscal_class, 'assets_open', x.n_open,
                   'cost_open', x.cost_open, 'additions', x.additions, 'disposals_cost', x.disp_cost,
                   'cost_close', x.cost_open + x.additions - x.disp_cost, 'dep_open', x.dep_open,
                   'dep_charge', x.dep_charge, 'dep_disposed', x.dep_disp,
                   'dep_close', x.dep_open + x.dep_charge - x.dep_disp,
                   'net_close', x.cost_open + x.additions - x.disp_cost - (x.dep_open + x.dep_charge - x.dep_disp),
                   'assets_close', x.n_close) order by x.fiscal_class), '[]'::jsonb)
                   from (select c.fiscal_class,
                                count(*) filter (where a.available_for_use_on <= v_prev
                                                   and (a.disposed_on is null or a.disposed_on > v_prev)) as n_open,
                                count(*) filter (where a.available_for_use_on <= v_to
                                                   and (a.disposed_on is null or a.disposed_on > v_to)) as n_close,
                                coalesce(sum(a.cost) filter (where a.available_for_use_on <= v_prev
                                                   and (a.disposed_on is null or a.disposed_on > v_prev)), 0) as cost_open,
                                coalesce(sum(a.cost) filter (where a.available_for_use_on between v_from and v_to), 0) as additions,
                                coalesce(sum(a.cost) filter (where a.disposed_on between v_from and v_to), 0) as disp_cost,
                                coalesce(sum(bp.book_accumulated) filter (where a.available_for_use_on <= v_open
                                                   and (a.disposed_on is null or a.disposed_on > v_prev)), 0) as dep_open,
                                coalesce(sum(ch.charge), 0) as dep_charge,
                                coalesce(sum(d.book_accumulated) filter (where a.disposed_on between v_from and v_to), 0) as dep_disp
                           from public.fixed_assets a
                           join public.asset_categories c on c.id = a.category_id
                           left join public.asset_balances(v_open) bp on bp.asset_id = a.id
                           left join lateral (select sum(l.book_amount) as charge from public.asset_depreciation_lines l
                                               where l.asset_id = a.id and l.schedule_period between v_from and v_to) ch on true
                           left join public.asset_disposals d on d.asset_id = a.id
                          where a.tenant_id = v_t and a.legal_entity_id = v_entity
                            and (a.available_for_use_on <= v_to)
                          group by c.fiscal_class) x),
    -- La conciliación: lo contable, lo deducible y las diferencias del año.
    'reconciliation', (select jsonb_build_object('book_depreciation', coalesce(sum(l.book_amount), 0),
                         'deductible_depreciation', coalesce(sum(l.deductible_amount), 0),
                         'permanent_difference', coalesce(sum(l.permanent_difference), 0),
                         'temporary_generated', coalesce(sum(greatest(l.temporary_difference, 0)), 0),
                         'temporary_reversed', coalesce(sum(greatest(-l.temporary_difference, 0)), 0),
                         'catch_up_lines', count(*) filter (where l.schedule_period <> dp.period))
                         from public.asset_depreciation_lines l
                         join public.depreciation_periods dp on dp.id = l.period_id
                        where l.tenant_id = v_t and dp.legal_entity_id = v_entity
                          and l.schedule_period between v_from and v_to),
    'disposals', (select coalesce(jsonb_agg(jsonb_build_object('asset_id', a.id, 'code', a.code, 'name', a.name,
                    'kind', d.kind, 'disposed_on', d.disposed_on, 'sale_price', d.sale_price, 'book_value', d.book_value,
                    'fiscal_value', d.fiscal_value, 'book_gain_loss', d.book_gain_loss,
                    'fiscal_gain_loss', d.fiscal_gain_loss, 'temporary_reversed', d.temporary_reversed)
                    order by d.disposed_on, a.number), '[]'::jsonb)
                    from public.asset_disposals d join public.fixed_assets a on a.id = d.asset_id
                   where d.tenant_id = v_t and d.legal_entity_id = v_entity and d.disposed_on between v_from and v_to),
    'year_close', (select jsonb_build_object('closed_at', y.closed_at, 'rate', y.rate, 'assets', y.assets,
                     'temporary_generated', y.temporary_generated, 'temporary_reversed', y.temporary_reversed,
                     'tax_generated', y.tax_generated, 'tax_reversed', y.tax_reversed,
                     'ledger', (select coalesce(jsonb_agg(jsonb_build_object('asset_id', a.id, 'code', a.code, 'name', a.name,
                                  'generated', dl.generated, 'reversed', dl.reversed, 'tax_generated', dl.tax_generated,
                                  'tax_reversed', dl.tax_reversed, 'source', dl.source) order by a.number), '[]'::jsonb)
                                  from public.deferred_tax_ledger dl join public.fixed_assets a on a.id = dl.asset_id
                                 where dl.year_close_id = y.id))
                     from public.asset_year_closes y
                    where y.tenant_id = v_t and y.legal_entity_id = v_entity and y.fiscal_year = v_year),
    'deferred_rate', v_s.deferred_tax_rate,
    -- El 1,5 por mil de Quito se paga sobre el activo total menos el pasivo
    -- corriente y el contingente (COOTAD art. 553): aquí van los activos
    -- fijos netos al cierre y, si hay libros aprobados, el activo total y el
    -- pasivo corriente del balance. La base la confirma el contador.
    'municipal', jsonb_build_object(
      'net_fixed_assets', (select coalesce(sum(b.net_value), 0) from public.fixed_assets a
                             join public.asset_balances(v_to) b on b.asset_id = a.id
                            where a.tenant_id = v_t and a.legal_entity_id = v_entity
                              and a.available_for_use_on <= v_to and (a.disposed_on is null or a.disposed_on > v_to)),
      'total_assets', (select coalesce(sum(l.debit - l.credit), 0) from public.journal_lines l
                         join public.journal_entries e on e.id = l.entry_id
                         join public.ledger_accounts ac on ac.id = l.account_id
                        where e.tenant_id = v_t and e.legal_entity_id = v_entity and e.status = 'posted'
                          and e.entry_date <= v_to and ac.type = 'asset'),
      'current_liabilities', (select coalesce(sum(l.credit - l.debit), 0) from public.journal_lines l
                                join public.journal_entries e on e.id = l.entry_id
                                join public.ledger_accounts ac on ac.id = l.account_id
                               where e.tenant_id = v_t and e.legal_entity_id = v_entity and e.status = 'posted'
                                 and e.entry_date <= v_to and ac.type = 'liability' and ac.section = 'current'),
      'books', exists (select 1 from public.journal_entries e
                        where e.tenant_id = v_t and e.legal_entity_id = v_entity and e.status = 'posted'
                          and e.entry_date <= v_to)));
end $$;
revoke all on function public.asset_reports(jsonb) from public, anon;
grant execute on function public.asset_reports(jsonb) to authenticated;
comment on function public.asset_reports(jsonb) is
  'G15b (docs/37 §4): los reportes del ejercicio de Activos. Lote 4 (p3): months_expected y first_period (los meses del ejercicio desde el primer mes del sistema), year_ready (asset_year_ready) y opening_at (la fecha del saldo inicial de la depreciación: en el ejercicio en que empieza el sistema, el día antes de su primer mes); «Dep. inicial» a esa fecha, con el saldo de apertura de los bienes que entraron antes en el mismo año y de los que se dieron de baja antes de esa fecha (también salen en «Bajas»). assets.view.';

-- ---------------------------------------------------------------------
-- 1c) El cierre del ejercicio: la regla de asset_year_ready y el mensaje.
-- ---------------------------------------------------------------------
create or replace function public.asset_close_year(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard  jsonb := public.asset_guard('assets.close');
  v_t      uuid := public.current_tenant_id();
  v_s      public.asset_settings%rowtype;
  v_year   int := public.try_int(p->>'fiscal_year');
  v_from   date;
  v_to     date;
  v_entity record;
  v_rows   jsonb;
  v_id     uuid;
  v_n      int := 0;
  v_gen    numeric := 0;
  v_rev    numeric := 0;
  v_tgen   numeric := 0;
  v_trev   numeric := 0;
  v_out    jsonb := '[]'::jsonb;
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_s from public.asset_settings where tenant_id = v_t;
  if v_year is null or v_year not between 2000 and 2100 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige el ejercicio.');
  end if;
  v_from := make_date(v_year, 1, 1);
  v_to := make_date(v_year, 12, 31);
  perform pg_advisory_xact_lock(hashtext('ojo.assets_close:' || v_t::text));
  if not public.asset_year_ready(v_year) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', format('Primero cierra la depreciación de %s hasta diciembre.', v_year));
  end if;
  if exists (select 1 from public.asset_year_closes where tenant_id = v_t and fiscal_year = v_year) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', format('El ejercicio %s ya está cerrado.', v_year));
  end if;
  for v_entity in
    select le.id from public.legal_entities le where le.tenant_id = v_t order by le.is_default desc, le.created_at
  loop
    -- Primero las cifras por bien; la fila del cierre nace con sus totales
    -- (después no cambia, B14).
    select coalesce(jsonb_agg(jsonb_build_object('asset_id', x.asset_id, 'generated', x.generated,
             'reversed', x.reversed, 'source', case when x.disposed and x.lines > 0 then 'both'
                                                    when x.disposed then 'disposal' else 'depreciation' end)), '[]'::jsonb),
           coalesce(sum(x.generated), 0), coalesce(sum(x.reversed), 0),
           coalesce(sum(round(x.generated * v_s.deferred_tax_rate / 100, 2)), 0),
           coalesce(sum(round(x.reversed * v_s.deferred_tax_rate / 100, 2)), 0), count(*)
      into v_rows, v_gen, v_rev, v_tgen, v_trev, v_n
      from (select a.id as asset_id,
                   coalesce(sum(greatest(l.temporary_difference, 0)), 0) as generated,
                   coalesce(sum(greatest(-l.temporary_difference, 0)), 0)
                     + coalesce((select d.temporary_reversed from public.asset_disposals d
                                  where d.asset_id = a.id and d.disposed_on between v_from and v_to), 0) as reversed,
                   exists (select 1 from public.asset_disposals d
                            where d.asset_id = a.id and d.disposed_on between v_from and v_to) as disposed,
                   count(l.id) as lines
              from public.fixed_assets a
              left join public.asset_depreciation_lines l
                on l.asset_id = a.id and l.schedule_period between v_from and v_to
             where a.tenant_id = v_t and a.legal_entity_id = v_entity.id
             group by a.id
            having coalesce(sum(greatest(l.temporary_difference, 0)), 0) > 0
                or coalesce(sum(greatest(-l.temporary_difference, 0)), 0) > 0
                or exists (select 1 from public.asset_disposals d
                            where d.asset_id = a.id and d.disposed_on between v_from and v_to
                              and d.temporary_reversed > 0)) x;
    insert into public.asset_year_closes (legal_entity_id, fiscal_year, rate, assets, temporary_generated,
      temporary_reversed, tax_generated, tax_reversed, closed_by)
    values (v_entity.id, v_year, v_s.deferred_tax_rate, v_n, v_gen, v_rev, v_tgen, v_trev, auth.uid())
    returning id into v_id;
    insert into public.deferred_tax_ledger (year_close_id, legal_entity_id, asset_id, fiscal_year, generated, reversed,
      rate, tax_generated, tax_reversed, source)
    select v_id, v_entity.id, (r->>'asset_id')::uuid, v_year, (r->>'generated')::numeric, (r->>'reversed')::numeric,
           v_s.deferred_tax_rate, round((r->>'generated')::numeric * v_s.deferred_tax_rate / 100, 2),
           round((r->>'reversed')::numeric * v_s.deferred_tax_rate / 100, 2), r->>'source'
      from jsonb_array_elements(v_rows) r;
    v_out := v_out || jsonb_build_object('legal_entity_id', v_entity.id, 'assets', v_n, 'temporary_generated', v_gen,
      'temporary_reversed', v_rev, 'tax_generated', v_tgen, 'tax_reversed', v_trev);
    perform public.log_audit('assets.year_closed', 'asset_year_close', v_id::text,
      jsonb_build_object('fiscal_year', v_year, 'legal_entity_id', v_entity.id, 'assets', v_n,
                         'tax_generated', v_tgen, 'tax_reversed', v_trev));
  end loop;
  return jsonb_build_object('ok', true, 'fiscal_year', v_year, 'entities', v_out);
end $$;
revoke all on function public.asset_close_year(jsonb) from public, anon;
grant execute on function public.asset_close_year(jsonb) to authenticated;
comment on function public.asset_close_year(jsonb) is
  'G15b (docs/37 §4): el cierre del ejercicio de Activos con el impuesto diferido por bien. Lote 4 (p3): pide asset_year_ready (diciembre cerrado en la depreciación) y el mensaje dice «hasta diciembre». assets.close.';

-- ---------------------------------------------------------------------
-- 2) Contabilidad → Plan de cuentas → «Clasificar gastos, movimientos de
--    caja y compras». El Resumen dice que los movimientos de caja sin
--    cuenta no dejan cerrar el mes y manda a clasificarlos, pero la lista
--    los ponía al final, detrás de los ya clasificados (en la base del
--    dueño, dos entradas de octubre detrás de unas 130 filas): el subselect
--    elegía bien las 300 filas (sin cuenta primero), pero la agregación
--    ordenaba el boolean «sin cuenta» de menor a mayor (false primero).
--    acct_classification_list v3 = v2 (20261016110000:634) con
--    `order by x.k desc, x.at desc` en los movimientos de caja y en las
--    compras, como ya hacían los gastos fijos. Nada más cambia.
-- ---------------------------------------------------------------------
create or replace function public.acct_classification_list()
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_days  constant int := 120;
  c_max   constant int := 300;
  v_guard jsonb := public.acct_guard('accounting.view');
  v_since timestamptz := now() - make_interval(days => c_days);
begin
  if v_guard is not null then return v_guard; end if;
  return jsonb_build_object('ok', true, 'days', c_days,
    'can_manage', public.has_tenant_permission('accounting.manage'),
    'expenses', coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'name', e.name, 'amount', e.amount,
                                                              'frequency', e.frequency, 'start_date', e.start_date,
                                                              'end_date', e.end_date,
                                                              'account_id', public.acct_source_account('expense', e.id))
                                           order by (public.acct_source_account('expense', e.id) is null) desc, e.name)
                            from public.expenses e where e.scope = 'restaurante' and e.voided_at is null
                             and (e.end_date is null or e.end_date >= current_date - c_days)), '[]'::jsonb),
    'cash_movements', coalesce((select jsonb_agg(x.j order by x.k desc, x.at desc) from (
        select (public.acct_source_account('cash_movement', m.id) is null) as k, m.created_at as at,
               jsonb_build_object('id', m.id, 'kind', m.kind, 'amount', m.amount, 'reason', m.reason,
                                  'at', m.created_at, 'branch', b.name, 'register', r.name,
                                  'account_id', public.acct_source_account('cash_movement', m.id)) as j
          from public.cash_movements m
          join public.cash_sessions s on s.id = m.session_id
          join public.branches b on b.id = s.branch_id
          join public.cash_registers r on r.id = s.cash_register_id
         where m.tenant_id = public.current_tenant_id() and m.kind in ('in', 'out', 'refund') and m.rejected_at is null
           and m.created_at >= v_since
         order by 1 desc, 2 desc limit c_max) x), '[]'::jsonb),
    'purchases', coalesce((select jsonb_agg(x.j order by x.k desc, x.at desc) from (
        select (public.acct_source_account('purchase', p.id) is null) as k, p.purchased_at as at,
               jsonb_build_object('id', p.id, 'item', p.item_name, 'total', p.total, 'at', p.purchased_at,
                                  'inventory_item_id', p.inventory_item_id,
                                  'account_id', public.acct_source_account('purchase', p.id)) as j
          from public.purchases p
         where p.scope = 'restaurante' and p.voided_at is null and p.purchased_at >= v_since
         order by 1 desc, 2 desc limit c_max) x), '[]'::jsonb));
end $$;
revoke all on function public.acct_classification_list() from public, anon;
grant execute on function public.acct_classification_list() to authenticated;
comment on function public.acct_classification_list() is
  'G16b: los gastos fijos, los movimientos de caja y las compras de los últimos 120 días con la cuenta asignada; lo que no tiene cuenta va primero en cada bloque (lote 4, p3: la v2 ponía los movimientos de caja y las compras sin cuenta al final). accounting.view.';
