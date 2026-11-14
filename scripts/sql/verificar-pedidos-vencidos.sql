-- =====================================================================
-- 4.2 · Anular a tiempo lo que no se paga · pruebas como postgres (CI,
-- migración 20261016045000). Todo va en una transacción que se deshace.
--
-- cancel_expired_unpaid con el plazo de Configuración → Datos en 3 días:
-- 1) cancela el pedido nuevo sin pagar de hace 4 días, con el motivo «No
--    llegó el pago» en el pedido y en su evento (con la nota del plazo);
-- 2) deja el de hace 1 día, la reserva pedida hace 5 días que es dentro de 2
--    (cuenta desde su fecha), el cobrado de hace 5 días y el que está en la
--    cocina (ese lo ve la conservación mensual, a los 7 días);
-- 3) la tarea unpaid-expiry existe cada 15 minutos y el catálogo de
--    Configuración → Automatizaciones la muestra como pausable;
-- 4) la conservación mensual usa la misma regla (no cancela por su cuenta
--    los nuevos sin pagar: lo hace cancel_expired_unpaid).
-- 6) B9.3 (migración 20261027150000): con el contacto vencido, la
--    conservación vacía las notas que escribió una persona en los eventos
--    del pedido (F-126) y deja las del sistema; los pedidos abandonados en
--    la cocina se cancelan con su stock de vuelta, bloqueando antes los
--    insumos de todos en orden de id (F-16a).
-- 7) D63 (F-273; F-248 y F-272; migración 20261029240000): al plazo se
--    retiran el contacto y las alergias de un pedido cobrado que nadie
--    cerró, en la cocina, listo o en camino; quedan su estado, su cobro y
--    su total. También las alergias de una línea cuyo pedido no tiene la
--    fecha del permiso. La cuenta de una reserva abierta cuenta el plazo
--    desde su fecha; una cerrada, como siempre, desde el pedido.
-- 8) D64 (F-274; migración 20261029240000): la tarea legal diaria
--    contact-retention-daily (08:15 UTC) existe, está en el catálogo sin
--    pausa y sus dos funciones son internas; retira el contacto vencido y
--    deja un aviso al día por negocio con los cobrados de días pasados que
--    nadie marcó «Entregado» (no los de hoy, ni los cerrados, ni la reserva
--    que todavía no llega); con un plazo menor que el mínimo no retira nada.
--    Lo abierto que la regla de los abandonados todavía anula sola (nuevo
--    sin cobrar ni comprobante, o en la cocina sin cobrar ni anticipo) espera
--    esa anulación, porque cancel_expired_unpaid y el paso 0 no tocan lo
--    anonimizado: la corrida mensual lo anula, con su stock de vuelta, y le
--    retira el contacto. Uno nuevo sin cobrar con comprobante (no se anula
--    solo) lo pierde al plazo.
-- =====================================================================
\set ON_ERROR_STOP on

begin;
do $$
declare
  v_old       uuid;
  v_recent    uuid;
  v_reserve   uuid;
  v_paid      uuid;
  v_cooking   uuid;
  v_n         int;
  v_row       record;
  v_event     record;
