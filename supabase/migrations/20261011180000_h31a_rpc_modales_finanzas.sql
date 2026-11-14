-- =====================================================================
-- H31a · RPC de los modales de Finanzas (docs/21 H31a, docs/05)
-- Expand: los dos modales dejan de leer filas en el navegador (con el tope
-- de PostgREST y un .limit(500) que recortaba los ingresos de un rango
-- largo) y piden los números agregados a Postgres, con la misma definición
-- que `daily_points` (pedidos no cancelados por fecha de Ecuador; compras del
-- restaurante, sin el hogar):
--   finance_range_breakdown(from, to)  ingresos, cantidad y reparto por tipo y
--                                      por forma de pago; compras de stock.
--   finance_day_detail(day)            los pedidos y las compras de un día,
--                                      sin datos de contacto ni de factura.
-- Solo admin; {ok:false, error, message} ante cualquier rechazo.
-- Idempotente y no destructiva.
-- =====================================================================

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
     where scope = 'restaurante' and purchased_at >= v_from and purchased_at < v_to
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
revoke all on function public.finance_range_breakdown(date, date) from public, anon;
grant execute on function public.finance_range_breakdown(date, date) to authenticated;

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
       where scope = 'restaurante' and purchased_at >= v_from and purchased_at < v_to
    ), '[]'::jsonb)
  );
end $$;
revoke all on function public.finance_day_detail(date) from public, anon;
grant execute on function public.finance_day_detail(date) to authenticated;
