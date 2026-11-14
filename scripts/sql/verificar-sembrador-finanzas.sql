-- =====================================================================
-- Sembrador · finanzas (B5 del plan de cierre; docs/43 §6, docs/38) ·
-- pruebas como postgres. Siembra el rango corto (del 24-feb al 8-abr de
-- 2025, sin libros ni activos) con sembrar-operacion.sql en una
-- transacción que se deshace, y comprueba cada cifra de Finanzas contra la
-- fórmula de docs/38 calculada aparte desde las tablas:
-- 1) el estado de resultados de marzo (finance_pnl, §2);
-- 2) el flujo de caja de marzo, día por día (finance_cashflow, §4): lo
--    cobrado menos lo que ya pagó el anticipo, por fecha de cobro, más los
--    anticipos de las reservas el día que se verificaron (B6.7), también lo
--    que después se devolvió, que sale el día que se autorizó (D73); y lo
--    por cobrar = los pedidos vivos sin cobrar, menos lo pagado con el
--    anticipo;
-- 3) el margen por plato sin platos «sin receta» (finance_dish_margin, §3);
-- 4) las pérdidas = rehechos + cortesías + platos quitados
--    (finance_losses);
-- 5) el presupuesto del mes y del anterior (finance_budget_report).
-- =====================================================================
\set ON_ERROR_STOP on
\ir sembrar-operacion.sql

-- D119: el costo con que salió la venta que deshace una devolución (la
-- última «venta» de su pedido y de su insumo antes que ella, como
-- inventory_apply).
create or replace function pg_temp.sale_cost(p_move bigint) returns numeric language sql stable as $$
  select v.unit_cost from public.inventory_movements d
    join public.inventory_movements v on v.order_id = d.order_id and v.inventory_item_id = d.inventory_item_id
   where d.id = p_move and v.kind = 'venta' and v.id < d.id
   order by v.id desc limit 1;
$$;

begin;
select pg_temp.sem_suite_preparar() as actor \gset
select pg_temp.sembrar(jsonb_build_object('desde', '2025-02-24', 'hasta', '2025-04-08', 'semilla', 'suite-finanzas',
  'actor', :'actor', 'escala', 0.35, 'libros', false, 'activos', false)) is not null as sembrado;
select pg_temp.sem_modules_on();
select pg_temp.sem_as(:'actor');

-- 1) Estado de resultados de marzo = la fórmula de docs/38 §2
do $$
declare
  v_tf   timestamptz := timestamp '2025-03-01' at time zone 'America/Guayaquil';
  v_tt   timestamptz := timestamp '2025-04-01' at time zone 'America/Guayaquil';
  v_m    jsonb := public.finance_pnl('2025-03-01', '2025-03-31')->'months'->0;
  v_want jsonb;