begin
  perform set_config('request.jwt.claims', '', true);
  insert into public.app_settings (key, value) values ('abandoned_new_days', to_jsonb(3))
  on conflict (key) do update set value = excluded.value;

  insert into public.orders (customer_name, order_type, payment_method, status, subtotal, total, created_at)
  values ('PRUEBA vencido', 'para_llevar', 'transferencia', 'nueva', 4, 4, now() - interval '4 days')
  returning id into v_old;
  insert into public.orders (customer_name, order_type, payment_method, status, subtotal, total, created_at)
  values ('PRUEBA reciente', 'para_llevar', 'transferencia', 'nueva', 4, 4, now() - interval '1 day')
  returning id into v_recent;
  insert into public.orders (customer_name, order_type, payment_method, status, subtotal, total, created_at,
                             reservation_at, people_count)
  values ('PRUEBA reserva', 'reserva', 'transferencia', 'nueva', 4, 4, now() - interval '5 days',
          now() + interval '2 days', 2)
  returning id into v_reserve;
  insert into public.orders (customer_name, order_type, payment_method, status, payment_status,
                             subtotal, total, created_at)
  values ('PRUEBA cobrado', 'para_llevar', 'transferencia', 'nueva', 'pagada', 4, 4, now() - interval '5 days')
  returning id into v_paid;
  insert into public.orders (customer_name, order_type, payment_method, status, subtotal, total, created_at)
  values ('PRUEBA cocina', 'para_llevar', 'transferencia', 'preparando', 4, 4, now() - interval '5 days')
  returning id into v_cooking;

  v_n := public.cancel_expired_unpaid();
  select status, cancel_kind, cancel_reason_code into v_row from public.orders where id = v_old;
  select reason_code, note into v_event from public.order_events
   where order_id = v_old and event = 'estado' and to_status = 'cancelada';
  if v_n < 1 or v_row.status <> 'cancelada' or v_row.cancel_kind <> 'cancel'
     or v_row.cancel_reason_code <> 'payment_not_received'
     or v_event.reason_code is distinct from 'payment_not_received' or v_event.note not like '%3 días%' then
    raise exception '1) el vencido debía cancelarse con su motivo y la nota del plazo: % / % / %', v_n, row_to_json(v_row), row_to_json(v_event);
  end if;
  raise notice '1) el pedido nuevo sin pagar de hace 4 días se cancela con «No llegó el pago» · ok';

  if exists (select 1 from public.orders where id in (v_recent, v_reserve, v_paid, v_cooking) and status = 'cancelada') then
    raise exception '2) el reciente, la reserva que viene, el cobrado y el de la cocina no se cancelan';
  end if;
  raise notice '2) el reciente, la reserva que viene, el cobrado y el de la cocina siguen · ok';

  if not exists (select 1 from cron.job where jobname = 'unpaid-expiry' and schedule = '*/15 * * * *')
     or not exists (select 1 from public.automation_catalog() c
                     where c.jobname = 'unpaid-expiry' and c.pausable and c.schedule_kind = 'fixed') then
    raise exception '3) falta la tarea unpaid-expiry cada 15 minutos o su fila en el catálogo';
  end if;
  raise notice '3) unpaid-expiry cada 15 minutos, en el catálogo y pausable · ok';

  -- La conservación llama a cancel_expired_unpaid y no tiene su propia regla
  -- para los pedidos en «nueva» (la de la cocina, sin cobrar, sí es suya).
  if position('cancel_expired_unpaid' in pg_get_functiondef('public.run_scheduled_retention(text, int, int)'::regprocedure)) = 0
     or position('status = ''nueva''' in pg_get_functiondef('public.run_scheduled_retention(text, int, int)'::regprocedure)) > 0 then
    raise exception '4) la conservación debía usar cancel_expired_unpaid para los nuevos sin pagar';
  end if;
  raise notice '4) la conservación mensual usa la misma regla · ok';
end $$;
rollback;

-- 5) Revisión adversaria (migración 20261016046000): no se cancela la
--    transferencia con comprobante (ya pagó; verificarla es de 6.4), un pedido
--    reactivado cuenta desde su último cambio de estado, y la conservación
--    mensual no cancela un pedido cobrado que se quedó en la cocina (quedaba
--    cancelado y cobrado, sin devolución ni arreglo).
begin;
do $$
declare
  v_receipt  uuid;
  v_back     uuid;
  v_kitchen  uuid;
  v_r        jsonb;
