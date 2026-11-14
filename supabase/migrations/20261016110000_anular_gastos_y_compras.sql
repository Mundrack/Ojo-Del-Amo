-- =====================================================================
-- R6b-2 · Los gastos y las compras se anulan; los competidores y las
-- consultas guardadas se archivan
-- =====================================================================
-- R6 del dueño (20-oct): «nunca se debe de eliminar nada, solo ya no
-- mostrar, y siempre quede un registro de todo». Tras R6b-1 (platos e
-- insumos) quedaban cuatro borrados en el panel (F-21):
-- - Un gasto fijo se borraba con todo su pasado: Finanzas perdía los meses
--   que sí se pagaron. Ahora hay dos caminos: «ya no se paga» cierra su
--   último día (end_expense; el pasado queda) y «fue un error» lo anula con
--   su motivo (void_expense): sale de Finanzas y de los borradores
--   contables, y lo ya contabilizado se queda, como antes.
-- - Una compra se borraba (delete_purchase) y devolvía su stock como
--   «ajuste»: Finanzas lo contaba como costo y, con inventario perpetuo, el
--   inventario contable bajaba dos veces (F-51). Ahora se anula con su
--   motivo (void_purchase): el stock vuelve como una compra en negativo
--   (no es costo), la compra sale de Finanzas y, si ya estaba en los
--   libros, el motor la revierte con lo guardado.
-- - Un competidor se borraba con todas sus publicaciones: ahora se archiva
--   (deja de seguirse y de verse) y se restaura.
-- - Una consulta guardada se borraba: ahora se archiva y se restaura.
-- Por la API nadie borra estas filas (tampoco el dueño), y los gastos y las
-- compras solo cambian con estas funciones, que dejan su huella en la
-- bitácora. Idempotente.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Gastos fijos: terminar o anular
-- ---------------------------------------------------------------------
alter table public.expenses add column if not exists voided_at timestamptz;
alter table public.expenses add column if not exists voided_by uuid;
alter table public.expenses add column if not exists void_reason text;
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'expenses_void_reason_len') then
    alter table public.expenses add constraint expenses_void_reason_len
      check (void_reason is null or char_length(void_reason) between 3 and 300);
  end if;
end $$;
comment on column public.expenses.voided_at is
  'R6b-2: anulado («fue un error»): no cuenta en Finanzas ni en los borradores contables; la fila queda con su motivo. Los gastos no se borran.';
-- El formulario solo crea gastos; terminarlos y anularlos va por función.
revoke update, delete on public.expenses from anon, authenticated;

create or replace function public.expense_void_guard()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  -- Por la API un gasto nace vigente: se anula con void_expense.
  if current_user = 'authenticated' then
    new.voided_at := null;
    new.voided_by := null;
    new.void_reason := null;
  end if;
  return new;
end $$;
revoke all on function public.expense_void_guard() from public, anon, authenticated;
drop trigger if exists trg_expense_void_guard on public.expenses;
create trigger trg_expense_void_guard
  before insert on public.expenses
  for each row execute function public.expense_void_guard();

create or replace function public.end_expense(p_id uuid, p_last_day date)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_e public.expenses%rowtype;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el administrador cambia los gastos.');
  end if;
  if p_id is null or p_last_day is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Falta el gasto o su último día.');
  end if;
  select * into v_e from public.expenses where id = p_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'El gasto ya no existe.');
  end if;
  if v_e.voided_at is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ese gasto está anulado.');
  end if;
  if p_last_day < v_e.start_date then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El último día no puede ser antes de que empiece el gasto (' || to_char(v_e.start_date, 'DD/MM/YYYY') || ').');
  end if;
  update public.expenses set end_date = p_last_day where id = p_id;
  insert into public.audit_log (tenant_id, actor, action, target_type, target_id, detail)
  values (public.current_tenant_id(), auth.uid(), 'expenses.ended', 'expenses', p_id::text,
          jsonb_build_object('name', v_e.name, 'amount', v_e.amount, 'frequency', v_e.frequency,
                             'from', v_e.end_date, 'to', p_last_day));
  return jsonb_build_object('ok', true,
    'message', 'Listo: el gasto cuenta hasta el ' || to_char(p_last_day, 'DD/MM/YYYY') || '. Lo anterior queda en Finanzas.');
exception when others then
  raise warning 'end_expense falló: % / %', sqlstate, sqlerrm;
  return jsonb_build_object('ok', false, 'error', 'internal_error', 'message', 'No se pudo cambiar el gasto.');
end $$;
revoke all on function public.end_expense(uuid, date) from public, anon;
grant execute on function public.end_expense(uuid, date) to authenticated;
comment on function public.end_expense(uuid, date) is
  'R6b-2: «ya no se paga»: fija el último día de un gasto fijo (lo anterior queda en Finanzas). Solo admin; deja «expenses.ended» en la bitácora.';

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
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el administrador anula gastos.');
  end if;
  if p_id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Falta el gasto que se quiere anular.');
  end if;
  if v_reason is null or char_length(v_reason) not between c_reason_min and c_reason_max then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe el motivo (de 3 a 300 caracteres).');
  end if;
  select * into v_e from public.expenses where id = p_id for update;
  if not found then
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
  return jsonb_build_object('ok', true, 'message', 'Gasto anulado: ya no cuenta en Finanzas. Queda en «Anulados» con su motivo.');
exception when others then
  raise warning 'void_expense falló: % / %', sqlstate, sqlerrm;
  return jsonb_build_object('ok', false, 'error', 'internal_error', 'message', 'No se pudo anular el gasto.');