begin
  -- La venta cuenta el día del pedido, o el de la reserva (order_sale_at, 4.4).
  select jsonb_build_object(
    'gross_sales', (select coalesce(sum(o.total), 0) from public.orders o join sem_order s on s.id = o.id
                     where o.status <> 'cancelada'
                       and public.order_sale_at(o) >= v_tf and public.order_sale_at(o) < v_tt),
    'delivery_income', (select coalesce(sum(o.delivery_fee), 0) from public.orders o join sem_order s on s.id = o.id
                         where o.status <> 'cancelada'
                           and public.order_sale_at(o) >= v_tf and public.order_sale_at(o) < v_tt),
    -- D119 (docs/09): el costo de una venta y su devolución van al mes de la
    -- venta del pedido (order_sale_at), como la venta; la devolución, al
    -- costo con que salió la venta (la última «venta» de ese pedido e
    -- insumo), y lo que volvió de más o de menos, al mes de la devolución.
    -- Lo que no es de un pedido, por su fecha.
    'cogs', (select coalesce(round(-sum(x.cost), 2), 0) from (
               select coalesce(public.order_sale_at(so), m.at) as at,
                      case when m.kind = 'devolucion' and so.id is not null
                           then round(m.quantity * coalesce(pg_temp.sale_cost(m.id), 0), 4)
                           else m.total_cost end as cost
                 from public.inventory_movements m left join public.orders so on so.id = m.order_id
                where m.kind in ('venta', 'devolucion')
               union all
               select m.at, m.total_cost - round(m.quantity * coalesce(pg_temp.sale_cost(m.id), 0), 4)
                 from public.inventory_movements m join public.orders so on so.id = m.order_id
                where m.kind = 'devolucion') x
             where x.at >= v_tf and x.at < v_tt),
    'waste', (select coalesce(round(-sum(m.total_cost), 2), 0) from public.inventory_movements m
               where m.kind = 'merma' and m.at >= v_tf and m.at < v_tt),
    'courtesies', (select coalesce(round(-sum(m.total_cost), 2), 0) from public.inventory_movements m
                    where m.kind = 'cortesia' and m.at >= v_tf and m.at < v_tt),
    'expenses_total', (select coalesce(sum(public.expense_amount_between(e.id, '2025-03-01', '2025-03-31')), 0)
                        from public.expenses e where e.scope = 'restaurante'),
    'purchases_expensed', (select coalesce(sum(p.total), 0) from public.purchases p
                            where p.scope = 'restaurante' and p.stock_applied is not true and p.voided_at is null
                              and p.purchased_at >= v_tf and p.purchased_at < v_tt),
    'delivery_cost', (select coalesce(sum(d.driver_cost), 0) from public.order_delivery d
                       where d.dispatched_at >= v_tf and d.dispatched_at < v_tt))
    into v_want;
  if (select count(*) from jsonb_each(v_want) w where (v_m->>w.key)::numeric is distinct from (w.value #>> '{}')::numeric) > 0 then
    raise exception 'FALLA §1a: el estado de resultados de marzo no es la fórmula: % (esperado %)', v_m, v_want;
  end if;
  if (v_m->>'net_sales')::numeric <> (v_m->>'gross_sales')::numeric - (v_m->>'vat')::numeric
     or (v_m->>'gross_margin')::numeric <> (v_m->>'net_sales')::numeric - (v_m->>'cogs')::numeric
     or (v_m->>'operating_result')::numeric <> (v_m->>'gross_margin')::numeric - (v_m->>'operating_total')::numeric then
    raise exception 'FALLA §1b: ventas netas, margen bruto y resultado operativo se restan bien: %', v_m;
  end if;
  raise notice 'OK §1: resultados de marzo (ventas %, resultado %)', v_m->>'gross_sales', v_m->>'operating_result';
end $$;

-- 2) Flujo de caja, día por día, y lo por cobrar
do $$
declare
  v_r   jsonb := public.finance_cashflow('2025-03-01', '2025-03-31');
  v_bad int;
begin
  -- B6.7: un pedido cobrado suma su total menos lo que ya pagó el anticipo
  -- de su reserva; el anticipo entra el día que se verifica.
  -- D73 (F-258; docs/09): lo cobrado queda el día que entró aunque después se
  -- devuelva: el pedido devuelto entero («reembolsada») sigue en su día de
  -- cobro y lo devuelto al quitar un plato se suma de vuelta, sin el 10 %;
  -- cada devolución sale el día que se autorizó (antes la fórmula solo
  -- contaba lo que sigue «pagada», como finance_cashflow v6).
  select count(*) into v_bad
    from jsonb_array_elements(v_r->'data') d
   where (d->>'inflow')::numeric
         <> (select coalesce(sum(o.total - o.service_charge
                                 - coalesce((select sum(i.prepaid) from public.order_items i
                                              where i.order_id = o.id and i.line_kind = 'normal'), 0)
                                 + coalesce((select sum(f.amount - coalesce(a.service_share, 0))
                                               from public.order_refunds f
                                               left join public.refund_requests q on q.refund_id = f.id
                                               left join public.order_adjustments a
                                                 on a.refund_request_id = q.id and a.kind = 'removal'
                                              where f.order_id = o.id and f.kind = 'partial'), 0)), 0)
               from public.orders o join sem_order s on s.id = o.id
              where ((o.status <> 'cancelada' and o.payment_status = 'pagada') or o.payment_status = 'reembolsada')
                and pg_temp.sem_local(o.paid_at) = (d->>'day')::date)
            + (select coalesce(sum(rp.amount), 0) from public.reservation_payments rp join sem_res r on r.id = rp.reservation_id
                where rp.status = 'verificado'
                  and pg_temp.sem_local(coalesce(rp.verified_at, rp.created_at)) = (d->>'day')::date)
      -- D73: lo devuelto, el día que se autorizó y sin el 10 % (el pedido
      -- entero, su servicio; un plato, la parte del servicio de su ajuste),
      -- más lo devuelto del anticipo (F-198).
      or (d->>'refunds')::numeric
         <> (select coalesce(sum(f.amount - case when f.kind = 'full' then o.service_charge
                                                 else coalesce(a.service_share, 0) end), 0)
               from public.order_refunds f
               join public.orders o on o.id = f.order_id
               join sem_order s on s.id = o.id
               left join public.refund_requests q on q.refund_id = f.id
               left join public.order_adjustments a on a.refund_request_id = q.id and a.kind = 'removal'
              where pg_temp.sem_local(f.created_at) = (d->>'day')::date)
            + (select coalesce(sum(q.amount), 0) from public.reservation_refund_requests q
                 join sem_res r on r.id = q.reservation_id
                where q.status = 'autorizada' and pg_temp.sem_local(q.decided_at) = (d->>'day')::date)
      -- Las salidas y el neto del día suman todo lo que sale (D73: también la
      -- nómina cerrada, que el sembrador no tiene).
      or (d->>'outflow')::numeric
         <> (d->>'purchases')::numeric + (d->>'expenses')::numeric + (d->>'drivers')::numeric
            + (d->>'refunds')::numeric + (d->>'payroll')::numeric
      or (d->>'net')::numeric <> (d->>'inflow')::numeric - (d->>'outflow')::numeric
      or (d->>'advances')::numeric
         <> (select coalesce(sum(rp.amount), 0) from public.reservation_payments rp join sem_res r on r.id = rp.reservation_id
              where rp.status = 'verificado'
                and pg_temp.sem_local(coalesce(rp.verified_at, rp.created_at)) = (d->>'day')::date)
      or (d->>'inflow')::numeric <> (select coalesce(sum(x.value::numeric), 0) from jsonb_each_text(d->'by_method') x)
      or (d->>'drivers')::numeric
         <> (select coalesce(sum(dl.driver_cost), 0) from public.order_delivery dl
              where pg_temp.sem_local(dl.driver_paid_at) = (d->>'day')::date)
      or (d->>'purchases')::numeric
         <> (select coalesce(sum(p.total), 0) from public.purchases p
              where p.scope = 'restaurante' and p.voided_at is null and pg_temp.sem_local(p.purchased_at) = (d->>'day')::date);
  if v_bad > 0 or jsonb_array_length(v_r->'data') <> 31 then
    raise exception 'FALLA §2a: % días del flujo no son lo cobrado (sin el anticipo) por fecha de cobro con los anticipos verificados, lo devuelto el día que salió, lo pagado a motorizados y lo comprado', v_bad;
  end if;
  if (v_r->>'receivable')::numeric
     <> (select coalesce(sum(o.total - coalesce((select sum(i.prepaid) from public.order_items i
                                                 where i.order_id = o.id and i.line_kind = 'normal'), 0)), 0)
           from public.orders o where o.status <> 'cancelada' and o.payment_status <> 'pagada')
     or (select coalesce(sum(o.total), 0) from public.orders o join sem_order s on s.id = o.id
          where o.status <> 'cancelada' and o.payment_status <> 'pagada')
        <> (select coalesce(sum(o.total), 0) from public.orders o join sem_order s on s.id = o.id where s.fate = 'impaga') then
    raise exception 'FALLA §2b: lo por cobrar son los pedidos vivos sin cobrar, menos lo pagado con el anticipo (de lo sembrado, los entregados sin cobrar)';
  end if;
  raise notice 'OK §2: flujo de marzo (entradas %, por cobrar %)', v_r->>'inflow', v_r->>'receivable';
end $$;

-- 3) Margen por plato sin «sin receta»
do $$
declare
  v_r jsonb := public.finance_dish_margin('2025-03-01', '2025-03-31');
