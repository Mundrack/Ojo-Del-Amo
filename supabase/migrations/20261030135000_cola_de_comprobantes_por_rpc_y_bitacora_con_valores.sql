-- =====================================================================
-- La cola de comprobantes se marca solo por la base, con bitácora; la
-- bitácora de los ajustes guarda el antes y el después; la conservación
-- cuenta las reservas, y la tarea de clientes frecuentes no escribe su plazo
-- a mano (F-373 y F-346 b; D97). Lote 2b, frente «Configuración y textos»
-- (3-nov).
--
-- 1) mark_receipts_removed(p_ids bigint[]) (nueva): Datos personales →
--    «Borrar de Storage» marcaba la cola con un UPDATE desde el navegador
--    (la policy receipt_cleanup_admin_all, FOR ALL, se lo permitía al dueño;
--    D55 solo cerró anon) y no quedaba rastro de qué se borró. Ahora la marca
--    esta función: solo el dueño (is_admin), de 1 a 200 ids, y deja
--    data.receipts_removed con cuántos y cuáles (los ids, sin las rutas).
-- 2) receipt_cleanup_queue sin INSERT, UPDATE ni DELETE para public, anon y
--    authenticated, y su policy pasa a solo lectura del dueño
--    (receipt_cleanup_admin_select). La escriben las funciones SECURITY
--    DEFINER de postgres (delete_my_account, discard_receipt,
--    anonymize_expired_contact, run_scheduled_retention,
--    receipts_enqueue_orphans…), service_role (la Edge Function
--    receipt-cleanup, con receipts_pending y receipts_mark_removed) y esta
--    RPC: ninguna cambia.
-- 3) audit_app_setting v2 = v1 (20261012120000_g01_bitacora.sql:208) con
--    `{from, to}` en config.setting_changed en vez de `{}`. G01 guardaba «la
--    clave, nunca el valor» como regla única; ningún valor de app_settings
--    es un secreto (las claves van a Vault, D29) y el dueño necesita saber
--    qué cambió (F-373). El correo de avisos de la IA (de una persona del
--    equipo) queda como «***», y un valor de más de 600 caracteres (el lote
--    de la semilla de demostración, que no edita nadie) como «[…]». Los
--    sensibles siguen además en config.sensitive_setting_changed (S15).
-- 4) retention_runs.reservations_anonymized (columna nueva, nula en las
--    corridas de antes) y run_scheduled_retention v16 = v15
--    (20261029240000_conservacion_diaria_del_contacto.sql:162) con solo esa
--    cuenta (las reservas del paso c-bis) en la fila y en el JSON.
--    get_retention_status no cambia: devuelve la fila entera.
-- 5) automation_catalog v13 = v12
--    (20261029240000_conservacion_diaria_del_contacto.sql:607) con solo la
--    descripción de loyalty-unlink-daily: decía «más de 24 meses», pero la
--    tarea lee loyalty_window_months (6 a 36, Configuración → Marketing)
--    (F-346 b). messages/es.json repite el texto exacto
--    (automatizaciones.test.ts).
--
-- Si otra migración posterior redefine alguna de estas funciones, se arma
-- sobre esta (D83, D84): los cambios exactos están arriba.
-- Idempotente (create or replace, if not exists, drop policy if exists,
-- revoke y grant) y no destructiva: quita privilegios, no datos; la columna
-- nueva nace nula.
-- =====================================================================

-- 1) La cola de comprobantes se marca por la base, con bitácora.
create or replace function public.mark_receipts_removed(p_ids bigint[])
returns jsonb
language plpgsql security definer
set search_path = public
as $fn$
declare
  -- Las tandas del panel son de 50 (lib/services/retention.ts); el tope es
  -- el de receipts_pending, la misma cola.
  c_max   constant int := 200;
  v_count int;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el dueño marca los comprobantes borrados.');
  end if;
  -- Validar antes de usar: ni nulo, ni vacío, ni más del tope, ni un id nulo.
  if p_ids is null or cardinality(p_ids) not between 1 and c_max
     or array_position(p_ids, null) is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Se marcan de 1 a 200 comprobantes a la vez.');
  end if;
  update public.receipt_cleanup_queue set processed_at = now()
   where id = any (p_ids) and processed_at is null;
  get diagnostics v_count = row_count;
  -- Los ids, no las rutas: la ruta de un comprobante no le dice nada al
  -- dueño y la fila de la cola la conserva.
  perform public.log_audit('data.receipts_removed', 'receipt_cleanup_queue', null,
    jsonb_build_object('count', v_count, 'ids', to_jsonb(p_ids)));
  return jsonb_build_object('ok', true, 'marked', v_count);