end $$;
revoke all on function public.void_expense(uuid, text) from public, anon;
grant execute on function public.void_expense(uuid, text) to authenticated;
comment on function public.void_expense(uuid, text) is
  'R6b-2: «fue un error»: anula un gasto fijo con su motivo; sale de Finanzas y de los borradores contables (lo contabilizado se queda). Solo admin; deja «expenses.voided» en la bitácora.';

-- expense_amount_between: un gasto anulado vale 0 en todo (Finanzas,
-- flujo de caja, hogar, presupuestos y los borradores de acct_expense_target).
create or replace function public.expense_amount_between(p_expense uuid, p_from date, p_to date)
returns numeric
language sql stable security definer
set search_path = public
as $$
  select coalesce(round(sum(
    case
      when d.day < e.start_date or (e.end_date is not null and d.day > e.end_date) then 0
      when e.frequency = 'unico' then case when d.day = e.start_date then e.amount else 0 end
      -- Con día de cobro (mensual o anual): todo ese día (o el último del mes
      -- si es más corto); el anual, además, en el mes de su inicio.
      when e.bill_day is not null and e.bill_day > 0 and e.frequency in ('mensual', 'anual') then
        case when extract(day from d.day)::int
                    = least(e.bill_day::int,
                            extract(day from (date_trunc('month', d.day) + interval '1 month - 1 day'))::int)
                  and (e.frequency = 'mensual' or extract(month from d.day) = extract(month from e.start_date))
             then e.amount else 0 end
      -- Sin día de cobro: prorrateo por los días reales del periodo.
      when e.frequency = 'semanal' then e.amount / 7
      when e.frequency = 'mensual'
        then e.amount / extract(day from (date_trunc('month', d.day) + interval '1 month - 1 day'))
      when e.frequency = 'anual'
        then e.amount / case when (extract(year from d.day)::int % 4 = 0 and extract(year from d.day)::int % 100 <> 0)
                                  or extract(year from d.day)::int % 400 = 0 then 366 else 365 end
      else 0
    end), 2), 0)
    from public.expenses e
    cross join lateral (select g::date as day from generate_series(p_from::timestamp, p_to::timestamp, interval '1 day') g) d
   where e.id = p_expense and e.voided_at is null and p_from <= p_to;
$$;
revoke all on function public.expense_amount_between(uuid, date, date) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 2. Compras: anular con motivo
-- ---------------------------------------------------------------------
alter table public.purchases add column if not exists voided_at timestamptz;
alter table public.purchases add column if not exists voided_by uuid;
alter table public.purchases add column if not exists void_reason text;
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'purchases_void_reason_len') then
    alter table public.purchases add constraint purchases_void_reason_len
      check (void_reason is null or char_length(void_reason) between 3 and 300);
  end if;
end $$;
comment on column public.purchases.voided_at is
  'R6b-2: anulada: devolvió su stock, no cuenta en Finanzas y el motor contable la revierte si estaba en los libros. Las compras no se borran.';
-- Las compras se registran y se anulan solo por función (register_purchase,
-- void_purchase): un INSERT o UPDATE directo no movería el stock.
revoke insert, update, delete on public.purchases from anon, authenticated;
-- delete_purchase queda solo para el mantenimiento (no por la API).
revoke execute on function public.delete_purchase(uuid) from authenticated;

create or replace function public.void_purchase(p_purchase_id uuid, p_reason text)
returns jsonb
language plpgsql security definer
set search_path = public
as $fn$
declare
  c_reason_min constant int := 3;
  c_reason_max constant int := 300;
  v_reason   text := nullif(btrim(coalesce(p_reason, '')), '');
  v_p        public.purchases%rowtype;
  v_stock    numeric;
  v_short    boolean := false;
  v_adjusted boolean := false;
  v_message  text;
  v_move     jsonb;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el administrador anula compras.');
  end if;
  if p_purchase_id is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Falta la compra que se quiere anular.');
  end if;
  if v_reason is null or char_length(v_reason) not between c_reason_min and c_reason_max then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe el motivo (de 3 a 300 caracteres).');
  end if;

  select * into v_p from public.purchases where id = p_purchase_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'La compra ya no existe.');
  end if;
  if v_p.voided_at is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Esa compra ya está anulada.');
  end if;

  if v_p.scope = 'restaurante' and v_p.stock_applied is true and v_p.inventory_item_id is not null then
    select quantity into v_stock from public.inventory_items where id = v_p.inventory_item_id for update;
    if found then
      -- Si parte del insumo ya se usó, el stock no baja de cero. Sale como una
      -- compra en negativo (F-51): no es costo ni merma, es deshacer la entrada.
      v_short := v_stock < v_p.quantity;
      if least(v_stock, v_p.quantity) > 0 then
        v_move := public.inventory_apply(v_p.inventory_item_id, 'compra', -least(v_stock, v_p.quantity), null, null,
                    v_p.id, 'Compra anulada: ' || left(v_p.item_name, 80), now());
        if coalesce(v_move->>'ok', 'false') <> 'true' then
          raise exception 'inventory_apply: %', v_move->>'message';
        end if;
      end if;
      v_adjusted := true;
    end if;
  end if;

  update public.purchases set voided_at = now(), voided_by = auth.uid(), void_reason = v_reason
   where id = p_purchase_id;
  insert into public.audit_log (tenant_id, actor, action, target_type, target_id, detail)
  values (public.current_tenant_id(), auth.uid(), 'purchases.voided', 'purchases', p_purchase_id::text,
          jsonb_build_object('name', left(v_p.item_name, 120), 'quantity', v_p.quantity, 'unit', v_p.unit,
                             'total', v_p.total, 'scope', v_p.scope, 'stock_adjusted', v_adjusted,
                             'reason', v_reason));

  v_message := case
    when v_short then 'Compra anulada. Parte de ese insumo ya se había usado: el stock quedó en 0.'
    when v_adjusted then 'Compra anulada y stock devuelto.'
    when v_p.scope = 'restaurante' and v_p.stock_applied is null
      then 'Compra anulada. Es anterior al control de stock por compra: revisa a mano el inventario de ese insumo.'
    else 'Compra anulada.'
  end;
  return jsonb_build_object('ok', true, 'stock_adjusted', v_adjusted, 'stock_short', v_short, 'message', v_message);
