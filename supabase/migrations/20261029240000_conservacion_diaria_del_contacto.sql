-- =====================================================================
-- El contacto de un pedido se retira al plazo aunque nadie lo haya cerrado,
-- y cada día (D63, D64; F-273, F-274; cuida F-248 y F-272)
-- =====================================================================
-- F-273 (revisión E3 del 29-oct, sonda ordenes-permisos-datos-5): la
-- conservación solo retiraba el contacto de los pedidos «entregado» o
-- «cancelada» (run_scheduled_retention v14, paso a) y solo cancelaba los
-- abandonados que no se cobraron (paso 0). Un pedido cobrado que nadie marcó
-- «Entregado» (desde F-246 toda orden del panel nace «Preparando») guardaba
-- para siempre su teléfono, su dirección y sus alergias, un dato de salud.
-- F-274 (sonda ordenes-permisos-datos-3): el contacto vencido solo se
-- retiraba el día 1 de cada mes (retention-monthly), entre 90 y unos 121 días
-- después del pedido. F-248 y F-272: las alergias de una línea se borraban
-- solo con el disparador del permiso (trg_orders_clear_line_allergens), que
-- no corre si el pedido nunca tuvo la fecha del permiso.
--
-- El dueño no respondió la pregunta 5 del PDF del 29-oct: se toma la opción
-- recomendada (D63). La pregunta 8 la respondió el 30-oct: la cédula de
-- «Cobrar» busca en todas las sucursales del negocio, trae los datos de la
-- factura mientras se conservan por ley (7 años) y también los de un cliente
-- con cuenta; no se limita a los 90 días, que son del contacto de cada
-- pedido (D64). Las dos, en docs/09 y reversibles:
--
-- - anonymize_expired_contact(p_contact_days, p_source) (nueva, interna): la
--   regla única del contacto vencido, el bloque a–c de la v14 movido, con dos
--   cambios. D63: alcanza al pedido abierto (cobrado sin «Entregado», en la
--   cocina, listo o en camino); la cuenta de una reserva abierta cuenta el
--   plazo también desde su fecha (order_sale_at, como el paso 0), porque se
--   reserva hasta con 90 días y la cocina necesita sus alergias ese día. Y
--   vacía las alergias de las líneas directamente (F-248/F-272). Quedan los
--   montos, las fechas, el estado y el cobro: una persona lo cierra. Lo
--   abierto que la regla de los abandonados todavía anula sola (nuevo sin
--   cobrar ni comprobante, o en la cocina sin cobrar ni anticipo) espera esa
--   anulación y se va ya cancelado: cancel_expired_unpaid y el paso 0 no
--   tocan lo anonimizado, y si se adelantara quedaría abierto para siempre,
--   con su stock.
-- - run_scheduled_retention v15: la v14 con el bloque a–c reemplazado por la
--   llamada a anonymize_expired_contact; todo lo demás igual.
-- - contact_retention_daily() (nueva, interna): la tarea legal diaria
--   contact-retention-daily (08:15 UTC, 03:15 de Quito; D64). Avisa por
--   negocio, una vez al día, cuántos pedidos cobrados de días pasados nadie
--   marcó «Entregado» (F-273) y corre la misma regla del contacto.
-- - billing_buyer_lookup v2 (D64): reusa los datos de la factura mientras se
--   conservan por ley (billing_retention_years), aunque el contacto del
--   pedido ya se haya retirado, y si esa identificación no facturó aquí, el
--   nombre y el correo de la cuenta de cliente que la tiene.
-- - automation_catalog v12: la fila de la tarea nueva (legal, no se pausa).
--
-- Idempotente y no destructiva: create or replace con sus permisos, el
-- índice con if not exists y la tarea con unschedule antes de schedule; no
-- cambia datos (la primera corrida de la tarea retira el contacto que ya
-- venció).
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) La regla única del contacto vencido (D63)
-- ---------------------------------------------------------------------
create or replace function public.anonymize_expired_contact(p_contact_days int, p_source text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
declare
  -- El mínimo de Configuración → Datos (validate_app_setting) y de run_scheduled_retention.
  c_min_days constant int := 30;
  v_uid      uuid := auth.uid();
  v_ids      uuid[];
  v_receipts int := 0;
begin
  -- Validar antes de usar: quien la llama ya lo revisó; esto es la defensa.
  if p_contact_days is null or p_contact_days < c_min_days then
    raise exception 'anonymize_expired_contact: el plazo % es menor que el mínimo de % días',
      p_contact_days, c_min_days using errcode = '22023';
  end if;
  if p_source is null or p_source not in ('cron', 'manual') then
    p_source := 'manual';
  end if;

  -- a) D63: los pedidos con el contacto vencido, cerrados o no. Uno abierto
  --    (cobrado sin «Entregado», en la cocina, listo o en camino) también lo
  --    pierde: el plazo es del dato, no del estado (F-273); el estado y el
  --    cobro quedan para que una persona lo cierre. La cuenta de una reserva
  --    abierta cuenta además desde su fecha (order_sale_at, como el paso 0
  --    de run_scheduled_retention y la reserva en su paso c-bis): se reserva
  --    hasta con 90 días y la fecha se puede mover.
  select coalesce(array_agg(o.id), '{}'::uuid[]) into v_ids
    from public.orders o
   where o.anonymized_at is null
     and o.created_at < now() - make_interval(days => p_contact_days)
     and (o.status in ('entregado', 'cancelada')
          or (public.order_sale_at(o) < now() - make_interval(days => p_contact_days)
              -- Lo abierto que la regla de los abandonados todavía anula sola
              -- espera esa anulación y se va ya cancelado: cancel_expired_unpaid
              -- (nuevo sin cobrar ni comprobante, fuera de una reserva) y el
              -- paso 0 de run_scheduled_retention (en la cocina sin cobrar ni
              -- anticipo) no tocan lo anonimizado; si esto se adelantara, ese
              -- pedido quedaría abierto para siempre, con su stock. Si cambia
              -- esa regla, cambia esto (conservacion-diaria.test.ts lo cuida).
              and not (o.payment_status = 'pendiente'
                       and ((o.status = 'nueva' and o.payment_receipt_url is null
                             and o.reservation_account_id is null)
                            or (o.status in ('preparando', 'motorizado', 'retirada')
                                and public.order_advance_applied(o.id) = 0)))));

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

  -- F-248/F-272 (D63): las alergias de las líneas se van aquí mismo, también
  -- las de una línea cuyo pedido nunca tuvo la fecha del permiso:
  -- trg_orders_clear_line_allergens solo corre cuando esa fecha pasa a null.
  update public.order_items set notes = null, allergens = '{}'
   where order_id = any(v_ids) and (notes is not null or allergens <> '{}');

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

  return jsonb_build_object('contact_anonymized', coalesce(array_length(v_ids, 1), 0),
                            'receipts_queued', v_receipts);
