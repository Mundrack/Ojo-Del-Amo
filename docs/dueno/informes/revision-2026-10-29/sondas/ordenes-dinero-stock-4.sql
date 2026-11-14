-- =====================================================================
-- Sonda ordenes-dinero-stock-4 (E3, lente «Dinero y stock», fila O16)
-- Se corre SOLO con: node ../herramientas-claude/sonda-rollback.mjs <este archivo>
-- (una transacción que siempre se deshace). Solo lee los pedidos que ya hay
-- (montos y conteos; ningún nombre, teléfono ni cédula). La única escritura
-- es un dueño «PRUEBA» para pasar finance_guard, y se deshace.
--
-- Compara, para un mismo día de Quito, las tres cifras de «ingresos»:
--  · Órdenes → «Ingresos hoy» / «Pagadas hoy» (lib/admin-orders.ts:146-166):
--    suma de total de lo pagado por paid_at desde las 00:00 (el dueño ve todo).
--  · Inicio/Finanzas → daily_points(día, día): revenue = Σ(total − servicio)
--    de lo no cancelado por order_sale_at; collected = lo mismo, solo pagado.
--  · Finanzas → Flujo: finance_cashflow(día, día).inflow (lo cobrado ese día,
--    sin lo que ya pagó el anticipo, más los anticipos verificados ese día).
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.mk_owner() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'sonda-ds4-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
-- «Ingresos hoy» de Órdenes para un día ya pasado (la página no pone tope
-- de fin porque es hoy; aquí se cierra en las 00:00 del día siguiente).
create or replace function pg_temp.kpi(p_day date) returns text language sql as $$
  select format('Ordenes: ingresos=%s pagadas=%s', coalesce(sum(o.total), 0), count(*))
    from public.orders o
   where o.payment_status = 'pagada'
     and o.paid_at >= (p_day::timestamp at time zone 'America/Guayaquil')
     and o.paid_at <  ((p_day + 1)::timestamp at time zone 'America/Guayaquil');
$$;

do $$
declare
  v_owner uuid := pg_temp.mk_owner();
  d       date;
  v_dp    record;
  v_cf    jsonb;
begin
  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', v_owner, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  foreach d in array array['2026-10-22'::date, '2026-10-28'::date] loop
    select * into v_dp from public.daily_points(d, d);
    v_cf := public.finance_cashflow(d, d);
    raise notice '% · % · daily_points: revenue=% collected=% pedidos=% · flujo: inflow=% anticipos=%',
      d, pg_temp.kpi(d), v_dp.revenue, v_dp.collected, v_dp.orders_count,
      v_cf->>'inflow', v_cf->>'advances';
  end loop;
  -- De dónde sale la diferencia del 28-oct: lo pagado ese día según el día de su venta.
  raise notice '28-oct, lo pagado ese día por fecha de venta (order_sale_at): %',
    (select string_agg(format('%s→%s pedidos, %s USD (anticipo aplicado %s)', x.sale_month, x.n, x.s, x.adv), ' | ' order by x.sale_month)
       from (select to_char(public.order_sale_at(o) at time zone 'America/Guayaquil', 'YYYY-MM') as sale_month,
                    count(*) n, sum(o.total) s, sum(public.order_advance_applied(o.id)) adv
               from public.orders o
              where o.payment_status = 'pagada'
                and o.paid_at >= ('2026-10-28'::timestamp at time zone 'America/Guayaquil')
                and o.paid_at <  ('2026-10-29'::timestamp at time zone 'America/Guayaquil')
              group by 1) x);
end $$;
