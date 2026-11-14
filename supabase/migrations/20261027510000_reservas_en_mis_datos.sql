-- =====================================================================
-- F-180 · Las reservas también van en «Mis datos» y en «Eliminar mi cuenta»
--
-- La auditoría final (parte 4) encontró que las reservas quedaban fuera de
-- los derechos del cliente: delete_my_account dejaba el titular, su
-- teléfono, las notas (que pueden decir una alergia), los nombres de las
-- cuentas y las notas de los pagos, y la captura del anticipo no iba a la
-- cola de borrado; export_my_data no las traía; y la conservación solo
-- alcanzaba las reservas cerradas o canceladas, así que una «abierta» que
-- nadie cerró no se anonimizaba nunca.
-- - delete_my_account v5: sus reservas quedan como las deja la
--   conservación («Cliente eliminado», sin teléfono ni notas, cuentas
--   «Cuenta n», pagos sin nota ni captura y sin el vínculo), las capturas a
--   la cola y los pedidos de sus cuentas también se anonimizan.
-- - export_my_data v8 trae sus reservas con sus cuentas y sus pagos (sin
--   quién del personal los registró o verificó, ni el turno de caja).
-- - run_scheduled_retention v11: el paso c-bis alcanza toda reserva cuya
--   fecha pasó el plazo de contacto, también la que sigue «abierta».
--
-- Idempotente y no destructiva.
-- =====================================================================

create or replace function public.delete_my_account()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_ids uuid[];
  v_res uuid[];
  v_rq  int := 0;
  v_q   int := 0;
  v_inv int := 0;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Debes iniciar sesión.');
  end if;
  -- F-155: el rol del perfil, no is_admin() (da false sin el segundo factor).
  if exists (select 1 from public.profiles where id = v_uid and role = 'admin') then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'La cuenta de administrador no se elimina desde aquí.');
  end if;
  if exists (select 1 from public.profiles where id = v_uid and role = 'personal') then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Las cuentas del personal las da de baja el dueño o RRHH en Gerencia → Personal; tus registros laborales se conservan.');
  end if;

  -- F-180: sus reservas y, con sus pedidos, los de las cuentas de esas reservas.
  select coalesce(array_agg(id), '{}'::uuid[]) into v_res
    from public.reservations where customer_id = v_uid;
  select coalesce(array_agg(o.id), '{}'::uuid[]) into v_ids
    from public.orders o
   where o.customer_id = v_uid
      or o.reservation_account_id in (select a.id from public.reservation_accounts a
                                       where a.reservation_id = any(v_res));

  -- Los comprobantes contienen datos bancarios del cliente. Supabase no
  -- permite borrar objetos de Storage desde SQL (storage.protect_delete),
  -- así que se desvinculan del pedido y su ruta queda en cola para que el
  -- admin los borre por la API (panel → Datos personales).
  insert into public.receipt_cleanup_queue (path, reason)
  select public.receipt_path(payment_receipt_url), 'delete_my_account'
    from public.orders
   where id = any(v_ids)
     and public.receipt_path(payment_receipt_url) is not null
  on conflict (path) do nothing;
  get diagnostics v_q = row_count;
  -- F-180: también las capturas de los pagos de sus reservas.
  insert into public.receipt_cleanup_queue (path, reason)
  select public.receipt_path(rp.receipt_url), 'delete_my_account'
    from public.reservation_payments rp
   where rp.reservation_id = any(v_res)
     and public.receipt_path(rp.receipt_url) is not null
  on conflict (path) do nothing;
  get diagnostics v_rq = row_count;
  v_q := v_q + v_rq;

  update public.orders set
    customer_name = 'Cliente eliminado', customer_phone = null, notes = null,
    allergy_notes = null, health_consent_at = null,
    address = null, delivery_reference = null,
    billing_name = null, billing_id = null, billing_email = null, billing_address = null,
    payment_receipt_url = null,
    customer_id = null,
    anonymized_at = coalesce(anonymized_at, now())
  where id = any(v_ids);

  update public.order_items set notes = null
   where order_id = any(v_ids) and notes is not null;

  -- F-180: sus reservas, como las deja la conservación (paso c-bis).
  update public.reservation_payments set note = null, receipt_url = null
   where reservation_id = any(v_res) and (note is not null or receipt_url is not null);
  update public.reservation_accounts set name = 'Cuenta ' || position
   where reservation_id = any(v_res);
  update public.reservations
     set holder_name = 'Cliente eliminado', holder_phone = null, notes = null, customer_id = null,
         anonymized_at = coalesce(anonymized_at, now())
   where id = any(v_res);

  -- H25: las facturas electrónicas se conservan 7 años (obligación
  -- tributaria). Al borrar la cuenta pierden el vínculo (customer_id pasa a
  -- null por la llave foránea), pero no se borran.
  select count(*) into v_inv from public.electronic_invoices where customer_id = v_uid;

  delete from auth.users where id = v_uid;
  return jsonb_build_object('ok', true,
    'orders_anonymized', coalesce(array_length(v_ids, 1), 0), 'receipts_queued', v_q,
    'reservations_anonymized', coalesce(array_length(v_res, 1), 0),
    'invoices_kept', v_inv,
    'invoices_notice', case when v_inv > 0 then
      'Tus facturas electrónicas se conservan 7 años por obligación tributaria, ya sin vínculo con tu cuenta.' end);
