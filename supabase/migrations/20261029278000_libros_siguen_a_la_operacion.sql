-- =====================================================================
-- D70 · Los libros siguen a la operación y no se desarman (F-284, F-280,
-- F-290, F-289; lote 1 de los arreglos del 30-oct, «Contabilidad según la
-- norma»; opción recomendada de la pregunta 25 y de las de F-284 y F-290 del
-- informe, reversible).
--
-- 1) F-284 · Un gasto fijo anulado («fue un error») que ya estaba en los
--    libros se revierte con la fecha de la anulación (o el primer día
--    abierto), como la compra anulada (R6b-2):
--    - acct_expense_target v2 = v1 (20261013120000): anulado → null;
--    - acct_source_target v6 = v5 (20261027580000): la fecha del cambio de
--      un gasto que ya no está es la de su anulación;
--    - acct_generate_core v8 = v7 (20261027580000): recorre los gastos
--      anulados que quedaron en los libros (el cron genera «hoy» y su mes ya
--      pasó) y no recorre los meses de un gasto anulado;
--    - void_expense v3 = v2 (20261027130000): el mensaje lo dice.
-- 2) F-280 · Con asientos aprobados el método de inventario no cambia, como
--    la fecha de inicio (acct_save_settings v2 = v1, 20261013110000); sin
--    método en la llamada, se queda el que hay.
-- 3) F-290 · ledger_roles.retired_at: un rol retirado no se exige para
--    generar (acct_generate_core v8) ni falta en el Resumen (acct_overview
--    v4 = v3, 20261016110000), y el plan de cuentas solo lo muestra si ya
--    tenía cuenta, con la marca (acct_chart v2 = v1, 20261013110000).
--    tips_payable (2.1.13) queda retirado: ningún asiento lo usa desde F-136
--    (2.1.17). La cuenta 2.1.13 sigue activa y con su rol: unirla a 2.1.17 o
--    desactivarla lo decide el contador.
-- 4) F-289 · Guardián de TRUNCATE en los libros (docs/36 §3.2), como la
--    nómina y las declaraciones: journal_entries, journal_lines,
--    journal_source_postings, journal_source_accounts, journal_counters y
--    accounting_periods. El vaciado total y la restauración del respaldo ya
--    apagan esos disparadores (vaciado-total.sql) o corren en modo replica.
--
-- Idempotente (add column if not exists, create or replace, drop trigger if
-- exists) y no destructiva: la única fila que cambia es la de tips_payable
-- (retired_at, una vez). Los permisos de las funciones no cambian.
-- =====================================================================

-- 0) El rol retirado.
alter table public.ledger_roles add column if not exists retired_at timestamptz;
comment on column public.ledger_roles.retired_at is
  'D70 (F-290): un rol retirado no se exige para generar ni se ofrece en el plan de cuentas; si un negocio ya lo mapeó, se muestra con la marca. tips_payable desde el 30-oct-2026 (ningún asiento lo usa desde F-136).';
update public.ledger_roles set retired_at = now() where key = 'tips_payable' and retired_at is null;

-- 1) El gasto fijo anulado.
create or replace function public.acct_expense_target(p_id text)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_eid    uuid := public.try_uuid(split_part(p_id, ':', 1));
  v_month  date := public.try_date(split_part(p_id, ':', 2) || '-01');
  v_end    date;
  v_start  date := (select start_date from public.accounting_settings where tenant_id = public.current_tenant_id());
  v_branch uuid := public.default_branch_id();
  v_entity uuid := (select b.legal_entity_id from public.branches b where b.id = public.default_branch_id());
  v_e      public.expenses%rowtype;
  v_posted numeric;
  v_amt    numeric;
  v_class  uuid;
  v_key    text;
  v_lines  jsonb := '[]'::jsonb;
  v_warn   jsonb := '[]'::jsonb;
