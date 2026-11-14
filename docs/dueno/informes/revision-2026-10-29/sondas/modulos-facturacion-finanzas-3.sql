-- =====================================================================
-- Sonda modulos-facturacion-finanzas-3 · E5 (plan maestro del 29-oct,
-- §7.2). Solo con
--   node ../herramientas-claude/sonda-rollback.mjs <este archivo>
-- que abre una transacción y SIEMPRE la deshace. Datos: solo «PRUEBA …»
-- creados aquí (una cuenta @ci.test, una reserva de hoy con su anticipo y un
-- gasto único). Mismo armado de reserva que verificar-anticipo-revision.sql.
--
-- A) «Pendiente» del Inicio (ventas − cobrado de daily_points) frente a «Por
--    cobrar» del Flujo de caja (finance_cashflow resta lo que ya pagó el
--    anticipo, B6.7): una cuenta de 20,00 con 10,00 de anticipo verificado.
-- B) Un gasto «único» del restaurante de hoy: Finanzas → Resumen lo resta
--    (amountOnDay; su gemelo SQL es expense_amount_between) y el Inicio no
--    (monthlyBurn da 0 al «único», lib/finance-pure.ts:26).
-- =====================================================================

create or replace function pg_temp.as_user(p_uid uuid) returns void language plpgsql as $$
declare v_sess uuid := gen_random_uuid();
begin
  insert into auth.sessions (id, user_id, created_at, updated_at, aal) values (v_sess, p_uid, now(), now(), 'aal2');
  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2', 'session_id', v_sess,
      'amr', jsonb_build_array(jsonb_build_object('method', 'password',
                                                   'timestamp', floor(extract(epoch from now())))))::text, true);
end $$;

do $$
declare
  v_owner  uuid := gen_random_uuid();
  v_branch uuid := (select id from public.branches where is_default limit 1);
  v_today  date := (now() at time zone 'America/Guayaquil')::date;
  v_at     timestamptz := (v_today::timestamp + time '20:00') at time zone 'America/Guayaquil';
  v_res    uuid;
  v_acc    uuid;
  v_order  uuid;
  v_rev    numeric; v_col numeric;
  v_rev0   numeric; v_col0 numeric;
  v_cf     jsonb;
  v_exp    uuid;
begin
  insert into auth.users (id, email) values (v_owner, 'prueba-e5-fin3-' || v_owner || '@ci.test');
  update public.profiles set role = 'admin' where id = v_owner;

  -- Lo de hoy antes de la reserva (para restar lo que ya hubiera).
  perform pg_temp.as_user(v_owner);
  set local role authenticated;
  select coalesce(sum(revenue), 0), coalesce(sum(collected), 0) into v_rev0, v_col0
    from public.daily_points(v_today, v_today);
  reset role;

  -- ---------------------------------------------------------------- A
  insert into public.reservations (branch_id, reserved_at, people_count, holder_name, holder_phone, advance_plan,
                                   status, channel)
  values (v_branch, v_at, 2, 'PRUEBA E5', '0999990005', 'mitad', 'abierta', 'panel')
  returning id into v_res;
  insert into public.reservation_accounts (reservation_id, position, name) values (v_res, 1, 'Cuenta 1')
  returning id into v_acc;
  insert into public.orders (customer_name, order_type, payment_method, status, subtotal, total, reservation_at,
                             reservation_account_id, branch_id)
  values ('PRUEBA E5', 'reserva', 'transferencia', 'nueva', 20, 20, v_at, v_acc, v_branch)
  returning id into v_order;
  insert into public.order_items (order_id, name, quantity, unit_price, subtotal, preordered)
  values (v_order, 'PRUEBA plato', 1, 20, 20, true);
  insert into public.reservation_payments (reservation_id, amount, method, status, verified_at)
  values (v_res, 10, 'transferencia', 'verificado', now());
  perform public.reservation_apply_advance(v_res);

  perform pg_temp.as_user(v_owner);
  set local role authenticated;
  select coalesce(sum(revenue), 0), coalesce(sum(collected), 0) into v_rev, v_col
    from public.daily_points(v_today, v_today);
  v_cf := public.finance_cashflow(v_today, v_today);
  reset role;
  raise notice 'A1 la cuenta: total % · anticipo aplicado (prepaid) % · payment_status %',
    (select total from public.orders where id = v_order),
    (select sum(prepaid) from public.order_items where order_id = v_order),
    (select payment_status from public.orders where id = v_order);
  raise notice 'A2 Inicio: ventas de hoy +% · cobrado +% · «Pendiente» +%',
    v_rev - v_rev0, v_col - v_col0, (v_rev - v_rev0) - (v_col - v_col0);
  raise notice 'A3 Flujo de caja de hoy: anticipos % · por cobrar (todo el negocio) %',
    v_cf->>'advances', v_cf->>'receivable';

  -- ---------------------------------------------------------------- B
  insert into public.expenses (scope, name, amount, frequency, start_date, category)
  values ('restaurante', 'PRUEBA reparación única', 500, 'unico', v_today, 'otros')
  returning id into v_exp;
  raise notice 'B1 gasto único de hoy: lo que resta el Resumen (amountOnDay) % · lo que resta el Inicio (monthlyBurn) %',
    public.expense_amount_between(v_exp, date_trunc('month', v_today::timestamp)::date, v_today),
    (select case frequency when 'semanal' then amount * 30 / 7 when 'mensual' then amount
                           when 'anual' then amount / 12 else 0 end
       from public.expenses where id = v_exp);
end $$;