exception when others then
  raise warning 'void_purchase falló: % / %', sqlstate, sqlerrm;
  return jsonb_build_object('ok', false, 'error', 'internal_error', 'message', 'No se pudo anular la compra.');
end;
$fn$;
revoke all on function public.void_purchase(uuid, text) from public, anon;
grant execute on function public.void_purchase(uuid, text) to authenticated;
comment on function public.void_purchase(uuid, text) is
  'R6b-2: anula una compra con su motivo (no se borra): devuelve su stock como compra en negativo (F-51), sale de Finanzas y el motor contable la revierte. Solo admin; deja «purchases.voided» en la bitácora.';

-- Lo anulado no cuenta: las lecturas de compras de Finanzas y Contabilidad.
create or replace function public.daily_points(p_from date, p_to date)
returns table (day date, revenue numeric, collected numeric, purchases numeric, orders_count integer)
language sql stable security definer
set search_path = public
as $$
  with days as (
    select d::date as day from generate_series(p_from, p_to, interval '1 day') d
  ),
  o as (
    select (created_at at time zone 'America/Guayaquil')::date as day,
           sum(total) as revenue,
           sum(total) filter (where payment_status = 'pagada') as collected,
           count(*)::int as n
    from public.orders
    where status <> 'cancelada'
      and created_at >= (p_from::timestamp at time zone 'America/Guayaquil')
      and created_at <  ((p_to + 1)::timestamp at time zone 'America/Guayaquil')
    group by 1
  ),
  p as (
    select (purchased_at at time zone 'America/Guayaquil')::date as day, sum(total) as purchases
    from public.purchases
    where scope = 'restaurante' and voided_at is null
      and purchased_at >= (p_from::timestamp at time zone 'America/Guayaquil')
      and purchased_at <  ((p_to + 1)::timestamp at time zone 'America/Guayaquil')
    group by 1
  )
  select days.day,
         coalesce(o.revenue, 0), coalesce(o.collected, 0), coalesce(p.purchases, 0), coalesce(o.n, 0)
  from days
  left join o on o.day = days.day
  left join p on p.day = days.day
  where public.is_admin()
  order by days.day;
$$;
revoke all on function public.daily_points(date, date) from public, anon;
grant execute on function public.daily_points(date, date) to authenticated;
create or replace function public.household_purchase_totals(p_from date, p_to date)
returns table (day date, total numeric)
language sql stable security definer
set search_path = public
as $$
  select (purchased_at at time zone 'America/Guayaquil')::date as day, sum(total) as total
  from public.purchases
  where public.is_admin()
    and scope = 'hogar' and voided_at is null
    and purchased_at >= (p_from::timestamp at time zone 'America/Guayaquil')
    and purchased_at <  ((p_to + 1)::timestamp at time zone 'America/Guayaquil')
  group by 1
  order by 1;
$$;
revoke all on function public.household_purchase_totals(date, date) from public, anon;
grant execute on function public.household_purchase_totals(date, date) to authenticated;
create or replace function public.finance_day_detail(p_day date)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_from timestamptz;
  v_to   timestamptz;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador ve el detalle de un día.');
  end if;
  if p_day is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Falta el día.');
  end if;
  v_from := p_day::timestamp at time zone 'America/Guayaquil';
  v_to := (p_day + 1)::timestamp at time zone 'America/Guayaquil';
  return jsonb_build_object(
    'ok', true,
    -- Sin teléfono, dirección, factura ni alergias: no hacen falta para cuadrar el día.
    'orders', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', id, 'created_at', created_at, 'customer_name', customer_name,
               'table_number', table_number, 'order_type', order_type,
               'payment_status', payment_status, 'payment_method', payment_method,
               'status', status, 'total', total) order by created_at)
        from public.orders
       where status <> 'cancelada' and created_at >= v_from and created_at < v_to
    ), '[]'::jsonb),
    'purchases', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', id, 'item_name', item_name, 'quantity', quantity, 'unit', unit,
               'total', total, 'purchased_at', purchased_at) order by purchased_at)
        from public.purchases
       where scope = 'restaurante' and voided_at is null and purchased_at >= v_from and purchased_at < v_to
    ), '[]'::jsonb)
  );