begin
  if v_eid is null or v_month is null then
    return null;
  end if;
  v_end := (v_month + interval '1 month')::date - 1;
  select * into v_e from public.expenses where id = v_eid;
  -- D70 (F-284): un gasto fijo anulado («fue un error») es como uno borrado,
  -- igual que la compra anulada (R6b-2): si quedó en los libros,
  -- acct_source_target lo revierte con lo guardado, con la fecha de la
  -- anulación.
  if v_e.id is not null and v_e.voided_at is not null then
    return null;
  end if;
  select sum(coalesce((l->>'credit')::numeric, 0) - coalesce((l->>'debit')::numeric, 0)) into v_posted
    from public.journal_source_postings sp
    join public.journal_entries e on e.id = sp.entry_id and e.status = 'posted'
    cross join jsonb_array_elements(sp.lines) l
   where sp.source_type = 'expense' and sp.source_id = p_id and l->>'key' = 'expenses_payable';
  if v_e.id is null and v_posted is null then
    return null;
  end if;
  v_amt := case when coalesce(v_posted, 0) <> 0 then v_posted
                when v_e.id is not null and v_e.scope = 'restaurante'
                  then public.expense_amount_between(v_eid, greatest(v_month, coalesce(v_start, v_month)), v_end)
                else 0 end;
  v_class := public.acct_source_account('expense', v_eid);
  v_key := case when v_class is not null then 'account:' || v_class else 'expense_unclassified' end;
  if v_amt > 0 then
    v_lines := jsonb_build_array(
      jsonb_build_object('key', v_key, 'branch_id', v_branch, 'amt', v_amt),
      jsonb_build_object('key', 'expenses_payable', 'branch_id', v_branch, 'amt', -v_amt));
    if v_class is null then
      v_warn := to_jsonb(array['Hay gastos fijos sin clasificar: clasifícalos en Contabilidad → Plan de cuentas.']);
    end if;
  end if;
  return jsonb_build_object('entity', v_entity, 'branch', v_branch, 'family', 'expenses', 'group', 'expenses:' || v_branch,
    'memo', 'Gastos fijos del restaurante al {date}', 'date', v_end, 'change_date', null,
    'lines', v_lines,
    'state', jsonb_build_object('month', to_char(v_month, 'YYYY-MM'), 'amount', v_amt,
                                'frequency', v_e.frequency, 'warnings', v_warn));
end $$;
revoke all on function public.acct_expense_target(text) from public, anon, authenticated;
comment on function public.acct_expense_target(text) is
  'G16b v2 (D70; F-284): el asiento de un gasto fijo en un mes. Anulado, es como borrado: lo que quedó en los libros se revierte. Interna.';

create or replace function public.acct_source_target(p_type text, p_id text)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_t     jsonb;
  v_state jsonb;
  v_start date := (select start_date from public.accounting_settings where tenant_id = public.current_tenant_id());
  v_any   boolean := exists (select 1 from public.journal_source_postings sp
                              where sp.tenant_id = public.current_tenant_id() and sp.source_type = p_type
                                and sp.source_id = p_id);
begin
  v_t := case p_type
    when 'order' then public.acct_order_target(public.try_uuid(p_id))
    when 'driver_cost' then public.acct_driver_cost_target(public.try_uuid(p_id))
    when 'cash_movement' then public.acct_cash_movement_target(public.try_uuid(p_id))
    when 'cash_close' then public.acct_cash_close_target(public.try_uuid(p_id))
    when 'purchase' then public.acct_purchase_target(public.try_uuid(p_id))
    when 'expense' then public.acct_expense_target(p_id)
    when 'payroll_run' then public.acct_payroll_target(p_id)
    when 'termination' then public.acct_termination_target(public.try_uuid(p_id))
    when 'profit_sharing' then public.acct_profit_sharing_target(public.try_uuid(p_id))
    -- G15b: la depreciación de un mes cerrado, una baja o el impuesto diferido.
    when 'depreciation_period' then public.acct_depreciation_target(public.try_uuid(p_id))
    when 'asset_event' then public.acct_asset_event_target(p_id)
    -- H34: el costo de ventas de un día (método perpetuo).
    when 'inventory_day' then public.acct_inventory_day_target(p_id)
    -- 6.1 B: un pago de la reserva (el anticipo).
    when 'reservation_payment' then public.acct_reservation_payment_target(public.try_uuid(p_id))
    -- B11.5: la devolución del anticipo y lo retenido cuando el cliente no llegó.
    when 'reservation_refund' then public.acct_reservation_refund_target(public.try_uuid(p_id))
    when 'reservation_retained' then public.acct_reservation_retained_target(public.try_uuid(p_id))
  end;
  if v_t is null then
    if not v_any then
      return null;
    end if;
    select sp.state into v_state from public.journal_source_postings sp
     where sp.tenant_id = public.current_tenant_id() and sp.source_type = p_type and sp.source_id = p_id
     order by sp.created_at desc limit 1;
    return jsonb_build_object('entity', null, 'branch', v_state->>'branch', 'family', v_state->>'family',
      'group', v_state->>'group', 'memo', v_state->>'memo',
      'change_date', case when p_type in ('order', 'driver_cost')
                          then (select (max(e.at) at time zone 'America/Guayaquil')::date from public.order_events e
                                 where e.order_id = public.try_uuid(p_id))
                          -- D70 (F-284): el gasto fijo anulado, con la fecha de la anulación
                          -- (acct_sync_source la lleva al primer día abierto).
                          when p_type = 'expense'
                          then (select (x.voided_at at time zone 'America/Guayaquil')::date from public.expenses x
                                 where x.id = public.try_uuid(split_part(p_id, ':', 1))) end,
      'lines', '[]'::jsonb, 'state', jsonb_build_object('deleted', true));
  end if;
  if v_start is null or (public.try_date(v_t->>'date') < v_start and not v_any) then
    return null;
  end if;
  return v_t;