exception when others then
  raise warning 'delete_my_account falló para %: % / %', v_uid, sqlstate, sqlerrm;
  return jsonb_build_object('ok', false, 'error', 'internal_error',
    'message', 'No pudimos eliminar la cuenta. Escríbenos y lo hacemos a mano.');
end;
$$;

revoke all on function public.delete_my_account() from public;
revoke execute on function public.delete_my_account() from anon;
revoke all on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated;

create or replace function public.export_my_data()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select case when auth.uid() is null then null else jsonb_build_object(
    'exported_at', now(),
    'account', (
      select jsonb_build_object('email', u.email, 'created_at', u.created_at,
                                'last_sign_in_at', u.last_sign_in_at)
      from auth.users u where u.id = auth.uid()
    ),
    'profile', (select to_jsonb(p) - 'role' from public.profiles p where p.id = auth.uid()),
    'orders', coalesce((
      select jsonb_agg(to_jsonb(o) - 'stock_consumed' - 'stock_restored_at' || jsonb_build_object(
        'items', (select coalesce(jsonb_agg(to_jsonb(i)), '[]'::jsonb) from public.order_items i where i.order_id = o.id),
        -- H15a: la entrega (zona, celda y, si no caducaron, las coordenadas).
        -- H17: sin el motorizado ni su costo (datos de un tercero y del negocio).
        'delivery', (select to_jsonb(d) - 'tenant_id' - 'driver_id' - 'driver_cost' - 'driver_paid_at'
                     from public.order_delivery d where d.order_id = o.id)
      ) order by o.created_at desc)
      from public.orders o where o.customer_id = auth.uid()
    ), '[]'::jsonb),
    -- F-180: sus reservas, con sus cuentas y sus pagos (sin quién del
    -- personal los registró o verificó, ni el turno de caja).
    'reservations', coalesce((
      select jsonb_agg(to_jsonb(r) - 'tenant_id' - 'seen_by' - 'created_by' - 'cancelled_by' || jsonb_build_object(
        'accounts', (select coalesce(jsonb_agg(jsonb_build_object('position', a.position, 'name', a.name)
                                               order by a.position), '[]'::jsonb)
                       from public.reservation_accounts a where a.reservation_id = r.id),
        'payments', (select coalesce(jsonb_agg(to_jsonb(p) - 'cash_session_id' - 'created_by' - 'verified_by'
                                               order by p.created_at), '[]'::jsonb)
                       from public.reservation_payments p where p.reservation_id = r.id)
      ) order by r.reserved_at desc)
      from public.reservations r where r.customer_id = auth.uid()
    ), '[]'::jsonb),
    'events', coalesce((
      select jsonb_agg(to_jsonb(e) order by e.at)
      from public.order_events e
      join public.orders o on o.id = e.order_id
      where o.customer_id = auth.uid()
    ), '[]'::jsonb),
    -- 6.5 (B6.3): las alergias que guardó en su cuenta y cuándo lo autorizó.
    'allergens', (select jsonb_build_object('allergens', a.allergens, 'consented_at', a.consented_at,
                                            'updated_at', a.updated_at)
                    from public.profile_allergens a where a.user_id = auth.uid()),
    -- H16: los consentimientos opcionales de la cuenta, con su historia.
    'consents', coalesce((
      select jsonb_agg(to_jsonb(c) - 'tenant_id' order by c.granted_at)
      from public.customer_consents c where c.profile_id = auth.uid()
    ), '[]'::jsonb),
    -- H25: sus facturas electrónicas, con el comprador y las líneas (el RIDE
    -- firmado llega en H27).
    'invoices', coalesce((
      select jsonb_agg(jsonb_build_object(
               'number', i.establishment_code || '-' || i.emission_point_code || '-' || lpad(i.sequential::text, 9, '0'),
               'access_key', i.access_key, 'issue_date', i.issue_date, 'status', i.status,
               'environment', i.environment, 'buyer_id_type', i.buyer_id_type, 'buyer_id', i.buyer_id,
               'buyer_name', i.buyer_name, 'buyer_email', i.buyer_email, 'total', i.total,
               'lines', (select coalesce(jsonb_agg(to_jsonb(l) - 'invoice_id' order by l.line_no), '[]'::jsonb)
                           from public.electronic_invoice_lines l where l.invoice_id = i.id))
             order by i.issue_date desc)
      from public.electronic_invoices i where i.customer_id = auth.uid()
    ), '[]'::jsonb)
  ) end;
$$;

revoke all on function public.export_my_data() from public;
revoke execute on function public.export_my_data() from anon;
revoke all on function public.export_my_data() from public, anon;
grant execute on function public.export_my_data() to authenticated;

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
    update public.reservations
       set holder_name = 'Cliente', holder_phone = null, notes = null, anonymized_at = now()
     where anonymized_at is null
       and reserved_at < now() - make_interval(days => p_contact_days);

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
  'Política de conservación sin sesión (H08): la llama el job retention-monthly de pg_cron y, con admin, anonymize_old_orders. Deja una fila en retention_runs. Desde 8.2 también anonimiza lo vencido de RRHH (hr_anonymize_expired) en su propio bloque; desde 6.9 termina las suscripciones a los avisos que quedaron vivas; desde 6.5 (B6.3) borra las alergias guardadas en cuentas sin pedidos ni cambios en 24 meses; desde B6.6 (F-52) borra la foto de los borradores de RRHH borrados al vencer el plazo de su dato. F-180: el paso c-bis alcanza también la reserva abierta cuya fecha pasó el plazo.';
revoke all on function public.run_scheduled_retention(text, int, int) from public, anon, authenticated;