begin
  perform set_config('request.jwt.claims', '', true);
  insert into public.app_settings (key, value) values ('abandoned_new_days', to_jsonb(3)), ('abandoned_other_days', to_jsonb(7))
  on conflict (key) do update set value = excluded.value;
  insert into public.orders (customer_name, order_type, payment_method, status, subtotal, total, created_at,
                             payment_receipt_url)
  values ('PRUEBA con comprobante', 'para_llevar', 'transferencia', 'nueva', 4, 4, now() - interval '5 days',
          public.app_storage_host() || '/storage/v1/object/public/payment-receipts/2026-10-15/'
            || gen_random_uuid()::text || '.webp')
  returning id into v_receipt;
  insert into public.orders (customer_name, order_type, payment_method, status, subtotal, total, created_at,
                             state_changed_at)
  values ('PRUEBA reactivado', 'para_llevar', 'transferencia', 'nueva', 4, 4, now() - interval '5 days',
          now() - interval '1 hour')
  returning id into v_back;
  insert into public.orders (customer_name, order_type, payment_method, status, payment_status,
                             subtotal, total, created_at)
  values ('PRUEBA cobrado en cocina', 'para_llevar', 'efectivo', 'motorizado', 'pagada', 4, 4, now() - interval '9 days')
  returning id into v_kitchen;

  perform public.cancel_expired_unpaid();
  if exists (select 1 from public.orders where id in (v_receipt, v_back) and status = 'cancelada') then
    raise exception '5) el de comprobante y el reactivado no se cancelan';
  end if;
  raise notice '5) la transferencia con comprobante y el reactivado hace 1 hora siguen · ok';

  v_r := public.run_scheduled_retention('manual', 90, 7);
  if (select status::text || '/' || payment_status::text from public.orders where id = v_kitchen) <> 'motorizado/pagada' then
    raise exception '5) la conservación no debía cancelar un cobrado en la cocina: %', v_r;
  end if;
  raise notice '5) la conservación deja el pedido cobrado que se quedó en la cocina · ok';
end $$;
rollback;

-- 6) Las notas escritas a mano se van con el contacto; la tanda de
--    abandonados bloquea sus insumos en orden.
begin;
do $$
declare
  v_staff    uuid := gen_random_uuid();
  v_old      uuid;
  v_low      uuid;
  v_high     uuid;
  v_first    uuid;
  v_second   uuid;
  v_r        jsonb;
  v_def      text;
begin
  perform set_config('request.jwt.claims', '', true);
  insert into auth.users (id, email) values (v_staff, 'vencidos6-' || v_staff || '@ci.test');
  insert into public.inventory_items (name, unit, quantity) values ('PRUEBA §6 uno', 'unidad', 10)
  returning id into v_low;
  insert into public.inventory_items (name, unit, quantity) values ('PRUEBA §6 dos', 'unidad', 10)
  returning id into v_high;
  if v_low > v_high then
    select v_high, v_low into v_low, v_high;
  end if;
  -- Tal cual, sin disparadores: en Supabase, postgres solo cambia
  -- session_replication_role con set local dentro de plpgsql.
  set local session_replication_role = replica;
  insert into public.orders (customer_name, order_type, payment_method, status, payment_status,
                             subtotal, total, created_at, state_changed_at)
  values ('PRUEBA §6 entregado', 'para_llevar', 'efectivo', 'entregado', 'pagada', 5, 5,
          now() - interval '120 days', now() - interval '120 days')
  returning id into v_old;
  insert into public.order_events (order_id, actor, event, note)
  values (v_old, v_staff, 'cancelado', 'PRUEBA nota a mano: lo pidió Juana Pérez'),
         (v_old, null, 'comprobante', 'PRUEBA nota del sistema');
  insert into public.orders (customer_name, order_type, payment_method, status, payment_status,
                             subtotal, total, stock_consumed, created_at, state_changed_at)
  values ('PRUEBA §6 abandonado uno', 'para_llevar', 'efectivo', 'preparando', 'pendiente', 5, 5,
          jsonb_build_object(v_high, 1), now() - interval '20 days', now() - interval '20 days')
  returning id into v_first;
  insert into public.orders (customer_name, order_type, payment_method, status, payment_status,
                             subtotal, total, stock_consumed, created_at, state_changed_at)
  values ('PRUEBA §6 abandonado dos', 'para_llevar', 'efectivo', 'preparando', 'pendiente', 5, 5,
          jsonb_build_object(v_low, 1), now() - interval '20 days', now() - interval '20 days')
  returning id into v_second;
  set local session_replication_role = origin;

  v_r := public.run_scheduled_retention('manual', 90, 7);
  if (v_r->>'ok')::boolean is not true then
    raise exception '6) la conservación debía correr: %', v_r;
  end if;
  if (select note from public.order_events where order_id = v_old and actor = v_staff) is not null
     or (select note from public.order_events where order_id = v_old and actor is null and event = 'comprobante')
        is distinct from 'PRUEBA nota del sistema' then
    raise exception '6) la nota escrita a mano debía irse y la del sistema quedar';
  end if;
  if exists (select 1 from public.orders where id in (v_first, v_second) and status <> 'cancelada')
     or exists (select 1 from public.inventory_items where id in (v_low, v_high) and quantity <> 11) then
    raise exception '6) los dos abandonados debían quedar cancelados con su stock de vuelta';
  end if;
  v_def := pg_get_functiondef('public.run_scheduled_retention(text, int, int)'::regprocedure);
  if position('from public.inventory_items' in v_def) = 0
     or position('from public.inventory_items' in v_def) > position('foreach v_id in array v_abandoned' in v_def) then
    raise exception '6) la tanda de abandonados debía bloquear los insumos de todos antes de cancelar';
  end if;
  raise notice '6) la conservación vacía las notas escritas a mano y la tanda de abandonados bloquea sus insumos en orden · ok';