end $$;
revoke all on function public.acct_source_target(text, text) from public, anon, authenticated;
comment on function public.acct_source_target(text, text) is
  'G16b v6 (D70; F-284): el asiento que corresponde a un origen. Uno que ya no está (o anulado) vuelve sin líneas para revertir lo aprobado; el gasto fijo anulado, con la fecha de su anulación. Interna.';

create or replace function public.acct_generate_core(p_from date, p_to date, p_after text default null,
                                                     p_limit int default null)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_max_errors constant int := 50;
  v_s         public.accounting_settings%rowtype;
  v_after_t   text := split_part(p_after, ':', 1);
  v_after_id  text := substr(p_after, strpos(p_after, ':') + 1);
  v_last      text;
  v_more      boolean := false;
  v_done      int := 0;
  v_today     date := (now() at time zone 'America/Guayaquil')::date;
  v_tenant    uuid := public.current_tenant_id();
  v_from      date;
  v_to        date;
  v_tf        timestamptz;
  v_tt        timestamptz;
  v_missing   text;
  v_src       record;
  v_r         text;
  v_j         jsonb;
  v_touched   uuid[] := '{}';
  v_synced    int := 0;
  v_unchanged int := 0;
  v_skipped   int := 0;
  v_nerr      int := 0;
  v_errors    jsonb := '[]'::jsonb;
