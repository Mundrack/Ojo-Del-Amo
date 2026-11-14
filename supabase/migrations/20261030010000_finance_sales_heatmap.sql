-- =====================================================================
-- «Cuándo vendo»: el mapa de calor de ventas de Finanzas (D49; pedido 5b
-- del dueño, 28-oct: «mapa de calor en Finanzas»)
-- =====================================================================
-- El único mapa día × hora era Marketing → Días y horas (mkt_sales_heatmap,
-- 20261016080000): solo el dueño (is_admin), en unidades y pedidos, por la
-- hora en que se creó el pedido (created_at) y con el canal deducido de
-- created_by. Finanzas cuenta distinto desde F-211 y D50: lo vendido sin el
-- 10 % de servicio (order_net_sale) por la fecha y la hora de la venta
-- (order_sale_at: una reserva, a la hora reservada), y lo ve también quien
-- tiene finance.view. Un mapa de Finanzas con otra cifra que el Resumen y
-- el Diario volvería a abrir la clase de falla de F-211 y F-260.
--
-- finance_sales_heatmap(p_from, p_to, p_filters):
-- - la guardia de finance_pnl (finance_guard: el dueño o finance.view);
-- - valida antes de castear (S4): fechas AAAA-MM-DD, el orden, hasta 400
--   días contando los dos extremos (MAX_RANGE_DAYS de lib/validation.ts) y
--   solo los filtros branch_id (una sucursal de este negocio), order_type
--   (el enum) y channel (la columna orders.channel de G02); si no,
--   {ok:false, error:'invalid_input', message};
-- - celdas día de la semana (Quito; 0 = domingo, como business_hours) ×
--   hora, con revenue (Σ order_net_sale), orders, avg_ticket, weeks (cuántas
--   veces cae ese día de la semana en el rango) y per_week, de los pedidos no
--   cancelados cuya order_sale_at cae en la misma ventana de días de Quito
--   que daily_points: la suma de las celdas es la de daily_points.revenue del
--   rango (la suite lo exige);
-- - hours {from, to, source}: el eje que sugiere el horario del negocio
--   (business_hours sin los días cerrados; un cierre pasada la medianoche
--   llega a las 23; sin horario, el día entero). La pantalla lo ensancha si
--   hubo ventas fuera de él: nunca se esconde una venta;
-- - branches [{id, name}]: las sucursales para el filtro (la tabla solo la
--   lee el dueño por RLS), sin las planificadas.
--
-- Idempotente y no destructiva: un create or replace con sus permisos; no
-- cambia datos.
-- =====================================================================

create or replace function public.finance_sales_heatmap(p_from text, p_to text, p_filters jsonb default '{}'::jsonb)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_guard    jsonb := public.finance_guard();
  f          jsonb := coalesce(p_filters, '{}'::jsonb);
  k          text;
  v_from     date;
  v_to       date;
  v_branch   uuid;
  v_tf       timestamptz;
  v_tt       timestamptz;
  v_weekdays jsonb;
  v_cells    jsonb;
  v_hours    jsonb;
  v_branches jsonb;
  v_revenue  numeric;
  v_orders   integer;