end $fn$;

revoke all on function public.mark_receipts_removed(bigint[]) from public, anon, authenticated;
grant execute on function public.mark_receipts_removed(bigint[]) to authenticated;
comment on function public.mark_receipts_removed(bigint[]) is
  'F-373 (20261030135000): Datos personales marca como borrados los comprobantes que el dueño quitó del bucket (de 1 a 200 por llamada). Solo el dueño; deja data.receipts_removed con cuántos y sus ids. Nadie escribe receipt_cleanup_queue por la API.';

-- 2) Nadie escribe la cola por la API; el dueño solo la lee.
revoke insert, update, delete on table public.receipt_cleanup_queue from public, anon, authenticated;
drop policy if exists "receipt_cleanup_admin_all" on public.receipt_cleanup_queue;
drop policy if exists receipt_cleanup_admin_select on public.receipt_cleanup_queue;
create policy receipt_cleanup_admin_select on public.receipt_cleanup_queue
  for select to authenticated
  using ((select public.is_admin()));
comment on table public.receipt_cleanup_queue is
  'Rutas de comprobantes por borrar del bucket payment-receipts (Supabase no deja borrarlos desde SQL). La escriben funciones SECURITY DEFINER y service_role; el dueño la lee y marca lo borrado solo con mark_receipts_removed (F-373, 20261030135000), que deja la bitácora.';

-- 3) La bitácora de los ajustes guarda el antes y el después.
create or replace function public.audit_app_setting()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  -- F-373: el correo de avisos de la IA es de una persona del equipo: la
  -- bitácora (5 años) guarda que cambió, no cuál era.
  c_masked_keys constant text[] := array['ai_notify_email'];
  c_masked      constant jsonb := '"***"'::jsonb;
  -- Lo que el panel edita cabe de sobra (el mensaje del envío llega a 500
  -- caracteres); más que esto es el lote de la semilla de demostración.
  c_max_chars   constant int := 600;
  c_too_long    constant jsonb := '"[…]"'::jsonb;
  v_from jsonb;
  v_to   jsonb;
begin
  if tg_op = 'INSERT' or new.value is distinct from old.value then
    v_from := case when tg_op = 'UPDATE' then old.value end;
    v_to := new.value;
    if new.key = any (c_masked_keys) then
      v_from := case when coalesce(v_from #>> '{}', '') = '' then v_from else c_masked end;
      v_to := case when coalesce(v_to #>> '{}', '') = '' then v_to else c_masked end;
    end if;
    if length(v_from::text) > c_max_chars then v_from := c_too_long; end if;
    if length(v_to::text) > c_max_chars then v_to := c_too_long; end if;
    perform public.log_audit('config.setting_changed', 'app_setting', new.key,
      jsonb_build_object('from', v_from, 'to', v_to));
  end if;
  return new;
end $$;

revoke all on function public.audit_app_setting() from public, anon, authenticated;
comment on function public.audit_app_setting() is
  'G01: deja config.setting_changed al crear o cambiar una clave de app_settings. Desde F-373 (20261030135000) con el antes y el después (from, to): el correo de avisos de la IA como «***» y un valor de más de 600 caracteres como «[…]».';

-- 4) La conservación cuenta las reservas.
alter table public.retention_runs add column if not exists reservations_anonymized integer
  constraint retention_runs_reservations_anonymized_check check (reservations_anonymized >= 0);
comment on column public.retention_runs.reservations_anonymized is
  'F-373: reservas que la corrida dejó sin su contacto (paso c-bis de run_scheduled_retention); nula en las corridas anteriores a 20261030135000.';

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
  v_run_id     bigint;
  v_billing    int := 0;
  v_receipts   int := 0;
  v_contact    jsonb;
  v_contact_n  int := 0;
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

    -- a–c) El contacto vencido de los pedidos, cerrados o no (D63): una sola
    --    regla con la tarea diaria contact-retention-daily (D64).
    v_contact   := public.anonymize_expired_contact(p_contact_days, p_source);
    v_contact_n := coalesce((v_contact->>'contact_anonymized')::int, 0);
    v_receipts  := coalesce((v_contact->>'receipts_queued')::int, 0);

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
    -- F-197: y las notas de las devoluciones de su anticipo.
    update public.reservation_refund_requests q
       set note = null, decision_note = null
      from public.reservations r
     where r.id = q.reservation_id and r.anonymized_at is null
       and r.reserved_at < now() - make_interval(days => p_contact_days)
       and (q.note is not null or q.decision_note is not null);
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
         contact_anonymized = v_contact_n,
         billing_anonymized = v_billing,
         receipts_queued = v_receipts,
         hr_anonymized = v_hr,
         allergen_profiles_deleted = v_allergens,
         -- F-373: y las reservas que perdieron su contacto (paso c-bis).
         reservations_anonymized = coalesce(array_length(v_res_ids, 1), 0)
   where id = v_run_id;

  return jsonb_build_object('ok', true,
    'run_id', v_run_id,
    'abandoned_cancelled', v_cancelled,
    'contact_anonymized', v_contact_n,
    'billing_anonymized', v_billing, 'receipts_queued', v_receipts, 'hr_anonymized', v_hr,
    'allergen_profiles_deleted', v_allergens,
    'reservations_anonymized', coalesce(array_length(v_res_ids, 1), 0));