begin
  select * into v_s from public.accounting_settings where tenant_id = v_tenant;
  if v_s.start_date is null then
    return jsonb_build_object('ok', false, 'error', 'not_configured',
      'message', 'Primero el dueño pone la fecha de inicio de los libros (Contabilidad → Periodos).');
  end if;
  -- D70 (F-290): un rol retirado (retired_at) no se exige.
  select string_agg(r.key, ', ' order by r.sort_order) into v_missing from public.ledger_roles r
   where r.retired_at is null
     and not exists (select 1 from public.ledger_role_accounts m where m.tenant_id = v_tenant and m.role = r.key);
  if v_missing is not null then
    return jsonb_build_object('ok', false, 'error', 'not_configured',
      'message', format('Asigna una cuenta a cada rol del sistema (Contabilidad → Plan de cuentas): falta %s.', v_missing));
  end if;
  -- Una corrida a la vez (la del cron, la del botón y la del cierre).
  perform pg_advisory_xact_lock(hashtext('ojo.acct_generate:' || v_tenant::text));
  v_from := greatest(p_from, v_s.start_date);
  v_to := least(p_to, v_today);
  if v_to >= v_from then
    v_tf := v_from::timestamp at time zone 'America/Guayaquil';
    v_tt := (v_to + 1)::timestamp at time zone 'America/Guayaquil';
    for v_src in
      with months as (
        select g::date as m from generate_series(date_trunc('month', v_from::timestamp),
                                                 date_trunc('month', v_to::timestamp), interval '1 month') g
         where (g + interval '1 month')::date - 1 <= v_to)
      select x.t, x.id from (
        select 'order'::text as t, o.id::text as id from public.orders o
         where o.payment_status <> 'pendiente'
           and coalesce(o.paid_at, o.created_at) >= v_tf and coalesce(o.paid_at, o.created_at) < v_tt
        union select 'order', e.order_id::text from public.order_events e
         where e.at >= v_tf and e.at < v_tt
           and (exists (select 1 from public.orders o where o.id = e.order_id)
                or exists (select 1 from public.journal_source_postings sp
                            where sp.tenant_id = v_tenant and sp.source_type = 'order'
                              and sp.source_id = e.order_id::text))
        union select 'driver_cost', d.order_id::text from public.order_delivery d
         where d.tenant_id = v_tenant and d.dispatched_at >= v_tf and d.dispatched_at < v_tt
        union select 'driver_cost', e.order_id::text from public.order_events e
         where e.at >= v_tf and e.at < v_tt and e.event in ('estado', 'eliminado')
           and (exists (select 1 from public.order_delivery d
                         where d.order_id = e.order_id and d.dispatched_at is not null)
                or exists (select 1 from public.journal_source_postings sp
                            where sp.tenant_id = v_tenant and sp.source_type = 'driver_cost'
                              and sp.source_id = e.order_id::text))) x
       -- Un pedido aprobado después de su último cambio (eventos y facturas) no cambió
       -- (estrictamente después: en una misma transacción now() no avanza).
       where x.t <> 'order'
          or not exists (select 1 from public.journal_source_postings sp
                           join public.journal_entries je on je.id = sp.entry_id and je.status = 'posted'
                          where sp.tenant_id = v_tenant and sp.source_type = 'order' and sp.source_id = x.id
                            and sp.created_at > greatest(
                                  coalesce((select max(ev.at) from public.order_events ev
                                             where ev.order_id = public.try_uuid(x.id)), sp.created_at),
                                  coalesce((select max(greatest(i.created_at, i.authorized_at))
                                              from public.electronic_invoices i
                                             where i.order_id = public.try_uuid(x.id)), sp.created_at)))
      -- 6.1 B: los pagos de las reservas verificados o revisados en el rango.
      union select 'reservation_payment', p.id::text from public.reservation_payments p
        join public.reservations r on r.id = p.reservation_id
       where r.tenant_id = v_tenant
         and ((p.verified_at >= v_tf and p.verified_at < v_tt) or (p.created_at >= v_tf and p.created_at < v_tt))
      -- B11.5: las devoluciones del anticipo decididas y lo retenido en el rango.
      union select 'reservation_refund', q.id::text from public.reservation_refund_requests q
       where q.tenant_id = v_tenant and q.decided_at >= v_tf and q.decided_at < v_tt
      union select 'reservation_retained', r.id::text from public.reservations r
       where r.tenant_id = v_tenant and r.advance_retained_at >= v_tf and r.advance_retained_at < v_tt
      union select 'cash_movement', m.id::text from public.cash_movements m
       where m.tenant_id = v_tenant
         and ((m.created_at >= v_tf and m.created_at < v_tt) or (m.approved_at >= v_tf and m.approved_at < v_tt)
              or (m.rejected_at >= v_tf and m.rejected_at < v_tt))
      union select 'cash_close', s.id::text from public.cash_sessions s
       where s.tenant_id = v_tenant and s.status = 'closed' and s.closed_at >= v_tf and s.closed_at < v_tt
      union select 'purchase', p.id::text from public.purchases p
       where (p.purchased_at >= v_tf and p.purchased_at < v_tt) or (p.created_at >= v_tf and p.created_at < v_tt)
      union select 'expense', e.id::text || ':' || to_char(mo.m, 'YYYY-MM') from public.expenses e cross join months mo
       where e.scope = 'restaurante' and e.voided_at is null and e.start_date <= (mo.m + interval '1 month')::date - 1
         and (e.end_date is null or e.end_date >= mo.m)
      union select 'expense', sp.source_id from public.journal_source_postings sp cross join months mo
       where sp.tenant_id = v_tenant and sp.source_type = 'expense' and split_part(sp.source_id, ':', 2) = to_char(mo.m, 'YYYY-MM')
      union select 'payroll_run', r.id::text || ':' || coalesce(sl.snapshot->>'legal_entity_id', b.legal_entity_id::text)
        from public.payroll_runs r join public.payroll_slips sl on sl.run_id = r.id
        join public.branches b on b.id = sl.branch_id
       where r.tenant_id = v_tenant and r.status = 'closed'
         and ((r.period + interval '1 month')::date - 1 between v_from and v_to
              or (r.closed_at >= v_tf and r.closed_at < v_tt))
      union select 'termination', t.id::text from public.employee_terminations t
       where t.tenant_id = v_tenant and t.status in ('approved', 'paid', 'cancelled')
         and (t.terminated_on between v_from and v_to or (t.approved_at >= v_tf and t.approved_at < v_tt)
              or (t.paid_at >= v_tf and t.paid_at < v_tt) or (t.cancelled_at >= v_tf and t.cancelled_at < v_tt))
      union select 'profit_sharing', r.id::text from public.profit_sharing_runs r
       where r.tenant_id = v_tenant and r.status in ('approved', 'paid')
         and (make_date(r.fiscal_year, 12, 31) between v_from and v_to
              or (r.approved_at >= v_tf and r.approved_at < v_tt))
      -- G15b: los meses de depreciación cerrados (por su último día o por
      -- cuándo se cerraron), las bajas y los cierres del ejercicio.
      union select 'depreciation_period', dp.id::text from public.depreciation_periods dp
       where dp.tenant_id = v_tenant
         and (((dp.period + interval '1 month' - interval '1 day')::date between v_from and v_to)
              or (dp.closed_at >= v_tf and dp.closed_at < v_tt))
      union select 'asset_event', 'disposal:' || d.asset_id from public.asset_disposals d
       where d.tenant_id = v_tenant
         and (d.disposed_on between v_from and v_to or (d.created_at >= v_tf and d.created_at < v_tt))
      union select 'asset_event', 'deferred:' || y.id from public.asset_year_closes y
       where y.tenant_id = v_tenant
         and (make_date(y.fiscal_year, 12, 31) between v_from and v_to
              or (y.closed_at >= v_tf and y.closed_at < v_tt))
      -- H34: los días con salidas o devoluciones de inventario (costo de ventas).
      union select 'inventory_day', to_char(m.at at time zone 'America/Guayaquil', 'YYYY-MM-DD')
        from public.inventory_movements m
       where m.tenant_id = v_tenant and m.kind in ('venta', 'merma', 'ajuste', 'devolucion', 'cortesia')
         and m.at >= v_tf and m.at < v_tt
      -- Lo pendiente se recalcula siempre (una cuenta reasignada, un cambio).
      union select sp.source_type, sp.source_id from public.journal_source_postings sp
        join public.journal_entries e on e.id = sp.entry_id
       where e.tenant_id = v_tenant and e.status = 'draft'
      -- Lo que contabilidad clasificó en el rango (de un gasto, cada mes que tenga).
      union select x.source_type, x.source_id::text from public.journal_source_accounts x
       where x.tenant_id = v_tenant and x.source_type <> 'expense' and x.set_at >= v_tf and x.set_at < v_tt
      union select 'expense', sp.source_id from public.journal_source_postings sp
        join public.journal_source_accounts x on x.tenant_id = sp.tenant_id and x.source_type = 'expense'
                                             and split_part(sp.source_id, ':', 1) = x.source_id::text
       where sp.tenant_id = v_tenant and sp.source_type = 'expense' and x.set_at >= v_tf and x.set_at < v_tt
      -- Lo borrado (o la compra anulada, R6b-2, o el gasto fijo anulado, D70)
      -- que quedó en los libros se revierte con lo guardado.
      union select sp.source_type, sp.source_id from public.journal_source_postings sp
       where sp.tenant_id = v_tenant
         and ((sp.source_type = 'order' and not exists (select 1 from public.orders o where o.id = public.try_uuid(sp.source_id)))
              or (sp.source_type = 'driver_cost'
                  and not exists (select 1 from public.order_delivery d where d.order_id = public.try_uuid(sp.source_id)))
              or (sp.source_type = 'purchase'
                  and not exists (select 1 from public.purchases p where p.id = public.try_uuid(sp.source_id)
                                                                      and p.voided_at is null))
              or (sp.source_type = 'cash_movement'
                  and not exists (select 1 from public.cash_movements m where m.id = public.try_uuid(sp.source_id)))
              or (sp.source_type = 'expense'
                  and exists (select 1 from public.expenses x
                               where x.id = public.try_uuid(split_part(sp.source_id, ':', 1))
                                 and x.voided_at is not null)))
      order by 1, 2
    loop
      continue when p_after is not null and (v_src.t, v_src.id) <= (v_after_t, v_after_id);
      if p_limit is not null and v_done >= p_limit then
        v_more := true;
        exit;
      end if;
      v_done := v_done + 1;
      v_last := v_src.t || ':' || v_src.id;
      begin
        v_j := public.acct_sync_one(v_src.t, v_src.id, true);
        v_r := v_j->>'result';
        v_touched := v_touched || array(select (x #>> '{}')::uuid
                                          from jsonb_array_elements(coalesce(v_j->'touched', '[]'::jsonb)) x);
        if v_r = 'synced' then v_synced := v_synced + 1;
        elsif v_r = 'unchanged' then v_unchanged := v_unchanged + 1;
        else v_skipped := v_skipped + 1; end if;
      exception when others then
        v_nerr := v_nerr + 1;
        if v_nerr <= c_max_errors then
          v_errors := v_errors || jsonb_build_object('source_type', v_src.t, 'source_id', v_src.id, 'message', sqlerrm);
        end if;
      end;
    end loop;
    -- Las líneas de cada borrador tocado, una sola vez (no por cada origen).
    perform public.acct_rebuild_entry_lines(x) from (select distinct unnest(v_touched) as x) u;
  end if;
  return jsonb_build_object('ok', true, 'from', v_from, 'to', v_to, 'synced', v_synced, 'unchanged', v_unchanged,
    'skipped', v_skipped, 'error_count', v_nerr, 'errors', v_errors,
    'next', case when v_more then v_last end,
    'drafts', (select count(*) from public.journal_entries
                where tenant_id = v_tenant and origin = 'auto' and status = 'draft'));
end $$;
revoke all on function public.acct_generate_core(date, date, text, int) from public, anon, authenticated;
comment on function public.acct_generate_core(date, date, text, integer) is
  'G16b v8 (D70; F-284, F-290): genera los borradores de un rango. Recorre también los gastos fijos anulados que quedaron en los libros (se revierten) y no exige los roles retirados. Interna.';

create or replace function public.void_expense(p_id uuid, p_reason text)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_reason_min constant int := 3;
  c_reason_max constant int := 300;
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_e      public.expenses%rowtype;
begin
  -- DR34 (B9.1): el dueño o quien administra los gastos, los del local (el
  -- hogar es del dueño: para los demás no existe).
  if not (public.is_admin()
          or public.has_tenant_permission('expenses.manage')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el dueño o quien administra los gastos anula gastos.');
  end if;
  if p_id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Falta el gasto que se quiere anular.');
  end if;
  if v_reason is null or char_length(v_reason) not between c_reason_min and c_reason_max then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe el motivo (de 3 a 300 caracteres).');
  end if;
  select * into v_e from public.expenses where id = p_id for update;
  if not found or (v_e.scope = 'hogar' and not public.is_admin()) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'El gasto ya no existe.');
  end if;
  if v_e.voided_at is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ese gasto ya está anulado.');
  end if;
  update public.expenses set voided_at = now(), voided_by = auth.uid(), void_reason = v_reason where id = p_id;
  insert into public.audit_log (tenant_id, actor, action, target_type, target_id, detail)
  values (public.current_tenant_id(), auth.uid(), 'expenses.voided', 'expenses', p_id::text,
          jsonb_build_object('name', v_e.name, 'amount', v_e.amount, 'frequency', v_e.frequency,
                             'scope', v_e.scope, 'reason', v_reason));
  -- D70 (F-284): lo que ya estaba en los libros se revierte con la fecha de hoy.
  return jsonb_build_object('ok', true, 'message',
    'Gasto anulado: ya no cuenta en Finanzas y, si ya estaba en los libros, la próxima generación de borradores lo revierte con la fecha de hoy. Queda en «Anulados» con su motivo.');
exception when others then
  raise warning 'void_expense falló: % / %', sqlstate, sqlerrm;
  return jsonb_build_object('ok', false, 'error', 'internal_error', 'message', 'No se pudo anular el gasto.');
end $$;
revoke all on function public.void_expense(uuid, text) from public, anon;
grant execute on function public.void_expense(uuid, text) to authenticated;
comment on function public.void_expense(uuid, text) is
  'R6b-2 v3 (D70; F-284): «fue un error»: anula un gasto fijo con su motivo; sale de Finanzas y, si ya estaba en los libros, la próxima generación lo revierte con la fecha de la anulación. El dueño o quien tiene expenses.manage (DR34); el hogar, solo el dueño. Deja «expenses.voided» en la bitácora con el scope del gasto.';

-- 2) El método de inventario.
create or replace function public.acct_save_settings(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_s       public.accounting_settings%rowtype;
  v_start   date;
  v_method  text := coalesce(nullif(p->>'inventory_method', ''), 'periodic');
  v_today   date := (now() at time zone 'America/Guayaquil')::date;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'La fecha de inicio de los libros y el método de inventario los decide el dueño.');
  end if;
  if not public.is_module_enabled('module_contabilidad') then
    return jsonb_build_object('ok', false, 'error', 'module_disabled',
      'message', 'El módulo de Contabilidad está apagado (Configuración → Módulos).');
  end if;
  if nullif(p->>'start_date', '') is not null and public.try_date(p->>'start_date') is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'La fecha de inicio no es válida.');
  end if;
  v_start := public.try_date(p->>'start_date');
  if v_start is not null and (v_start <> date_trunc('month', v_start)::date or v_start > v_today) then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Los libros empiezan el primer día de un mes que ya empezó.');
  end if;
  if v_method not in ('periodic', 'perpetual') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige el método de inventario.');
  end if;
  select * into v_s from public.accounting_settings where tenant_id = public.current_tenant_id();
  -- D70 (F-280): sin método en la llamada se queda el que hay, y con asientos
  -- aprobados el método no cambia, como la fecha de inicio: el costo de
  -- ventas de cada día lee el método de hoy y al cambiarlo «Generar» revertiría
  -- lo aprobado.
  if nullif(p->>'inventory_method', '') is null then
    v_method := coalesce(v_s.inventory_method, v_method);
  end if;
  if v_s.inventory_method is not null and v_method is distinct from v_s.inventory_method
     and exists (select 1 from public.journal_entries e
                  where e.tenant_id = public.current_tenant_id() and e.status = 'posted') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Ya hay asientos aprobados: el método de inventario no cambia. Si el contador lo necesita, se cambia al empezar un ejercicio con un asiento de ajuste del inventario.');
  end if;
  if v_start is distinct from v_s.start_date and exists (select 1 from public.journal_entries e
                                                         where e.tenant_id = public.current_tenant_id()
                                                           and e.status = 'posted') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Ya hay asientos aprobados: la fecha de inicio de los libros no cambia.');
  end if;
  insert into public.accounting_settings (tenant_id, start_date, inventory_method, chart_validated_at, updated_by, updated_at)
  values (public.current_tenant_id(), v_start, v_method,
          case when coalesce((p->>'chart_validated')::boolean, false) then now() end, auth.uid(), now())
  on conflict (tenant_id) do update set start_date = excluded.start_date, inventory_method = excluded.inventory_method,
    chart_validated_at = case when coalesce((p->>'chart_validated')::boolean, false)
                              then coalesce(public.accounting_settings.chart_validated_at, now())
                              else public.accounting_settings.chart_validated_at end,
    updated_by = auth.uid(), updated_at = now();
  perform public.log_audit('accounting.settings_saved', 'accounting_settings', public.current_tenant_id()::text,
    jsonb_build_object('start_date', v_start, 'inventory_method', v_method,
                       'chart_validated', coalesce((p->>'chart_validated')::boolean, false)));
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.acct_save_settings(jsonb) from public, anon;
grant execute on function public.acct_save_settings(jsonb) to authenticated;
comment on function public.acct_save_settings(jsonb) is
  'G16a v2 (D70; F-280): la fecha de inicio de los libros, el método de inventario y el plan validado; lo decide el dueño. Con asientos aprobados, ni la fecha ni el método cambian; sin método en la llamada, se queda el que hay.';

