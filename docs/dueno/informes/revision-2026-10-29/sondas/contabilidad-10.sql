-- Sonda contabilidad-10 (E4a, C3 y C4): una cuenta de reserva cobrada con
-- parte del anticipo (prepaid > 0) que pasa a «cancelada»: ¿el asiento que
-- arma acct_order_target cuadra? En el código, la rama «cancelada» acredita
-- «Valores por devolver» por el total, pero el debe es total − anticipo. Se
-- prueba como postgres (los guardianes de orders corren igual) y como el
-- dueño por la API (PATCH = update con el rol authenticated). Datos «PRUEBA»;
-- todo se deshace (sonda-rollback.mjs).
create or replace function pg_temp.as_user(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
$$;
create or replace function pg_temp.mk_admin()
returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'sonda-contab-' || v_id || '@prueba.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
create or replace function pg_temp.balance_of(p_order uuid)
returns text language sql as $$
  select coalesce((select string_agg(l->>'key' || ' ' || (l->>'amt'), ' · ' order by l->>'key')
                     from jsonb_array_elements(public.acct_order_target(p_order)->'lines') l), '(sin líneas)')
         || ' | suma = '
         || coalesce((select sum((l->>'amt')::numeric) from jsonb_array_elements(public.acct_order_target(p_order)->'lines') l), 0);
$$;
create temp table sonda_ids (k text primary key, id uuid) on commit drop;
update public.module_switches set enabled = false where key = 'module_facturacion';
update public.legal_entities set regime = null where regime is not null;
insert into sonda_ids values ('admin', pg_temp.mk_admin());

do $$
declare
  v_branch uuid := (select id from public.branches where is_default limit 1);
  v_res uuid; v_acc uuid; v_o uuid;
begin
  insert into public.reservations (branch_id, reserved_at, people_count, holder_name, holder_phone, advance_plan,
                                   status, channel)
  values (v_branch, now() + interval '2 days', 2, 'PRUEBA reserva cancelada', '0999990010', 'total', 'abierta', 'panel')
  returning id into v_res;
  insert into public.reservation_accounts (reservation_id, position, name) values (v_res, 1, 'Cuenta 1')
  returning id into v_acc;
  insert into public.orders (customer_name, order_type, payment_method, status, payment_status, subtotal, total,
                             reservation_at, reservation_account_id, branch_id, paid_at)
  values ('PRUEBA reserva cancelada', 'reserva', 'efectivo', 'nueva', 'pagada', 23.00, 23.00, now() + interval '2 days',
          v_acc, v_branch, now())
  returning id into v_o;
  insert into public.order_items (order_id, name, quantity, unit_price, subtotal, preordered, prepaid)
  values (v_o, 'PRUEBA plato', 2, 11.50, 23.00, true, 10.00);
  insert into public.reservation_payments (reservation_id, amount, method, status, verified_at)
  values (v_res, 10.00, 'transferencia', 'verificado', now());
  insert into sonda_ids values ('o', v_o), ('res', v_res);
end $$;

select '1) cobrada, sin entregar' as caso, pg_temp.balance_of((select id from sonda_ids where k = 'o')) as lineas;

-- 2) Como el dueño por la API: PATCH status = cancelada.
-- (el id va en un ajuste de la sesión: el rol authenticated no lee la tabla temporal)
select set_config('sonda.o', (select id::text from sonda_ids where k = 'o'), true) as orden;
select pg_temp.as_user((select id from sonda_ids where k = 'admin'));
set local role authenticated;
do $$
declare v_n int;
begin
  update public.orders set status = 'cancelada' where id = current_setting('sonda.o')::uuid;
  get diagnostics v_n = row_count;
  raise notice '2) PATCH del dueño: pasó (% fila)', v_n;
exception when others then
  raise notice '2) PATCH del dueño: rechazado (%: %)', sqlstate, sqlerrm;
end $$;
reset role;
select '2) estado y anticipo aplicado' as caso, o.status, o.payment_status, public.order_advance_applied(o.id) as anticipo_aplicado,
       pg_temp.balance_of(o.id) as lineas
  from public.orders o where o.id = (select id from sonda_ids where k = 'o');

-- 3) Como postgres (los mismos guardianes), si el PATCH no pasó.
do $$
begin
  update public.orders set status = 'cancelada' where id = (select id from sonda_ids where k = 'o') and status <> 'cancelada';
  raise notice '3) como postgres: % fila(s)', (select count(*) from public.orders
                                                where id = (select id from sonda_ids where k = 'o') and status = 'cancelada');
exception when others then
  raise notice '3) como postgres: rechazado (%: %)', sqlstate, sqlerrm;
end $$;
select '3) estado y anticipo aplicado' as caso, o.status, o.payment_status, public.order_advance_applied(o.id) as anticipo_aplicado,
       pg_temp.balance_of(o.id) as lineas
  from public.orders o where o.id = (select id from sonda_ids where k = 'o');
