-- =====================================================================
-- Sonda ordenes-estados-concurrencia-5 · E3 (O23, envíos) · 29-oct
--
-- dispatch_order dos veces seguidas (dos pantallas) y lo que pasa con el
-- registro del motorizado cuando un domicilio ya despachado, pagado al
-- motorizado y entregado vuelve a la cocina («Volver a la cocina») y se
-- despacha otra vez: `on conflict (order_id) do update` pisa motorizado,
-- costo, hora de entrega y pago (dispatch_order, 20261027080000:861).
--
-- Envíos se enciende dentro de la sonda (en la base del dueño está
-- apagado). Datos «PRUEBA»; la herramienta sonda-rollback deshace todo.
-- =====================================================================

create temp table sonda_r (n int generated always as identity, caso text, quien text, resultado text);

create or replace function pg_temp.as_user(p_uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    case when p_uid is null then ''
         else json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text end, true);
end $$;
create or replace function pg_temp.main() returns uuid language sql as $$
  select id from public.branches where is_default and tenant_id = public.current_tenant_id() limit 1;
$$;
create or replace function pg_temp.delivery(p_order uuid) returns text language sql as $$
  select format('motorizado=%s costo=%s despachado=%s entregado=%s pagado=%s',
                coalesce(d.alias, '-'), od.driver_cost, od.dispatched_at is not null,
                od.delivered_at is not null, od.driver_paid_at is not null)
    from public.order_delivery od left join public.delivery_drivers d on d.id = od.driver_id
   where od.order_id = p_order;
$$;
create or replace function pg_temp.books(p_order uuid) returns text language sql as $$
  select coalesce((select string_agg((l->>'key') || ':' || (l->>'amt'), ' | ')
                     from jsonb_array_elements(public.acct_driver_cost_target(p_order)->'lines') l), 'sin líneas');
$$;

do $$
declare
  v_owner uuid := gen_random_uuid();
  v_a     uuid;
  v_b     uuid;
  v_o     uuid;
  v_r     jsonb;
begin
  perform pg_temp.as_user(null);
  update public.module_switches set enabled = true where key = 'module_envios';
  insert into auth.users (id, email) values (v_owner, 'sonda-ec5-dueno-' || v_owner || '@prueba.test');
  update public.profiles set role = 'admin' where id = v_owner;
  insert into public.delivery_drivers (alias, phone) values ('PRUEBA motorizado A', '0990000001') returning id into v_a;
  insert into public.delivery_drivers (alias, phone) values ('PRUEBA motorizado B', '0990000002') returning id into v_b;
  insert into public.orders (customer_name, customer_phone, order_type, status, payment_status, payment_method,
                             subtotal, total, address, paid_at, branch_id, channel)
  values ('PRUEBA sonda envío', '0990000000', 'domicilio', 'preparando', 'pagada', 'efectivo', 15, 15,
          'PRUEBA calle', now(), pg_temp.main(), 'delivery')
  returning id into v_o;
  insert into public.order_items (order_id, name, quantity, unit_price, subtotal)
  values (v_o, 'PRUEBA plato', 1, 15, 15);

  perform pg_temp.as_user(v_owner);
  v_r := public.dispatch_order(v_o, v_a, 3);
  insert into sonda_r (caso, quien, resultado) values ('1) pantalla A despacha con A (3 USD)', 'dueño',
    format('ok=%s · %s', v_r->>'ok', pg_temp.delivery(v_o)));
  v_r := public.dispatch_order(v_o, v_b, 4);
  insert into sonda_r (caso, quien, resultado) values ('2) pantalla B (vista vieja) despacha con B', 'dueño',
    format('ok=%s error=%s message=%s', v_r->>'ok', v_r->>'error', v_r->>'message'));
  v_r := public.mark_driver_paid(v_o, true);
  insert into sonda_r (caso, quien, resultado) values ('3) se le paga a A', 'dueño',
    format('ok=%s · %s', v_r->>'ok', pg_temp.delivery(v_o)));
  set local role authenticated;
  update public.orders set status = 'entregado' where id = v_o and status = 'motorizado';
  reset role;
  insert into sonda_r (caso, quien, resultado) values ('4) entregado (PATCH de la cocina)', 'dueño',
    pg_temp.delivery(v_o) || ' · libros: ' || pg_temp.books(v_o));
  v_r := public.reopen_order(jsonb_build_object('order_id', v_o, 'reason_code', 'status_by_mistake'));
  insert into sonda_r (caso, quien, resultado) values ('5) «Volver a la cocina»', 'dueño',
    format('ok=%s · status=%s', v_r->>'ok', (select status from public.orders where id = v_o)));
  v_r := public.dispatch_order(v_o, v_b, 4);
  insert into sonda_r (caso, quien, resultado) values ('6) se despacha otra vez con B (4 USD)', 'dueño',
    format('ok=%s · %s · libros: %s', v_r->>'ok', pg_temp.delivery(v_o), pg_temp.books(v_o)));
  insert into sonda_r (caso, quien, resultado) values ('7) ¿quedó rastro del primer viaje? (bitácora / eventos de pago)', 'postgres',
    format('bitácora=%s · eventos=%s',
      (select count(*) from public.audit_log where target_id = v_o::text),
      (select string_agg(e.event || ':' || coalesce(e.to_status::text, '-'), ', ' order by e.id)
         from public.order_events e where e.order_id = v_o)));
end $$;

select n, caso, quien, resultado from sonda_r order by n;