-- 3) El rol retirado en el plan de cuentas y en el Resumen.
create or replace function public.acct_chart()
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard jsonb := public.acct_guard('accounting.view');
begin
  if v_guard is not null then return v_guard; end if;
  return jsonb_build_object('ok', true,
    'can_manage', public.has_tenant_permission('accounting.manage'),
    'accounts', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'code', a.code, 'name', a.name,
                                                              'parent_id', a.parent_id, 'type', a.type, 'section', a.section,
                                                              'is_postable', a.is_postable, 'active', a.active,
                                                              'is_suspense', a.is_suspense, 'seeded', a.seeded,
                                                              'has_lines', exists (select 1 from public.journal_lines l
                                                                                    where l.account_id = a.id))
                                           order by string_to_array(a.code, '.')::int[])
                            from public.ledger_accounts a where a.tenant_id = public.current_tenant_id()), '[]'::jsonb),
    -- D70 (F-290): un rol retirado no se ofrece; si ya tenía cuenta, se
    -- muestra con la marca.
    'roles', coalesce((select jsonb_agg(jsonb_build_object('key', r.key, 'expected_type', r.expected_type,
                                                           'is_suspense', r.is_suspense, 'family', r.family,
                                                           'account_id', m.account_id,
                                                           'retired', r.retired_at is not null) order by r.sort_order)
                         from public.ledger_roles r
                         left join public.ledger_role_accounts m
                           on m.role = r.key and m.tenant_id = public.current_tenant_id()
                        where r.retired_at is null or m.account_id is not null), '[]'::jsonb));