end;
$fn$;
revoke all on function public.run_scheduled_retention(text, int, int) from public, anon, authenticated;
comment on function public.run_scheduled_retention(text, int, int) is
  'Política de conservación sin sesión (H08): la llama el job retention-monthly de pg_cron y, con admin, anonymize_old_orders. Deja una fila en retention_runs. Desde 8.2 también anonimiza lo vencido de RRHH (hr_anonymize_expired) en su propio bloque; desde 6.9 termina las suscripciones a los avisos que quedaron vivas; desde 6.5 (B6.3) borra las alergias guardadas en cuentas sin pedidos ni cambios en 24 meses; desde B6.6 (F-52) borra la foto de los borradores de RRHH borrados al vencer el plazo de su dato. F-180: el paso c-bis alcanza también la reserva abierta cuya fecha pasó el plazo. F-183: con el contacto se van los motivos escritos a mano (devoluciones, ajustes y la bitácora del pedido o la reserva). F-184: borra cada mes los topes de intentos de más de un día. F-197: también las notas de las devoluciones del anticipo de la reserva. D63/D64 (F-273, F-274): el contacto de los pedidos, cerrados o no, lo retira anonymize_expired_contact, la misma regla que corre cada día la tarea contact-retention-daily (aquí después del paso 0, que antes anula los abandonados). F-373 (20261030135000): la fila y el JSON cuentan también las reservas que perdieron su contacto (reservations_anonymized).';