end;
$fn$;
revoke all on function public.anonymize_expired_contact(int, text) from public, anon, authenticated;
comment on function public.anonymize_expired_contact(int, text) is
  'D63 (F-273): la regla única del contacto vencido, sin sesión. Retira el teléfono, la dirección, la referencia, las notas, las alergias y su permiso, el comprobante (a la cola del bucket), las alergias y notas de las líneas (también las de una línea sin fecha de permiso, F-248/F-272), los motivos escritos a mano y el texto libre de la bitácora de los pedidos de más de p_contact_days días, cerrados o no (la cuenta de una reserva abierta, desde su fecha); el nombre pasa a «Cliente» salvo factura y quedan montos, fechas, estado y cobro. Lo abierto que la regla de los abandonados todavía anula sola (nuevo sin cobrar ni comprobante fuera de una reserva, o en la cocina sin cobrar ni anticipo) espera esa anulación: cancel_expired_unpaid y el paso 0 no tocan lo anonimizado. La llaman run_scheduled_retention (retention-monthly y «Aplicar ahora», después de su paso 0) y contact_retention_daily (contact-retention-daily, D64). Devuelve {contact_anonymized, receipts_queued}.';


-- ---------------------------------------------------------------------
-- 2) La corrida mensual y «Aplicar ahora» usan esa regla (v15 = v14 con el
--    bloque a–c reemplazado por la llamada, y nada más)
-- ---------------------------------------------------------------------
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
         allergen_profiles_deleted = v_allergens
   where id = v_run_id;

  return jsonb_build_object('ok', true,
    'run_id', v_run_id,
    'abandoned_cancelled', v_cancelled,
    'contact_anonymized', v_contact_n,
    'billing_anonymized', v_billing, 'receipts_queued', v_receipts, 'hr_anonymized', v_hr,
    'allergen_profiles_deleted', v_allergens);