end $$;
create or replace function public.finance_range_breakdown(p_from date, p_to date)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  -- Igual que MAX_RANGE_DAYS de lib/validation.ts: 400 días contando ambos extremos.
  c_max_days constant int := 400;
  v_from timestamptz;
  v_to   timestamptz;
  v_out  jsonb;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador ve el desglose de Finanzas.');
  end if;
  if p_from is null or p_to is null or p_from > p_to or p_to - p_from + 1 > c_max_days then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El rango de fechas no es válido (máximo 400 días).');
  end if;
  v_from := p_from::timestamp at time zone 'America/Guayaquil';
  v_to := (p_to + 1)::timestamp at time zone 'America/Guayaquil';
  with o as (
    select order_type::text as type, coalesce(payment_method::text, 'pendiente') as payment, total
      from public.orders
     where status <> 'cancelada' and created_at >= v_from and created_at < v_to
  ),
  p as (
    select total from public.purchases
     where scope = 'restaurante' and voided_at is null and purchased_at >= v_from and purchased_at < v_to
  )
  select jsonb_build_object(
    'ok', true,
    'revenue', coalesce((select sum(total) from o), 0),
    'orders', (select count(*) from o),
    'by_type', coalesce((
      select jsonb_agg(jsonb_build_object('key', type, 'orders', n, 'total', t) order by t desc)
        from (select type, count(*) as n, sum(total) as t from o group by type) g
    ), '[]'::jsonb),
    'by_payment', coalesce((
      select jsonb_agg(jsonb_build_object('key', payment, 'orders', n, 'total', t) order by t desc)
        from (select payment, count(*) as n, sum(total) as t from o group by payment) g
    ), '[]'::jsonb),
    'stock', coalesce((select sum(total) from p), 0),
    'purchases', (select count(*) from p)
  ) into v_out;
  return v_out;
end $$;
create or replace function public.finance_cashflow(p_from date, p_to date)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_max_days   constant int := 400;
  c_trend_days constant int := 28;
  c_horizon    constant int := 30;
  v_guard jsonb := public.finance_guard();
  v_tf timestamptz;
  v_tt timestamptz;
  v_today date := (now() at time zone 'America/Guayaquil')::date;
  v_days jsonb;
  v_receivable numeric;
  v_payable numeric;
  v_trend numeric;
begin
  if v_guard is not null then return v_guard; end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from + 1 > c_max_days then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El rango de fechas no es válido (máximo 400 días).');
  end if;
  v_tf := p_from::timestamp at time zone 'America/Guayaquil';
  v_tt := (p_to + 1)::timestamp at time zone 'America/Guayaquil';
  with days as (
    select g::date as day from generate_series(p_from::timestamp, p_to::timestamp, interval '1 day') g
  ),
  inflow as (
    select (coalesce(o.paid_at, o.created_at) at time zone 'America/Guayaquil')::date as day,
           coalesce(o.payment_method::text, 'otro') as method, sum(o.total) as amount
      from public.orders o
     where o.status <> 'cancelada' and o.payment_status = 'pagada'
       and coalesce(o.paid_at, o.created_at) >= v_tf and coalesce(o.paid_at, o.created_at) < v_tt
     group by 1, 2
  ),
  purchases as (
    select (pu.purchased_at at time zone 'America/Guayaquil')::date as day, sum(pu.total) as amount
      from public.purchases pu
     where pu.scope = 'restaurante' and pu.voided_at is null and pu.purchased_at >= v_tf and pu.purchased_at < v_tt
     group by 1
  ),
  expenses as (
    select d.day, sum(public.expense_amount_between(e.id, d.day, d.day)) as amount
      from days d cross join public.expenses e
     where e.scope = 'restaurante'
     group by d.day
  ),
  drivers as (
    select (dl.driver_paid_at at time zone 'America/Guayaquil')::date as day, sum(dl.driver_cost) as amount
      from public.order_delivery dl
     where dl.driver_paid_at >= v_tf and dl.driver_paid_at < v_tt
     group by 1
  ),
  rows_ as (
    select d.day,
      coalesce((select jsonb_object_agg(i.method, round(i.amount, 2)) from inflow i where i.day = d.day), '{}'::jsonb) as by_method,
      coalesce((select sum(i.amount) from inflow i where i.day = d.day), 0) as inflow,
      coalesce((select pu.amount from purchases pu where pu.day = d.day), 0) as purchases,
      coalesce((select ex.amount from expenses ex where ex.day = d.day), 0) as expenses,
      coalesce((select dr.amount from drivers dr where dr.day = d.day), 0) as drivers
    from days d
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'day', x.day, 'by_method', x.by_method, 'inflow', round(x.inflow, 2),
           'purchases', round(x.purchases, 2), 'expenses', round(x.expenses, 2), 'drivers', round(x.drivers, 2),
           'outflow', round(x.purchases + x.expenses + x.drivers, 2),
           'net', round(x.inflow - x.purchases - x.expenses - x.drivers, 2),
           'balance', round(x.balance, 2)
         ) order by x.day), '[]'::jsonb)
    into v_days
    from (select r.*, sum(r.inflow - r.purchases - r.expenses - r.drivers) over (order by r.day) as balance
            from rows_ r) x;
  -- Por cobrar: pedidos vivos sin cobrar (transferencias por verificar).
  select coalesce(round(sum(o.total), 2), 0) into v_receivable
    from public.orders o where o.status <> 'cancelada' and o.payment_status <> 'pagada';
  -- Por pagar a 30 días: los gastos del restaurante que vencen y los motorizados sin pagar.
  select coalesce(round(sum(public.expense_amount_between(e.id, v_today + 1, v_today + c_horizon)), 2), 0)
    + coalesce((select round(sum(dl.driver_cost), 2) from public.order_delivery dl
                 where dl.dispatched_at is not null and dl.driver_paid_at is null and dl.driver_cost > 0), 0)
    into v_payable
    from public.expenses e where e.scope = 'restaurante';
  -- El ritmo: el neto diario promedio de los últimos 28 días del rango.
  select coalesce(avg((r->>'net')::numeric), 0) into v_trend
    from (select r from jsonb_array_elements(v_days) r order by (r->>'day') desc limit c_trend_days) x;
  return jsonb_build_object('ok', true, 'from', p_from, 'to', p_to, 'data', v_days,
    'inflow', (select coalesce(round(sum((r->>'inflow')::numeric), 2), 0) from jsonb_array_elements(v_days) r),
    'outflow', (select coalesce(round(sum((r->>'outflow')::numeric), 2), 0) from jsonb_array_elements(v_days) r),
    'net', (select coalesce(round(sum((r->>'net')::numeric), 2), 0) from jsonb_array_elements(v_days) r),
    'receivable', v_receivable, 'payable_30', v_payable,
    'daily_trend', round(v_trend, 2),
    'projected_30', round(v_trend * c_horizon + v_receivable - v_payable, 2));
