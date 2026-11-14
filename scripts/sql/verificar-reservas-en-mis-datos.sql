-- =====================================================================
-- F-180 · Las reservas también van en «Mis datos» y en «Eliminar mi cuenta»
-- (migración 20261027510000, docs/02) · pruebas como postgres (CI). Cada
-- bloque va en una transacción que se deshace.
--
-- 1) export_my_data trae las reservas del cliente con sus cuentas y sus
--    pagos (sin quién del personal los verificó).
-- 2) delete_my_account deja la reserva como la conservación: «Cliente
--    eliminado», sin teléfono ni notas, cuentas «Cuenta n», pagos sin nota ni
--    captura (la captura, a la cola de borrado) y sin el vínculo; los pedidos
--    de sus cuentas también se anonimizan.
-- 3) La conservación mensual alcanza también una reserva que nadie cerró
--    («abierta») cuando su fecha pasó el plazo de contacto.
-- Las personas son sintéticas.
-- =====================================================================
\set ON_ERROR_STOP on

create or replace function pg_temp.seed(p_status text, p_days int) returns jsonb language plpgsql as $$
declare
  v_uid    uuid := gen_random_uuid();
  v_branch uuid := (select id from public.branches where is_default limit 1);
  v_res    uuid;
  v_acc    uuid;
  v_path   text := '2026-10-25/' || replace(gen_random_uuid()::text, '-', '') || '.png';
begin
  insert into auth.users (id, email) values (v_uid, 'f180-' || v_uid || '@ci.test');
  insert into public.reservations (branch_id, reserved_at, people_count, holder_name, holder_phone, customer_id,
                                   advance_plan, status, channel, notes)
  values (v_branch, now() + make_interval(days => p_days), 4, 'PRUEBA F-180 Titular', '0999999180', v_uid,
          'ninguno', p_status, 'web', 'PRUEBA nota con un dato de salud')
  returning id into v_res;
  insert into public.reservation_accounts (reservation_id, position, name)
  values (v_res, 1, 'PRUEBA F-180 Cuenta') returning id into v_acc;
  insert into public.reservation_payments (reservation_id, amount, method, status, note, receipt_url)
  values (v_res, 10, 'transferencia', 'por_verificar', 'PRUEBA pago de alguien',
          public.app_storage_host() || '/storage/v1/object/public/payment-receipts/' || v_path);
  return jsonb_build_object('uid', v_uid, 'res', v_res, 'acc', v_acc, 'path', v_path);
end $$;

-- ---------------------------------------------------------------------
-- 1) y 2)
-- ---------------------------------------------------------------------
begin;
create temp table t_f180 (s jsonb);
insert into t_f180 select pg_temp.seed('abierta', 3);
grant select on t_f180 to authenticated;
do $$
declare
  v_s   jsonb := (select s from t_f180);
  v_exp jsonb;
  v_r   jsonb;
  v_res public.reservations%rowtype;
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', v_s->>'uid', 'role', 'authenticated', 'aal', 'aal1')::text, true);
  v_exp := public.export_my_data();
  if v_exp->'reservations' is null
     or v_exp->'reservations'->0->>'holder_name' is distinct from 'PRUEBA F-180 Titular'
     or v_exp->'reservations'->0->'accounts'->0->>'name' is distinct from 'PRUEBA F-180 Cuenta'
     or v_exp->'reservations'->0->'payments'->0->>'note' is distinct from 'PRUEBA pago de alguien'
     or (v_exp->'reservations'->0->'payments'->0) ? 'verified_by' then
    raise exception 'FALLA 1: «Mis datos» debía traer la reserva con sus cuentas y pagos: %', v_exp->'reservations';
  end if;
  raise notice 'OK 1: «Mis datos» trae la reserva, sus cuentas y sus pagos';

  v_r := public.delete_my_account();
  perform set_config('request.jwt.claims', '', true);
  select * into v_res from public.reservations where id = (v_s->>'res')::uuid;
  if v_r->>'ok' is distinct from 'true'
     or v_res.holder_name <> 'Cliente eliminado' or v_res.holder_phone is not null or v_res.notes is not null
     or v_res.customer_id is not null or v_res.anonymized_at is null
     or (select name from public.reservation_accounts where id = (v_s->>'acc')::uuid) <> 'Cuenta 1'
     or exists (select 1 from public.reservation_payments
                 where reservation_id = v_res.id and (note is not null or receipt_url is not null))
     or not exists (select 1 from public.receipt_cleanup_queue
                     where path = v_s->>'path' and reason = 'delete_my_account') then
    raise exception 'FALLA 2: «Eliminar mi cuenta» debía anonimizar la reserva como la conservación: % · %',
      v_r, row_to_json(v_res);
  end if;
  raise notice 'OK 2: «Eliminar mi cuenta» anonimiza la reserva, sus cuentas y sus pagos, y encola la captura';
end $$;
rollback;

-- ---------------------------------------------------------------------
-- 3) La reserva que nadie cerró
-- ---------------------------------------------------------------------
begin;
do $$
declare
  v_s jsonb := pg_temp.seed('abierta', -400);
begin
  perform public.run_scheduled_retention('manual', 90, 7);
  if (select anonymized_at from public.reservations where id = (v_s->>'res')::uuid) is null
     or (select holder_name from public.reservations where id = (v_s->>'res')::uuid) <> 'Cliente' then
    raise exception 'FALLA 3: una reserva abierta de hace 400 días también debía anonimizarse';
  end if;
  raise notice 'OK 3: la conservación alcanza la reserva que nadie cerró';
end $$;
rollback;
