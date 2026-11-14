-- =====================================================================
-- F-184 · Los topes de intentos no guardan el teléfono ni la IP en claro
--
-- rate_limits.key guardaba en claro los dígitos del teléfono del cliente
-- (order_phone_hour) y la IP de cada tope, y lo de más de un día se borraba
-- solo al azar (1 de cada 50 llamadas); el mapa de conservación nombraba
-- solo las IP (B9.3, parte 4).
-- - La llave rate_limit_hmac_key en Vault (no sale de la base) y
--   rate_limit_key (interna): la clave de un tope es su HMAC; sin la llave
--   (una base restaurada sin Vault), su SHA-256, nunca el texto.
-- - rate_limit_hit v2 guarda y cuenta con esa clave: el tope cuenta igual.
-- - Las claves que ya estaban se convierten.
-- - run_scheduled_retention v13 borra cada mes lo de más de un día (además
--   del borrado al azar de siempre).
--
-- Idempotente.
-- =====================================================================

do $$
begin
  if not exists (select 1 from vault.secrets where name = 'rate_limit_hmac_key') then
    perform vault.create_secret(
      encode(extensions.gen_random_bytes(32), 'hex'),
      'rate_limit_hmac_key',
      'Clave HMAC de las claves de los topes de intentos (F-184): el teléfono y la IP no se guardan en claro. No sale de la base.');
  end if;
end $$;

create or replace function public.rate_limit_key(p text)
returns text
language sql stable security definer
set search_path = public, extensions
as $$
  select coalesce(
    encode(extensions.hmac(p,
      (select decrypted_secret from vault.decrypted_secrets where name = 'rate_limit_hmac_key' limit 1),
      'sha256'), 'hex'),
    encode(extensions.digest(p, 'sha256'), 'hex'));
$$;
revoke all on function public.rate_limit_key(text) from public, anon, authenticated;
comment on function public.rate_limit_key(text) is
  'F-184: la clave guardada de un tope de intentos: HMAC con la llave rate_limit_hmac_key de Vault (sin ella, SHA-256); nunca el teléfono ni la IP en claro. La usa rate_limit_hit.';

create or replace function public.rate_limit_hit(p_scope text, p_key text, p_limit integer, p_window_seconds integer)
returns boolean
language plpgsql security definer
set search_path = public
as $fn$
declare v_bucket timestamptz; v_hits integer; v_key text;
begin
  if p_key is null or p_key = '' then return false; end if;
  if not public.rate_limits_active() then return false; end if;
  v_bucket := to_timestamp(floor(extract(epoch from now()) / p_window_seconds) * p_window_seconds);
  -- F-184: la clave (el teléfono, la IP…) se guarda como HMAC, nunca en claro.
  v_key := public.rate_limit_key(p_key);
  insert into public.rate_limits (scope, key, bucket, hits)
  values (p_scope, v_key, v_bucket, 1)
  on conflict (scope, key, bucket) do update set hits = public.rate_limits.hits + 1
  returning hits into v_hits;
  if random() < 0.02 then
    delete from public.rate_limits where bucket < now() - interval '1 day';
  end if;
  return v_hits > p_limit;
end $fn$;

revoke all on function public.rate_limit_hit(text, text, integer, integer) from public;
revoke execute on function public.rate_limit_hit(text, text, integer, integer) from anon, authenticated;

create or replace function public.run_scheduled_retention(
  p_source        text default 'cron',
  p_contact_days  int  default null,
  p_billing_years int  default null
)
returns jsonb
language plpgsql security definer
set search_path = public
as $fn$
declare
  v_res_receipts int := 0;
  v_res_ids    text[];
  v_uid        uuid := auth.uid();
  v_run_id     bigint;
  v_ids        uuid[];
  v_billing    int := 0;
  v_receipts   int := 0;
  v_cancelled  int := 0;
  v_other_days int;
  v_id         uuid;
  v_abandoned  uuid[];
  v_hr         jsonb;
  -- 6.9: una suscripción de un pedido abierto hace más de esto ya no avisa nada.
  c_push_days  constant int := 30;
  -- 6.5 (B6.3): las alergias guardadas en la cuenta, 24 meses sin pedidos
  -- (como los clientes frecuentes; plazo propuesto, lo confirma el abogado).
  c_allergen_months constant int := 24;
  v_allergens  int := 0;
  -- F-52 (B6.6): los plazos de la foto de lo de RRHH (se leen en el paso h).
  v_payroll_years int;
  v_health_years  int;