end;
$fn$;
revoke all on function public.run_scheduled_retention(text, int, int) from public, anon, authenticated;
comment on function public.run_scheduled_retention(text, int, int) is
  'Política de conservación sin sesión (H08): la llama el job retention-monthly de pg_cron y, con admin, anonymize_old_orders. Deja una fila en retention_runs. Desde 8.2 también anonimiza lo vencido de RRHH (hr_anonymize_expired) en su propio bloque; desde 6.9 termina las suscripciones a los avisos que quedaron vivas; desde 6.5 (B6.3) borra las alergias guardadas en cuentas sin pedidos ni cambios en 24 meses; desde B6.6 (F-52) borra la foto de los borradores de RRHH borrados al vencer el plazo de su dato. F-180: el paso c-bis alcanza también la reserva abierta cuya fecha pasó el plazo. F-183: con el contacto se van los motivos escritos a mano (devoluciones, ajustes y la bitácora del pedido o la reserva). F-184: borra cada mes los topes de intentos de más de un día. F-197: también las notas de las devoluciones del anticipo de la reserva. D63/D64 (F-273, F-274): el contacto de los pedidos, cerrados o no, lo retira anonymize_expired_contact, la misma regla que corre cada día la tarea contact-retention-daily (aquí después del paso 0, que antes anula los abandonados).';


-- ---------------------------------------------------------------------
-- 3) La tarea diaria del contacto (D64) y el aviso de los cobrados sin
--    cerrar (F-273)
-- ---------------------------------------------------------------------
create or replace function public.contact_retention_daily()
returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
declare
  c_job          constant text := 'contact-retention-daily';
  c_default_days constant int := 90;
  c_min_days     constant int := 30;
  c_tz           constant text := 'America/Guayaquil';
  -- Un aviso al día por negocio, no uno por corrida (como reservations-closeout-daily).
  c_notice_gap   constant interval := interval '20 hours';
  c_message_max  constant int := 300;
  v_days    int := coalesce((select public.try_int(value #>> '{}') from public.app_settings
                              where key = 'contact_retention_days'), c_default_days);
  v_open    int := 0;
  v_tenant  record;
  v_contact jsonb;
begin
  -- Defensa: validate_app_setting ya deja el plazo entre 30 y 3650 días.
  if v_days < c_min_days then
    insert into public.automation_notices (jobname, message)
    values (c_job, left(format('El plazo de contacto (%s días) es menor que el mínimo de %s: la tarea no retiró nada. Revisa Configuración → Datos.',
                               v_days, c_min_days), c_message_max));
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', format('El plazo mínimo de contacto es de %s días.', c_min_days));
  end if;

  -- F-273: los pedidos cobrados de días pasados (en Quito; la cuenta de una
  -- reserva, desde su fecha) que nadie marcó «Entregado», un aviso por
  -- negocio. Va antes de la limpieza para que un fallo de esta no lo tape, y
  -- cuenta también los ya anonimizados: lo abierto hay que cerrarlo igual.
  for v_tenant in
    select b.tenant_id, count(*) as n
      from public.orders o
      join public.branches b on b.id = o.branch_id
     where o.payment_status = 'pagada'
       and o.status not in ('entregado', 'cancelada')
       and (public.order_sale_at(o) at time zone c_tz)::date < (now() at time zone c_tz)::date
       and not exists (select 1 from public.automation_notices x
                        where x.tenant_id = b.tenant_id and x.jobname = c_job
                          and x.created_at > now() - c_notice_gap)
     group by b.tenant_id
  loop
    insert into public.automation_notices (tenant_id, jobname, message)
    values (v_tenant.tenant_id, c_job,
            left(format('Hay %s pedidos cobrados de días pasados que nadie marcó «Entregado»: márcalos o cancélalos en Órdenes (la cuenta de una reserva, en Reservas). A los %s días del pedido se retiran su contacto y sus alergias aunque sigan abiertos.',
                        v_tenant.n, v_days), c_message_max));
    v_open := v_open + v_tenant.n;
  end loop;

  -- D64: la misma regla del contacto que la corrida mensual, cada día.
  begin
    v_contact := public.anonymize_expired_contact(v_days, 'cron');
  exception when others then
    raise warning 'contact_retention_daily falló: % / %', sqlstate, sqlerrm;
    insert into public.automation_notices (jobname, message)
    values (c_job, left('La conservación diaria del contacto falló: ' || sqlerrm, c_message_max));
    return jsonb_build_object('ok', false, 'error', 'internal_error',
      'message', 'No se pudo retirar el contacto vencido.', 'paid_open_notified', v_open);
  end;

  return jsonb_build_object('ok', true,
    'contact_anonymized', v_contact->'contact_anonymized',
    'receipts_queued', v_contact->'receipts_queued',
    'paid_open_notified', v_open);
end;
$fn$;
revoke all on function public.contact_retention_daily() from public, anon, authenticated;
comment on function public.contact_retention_daily() is
  'D64 (F-274) y D63 (F-273): la tarea contact-retention-daily de pg_cron (08:15 UTC, 03:15 de Quito). Lee contact_retention_days (90 por omisión), deja un aviso por negocio al día con cuántos pedidos cobrados de días pasados nadie marcó «Entregado» y retira el contacto vencido con anonymize_expired_contact, la misma regla de la corrida mensual: el contacto vence a lo sumo un día después del plazo (lo que la regla de los abandonados todavía anula solo, al día siguiente de anularse). Devuelve {ok, contact_anonymized, receipts_queued, paid_open_notified}.';

-- ---------------------------------------------------------------------
-- 4) La cédula en «Cobrar» (D64; el dueño, 30-oct, pregunta 8): los datos
--    de la factura mientras se conservan por ley, de cualquier sucursal del
--    negocio, y si esa identificación no facturó aquí, su cuenta de cliente
-- ---------------------------------------------------------------------
-- La cuenta por su cédula o su RUC exactos (la rama de la cuenta).
create index if not exists profiles_cedula_lookup_idx
  on public.profiles (cedula)
  where cedula is not null;