end $$;
revoke all on function public.acct_chart() from public, anon;
grant execute on function public.acct_chart() to authenticated;
comment on function public.acct_chart() is
  'G16a v2 (D70; F-290): el plan de cuentas y las cuentas del sistema. Un rol retirado solo sale si ya tenía cuenta, con «retired». Pide accounting.view.';

create or replace function public.acct_overview()
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_months constant int := 12;
  v_guard jsonb := public.acct_guard('accounting.view');
  v_s     public.accounting_settings%rowtype;
  v_today date := (now() at time zone 'America/Guayaquil')::date;
begin
  if v_guard is not null then return v_guard; end if;
  select * into v_s from public.accounting_settings where tenant_id = public.current_tenant_id();
  return jsonb_build_object('ok', true,
    'today', v_today,
    'is_owner', public.is_admin(),
    'can_manage', public.has_tenant_permission('accounting.manage'),
    'can_approve', public.has_tenant_permission('accounting.approve'),
    'can_close', public.has_tenant_permission('accounting.close'),
    'settings', jsonb_build_object('start_date', v_s.start_date, 'inventory_method', coalesce(v_s.inventory_method, 'periodic'),
                                   'chart_validated_at', v_s.chart_validated_at),
    'has_posted', exists (select 1 from public.journal_entries e
                           where e.tenant_id = public.current_tenant_id() and e.status = 'posted'),
    'sync', jsonb_build_object('last_synced_at', v_s.last_synced_at,
                               'result', coalesce(v_s.last_sync_result - 'errors', '{}'::jsonb),
                               'errors', coalesce(v_s.last_sync_result->'errors', '[]'::jsonb)),
    'unclassified', jsonb_build_object(
      'expenses', (select count(*) from public.expenses e where e.scope = 'restaurante' and e.voided_at is null
                    and (e.end_date is null or e.end_date >= v_today)
                    and public.acct_source_account('expense', e.id) is null),
      'cash_movements', (select count(*) from public.cash_movements m
                          where m.tenant_id = public.current_tenant_id() and m.kind in ('in', 'out')
                            and m.rejected_at is null and m.created_at >= coalesce(v_s.start_date, v_today)::timestamp
                            and public.acct_source_account('cash_movement', m.id) is null)),
    'entities', coalesce((select jsonb_agg(jsonb_build_object('id', le.id, 'legal_name', le.legal_name, 'ruc', le.ruc,
                                                              'keeps_books', le.keeps_books, 'is_default', le.is_default)
                                           order by le.is_default desc, le.legal_name)
                            from public.legal_entities le where le.tenant_id = public.current_tenant_id()), '[]'::jsonb),
    'branches', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'name', b.name, 'legal_entity_id', b.legal_entity_id)
                                           order by b.is_default desc, b.name)
                            from public.branches b where b.tenant_id = public.current_tenant_id()), '[]'::jsonb),
    'drafts', coalesce((select jsonb_agg(jsonb_build_object('family', x.family, 'origin', x.origin, 'count', x.n,
                                                            'debit', x.debit) order by x.family)
                          from (select e.family, e.origin, count(*) as n,
                                       coalesce(sum((select sum(l.debit) from public.journal_lines l where l.entry_id = e.id)), 0) as debit
                                  from public.journal_entries e
                                 where e.tenant_id = public.current_tenant_id() and e.status = 'draft'
                                 group by e.family, e.origin) x), '[]'::jsonb),
    'suspense', coalesce((select jsonb_agg(jsonb_build_object('account_id', a.id, 'code', a.code, 'name', a.name,
                                                              'legal_entity_id', le.id, 'balance', b.balance) order by a.code)
                            from public.ledger_accounts a
                            cross join public.legal_entities le
                            cross join lateral (select public.acct_account_balance(a.id, le.id, v_today) as balance) b
                           where a.tenant_id = public.current_tenant_id() and le.tenant_id = a.tenant_id and a.is_suspense
                             and b.balance <> 0), '[]'::jsonb),
    -- D70 (F-290): un rol retirado no falta.
    'unmapped_roles', coalesce((select jsonb_agg(r.key order by r.sort_order) from public.ledger_roles r
                                 where r.retired_at is null
                                   and not exists (select 1 from public.ledger_role_accounts m
                                                    where m.tenant_id = public.current_tenant_id() and m.role = r.key)),
                               '[]'::jsonb),
    'periods', coalesce((select jsonb_agg(jsonb_build_object('legal_entity_id', p.legal_entity_id, 'period', p.period,
                                                             'status', p.status, 'closed_at', p.closed_at,
                                                             'reopened_at', p.reopened_at, 'reopen_reason', p.reopen_reason)
                                          order by p.legal_entity_id, p.period desc)
                           from public.accounting_periods p
                          where p.tenant_id = public.current_tenant_id()
                            and p.period >= (date_trunc('month', v_today) - make_interval(months => c_months))::date),
                         '[]'::jsonb));
