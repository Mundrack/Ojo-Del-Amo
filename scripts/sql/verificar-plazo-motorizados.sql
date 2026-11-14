-- Plazo de los motorizados desactivados (H17, DR20 provisional) con fechas
-- simuladas, como postgres: purge_inactive_drivers borra solo a los
-- desactivados hace más de driver_retention_days, y el despacho que los
-- nombraba se queda sin motorizado pero con su costo.
-- Corre en la CI contra el Supabase local:
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f scripts/sql/verificar-plazo-motorizados.sql
-- Todo va en una transacción que se deshace al final: no deja filas.
begin;

do $$
declare
  v_old    uuid;
  v_recent uuid;
  v_active uuid;
  v_order  uuid;
  v_n      int;
begin
  insert into public.delivery_drivers (alias, phone, active, deactivated_at)
  values ('Prueba plazo viejo', '0990000001', false, now() - interval '40 days')
  returning id into v_old;
  insert into public.delivery_drivers (alias, phone, active, deactivated_at)
  values ('Prueba plazo reciente', '0990000002', false, now() - interval '5 days')
  returning id into v_recent;
  insert into public.delivery_drivers (alias, phone)
  values ('Prueba plazo activo', '0990000003')
  returning id into v_active;

  select id into v_order from public.orders order by created_at desc limit 1;
  if v_order is not null then
    insert into public.order_delivery (order_id, driver_id, driver_cost, dispatched_at)
    values (v_order, v_old, 2.5, now())
    on conflict (order_id) do update set driver_id = excluded.driver_id,
      driver_cost = excluded.driver_cost, dispatched_at = excluded.dispatched_at;
  end if;

  v_n := public.purge_inactive_drivers();
  if exists (select 1 from public.delivery_drivers where id = v_old) then
    raise exception 'H17: el motorizado desactivado hace 40 días no se borró';
  end if;
  if not exists (select 1 from public.delivery_drivers where id = v_recent)
     or not exists (select 1 from public.delivery_drivers where id = v_active) then
    raise exception 'H17: se borró un motorizado dentro de su plazo o activo';
  end if;
  if v_order is not null and exists (
    select 1 from public.order_delivery
     where order_id = v_order and (driver_id is not null or driver_cost <> 2.5)
  ) then
    raise exception 'H17: el despacho no quedó sin motorizado o perdió su costo';
  end if;
  raise notice 'H17: plazo de motorizados OK (% borrados)', v_n;
end $$;

rollback;