create or replace function public.billing_buyer_lookup(p_id text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  -- Consultas por persona en la ventana: de sobra para una caja con fila,
  -- muy poco para recorrer identificaciones.
  c_per_staff     constant int := 60;
  c_window        constant int := 600;
  c_cedula_digits constant int := 10;
  c_visible       constant int := 3;
  -- Los años que se conserva la facturación (obligación tributaria; el paso
  -- d de run_scheduled_retention la borra después).
  c_default_years constant int := 7;
  v_id            text := btrim(coalesce(p_id, ''));
  v_order         public.orders%rowtype;
  v_years         int := coalesce((select public.try_int(value #>> '{}') from public.app_settings
                                    where key = 'billing_retention_years'), c_default_years);
  v_account       public.profiles%rowtype;
begin
  -- El mismo permiso que cobra (confirm_payment).
  if auth.uid() is null or not (public.is_admin() or public.has_permission('payments.confirm')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para registrar cobros.');
  end if;
  -- Validar antes de usarla: solo dígitos, 10 o 13, cédula o RUC válidos.
  if v_id !~ '^([0-9]{10}|[0-9]{13})$' or not public.is_valid_billing_id(v_id) then
    return jsonb_build_object('ok', false, 'error', 'invalid_billing_id',
      'message', 'Esa cédula o RUC no es válido: revisa los dígitos.');
  end if;
  -- El tope cuenta las consultas que de verdad buscan (recorrer cédulas
  -- exige que sean válidas); una mal escrita no gasta el cupo de la caja.
  if public.rate_limit_hit('billing_lookup_staff', auth.uid()::text, c_per_staff, c_window) then
    return jsonb_build_object('ok', false, 'error', 'rate_limited',
      'message', 'Demasiadas consultas de cédulas seguidas: espera unos minutos y escribe los datos a mano.');
  end if;

  select o.* into v_order
    from public.orders o
    left join public.branches b on b.id = o.branch_id
   where o.billing_type = 'factura'
     and o.billing_id = v_id
     and o.billing_name is not null
     and o.payment_status = 'pagada'
     -- D64 (el dueño, 30-oct): los datos de la factura se reusan mientras se
     -- conservan por ley, aunque la conservación ya haya retirado el contacto
     -- del pedido (anonymized_at): el nombre, el correo y la dirección de una
     -- factura no son contacto y quedan los años de facturación. «Eliminar mi
     -- cuenta» y el paso d los borran (billing_name e id en null).
     and o.created_at >= now() - make_interval(years => v_years)
     and coalesce(b.tenant_id, public.current_tenant_id()) = public.current_tenant_id()
   order by o.created_at desc, o.id desc
   limit 1;

  -- D64: si no facturó aquí, la cuenta de cliente con esa identificación (la
  -- web ya la usa para llenar sus facturas): el nombre y el correo, sin
  -- dirección, nunca la de alguien del personal. Las cuentas son de la
  -- plataforma, que hoy tiene un solo negocio (current_tenant_id); con varios
  -- por sesión (H37/H38) esta rama pide el vínculo de la cuenta con el negocio.
  if v_order.id is null then
    select p.* into v_account
      from public.profiles p
     where p.cedula = v_id
       and p.role = 'cliente'
       and nullif(btrim(p.full_name), '') is not null
     order by p.updated_at desc, p.id
     limit 1;
  end if;

  perform public.log_audit('sri.billing_lookup',
    case when v_account.id is not null then 'profile' else 'order' end,
    coalesce(v_order.id::text, v_account.id::text),
    jsonb_strip_nulls(jsonb_build_object(
      'found', v_order.id is not null or v_account.id is not null,
      'source', case when v_order.id is not null then 'invoice'
                     when v_account.id is not null then 'account' end,
      'kind', case when char_length(v_id) = c_cedula_digits then 'cedula' else 'ruc' end,
      'id_masked', repeat('*', char_length(v_id) - c_visible) || right(v_id, c_visible))));

  if v_order.id is not null then
    return jsonb_build_object('ok', true, 'found', true,
      'name', v_order.billing_name,
      'email', v_order.billing_email,
      'address', v_order.billing_address);
  end if;
  if v_account.id is not null then
    return jsonb_build_object('ok', true, 'found', true,
      'name', btrim(v_account.full_name),
      'email', v_account.email,
      'address', null);
  end if;
  return jsonb_build_object('ok', true, 'found', false);
end $$;

revoke all on function public.billing_buyer_lookup(text) from public, anon;
grant execute on function public.billing_buyer_lookup(text) to authenticated;
comment on function public.billing_buyer_lookup(text) is
  'Cobrar → «Factura con datos» (pedido del dueño del 28-oct): con una cédula o un RUC exactos y válidos, el nombre, el correo y la dirección de la última venta cobrada con factura de ese comprador en el negocio de quien llama (cualquier sucursal), para llenar lo que la caja no escribió en el cuadro de cobro. D64 (el dueño, 30-oct): mientras la facturación se conserva por ley (billing_retention_years, 7 años), aunque la conservación ya haya retirado el contacto del pedido; si esa identificación no facturó aquí, el nombre y el correo de la cuenta de cliente que la tiene (sin dirección; nunca una cuenta del personal). Solo quien cobra (dueño o payments.confirm); nunca de otro negocio; sin búsquedas parciales; tope de 60 consultas por persona en 10 minutos; cada consulta queda en la bitácora (sri.billing_lookup) con el pedido o la cuenta de donde salieron los datos, su origen (invoice o account) y la identificación enmascarada. Devuelve {ok, found, name, email, address}.';

-- ---------------------------------------------------------------------
-- 5) El catálogo de Configuración → Automatizaciones: la tarea nueva
-- ---------------------------------------------------------------------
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
     'Desvincula del programa de clientes frecuentes los pedidos de más de 24 meses y borra el nombre y la cédula de quien no pidió en ese tiempo.',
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
  '2.5: las tareas de pg_cron que ve el dueño en Configuración → Automatizaciones: qué hacen, tipo, si se pausan (las legales no) y qué forma de horario admiten. 3.1: sri-dispatch queda de respaldo cada minuto. B7.1: translation-dispatch cada 5 minutos. B8.8: la limpieza diaria también borra las imágenes con IA. B9.1: refund-expiry cada 15 minutos y cron-history-weekly (el historial de las tareas). F-140: payphone-reverse cada 5 minutos (no se pausa). F-174: la limpieza diaria también borra las capturas de pago sin usar. F-181: el plazo de clientes frecuentes también borra a quien no volvió. B11.5: reservations-closeout-daily (las reservas de días pasados). F-274 (D64): contact-retention-daily, el contacto vencido cada día (legal, no se pausa).';

-- ---------------------------------------------------------------------
-- 6) La tarea: una sola vez aunque la migración corra dos veces
-- ---------------------------------------------------------------------
do $$
begin
  perform cron.unschedule(jobid) from cron.job where jobname = 'contact-retention-daily';
  -- 03:15 de Quito (pg_cron trabaja en UTC): después de retention-monthly
  -- (03:00 del día 1) y antes de delivery-coords-daily (03:30).
  perform cron.schedule('contact-retention-daily', '15 8 * * *',
    $job$select public.contact_retention_daily()$job$);
exception when others then
  raise warning 'No se pudo programar contact-retention-daily: % / %', sqlstate, sqlerrm;
end $$;