begin
  if p_source not in ('cron', 'manual') then
    p_source := 'manual';
  end if;
  -- Sin argumentos, los plazos son los de Configuración → Datos (H07).
  p_contact_days  := coalesce(p_contact_days,
    (select public.try_int(value #>> '{}') from public.app_settings where key = 'contact_retention_days'), 90);
  p_billing_years := coalesce(p_billing_years,
    (select public.try_int(value #>> '{}') from public.app_settings where key = 'billing_retention_years'), 7);
  if p_contact_days < 30 or p_billing_years < 1 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El plazo mínimo es de 30 días para contacto y 1 año para facturación.');
  end if;

  insert into public.retention_runs (source, contact_days, billing_years)
  values (p_source, p_contact_days, p_billing_years)
  returning id into v_run_id;

  begin
    -- 0) Pedidos abandonados: nadie los cerró. Se cancelan (el trigger devuelve
    --    el stock y deja el evento) y así entran en la retención de abajo.
    --    Las reservas cuentan desde su fecha, no desde que se pidieron.
    --    4.2: los nuevos sin pagar los cancela cancel_expired_unpaid (la misma
    --    regla que la tarea de cada 15 minutos, con su motivo); aquí quedan
    --    los que se quedaron en la cocina.
    v_cancelled := public.cancel_expired_unpaid();
    v_other_days := coalesce((select public.try_int(value #>> '{}') from public.app_settings where key = 'abandoned_other_days'), 7);
    select coalesce(array_agg(id order by id), '{}'::uuid[]) into v_abandoned
      from public.orders
     where anonymized_at is null
       and status in ('preparando', 'motorizado', 'retirada')
       -- Revisión de P4: solo los que no se cobraron. Uno cobrado y olvidado
       -- en la cocina se cerraba como cancelado y cobrado, sin devolución, y
       -- desde P4 ya no había cómo arreglarlo: lo resuelve una persona.
       and payment_status = 'pendiente'
       -- 6.1 B: una cuenta con parte pagada por el anticipo la resuelve una persona.
       and public.order_advance_applied(id) = 0
       and greatest(created_at, coalesce(reservation_at, created_at)) < now() - make_interval(days => greatest(v_other_days, 1));
    -- F-16a (B9.3): varios pedidos en una transacción devuelven stock. Primero
    -- los pedidos y después los insumos de todos, en orden de id (como
    -- cancel_unpaid_batch y create_order); si no, un pedido nuevo con los
    -- mismos insumos podía cruzarse con esta tanda.
    perform 1 from public.orders where id = any (v_abandoned) order by id for update;
    perform 1 from public.inventory_items
     where id in (select public.try_uuid(e.key)
                    from public.orders o
                    cross join lateral jsonb_each(o.stock_consumed) e
                   where o.id = any (v_abandoned) and jsonb_typeof(o.stock_consumed) = 'object'
                     and o.stock_restored_at is null)
     order by id
       for update;
    foreach v_id in array v_abandoned
    loop
      begin
        update public.orders set status = 'cancelada' where id = v_id;
        v_cancelled := v_cancelled + 1;
      exception when others then
        raise warning 'run_scheduled_retention no pudo cancelar %: % / %', v_id, sqlstate, sqlerrm;
        insert into public.automation_notices (jobname, ref_id, message)
        values ('retention-monthly', v_id, left(format('No se pudo cancelar el pedido %s: %s', upper(left(v_id::text, 8)), sqlerrm), 300));
      end;
    end loop;

    -- a) Pedidos cerrados con datos de contacto vencidos.
    select coalesce(array_agg(id), '{}'::uuid[]) into v_ids
      from public.orders
     where anonymized_at is null
       and status in ('entregado', 'cancelada')
       and created_at < now() - make_interval(days => p_contact_days);

    -- b) Sus comprobantes, a la cola de borrado del bucket.
    insert into public.receipt_cleanup_queue (path, reason)
    select public.receipt_path(payment_receipt_url), 'retention'
      from public.orders
     where id = any(v_ids)
       and public.receipt_path(payment_receipt_url) is not null
    on conflict (path) do nothing;
    get diagnostics v_receipts = row_count;

    -- c) Contacto operativo.
    update public.orders
       set customer_phone = null, address = null, delivery_reference = null,
           notes = null, allergy_notes = null, health_consent_at = null,
           payment_receipt_url = null,
           customer_name = case when billing_type = 'factura' then customer_name else 'Cliente' end,
           billing_name  = case when billing_type = 'factura' then billing_name end,
           billing_email = case when billing_type = 'factura' then billing_email end,
           anonymized_at = now()
     where id = any(v_ids);

    update public.order_items set notes = null
     where order_id = any(v_ids) and notes is not null;

    -- F-126 (B9.3): las notas que escribió una persona en los eventos del
    -- pedido (el motivo de «Otro motivo», el de una devolución) pueden llevar
    -- un nombre: se van con el contacto. Las del sistema (sin actor) quedan.
    update public.order_events set note = null
     where order_id = any(v_ids) and actor is not null and note is not null;
    -- F-183: el mismo texto sigue en las devoluciones, los ajustes y la
    -- bitácora del pedido: también se va (en la bitácora queda la marca).
    update public.refund_requests set note = null, decision_note = null
     where order_id = any(v_ids) and (note is not null or decision_note is not null);
    update public.order_refunds set note = null where order_id = any(v_ids) and note is not null;
    update public.order_adjustments set note = null where order_id = any(v_ids) and note is not null;
    perform public.audit_redact_free_text('order', (select array_agg(x::text) from unnest(v_ids) x));

    insert into public.order_events (order_id, event, actor, note)
    select unnest(v_ids), 'anonimizado', v_uid,
           format('Conservación (%s): datos de contacto retirados a los %s días', p_source, p_contact_days);

    -- c-bis) 6.1 B (revisión, #13): las reservas con el contacto vencido
    --    (desde su fecha; F-180: también la que sigue «abierta» porque nadie
    --    la cerró): el titular, su teléfono, las
    --    notas, los nombres de las cuentas y las notas de los pagos; los
    --    comprobantes de sus pagos, a la cola de borrado del bucket.
    insert into public.receipt_cleanup_queue (path, reason)
    select public.receipt_path(rp.receipt_url), 'retention'
      from public.reservation_payments rp
      join public.reservations r on r.id = rp.reservation_id
     where r.anonymized_at is null
       and r.reserved_at < now() - make_interval(days => p_contact_days)
       and public.receipt_path(rp.receipt_url) is not null
    on conflict (path) do nothing;
    get diagnostics v_res_receipts = row_count;
    v_receipts := v_receipts + v_res_receipts;
    update public.reservation_payments rp
       set note = null, receipt_url = null
      from public.reservations r
     where r.id = rp.reservation_id and r.anonymized_at is null
       and r.reserved_at < now() - make_interval(days => p_contact_days)
       and (rp.note is not null or rp.receipt_url is not null);
    update public.reservation_accounts a
       set name = 'Cuenta ' || a.position
      from public.reservations r
     where r.id = a.reservation_id and r.anonymized_at is null
       and r.reserved_at < now() - make_interval(days => p_contact_days);
    with anon as (
      update public.reservations
         set holder_name = 'Cliente', holder_phone = null, notes = null, anonymized_at = now()
       where anonymized_at is null
         and reserved_at < now() - make_interval(days => p_contact_days)
      returning id)
    select coalesce(array_agg(id::text), '{}'::text[]) into v_res_ids from anon;
    -- F-183: y el motivo escrito en su bitácora.
    perform public.audit_redact_free_text('reservation', v_res_ids);

    -- d) Facturación, pasados los años de obligación tributaria.
    update public.orders
       set customer_name = 'Cliente', billing_name = null, billing_id = null,
           billing_email = null, billing_address = null
     where billing_type = 'factura'
       and created_at < now() - make_interval(years => p_billing_years)
       and (customer_name <> 'Cliente' or billing_name is not null or billing_id is not null
            or billing_email is not null or billing_address is not null);
    get diagnostics v_billing = row_count;

    -- e) 8.2: lo vencido de RRHH (R6: se anonimiza, no se borra). Si falla
    --    (un parámetro legal que falta), avisa y lo de arriba sigue.
    begin
      v_hr := public.hr_anonymize_expired();
    exception when others then
      raise warning 'hr_anonymize_expired falló: % / %', sqlstate, sqlerrm;
      insert into public.automation_notices (jobname, message)
      values ('retention-monthly', left('La conservación de RRHH falló: ' || sqlerrm, 300));
      v_hr := jsonb_build_object('error', left(sqlerrm, 300));
    end;

    -- e-bis) F-184: los topes de intentos de más de un día (además del
    --    borrado al azar de rate_limit_hit).
    delete from public.rate_limits where bucket < now() - interval '1 day';

    -- f) 6.9: las suscripciones a los avisos que quedaron vivas (un pedido
    --    cerrado sin su último aviso, o abierto hace más de un mes) terminan;
    --    queda la fila sin el endpoint ni las claves.
    update public.push_subscriptions s
       set ended_at = now(), end_reason = 'conservacion', endpoint = null, p256dh = null, auth = null
      from public.orders o
     where o.id = s.order_id and s.ended_at is null
       and (o.status in ('entregado', 'cancelada') or o.created_at < now() - make_interval(days => c_push_days));

    -- g) 6.5 (B6.3): las alergias guardadas en una cuenta que no pidió ni las
    --    cambió en el plazo (dato de salud): se borran.
    delete from public.profile_allergens a
     where a.updated_at < now() - make_interval(months => c_allergen_months)
       and not exists (select 1 from public.orders o
                        where o.customer_id = a.user_id
                          and o.created_at >= now() - make_interval(months => c_allergen_months));
    get diagnostics v_allergens = row_count;

    -- h) F-52 (B6.6): la foto de un borrador de RRHH borrado (nómina,
    --    utilidades, salidas, ausencias, turnos) dura lo que su dato: los
    --    permisos de ausencia, el plazo de salud; lo demás, el de la nómina.
    --    Si falta un parámetro legal, avisa y lo de arriba sigue (como e).
    --    Revisión de B6.6 (F-98): como hr_anonymize_expired, no toca lo de
    --    una persona con un documento retenido por un juicio (legal_hold).
    begin
      v_payroll_years := public.legal_num('payroll_record_retention_years')::int;
      v_health_years := public.legal_num('health_record_retention_years')::int;
      delete from public.deleted_rows d
       where d.table_name in ('payroll_runs', 'payroll_adjustments', 'profit_sharing_runs',
                              'employee_termination_lines', 'work_shifts', 'employee_leaves')
         and d.deleted_at < now() - make_interval(years => case when d.table_name = 'employee_leaves'
                                                               then v_health_years else v_payroll_years end)
         and not exists (
               select 1
                 from (select public.try_uuid(d.row_data->>'employee_id') as e
                       union all
                       select public.try_uuid(x->>'employee_id')
                         from jsonb_array_elements(case when jsonb_typeof(d.row_data->'slips') = 'array'
                                                        then d.row_data->'slips' else '[]'::jsonb end) x
                       union all
                       select public.try_uuid(x->>'employee_id')
                         from jsonb_array_elements(case when jsonb_typeof(d.row_data->'lines') = 'array'
                                                        then d.row_data->'lines' else '[]'::jsonb end) x
                       union all
                       select t.employee_id from public.employee_terminations t
                        where t.id = public.try_uuid(d.row_data->>'termination_id')) ids
                where ids.e is not null and public.employee_on_legal_hold(ids.e));
    exception when others then
      raise warning 'la conservación de las fotos de RRHH falló: % / %', sqlstate, sqlerrm;
      insert into public.automation_notices (jobname, message)
      values ('retention-monthly', left('La conservación de las fotos de RRHH falló: ' || sqlerrm, 300));
    end;
  exception when others then
    raise warning 'run_scheduled_retention falló: % / %', sqlstate, sqlerrm;
    insert into public.automation_notices (jobname, message)
    values ('retention-monthly', left('La conservación falló: ' || sqlerrm, 300));
    update public.retention_runs
       set finished_at = now(), ok = false, error = left(sqlstate || ' ' || sqlerrm, 500)
     where id = v_run_id;
    return jsonb_build_object('ok', false, 'error', 'internal_error',
      'message', 'No se pudo ejecutar la política de conservación.', 'run_id', v_run_id);
  end;

  update public.retention_runs
     set finished_at = now(), ok = true,
         abandoned_cancelled = v_cancelled,
         contact_anonymized = coalesce(array_length(v_ids, 1), 0),
         billing_anonymized = v_billing,
         receipts_queued = v_receipts,
         hr_anonymized = v_hr,
         allergen_profiles_deleted = v_allergens
   where id = v_run_id;

  return jsonb_build_object('ok', true,
    'run_id', v_run_id,
    'abandoned_cancelled', v_cancelled,
    'contact_anonymized', coalesce(array_length(v_ids, 1), 0),
    'billing_anonymized', v_billing, 'receipts_queued', v_receipts, 'hr_anonymized', v_hr,
    'allergen_profiles_deleted', v_allergens);
end;
$fn$;

comment on function public.run_scheduled_retention(text, int, int) is
  'Política de conservación sin sesión (H08): la llama el job retention-monthly de pg_cron y, con admin, anonymize_old_orders. Deja una fila en retention_runs. Desde 8.2 también anonimiza lo vencido de RRHH (hr_anonymize_expired) en su propio bloque; desde 6.9 termina las suscripciones a los avisos que quedaron vivas; desde 6.5 (B6.3) borra las alergias guardadas en cuentas sin pedidos ni cambios en 24 meses; desde B6.6 (F-52) borra la foto de los borradores de RRHH borrados al vencer el plazo de su dato. F-180: el paso c-bis alcanza también la reserva abierta cuya fecha pasó el plazo. F-183: con el contacto se van los motivos escritos a mano (devoluciones, ajustes y la bitácora del pedido o la reserva). F-184: borra cada mes los topes de intentos de más de un día.';
revoke all on function public.run_scheduled_retention(text, int, int) from public, anon, authenticated;

-- Las claves que ya estaban, convertidas (antes eran el texto).
update public.rate_limits set key = public.rate_limit_key(key) where key !~ '^[0-9a-f]{64}$';