end $$;
rollback;

-- 7) y 8): un pedido con todo su contacto, tal cual (sin disparadores), de
-- hace p_age: teléfono, dirección, referencia, notas, alergias con su
-- permiso (sin ellos si p_consent es falso: la forma que dejaron F-248 y
-- F-272) y una línea con alergias y notas. Cobrado en efectivo, salvo
-- p_paid falso (sin cobrar); con p_receipt, una transferencia con su
-- comprobante.
create or replace function pg_temp.contact_order(
  p_tag            text,
  p_status         text,
  p_age            interval,
  p_consent        boolean default true,
  p_type           text default 'domicilio',
  p_reservation_at timestamptz default null,
  p_paid           boolean default true,
  p_receipt        boolean default false
) returns uuid language plpgsql as $$
declare
  v_id uuid;
begin
  set local session_replication_role = replica;
  insert into public.orders (customer_name, customer_phone, order_type, status, payment_status,
                             payment_method, subtotal, total, address, delivery_reference, notes,
                             allergy_notes, health_consent_at, created_at, state_changed_at,
                             reservation_at, people_count, payment_receipt_url)
  values ('PRUEBA conservación ' || p_tag, '0990000007', p_type::public.order_type,
          p_status::public.order_status,
          (case when p_paid then 'pagada' else 'pendiente' end)::public.payment_status,
          (case when p_receipt then 'transferencia' else 'efectivo' end)::public.payment_method,
          10, 10, 'PRUEBA calle', 'PRUEBA referencia', 'PRUEBA nota',
          case when p_consent then 'PRUEBA alergia' end,
          case when p_consent then now() - p_age end,
          now() - p_age, now() - p_age, p_reservation_at,
          case when p_type = 'reserva' then 2 end,
          case when p_receipt then public.app_storage_host()
            || '/storage/v1/object/public/payment-receipts/2026-07-01/' || gen_random_uuid()::text || '.webp' end)
  returning id into v_id;
  insert into public.order_items (order_id, name, quantity, unit_price, subtotal, notes, allergens)
  values (v_id, 'PRUEBA plato conservación', 1, 10, 10, 'PRUEBA sin cebolla',
          array['mani']::public.allergen[]);
  set local session_replication_role = origin;
  return v_id;
end $$;