begin
  if v_r->>'ok' is distinct from 'true'
     or exists (select 1 from jsonb_array_elements(v_r->'data') d
                 where (d->>'units')::numeric > 0
                   and (not (d->>'has_recipe')::boolean or (d->>'cost_incomplete')::boolean)) then
    raise exception 'FALLA §3: todo plato vendido tiene receta y su costo completo';
  end if;
  raise notice 'OK §3: % platos con margen', (select count(*) from jsonb_array_elements(v_r->'data') d
                                               where (d->>'units')::numeric > 0);
end $$;

-- 4) Pérdidas = rehechos + cortesías + platos quitados
do $$
declare
  v_r  jsonb := public.finance_losses('2025-02-24', '2025-04-08');
  v_k  text;
begin
  foreach v_k in array array['remake', 'courtesy', 'removal'] loop
    if (v_r->'kinds'->v_k->>'count')::int
       <> (select count(*) from public.order_adjustments a join sem_order s on s.id = a.order_id where a.kind = v_k)
       or (v_r->'kinds'->v_k->>'count')::int = 0 then
      raise exception 'FALLA §4a: «%» en Pérdidas son los ajustes de lo sembrado: %', v_k, v_r->'kinds';
    end if;
  end loop;
  -- D119 (docs/09): lo devuelto va sin el 10 % de servicio de cada ajuste.
  if (v_r->'kinds'->'removal'->>'refunded')::numeric
     <> (select sum(a.amount - a.service_share) from public.order_adjustments a join sem_order s on s.id = a.order_id
          where a.kind = 'removal')
     or (v_r->'kinds'->'remake'->>'cost')::numeric
        <> (select sum(a.cost) from public.order_adjustments a join sem_order s on s.id = a.order_id where a.kind = 'remake') then
    raise exception 'FALLA §4b: lo devuelto por platos quitados y el costo de lo rehecho son los de sus ajustes: %', v_r->'kinds';
  end if;
  raise notice 'OK §4: pérdidas %', v_r->'kinds';
end $$;

-- 5) El presupuesto del mes y del anterior
do $$
declare
  v_m text;
  v_r jsonb;
begin
  foreach v_m in array array['2025-03-01', '2025-04-01'] loop
    v_r := public.finance_budget_report(v_m::date);
    if v_r->>'ok' is distinct from 'true'
       or (select count(*) from jsonb_each(v_r->'budget') b where (b.value #>> '{}')::numeric > 0) <> 6 then
      raise exception 'FALLA §5: el presupuesto de % tiene sus seis rubros: %', v_m, v_r->'budget';
    end if;
  end loop;
  raise notice 'OK §5: presupuesto de marzo y abril';
end $$;
rollback;