end $$;
revoke all on function public.acct_overview() from public, anon;
grant execute on function public.acct_overview() to authenticated;
comment on function public.acct_overview() is
  'G16a v4 (D70; F-290): el Resumen de Contabilidad. Un rol retirado no falta en unmapped_roles. Pide accounting.view.';

-- 4) Los libros no se vacían de golpe.
create or replace function public.acct_no_truncate()
returns trigger
language plpgsql security definer
set search_path = public
as $$
begin
  raise exception 'Los libros no se vacían de golpe.' using errcode = 'check_violation';
end $$;
revoke all on function public.acct_no_truncate() from public, anon, authenticated;
comment on function public.acct_no_truncate() is
  'D70 (F-289): el guardián BEFORE TRUNCATE de los libros (docs/36 §3.2), como payroll_no_truncate. Interna (función de disparador).';

do $$
declare t text;
begin
  foreach t in array array['journal_entries', 'journal_lines', 'journal_source_postings', 'journal_source_accounts', 'journal_counters', 'accounting_periods'] loop
    execute format('drop trigger if exists %I on public.%I', t || '_no_truncate', t);
    execute format('create trigger %I before truncate on public.%I for each statement execute function public.acct_no_truncate()',
                   t || '_no_truncate', t);
  end loop;
end $$;