begin
  -- La guardia de finance_pnl: el dueño o finance.view.
  if v_guard is not null then
    return v_guard;
  end if;

  -- Validar antes de castear (S4).
  v_from := public.try_date(p_from);
  v_to   := public.try_date(p_to);
  if v_from is null or v_to is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Las fechas deben tener el formato AAAA-MM-DD.');
  end if;
  if v_to < v_from then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'La fecha final no puede ser anterior a la inicial.');
  end if;
  -- MAX_RANGE_DAYS (lib/validation.ts): 400 días contando los dos extremos.
  if v_to - v_from + 1 > 400 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El rango no puede pasar de 400 días.');
  end if;
  if jsonb_typeof(f) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Los filtros no tienen el formato esperado.');
  end if;
  for k in select jsonb_object_keys(f) loop
    if k not in ('branch_id', 'order_type', 'channel') then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'Filtro desconocido: ' || left(k, 40));
    end if;
  end loop;
  if f->>'branch_id' is not null then
    v_branch := public.try_uuid(f->>'branch_id');
    if v_branch is null or not exists (
         select 1 from public.branches b
          where b.id = v_branch and b.tenant_id = public.current_tenant_id()) then
      return jsonb_build_object('ok', false, 'error', 'invalid_input',
        'message', 'La sucursal no es válida.');
    end if;
  end if;
  if f->>'order_type' is not null
     and f->>'order_type' not in ('restaurante', 'domicilio', 'reserva', 'para_llevar') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El tipo de pedido no es válido.');
  end if;
  -- Los cuatro canales del CHECK de orders.channel (G02).
  if f->>'channel' is not null
     and f->>'channel' not in ('dine_in', 'takeaway', 'delivery', 'web') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El canal no es válido.');
  end if;

  -- La misma ventana de días de Quito que daily_points.
  v_tf := v_from::timestamp at time zone 'America/Guayaquil';
  v_tt := (v_to + 1)::timestamp at time zone 'America/Guayaquil';

  -- Cuántas veces cae cada día de la semana en el rango (0 = domingo).
  select coalesce(jsonb_agg(jsonb_build_object('weekday', w.weekday, 'weeks', w.weeks)
                            order by w.weekday), '[]'::jsonb)
    into v_weekdays
  from (
    select extract(dow from g::date)::int as weekday, count(*)::int as weeks
      from generate_series(v_from::timestamp, v_to::timestamp, interval '1 day') g
     group by 1
  ) w;

  with o as (
    -- La hora de la venta en Quito y lo vendido sin el 10 % (D50).
    select s.sale_at at time zone 'America/Guayaquil' as local_at,
           public.order_net_sale(x) as net
      from public.orders x
     cross join lateral (select public.order_sale_at(x) as sale_at) s
     where x.status <> 'cancelada'
       and s.sale_at >= v_tf and s.sale_at < v_tt
       and (v_branch is null or x.branch_id = v_branch)
       and (f->>'order_type' is null or x.order_type::text = f->>'order_type')
       and (f->>'channel' is null or x.channel = f->>'channel')
  ),
  c as (
    select extract(dow from o.local_at)::int as weekday,
           extract(hour from o.local_at)::int as hour,
           round(sum(o.net), 2) as revenue,
           count(*)::int as orders
      from o
     group by 1, 2
  ),
  wk as (
    select (e->>'weekday')::int as weekday, (e->>'weeks')::int as weeks
      from jsonb_array_elements(v_weekdays) e
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'weekday', c.weekday,
           'hour', c.hour,
           'revenue', c.revenue,
           'orders', c.orders,
           'avg_ticket', round(c.revenue / c.orders, 2),
           'weeks', wk.weeks,
           'per_week', round(c.revenue / nullif(wk.weeks, 0), 2)
         ) order by c.weekday, c.hour), '[]'::jsonb)
    into v_cells
  from c
  left join wk on wk.weekday = c.weekday;

  select coalesce(sum((e->>'revenue')::numeric), 0), coalesce(sum((e->>'orders')::int), 0)
    into v_revenue, v_orders
  from jsonb_array_elements(v_cells) e;

  -- El eje de horas que sugiere el horario del negocio (sin los días
  -- cerrados); un cierre pasada la medianoche llega a las 23. Sin horario,
  -- el día entero.
  select jsonb_build_object(
           'from', coalesce(min(extract(hour from h.opens_at))::int, 0),
           'to', coalesce(max(case when h.closes_at <= h.opens_at then 23
                                   else extract(hour from h.closes_at)::int end), 23),
           'source', case when count(*) > 0 then 'business_hours' else 'default' end)
    into v_hours
  from public.business_hours h
  where h.tenant_id = public.current_tenant_id()
    and not h.closed
    and h.opens_at is not null
    and h.closes_at is not null;

  -- Las sucursales del negocio para el filtro (sin las planificadas, que no
  -- venden); la predeterminada primero.
  select coalesce(jsonb_agg(jsonb_build_object('id', b.id, 'name', b.name)
                            order by b.is_default desc, b.name), '[]'::jsonb)
    into v_branches
  from public.branches b
  where b.tenant_id = public.current_tenant_id()
    and b.status <> 'planned';

  return jsonb_build_object(
    'ok', true,
    'from', v_from,
    'to', v_to,
    'days', v_to - v_from + 1,
    'hours', v_hours,
    'weekdays', v_weekdays,
    'cells', v_cells,
    'total_revenue', v_revenue,
    'total_orders', v_orders,
    'branches', v_branches,
    'filters', f);
end $$;

revoke all on function public.finance_sales_heatmap(text, text, jsonb) from public, anon, authenticated;
grant execute on function public.finance_sales_heatmap(text, text, jsonb) to authenticated;
comment on function public.finance_sales_heatmap(text, text, jsonb) is
  'D49 (pedido 5b): ventas por día de la semana (Quito) × hora, sin el 10 % de servicio (order_net_sale) y por la hora de la venta (order_sale_at), como daily_points; filtros branch_id, order_type y channel (orders.channel, G02); el eje de horas sale de business_hours. El dueño o finance.view (finance_guard).';