-- 7) El contacto y las alergias se van al plazo aunque nadie cierre el pedido.
begin;
do $$
declare
  v_open     uuid[];
  v_states   text[] := array['preparando/pagada', 'retirada/pagada', 'motorizado/pagada'];
  v_nodate   uuid;
  v_res_open uuid;
  v_res_done uuid;
  v_gone     uuid[];
  v_r        jsonb;
  v_o        record;
begin
  perform set_config('request.jwt.claims', '', true);
  insert into public.app_settings (key, value) values ('contact_retention_days', to_jsonb(90))
  on conflict (key) do update set value = excluded.value;
  v_open := array[
    pg_temp.contact_order('§7 en la cocina', 'preparando', interval '100 days'),
    pg_temp.contact_order('§7 listo para retirar', 'retirada', interval '100 days', true, 'para_llevar'),
    pg_temp.contact_order('§7 en camino', 'motorizado', interval '100 days')];
  v_nodate := pg_temp.contact_order('§7 sin fecha de permiso', 'preparando', interval '100 days', false);
  -- Pedidas hace 100 días para una fecha de hace 30 (la reserva se movió).
  v_res_open := pg_temp.contact_order('§7 reserva abierta', 'preparando', interval '100 days', true,
                                      'reserva', now() - interval '30 days');
  v_res_done := pg_temp.contact_order('§7 reserva entregada', 'entregado', interval '100 days', true,
                                      'reserva', now() - interval '30 days');
  v_gone := v_open || v_nodate || v_res_done;

  v_r := public.run_scheduled_retention('manual', 90, 7);
  if (v_r->>'ok')::boolean is not true or (v_r->>'contact_anonymized')::int < cardinality(v_gone) then
    raise exception '7) la conservación debía correr y retirar al menos % contactos: %', cardinality(v_gone), v_r;
  end if;
  for i in 1 .. cardinality(v_open) loop
    select status::text || '/' || payment_status::text as state, total into v_o
      from public.orders where id = v_open[i];
    if v_o.state <> v_states[i] or v_o.total <> 10 then
      raise exception '7) el pedido abierto debía conservar su estado, su cobro y su total: % → %', v_states[i], row_to_json(v_o);
    end if;
  end loop;
  if exists (select 1 from public.orders
              where id = any (v_gone)
                and (anonymized_at is null or customer_name <> 'Cliente'
                     or num_nonnulls(customer_phone, address, delivery_reference, notes, allergy_notes,
                                     health_consent_at, payment_receipt_url) > 0))
     or exists (select 1 from public.order_items
                 where order_id = any (v_gone) and (allergens <> '{}' or notes is not null))
     or (select count(distinct order_id) from public.order_events
          where order_id = any (v_gone) and event = 'anonimizado') <> cardinality(v_gone) then
    raise exception '7) el cobrado sin cerrar (también el sin fecha de permiso) y la reserva entregada debían quedar sin contacto ni alergias, con su evento';
  end if;
  if (select anonymized_at is not null or customer_phone is null or allergy_notes is null
        from public.orders where id = v_res_open)
     or not exists (select 1 from public.order_items where order_id = v_res_open and allergens <> '{}') then
    raise exception '7) la cuenta de una reserva abierta cuenta el plazo desde su fecha: todavía conserva su contacto y sus alergias';
  end if;
  raise notice '7) al plazo se retiran el contacto y las alergias del cobrado sin cerrar, también sin fecha de permiso; la reserva abierta cuenta desde su fecha · ok';
end $$;
rollback;

-- 8) La tarea diaria del contacto y su aviso.
begin;
do $$
declare
  v_tenant   uuid := public.current_tenant_id();
  v_tz       text := 'America/Guayaquil';
  v_mine     int;
  v_all      int;
  v_old      uuid;
  v_fresh    uuid[];
  v_wait     uuid[];
  v_proof    uuid;
  v_proof_url text;
  v_r        jsonb;
  v_msg      text;