-- 5) La tarea de clientes frecuentes sin el plazo escrito a mano.
create or replace function public.automation_catalog()
returns table (
  jobname       text,
  title         text,
  description   text,
  category      text,
  pausable      boolean,
  schedule_kind text,
  sort_order    int
)
language sql
immutable
set search_path = public
as $$
  values
    ('sri-dispatch', 'Envío de facturas al SRI (respaldo)',
     'Cada cobro ya envía su factura al SRI en el acto. Esta tarea es el respaldo: cada minuto manda las que quedaron en cola y reintenta las que fallaron, como máximo cada 15 minutos. El SRI pide enviarlas sin demora: no se pausa ni cambia de horario.',
     'legal', false, 'fixed', 10),
    ('payphone-reverse', 'Anulaciones en PayPhone',
     'Cada 5 minutos anula en PayPhone los cobros con tarjeta en línea cuya devolución se autorizó y que la pantalla de quien autorizó no alcanzó a anular. PayPhone solo anula el mismo día: después, la devolución va por transferencia. Es el dinero del cliente: no se pausa. Con PayPhone apagado no hace nada.',
     'legal', false, 'fixed', 15),
    ('retention-monthly', 'Conservación de datos personales',
     'Retira los datos de contacto y de facturación que cumplieron su plazo (Configuración → Datos) y cancela los pedidos abandonados. La exige la LOPDP.',
     'legal', false, 'monthly', 20),
    ('contact-retention-daily', 'Contacto de los pedidos vencido',
     'Cada día retira el teléfono, la dirección, las notas y las alergias de los pedidos que cumplieron el plazo de contacto (Configuración → Datos), estén cerrados o no, y avisa de los pedidos cobrados de días pasados que nadie marcó «Entregado». La exige la LOPDP.',
     'legal', false, 'daily', 25),
    ('delivery-coords-daily', 'Ubicaciones de entrega vencidas',
     'Borra las coordenadas de los domicilios que pasaron el plazo de contacto.',
     'legal', false, 'daily', 30),
    ('loyalty-unlink-daily', 'Plazo de clientes frecuentes',
     'Desvincula del programa de clientes frecuentes los pedidos que pasaron el plazo del programa (Configuración → Marketing) y borra el nombre y la cédula de quien no pidió en ese tiempo.',
     'legal', false, 'daily', 40),
    ('delivery-drivers-daily', 'Motorizados dados de baja',
     'Borra los datos de los motorizados desactivados que cumplieron su plazo.',
     'legal', false, 'daily', 50),
    ('receipt-cleanup-daily', 'Archivos vencidos',
     'Borra del almacenamiento los comprobantes, los documentos del personal, las facturas y las imágenes con IA que cumplieron su plazo de conservación, y las capturas de pago que nadie usó en 24 horas.',
     'legal', false, 'daily', 60),
    ('audit-log-monthly', 'Plazo de la bitácora',
     'Borra las filas de la bitácora de más de 5 años.',
     'legal', false, 'monthly', 70),
    ('legal-watch-purge-monthly', 'Copias del vigilante normativo',
     'Borra las copias de fuentes oficiales de más de 400 días que no respaldan ninguna detección.',
     'legal', false, 'monthly', 80),
    ('unpaid-expiry', 'Pedidos sin pagar vencidos',
     'Cada 15 minutos cancela los pedidos nuevos que nadie pagó en el plazo de Configuración → Datos (las reservas cuentan desde su fecha), con el motivo «No llegó el pago», y devuelve su stock.',
     'negocio', true, 'fixed', 100),
    ('refund-expiry', 'Devoluciones sin decidir',
     'Cada 15 minutos vence las devoluciones pedidas que nadie autorizó ni rechazó en 72 horas y libera su pedido; si todavía hace falta, se pide de nuevo.',
     'negocio', true, 'fixed', 105),
    ('reservations-closeout-daily', 'Reservas de días pasados',
     'Lleva a «Ventas sin comprobante» las cuentas de reserva cobradas que no se marcaron «Entregado», avisa de las reservas pasadas sin cerrar y vence las devoluciones del anticipo que nadie decidió en 72 horas.',
     'negocio', true, 'daily', 107),
    ('accounting-daily', 'Asientos contables automáticos',
     'Pasa al libro diario lo del día anterior: ventas, caja, compras, gastos y nómina. Sin la contabilidad encendida no hace nada.',
     'negocio', true, 'daily', 110),
    ('compliance-daily', 'Calendario de obligaciones',
     'Pone al día las fechas de declaraciones y pagos (SRI e IESS) y manda los recordatorios por correo.',
     'negocio', true, 'daily', 120),
    ('legal-watch-checks-daily', 'Valores legales por vencer',
     'Revisa qué valores legales de la nómina se acaban pronto o no llegaron, y deja el aviso.',
     'negocio', true, 'daily', 130),
    ('translation-dispatch', 'Traducción de la carta con IA',
     'Cada 5 minutos traduce con la IA lo que cambió en la carta (platos, opciones, ingredientes y categorías), dentro de su tope del mes. Con la traducción en el navegador, la de fábrica, no hace nada.',
     'negocio', true, 'fixed', 140),
    ('cron-history-weekly', 'Historial de las tareas',
     'Cada semana borra el registro de las corridas de las tareas programadas de más de 30 días; deja la última de cada tarea, la que se ve aquí.',
     'negocio', true, 'weekly', 150),
    ('zone-stats-daily', 'Ventas por sector',
     'Recalcula las ventas por sector del mapa de Marketing.',
     'marketing', true, 'daily', 210),
    ('sources-weekly', 'Fuentes oficiales (YouTube e Instagram)',
     'Recoge las publicaciones de las cuentas que sigues en YouTube e Instagram; conviene que corra antes del lote de la IA. Sin claves no hace nada.',
     'marketing', true, 'weekly', 220),
    ('ai-weekly', 'Lote semanal de la IA',
     'Prepara las propuestas de contenido de la semana, dentro del tope de gasto. Si la semana ya está lista, no hace nada.',
     'marketing', true, 'weekly', 230)
$$;

revoke all on function public.automation_catalog() from public, anon, authenticated;
comment on function public.automation_catalog() is
  '2.5: las tareas de pg_cron que ve el dueño en Configuración → Automatizaciones: qué hacen, tipo, si se pausan (las legales no) y qué forma de horario admiten. 3.1: sri-dispatch queda de respaldo cada minuto. B7.1: translation-dispatch cada 5 minutos. B8.8: la limpieza diaria también borra las imágenes con IA. B9.1: refund-expiry cada 15 minutos y cron-history-weekly (el historial de las tareas). F-140: payphone-reverse cada 5 minutos (no se pausa). F-174: la limpieza diaria también borra las capturas de pago sin usar. F-181: el plazo de clientes frecuentes también borra a quien no volvió. B11.5: reservations-closeout-daily (las reservas de días pasados). F-274 (D64): contact-retention-daily, el contacto vencido cada día (legal, no se pausa). F-346 (20261030135000): loyalty-unlink-daily sin el plazo escrito a mano (lo fija loyalty_window_months).';