end $$;
create or replace function public.finance_household(p_from date, p_to date)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_guard jsonb := public.finance_guard();
  v_err   text := public.finance_months_error(p_from, p_to);
  v_pnl   jsonb;
  v_rows  jsonb;
begin
  if v_guard is not null then return v_guard; end if;
  if v_err is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', v_err);
  end if;
  v_pnl := public.finance_pnl(p_from, p_to);
  if v_pnl->>'ok' is distinct from 'true' then return v_pnl; end if;
  select coalesce(jsonb_agg(jsonb_build_object(
           'month', m->>'month',
           'operating_result', (m->>'operating_result')::numeric,
           'household_expenses', x.exp, 'household_purchases', x.pur,
           'household_total', round(x.exp + x.pur, 2),
           'after_household', round((m->>'operating_result')::numeric - x.exp - x.pur, 2)
         ) order by m->>'month'), '[]'::jsonb)
    into v_rows
    from jsonb_array_elements(v_pnl->'months') m
    cross join lateral (
      select coalesce(round(sum(public.expense_amount_between(e.id, to_date(m->>'month', 'YYYY-MM'),
               (to_date(m->>'month', 'YYYY-MM') + interval '1 month - 1 day')::date)), 2), 0) as exp
        from public.expenses e where e.scope = 'hogar') h1
    cross join lateral (
      select coalesce(round(sum(pu.total), 2), 0) as pur from public.purchases pu
       where pu.scope = 'hogar' and pu.voided_at is null
         and pu.purchased_at >= (to_date(m->>'month', 'YYYY-MM')::timestamp at time zone 'America/Guayaquil')
         and pu.purchased_at <  ((to_date(m->>'month', 'YYYY-MM') + interval '1 month')::timestamp at time zone 'America/Guayaquil')) h2
    cross join lateral (select h1.exp, h2.pur) x;
  return jsonb_build_object('ok', true, 'from', p_from, 'to', p_to, 'months', v_rows);
end $$;
create or replace function public.finance_pnl(p_from date, p_to date)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_guard jsonb := public.finance_guard();
  v_err   text := public.finance_months_error(p_from, p_to);
  v_months jsonb;
begin
  if v_guard is not null then return v_guard; end if;
  if v_err is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', v_err);
  end if;
  with months as (
    select g::date as m_start, (g + interval '1 month - 1 day')::date as m_end
      from generate_series(date_trunc('month', p_from::timestamp), date_trunc('month', p_to::timestamp), interval '1 month') g
  ),
  per as (
    select m.m_start, m.m_end,
      m.m_start::timestamp at time zone 'America/Guayaquil' as tf,
      (m.m_end + 1)::timestamp at time zone 'America/Guayaquil' as tt
    from months m
  ),
  calc as (
    select p.m_start, p.m_end,
      (select coalesce(jsonb_object_agg(x.t, x.s), '{}'::jsonb) from (
         select o.order_type::text as t, round(sum(o.total - coalesce(o.delivery_fee, 0)), 2) as s
           from public.orders o where o.status <> 'cancelada' and public.order_sale_at(o) >= p.tf and public.order_sale_at(o) < p.tt
          group by o.order_type) x) as by_channel,
      (select coalesce(round(sum(o.total), 2), 0) from public.orders o
         where o.status <> 'cancelada' and public.order_sale_at(o) >= p.tf and public.order_sale_at(o) < p.tt) as gross,
      (select count(*) from public.orders o
         where o.status <> 'cancelada' and public.order_sale_at(o) >= p.tf and public.order_sale_at(o) < p.tt) as orders,
      (select coalesce(round(sum(o.delivery_fee), 2), 0) from public.orders o
         where o.status <> 'cancelada' and public.order_sale_at(o) >= p.tf and public.order_sale_at(o) < p.tt) as delivery_income,
      (select coalesce(round(sum(v.tax), 2), 0) from public.finance_vat_between(p.m_start, p.m_end) v) as vat,
      (select coalesce(round(-sum(m.total_cost), 2), 0) from public.inventory_movements m
         where m.kind in ('venta', 'devolucion') and m.at >= p.tf and m.at < p.tt) as cogs,
      (select coalesce(round(-sum(m.total_cost), 2), 0) from public.inventory_movements m
         where m.kind = 'merma' and m.at >= p.tf and m.at < p.tt) as waste,
      (select coalesce(round(-sum(m.total_cost), 2), 0) from public.inventory_movements m
         where m.kind = 'ajuste' and m.at >= p.tf and m.at < p.tt) as adjustments,
      -- P5: las cortesías, aparte (al costo de sus insumos).
      (select coalesce(round(-sum(m.total_cost), 2), 0) from public.inventory_movements m
         where m.kind = 'cortesia' and m.at >= p.tf and m.at < p.tt) as courtesies,
      (select coalesce(jsonb_agg(jsonb_build_object('name', x.name, 'amount', x.amt) order by x.amt desc), '[]'::jsonb) from (
         select e.name, public.expense_amount_between(e.id, p.m_start, p.m_end) as amt
           from public.expenses e where e.scope = 'restaurante') x where x.amt > 0) as expenses,
      (select coalesce(round(sum(public.expense_amount_between(e.id, p.m_start, p.m_end)), 2), 0)
         from public.expenses e where e.scope = 'restaurante') as expenses_total,
      (select coalesce(round(sum(pu.total), 2), 0) from public.purchases pu
         where pu.scope = 'restaurante' and pu.stock_applied is not true and pu.voided_at is null
           and pu.purchased_at >= p.tf and pu.purchased_at < p.tt) as purchases_expensed,
      (select coalesce(round(sum(d.driver_cost), 2), 0) from public.order_delivery d
         where d.dispatched_at >= p.tf and d.dispatched_at < p.tt) as delivery_cost
    from per p
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'month', to_char(c.m_start, 'YYYY-MM'),
           'orders', c.orders,
           'by_channel', c.by_channel,
           'gross_sales', c.gross,
           'delivery_income', c.delivery_income,
           'vat', c.vat,
           'net_sales', round(c.gross - c.vat, 2),
           'cogs', c.cogs,
           'gross_margin', round(c.gross - c.vat - c.cogs, 2),
           'gross_margin_pct', case when c.gross - c.vat > 0 then round((c.gross - c.vat - c.cogs) / (c.gross - c.vat) * 100, 1) else null end,
           'expenses', c.expenses,
           'expenses_total', c.expenses_total,
           'purchases_expensed', c.purchases_expensed,
           'waste', c.waste,
           'adjustments', c.adjustments,
           'courtesies', c.courtesies,
           'delivery_cost', c.delivery_cost,
           'operating_total', round(c.expenses_total + c.purchases_expensed + c.waste + c.adjustments + c.courtesies + c.delivery_cost, 2),
           'operating_result', round(c.gross - c.vat - c.cogs - c.expenses_total - c.purchases_expensed - c.waste - c.adjustments - c.courtesies - c.delivery_cost, 2)
         ) order by c.m_start), '[]'::jsonb)
    into v_months
    from calc c;
  return jsonb_build_object('ok', true, 'from', p_from, 'to', p_to, 'months', v_months);