begin
  perform set_config('request.jwt.claims', '', true);
  insert into public.app_settings (key, value)
  values ('contact_retention_days', to_jsonb(90)), ('abandoned_new_days', to_jsonb(3)),
         ('abandoned_other_days', to_jsonb(7))
  on conflict (key) do update set value = excluded.value;
  if not exists (select 1 from cron.job
                  where jobname = 'contact-retention-daily' and schedule = '15 8 * * *'
                    and command like '%public.contact_retention_daily()%')
     or not exists (select 1 from public.automation_catalog() c
                     where c.jobname = 'contact-retention-daily' and c.category = 'legal'
                       and not c.pausable and c.schedule_kind = 'daily')
     or not public.automation_schedule_ok('daily', '15 8 * * *') then
    raise exception '8) falta la tarea contact-retention-daily a las 08:15 UTC o su fila legal, diaria y sin pausa en el catálogo';
  end if;
  if has_function_privilege('anon', 'public.contact_retention_daily()', 'EXECUTE')
     or has_function_privilege('authenticated', 'public.contact_retention_daily()', 'EXECUTE')
     or has_function_privilege('anon', 'public.anonymize_expired_contact(int, text)', 'EXECUTE')
     or has_function_privilege('authenticated', 'public.anonymize_expired_contact(int, text)', 'EXECUTE')
     or exists (select 1 from pg_proc
                 where oid in ('public.contact_retention_daily()'::regprocedure,
                               'public.anonymize_expired_contact(int, text)'::regprocedure)
                   and not (prosecdef and 'search_path=public' = any (proconfig))) then
    raise exception '8) las dos funciones de la tarea debían ser SECURITY DEFINER con search_path fijo y sin EXECUTE para anon ni authenticated';
  end if;
  raise notice '8) contact-retention-daily cada día a las 03:15 de Quito, legal y sin pausa; sus funciones son internas · ok';

  -- Los cobrados de días pasados que ya hay en la base (la fecha de una
  -- reserva, la suya), por negocio y en total; la prueba suma uno.
  delete from public.automation_notices where jobname = 'contact-retention-daily';
  select count(*) filter (where b.tenant_id = v_tenant), count(*) into v_mine, v_all
    from public.orders o
    join public.branches b on b.id = o.branch_id
   where o.payment_status = 'pagada' and o.status not in ('entregado', 'cancelada')
     and ((case when o.order_type = 'reserva' and o.reservation_at is not null
                then o.reservation_at else o.created_at end) at time zone v_tz)::date
         < (now() at time zone v_tz)::date;
  v_old := pg_temp.contact_order('§8 entregado de hace 100 días', 'entregado', interval '100 days');
  perform pg_temp.contact_order('§8 cobrado de hace 2 días', 'preparando', interval '2 days');
  v_fresh := array[
    pg_temp.contact_order('§8 cobrado de hoy', 'preparando', interval '0 days'),
    pg_temp.contact_order('§8 entregado ayer', 'entregado', interval '1 day'),
    pg_temp.contact_order('§8 reserva de mañana', 'preparando', interval '3 days', true, 'reserva',
                          now() + interval '1 day')];
  -- Sin cobrar, de hace 100 días: dos que la regla de los abandonados todavía
  -- anula sola (en la cocina sin anticipo; nuevo sin comprobante) y uno nuevo
  -- con su comprobante, que no se anula solo.
  v_wait := array[
    pg_temp.contact_order('§8 en la cocina sin cobrar', 'preparando', interval '100 days', true,
                          'domicilio', null, false),
    pg_temp.contact_order('§8 nuevo sin cobrar', 'nueva', interval '100 days', true,
                          'para_llevar', null, false)];
  v_proof := pg_temp.contact_order('§8 nuevo con comprobante', 'nueva', interval '100 days', true,
                                   'para_llevar', null, false, true);
  v_proof_url := (select payment_receipt_url from public.orders where id = v_proof);

  v_r := public.contact_retention_daily();
  if (v_r->>'ok')::boolean is not true or (v_r->>'contact_anonymized')::int < 2
     or (v_r->>'paid_open_notified')::int <> v_all + 1 then
    raise exception '8) la tarea debía retirar el contacto vencido y avisar de % cobrados sin cerrar: %', v_all + 1, v_r;
  end if;
  if (select customer_phone is not null or anonymized_at is null from public.orders where id = v_old)
     or exists (select 1 from public.orders where id = any (v_fresh) and anonymized_at is not null) then
    raise exception '8) solo el pedido de hace 100 días debía perder su contacto';
  end if;
  if exists (select 1 from public.orders
              where id = any (v_wait) and (anonymized_at is not null or customer_phone is null))
     or (select anonymized_at is null or payment_receipt_url is not null or customer_phone is not null
           from public.orders where id = v_proof)
     or not exists (select 1 from public.receipt_cleanup_queue q
                     where q.reason = 'retention' and q.path = public.receipt_path(v_proof_url)) then
    raise exception '8) lo que los abandonados todavía anulan solo debía esperar con su contacto, y el nuevo con comprobante perderlo (con el comprobante a la cola)';
  end if;
  select string_agg(message, ' | ') into v_msg from public.automation_notices
   where jobname = 'contact-retention-daily' and tenant_id = v_tenant;
  if (select count(*) from public.automation_notices
       where jobname = 'contact-retention-daily' and tenant_id = v_tenant) <> 1
     or v_msg not like format('Hay %s pedidos cobrados de días pasados que nadie marcó «Entregado»%%', v_mine + 1) then
    raise exception '8) debía quedar un aviso del negocio con sus % cobrados sin cerrar: %', v_mine + 1, v_msg;
  end if;
  -- La segunda corrida del día no repite el aviso ni encuentra más que retirar.
  v_r := public.contact_retention_daily();
  if (v_r->>'ok')::boolean is not true or (v_r->>'paid_open_notified')::int <> 0
     or (v_r->>'contact_anonymized')::int <> 0
     or (select count(*) from public.automation_notices
          where jobname = 'contact-retention-daily' and tenant_id = v_tenant) <> 1 then
    raise exception '8) la segunda corrida del día no debía repetir el aviso ni retirar nada: %', v_r;
  end if;
  raise notice '8) la tarea retira el contacto vencido y avisa una vez al día de los cobrados de días pasados sin cerrar · ok';

  -- La corrida mensual anula los dos abandonados (sigue alcanzándolos: no
  -- están anonimizados) y en la misma corrida les retira el contacto.
  v_r := public.run_scheduled_retention('manual', 90, 7);
  if (v_r->>'ok')::boolean is not true
     or exists (select 1 from public.orders
                 where id = any (v_wait)
                   and (status <> 'cancelada' or anonymized_at is null or customer_phone is not null))
     or exists (select 1 from public.order_items where order_id = any (v_wait) and allergens <> '{}') then
    raise exception '8) la corrida mensual debía anular los abandonados sin cobrar y después retirarles el contacto: %', v_r;
  end if;
  raise notice '8) lo que la regla de los abandonados anula sola espera esa anulación; el nuevo con comprobante pierde el contacto al plazo · ok';

  -- Defensa: con un plazo menor que el mínimo no retira nada y lo avisa.
  update public.app_settings set value = to_jsonb(10) where key = 'contact_retention_days';
  v_old := pg_temp.contact_order('§8 de hace 20 días', 'entregado', interval '20 days');
  v_r := public.contact_retention_daily();
  if v_r->>'ok' is distinct from 'false' or v_r->>'error' is distinct from 'invalid_input'
     or (select anonymized_at is not null from public.orders where id = v_old)
     or not exists (select 1 from public.automation_notices
                     where jobname = 'contact-retention-daily' and message like 'El plazo de contacto (10 días)%') then
    raise exception '8) con 10 días de plazo la tarea no debía retirar nada y debía avisarlo: %', v_r;
  end if;
  raise notice '8) con un plazo menor que el mínimo la tarea no retira nada y deja el aviso · ok';
end $$;
rollback;