end $$;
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
    'cash_movements', coalesce((select jsonb_agg(x.j order by x.k, x.at desc) from (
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
    'purchases', coalesce((select jsonb_agg(x.j order by x.k, x.at desc) from (
        select (public.acct_source_account('purchase', p.id) is null) as k, p.purchased_at as at,
               jsonb_build_object('id', p.id, 'item', p.item_name, 'total', p.total, 'at', p.purchased_at,
                                  'inventory_item_id', p.inventory_item_id,
                                  'account_id', public.acct_source_account('purchase', p.id)) as j
          from public.purchases p
         where p.scope = 'restaurante' and p.voided_at is null and p.purchased_at >= v_since
         order by 1 desc, 2 desc limit c_max) x), '[]'::jsonb));
end $$;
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
    'unmapped_roles', coalesce((select jsonb_agg(r.key order by r.sort_order) from public.ledger_roles r
                                 where not exists (select 1 from public.ledger_role_accounts m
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
create or replace function public.acct_purchase_target(p_id uuid)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_p      public.purchases%rowtype;
  v_branch uuid := public.default_branch_id();
  v_entity uuid := (select b.legal_entity_id from public.branches b where b.id = public.default_branch_id());
  v_method text;
  v_class  uuid;
  v_key    text;
  v_lines  jsonb := '[]'::jsonb;
begin
  select * into v_p from public.purchases where id = p_id;
  -- R6b-2: una compra anulada es como una borrada: si quedó en los libros,
  -- acct_source_target la revierte con lo guardado.
  if not found or v_p.voided_at is not null then
    return null;
  end if;
  v_method := coalesce(
    (select sp.state->>'method' from public.journal_source_postings sp
       join public.journal_entries e on e.id = sp.entry_id and e.status = 'posted'
      where sp.source_type = 'purchase' and sp.source_id = p_id::text order by sp.revision limit 1),
    (select inventory_method from public.accounting_settings where tenant_id = public.current_tenant_id()),
    'periodic');
  v_class := public.acct_source_account('purchase', p_id);
  v_key := case when v_class is not null then 'account:' || v_class
                when v_method = 'perpetual' and v_p.inventory_item_id is not null then 'food_inventory'
                else 'cost_of_sales_food' end;
  if v_p.scope = 'restaurante' and coalesce(v_p.total, 0) > 0 then
    v_lines := jsonb_build_array(
      jsonb_build_object('key', v_key, 'branch_id', v_branch, 'amt', v_p.total),
      jsonb_build_object('key', 'purchases_clearing', 'branch_id', v_branch, 'amt', -v_p.total));
  end if;
  return jsonb_build_object('entity', v_entity, 'branch', v_branch, 'family', 'purchases', 'group', 'purchases:' || v_branch,
    'memo', 'Compras del restaurante del {date}',
    'date', (v_p.purchased_at at time zone 'America/Guayaquil')::date, 'change_date', null,
    'lines', v_lines,
    'state', jsonb_build_object('item', left(v_p.item_name, 140), 'total', v_p.total, 'method', v_method));
end $$;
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
  select string_agg(r.key, ', ' order by r.sort_order) into v_missing from public.ledger_roles r
   where not exists (select 1 from public.ledger_role_accounts m where m.tenant_id = v_tenant and m.role = r.key);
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
      union select 'cash_movement', m.id::text from public.cash_movements m
       where m.tenant_id = v_tenant
         and ((m.created_at >= v_tf and m.created_at < v_tt) or (m.approved_at >= v_tf and m.approved_at < v_tt)
              or (m.rejected_at >= v_tf and m.rejected_at < v_tt))
      union select 'cash_close', s.id::text from public.cash_sessions s
       where s.tenant_id = v_tenant and s.status = 'closed' and s.closed_at >= v_tf and s.closed_at < v_tt
      union select 'purchase', p.id::text from public.purchases p
       where (p.purchased_at >= v_tf and p.purchased_at < v_tt) or (p.created_at >= v_tf and p.created_at < v_tt)
      union select 'expense', e.id::text || ':' || to_char(mo.m, 'YYYY-MM') from public.expenses e cross join months mo
       where e.scope = 'restaurante' and e.start_date <= (mo.m + interval '1 month')::date - 1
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
      -- Lo borrado (o la compra anulada, R6b-2) que quedó en los libros se
      -- revierte con lo guardado.
      union select sp.source_type, sp.source_id from public.journal_source_postings sp
       where sp.tenant_id = v_tenant
         and ((sp.source_type = 'order' and not exists (select 1 from public.orders o where o.id = public.try_uuid(sp.source_id)))
              or (sp.source_type = 'driver_cost'
                  and not exists (select 1 from public.order_delivery d where d.order_id = public.try_uuid(sp.source_id)))
              or (sp.source_type = 'purchase'
                  and not exists (select 1 from public.purchases p where p.id = public.try_uuid(sp.source_id)
                                                                      and p.voided_at is null))
              or (sp.source_type = 'cash_movement'
                  and not exists (select 1 from public.cash_movements m where m.id = public.try_uuid(sp.source_id))))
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
revoke all on function public.finance_day_detail(date) from public, anon;
grant execute on function public.finance_day_detail(date) to authenticated;
revoke all on function public.finance_range_breakdown(date, date) from public, anon;
grant execute on function public.finance_range_breakdown(date, date) to authenticated;
revoke all on function public.finance_cashflow(date, date) from public, anon;
grant execute on function public.finance_cashflow(date, date) to authenticated;
revoke all on function public.finance_household(date, date) from public, anon;
grant execute on function public.finance_household(date, date) to authenticated;
revoke all on function public.finance_pnl(date, date) from public, anon;
grant execute on function public.finance_pnl(date, date) to authenticated;
revoke all on function public.acct_classification_list() from public, anon;
grant execute on function public.acct_classification_list() to authenticated;
revoke all on function public.acct_overview() from public, anon;
grant execute on function public.acct_overview() to authenticated;
revoke all on function public.acct_purchase_target(uuid) from public, anon, authenticated;
revoke all on function public.acct_generate_core(date, date, text, int) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 3. Competidores: archivar
-- ---------------------------------------------------------------------
alter table public.competitors add column if not exists archived_at timestamptz;
comment on column public.competitors.archived_at is
  'R6b-2: archivado: deja de seguirse y de verse en el tablero; sus publicaciones se guardan. Se restaura desde Marketing → Competencia.';
revoke delete on public.competitors from anon, authenticated;

create or replace function public.competitor_archive_guard()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if new.archived_at is not null then
    -- La fecha es la de la base y no se reescribe; archivado no se sigue.
    new.archived_at := case when tg_op = 'INSERT' or old.archived_at is null then now()
                            else old.archived_at end;
    new.active := false;
  end if;
  return new;
end $$;
revoke all on function public.competitor_archive_guard() from public, anon, authenticated;
drop trigger if exists trg_competitor_archive_guard on public.competitors;
create trigger trg_competitor_archive_guard
  before insert or update of archived_at, active on public.competitors
  for each row execute function public.competitor_archive_guard();

-- El tablero no muestra lo archivado (la recolección ya solo toma las activas).
create or replace function public.competitor_board_rows(p_from date, p_to date)
returns table (
  id uuid, competitor_id uuid, competitor text, platform text, is_own boolean,
  url text, post_type text, published_at timestamptz, views integer, likes integer,
  comments integer, shares integer, saves integer, topic text, hook_type text, tone text,
  engagement numeric, baseline_mean numeric, baseline_sd numeric, baseline_n integer,
  is_outlier boolean
)
language sql stable security definer
set search_path = public
as $$
  with scored as (
    select p.*, c.name as competitor, c.platform, c.is_own,
           public.post_engagement(c.platform, p.views, p.likes, p.comments, p.shares, p.saves) as engagement
      from public.competitor_posts p
      join public.competitors c on c.id = p.competitor_id
     where p.tenant_id = public.current_tenant_id() and c.archived_at is null
  ),
  baseline as (
    select s.competitor_id,
           avg(s.engagement) as mean,
           stddev_samp(s.engagement) as sd,
           count(*)::integer as n
      from scored s
     where (s.published_at at time zone 'America/Guayaquil')::date
           between p_to - 55 and p_to
     group by s.competitor_id
  )
  select s.id, s.competitor_id, s.competitor, s.platform, s.is_own, s.url, s.post_type,
         s.published_at, s.views, s.likes, s.comments, s.shares, s.saves, s.topic,
         s.hook_type, s.tone, s.engagement,
         round(b.mean, 2), round(b.sd, 2), coalesce(b.n, 0),
         case when coalesce(b.n, 0) < 5 or b.sd is null then null
              else s.engagement > b.mean + 2 * b.sd end
    from scored s
    left join baseline b on b.competitor_id = s.competitor_id
   where (s.published_at at time zone 'America/Guayaquil')::date between p_from and p_to
   order by s.comments desc, s.published_at desc
   limit 500;
$$;
revoke all on function public.competitor_board_rows(date, date) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 4. Consultas guardadas: archivar
-- ---------------------------------------------------------------------
alter table public.mkt_saved_queries add column if not exists archived_at timestamptz;
comment on column public.mkt_saved_queries.archived_at is
  'R6b-2: archivada (no se ve en la lista; se restaura). Las consultas no se borran.';
revoke delete on public.mkt_saved_queries from anon, authenticated;
drop policy if exists mkt_saved_queries_admin_delete on public.mkt_saved_queries;

create or replace function public.mkt_archive_query(p_id uuid, p_archived boolean)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_max_saved constant int := 50;
  v_q public.mkt_saved_queries%rowtype;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el administrador archiva consultas.');
  end if;
  if p_id is null or p_archived is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Falta la consulta.');
  end if;
  select * into v_q from public.mkt_saved_queries
   where id = p_id and tenant_id = public.current_tenant_id() for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'La consulta ya no existe.');
  end if;
  if not p_archived and v_q.archived_at is not null
     and (select count(*) from public.mkt_saved_queries
           where tenant_id = public.current_tenant_id() and archived_at is null) >= c_max_saved then
    return jsonb_build_object('ok', false, 'error', 'too_many',
      'message', 'Como mucho 50 consultas guardadas. Archiva alguna para restaurar esta.');
  end if;
  update public.mkt_saved_queries
     set archived_at = case when p_archived then coalesce(v_q.archived_at, now()) end
   where id = p_id;
  return jsonb_build_object('ok', true);
exception when others then
  raise warning 'mkt_archive_query falló: % / %', sqlstate, sqlerrm;
  return jsonb_build_object('ok', false, 'error', 'internal_error', 'message', 'No se pudo archivar la consulta.');
end $$;
revoke all on function public.mkt_archive_query(uuid, boolean) from public, anon;
grant execute on function public.mkt_archive_query(uuid, boolean) to authenticated;
comment on function public.mkt_archive_query(uuid, boolean) is
  'R6b-2: archiva o restaura una consulta guardada del explorador (no se borran). Solo admin.';

-- mkt_save_query: el tope de 50 cuenta solo las vigentes, y el nombre de una
-- archivada sigue ocupado (se dice dónde está).
create or replace function public.mkt_save_query(
  p_name text, p_from text, p_to text, p_dimensions text[], p_metrics text[], p_filters jsonb default '{}'::jsonb
)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_max_saved constant int := 50;
  v_name text := nullif(trim(coalesce(p_name, '')), '');
  f      jsonb := coalesce(p_filters, '{}'::jsonb);
  v_err  text;
  v_from date;
  v_to   date;
  v_id   uuid;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el administrador guarda consultas.');
  end if;
  if v_name is null or char_length(v_name) > 80 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El nombre de la consulta va de 1 a 80 caracteres.');
  end if;
  if nullif(p_from, '') is not null or nullif(p_to, '') is not null then
    v_err := public.mkt_filters_error(p_from, p_to, f);
    if v_err is not null then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', v_err);
    end if;
    v_from := p_from::date;
    v_to   := p_to::date;
  else
    -- Solo los filtros: las fechas de hoy valen para validar la forma.
    v_err := public.mkt_filters_error(to_char(current_date, 'YYYY-MM-DD'), to_char(current_date, 'YYYY-MM-DD'), f);
    if v_err is not null then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', v_err);
    end if;
  end if;
  v_err := public.mkt_explore_error(p_dimensions, p_metrics);
  if v_err is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', v_err);
  end if;
  if (select count(*) from public.mkt_saved_queries
       where tenant_id = public.current_tenant_id() and archived_at is null) >= c_max_saved then
    return jsonb_build_object('ok', false, 'error', 'too_many',
      'message', 'Como mucho 50 consultas guardadas. Archiva alguna para guardar otra.');
  end if;
  if exists (
    select 1 from public.mkt_saved_queries
    where tenant_id = public.current_tenant_id() and lower(name) = lower(v_name)
  ) then
    return jsonb_build_object('ok', false, 'error', 'duplicate_name',
      'message', case when exists (select 1 from public.mkt_saved_queries
                                   where tenant_id = public.current_tenant_id() and lower(name) = lower(v_name)
                                     and archived_at is not null)
                      then 'Ya hay una consulta archivada con ese nombre: restáurala desde «Archivadas» o usa otro nombre.'
                      else 'Ya hay una consulta con ese nombre.' end);
  end if;

  insert into public.mkt_saved_queries (name, date_from, date_to, dimensions, metrics, filters, created_by)
  values (v_name, v_from, v_to, p_dimensions, p_metrics, f, auth.uid())
  returning id into v_id;

  return jsonb_build_object('ok', true, 'id', v_id);
exception when others then
  raise warning 'mkt_save_query falló: % / %', sqlstate, sqlerrm;
  return jsonb_build_object('ok', false, 'error', 'internal_error',
    'message', 'No se pudo guardar la consulta.');
end $$;
revoke all on function public.mkt_save_query(text, text, text, text[], text[], jsonb) from public, anon;
grant execute on function public.mkt_save_query(text, text, text, text[], text[], jsonb) to authenticated;
