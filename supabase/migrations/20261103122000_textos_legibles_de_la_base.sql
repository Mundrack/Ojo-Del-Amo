-- =====================================================================
-- Los textos que escribe la base, legibles (D110; revisión visual del
-- 3-nov, hallazgos 60, 61, 62 y 83). Lote 4, frente «La bitácora y los
-- textos legibles» (4-nov).
--
-- 1) compliance_overview v2 = v1 (20261013080000) con dos claves nuevas:
--    `holiday_cantons` (los cantones con feriados locales aprobados, por
--    región, la misma subconsulta de employees_overview) para que RRHH →
--    Declaraciones → Ajustes ofrezca el cantón en una lista en vez de pedir
--    el código («quito») a mano, y, en cada RUC, `current_regions` (las
--    regiones de sus sucursales abiertas) para que el décimo cuarto proponga
--    la región de hoy y no la primera en orden alfabético de todas las que
--    tuvo (`regions` sigue igual: trae también la historia).
-- 2) tax_certificate v2 = v1 (20261013090000) con un mensaje por caso: sin
--    año, «Elige el año.»; con una persona que no es un id, «Elige la
--    persona.»; y sin ficha propia (Mi ficha de quien no es empleado),
--    'not_found' con «No tienes una ficha de empleado en este negocio.».
--    Antes los tres decían «Elige la persona y el año.», también en Mi
--    ficha, donde nadie elige a una persona.
-- 3) reservations_closeout_daily v3 = v2 (20261027590000) con el aviso en
--    singular cuando hay una sola reserva («Hay 1 reserva … márcala …»).
--
-- Firmas, permisos y lo demás, igual. Idempotente (create or replace); no
-- destructiva. Cómo se revierte: volver a crear la versión anterior de cada
-- una (las migraciones citadas).
-- =====================================================================

-- 1) Los cantones y las regiones de hoy en el resumen de las declaraciones.
create or replace function public.compliance_overview()
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_guard jsonb := public.compliance_guard(array['payroll.review', 'payroll.approve']);
  v_today date := (now() at time zone 'America/Guayaquil')::date;
  -- Los ejercicios con su régimen para la pantalla (el 103 semestral).
  c_tax_years_back constant int := 3;
begin
  if v_guard is not null then return v_guard; end if;
  return jsonb_build_object('ok', true,
    'today', v_today,
    'can_review', public.has_tenant_permission('payroll.review'),
    'can_approve', public.has_tenant_permission('payroll.approve'),
    'is_owner', public.is_admin(),
    'thresholds', to_jsonb(public.compliance_reminder_thresholds()),
    'settings', coalesce((select jsonb_build_object('start_on', s.start_on, 'email_reminders', s.email_reminders,
                                                    'last_reminder_at', s.last_reminder_at,
                                                    'last_reminder_ok', s.last_reminder_ok,
                                                    'last_reminder_note', s.last_reminder_note)
                            from public.compliance_settings s where s.tenant_id = public.current_tenant_id()),
                         jsonb_build_object('start_on', null, 'email_reminders', false)),
    -- ¿Hay un correo configurado en Integraciones? (sin él no sale ningún aviso)
    'mail_configured', exists (select 1 from public.integration_secrets i
                                where i.tenant_id = public.current_tenant_id() and i.provider = 'email'),
    'entities', coalesce((select jsonb_agg(jsonb_build_object(
        'id', le.id, 'legal_name', le.legal_name, 'ruc', le.ruc,
        'ninth_digit', case when le.ruc is not null then substr(le.ruc, 9, 1) end,
        'regime', coalesce(le.regime, 'general'), 'keeps_books', le.keeps_books,
        'special_taxpayer', exists (select 1 from public.sri_issuer_settings s
                                     where s.legal_entity_id = le.id and s.special_taxpayer is not null),
        'domicile_region', le.domicile_region, 'domicile_canton', le.domicile_canton,
        -- D110: las regiones de sus sucursales de hoy, para proponer la del
        -- décimo cuarto (`regions` trae también las de antes).
        'current_regions', coalesce((select jsonb_agg(distinct b.labor_region) from public.branches b
                                      where b.legal_entity_id = le.id and b.status <> 'closed'
                                        and b.labor_region is not null), '[]'::jsonb),
        -- Las de hoy y las que tuvo antes (la historia; hist-12).
        'regions', coalesce((select jsonb_agg(distinct x.r) from (
                               select b.labor_region as r from public.branches b where b.legal_entity_id = le.id
                               union select h.labor_region from public.employee_branch_history h
                                      where h.legal_entity_id = le.id) x), '[]'::jsonb),
        -- La historia del régimen (critic-2) y el de los últimos ejercicios:
        -- el 103 se rotula con el del periodo (critic-7).
        'tax_history', coalesce((select jsonb_agg(jsonb_build_object(
                           'until_year', extract(year from h.valid_until)::int,
                           'regime', coalesce(h.regime, 'general'), 'keeps_books', coalesce(h.keeps_books, false))
                           order by h.valid_until)
                         from public.legal_entity_tax_history h where h.legal_entity_id = le.id), '[]'::jsonb),
        'tax_years', (select jsonb_object_agg(y::text, public.legal_entity_tax_profile(le.id, make_date(y, 12, 31)))
                        from generate_series(extract(year from v_today)::int - c_tax_years_back,
                                             extract(year from v_today)::int) y))
        order by le.is_default desc, le.legal_name)
      from public.legal_entities le where le.tenant_id = public.current_tenant_id()), '[]'::jsonb),
    -- D110: los cantones con feriados locales cargados (G07), por región,
    -- como en employees_overview: Ajustes los ofrece en una lista.
    'holiday_cantons', coalesce((select jsonb_agg(distinct jsonb_build_object('region', split_part(v.scope, '-', 2),
                                                                             'canton', split_part(v.scope, '-', 3)))
                  from public.legal_parameter_versions v
                 where v.key = 'local_holidays' and v.status = 'approved' and v.scope ~ '^EC-[a-z_]+-[a-z_]+$'), '[]'::jsonb),
    'kinds', coalesce((select jsonb_agg(jsonb_build_object('code', k.code, 'authority', k.authority,
        'recurrence', k.recurrence, 'receipt_required', k.receipt = 'required', 'has_filing', k.has_filing,
        'legal_basis', k.legal_basis) order by k.sort_order) from public.compliance_kinds k), '[]'::jsonb),
    'counts', jsonb_build_object(
      'overdue', (select count(*) from public.compliance_obligations o
                   where o.tenant_id = public.current_tenant_id() and o.status = 'pending' and o.due_on < v_today),
      'soon', (select count(*) from public.compliance_obligations o
                where o.tenant_id = public.current_tenant_id() and o.status = 'pending'
                  and public.compliance_threshold(o.due_on - v_today) is not null)));
end $$;

revoke all on function public.compliance_overview() from public, anon, authenticated;
grant execute on function public.compliance_overview() to authenticated;
comment on function public.compliance_overview() is
  'G14a: el resumen de RRHH → Declaraciones (permisos, ajustes, RUC con su régimen, tipos de obligación y cuántas vencen). Desde D110 (20261103122000) con los cantones con feriados locales (holiday_cantons) y, por RUC, las regiones de sus sucursales de hoy (current_regions).';

-- 2) El formulario 107 con un mensaje por caso.
create or replace function public.tax_certificate(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  -- Sin persona, la propia (Mi ficha).
  v_emp   uuid := coalesce(public.try_uuid(p->>'employee_id'),
                           (select id from public.employees where user_id = auth.uid()
                               and tenant_id = public.current_tenant_id() order by hired_on desc limit 1));
  v_year  int := public.try_int(p->>'year');
  v_guard jsonb;
  v_own   boolean;
  v_out   jsonb := '[]'::jsonb;
  v_le    record;
  v_fid   uuid;
  v_row   jsonb;
  v_f     public.compliance_filings%rowtype;
begin
  -- D110: un mensaje por caso. En Mi ficha nadie elige a una persona: quien
  -- no tiene ficha en el negocio lo sabe, en vez de «Elige la persona».
  if v_year is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige el año.');
  end if;
  if v_emp is null and nullif(p->>'employee_id', '') is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige la persona.');
  end if;
  if v_emp is null then
    return jsonb_build_object('ok', false, 'error', 'not_found',
      'message', 'No tienes una ficha de empleado en este negocio.');
  end if;
  v_own := exists (select 1 from public.employees where id = v_emp and user_id = auth.uid()
                     and tenant_id = public.current_tenant_id());
  if not v_own then
    v_guard := public.compliance_guard(array['payroll.review', 'payroll.approve']);
    if v_guard is not null then return v_guard; end if;
  elsif not public.is_module_enabled('module_rrhh') then
    return jsonb_build_object('ok', false, 'error', 'module_disabled', 'message', 'El módulo de RRHH está apagado.');
  end if;
  -- Un 107 por cada RUC que le pagó en el año.
  for v_le in select le.* from public.legal_entities le where le.tenant_id = public.current_tenant_id() order by le.legal_name loop
    v_fid := public.rdep_current_filing(v_le.id, v_year);
    continue when v_fid is null;
    select x.value into v_row
      from public.compliance_filing_payloads pl, jsonb_array_elements(pl.dataset->'rows') as x(value)
     where pl.filing_id = v_fid and (x.value->>'employee_id')::uuid = v_emp;
    continue when v_row is null;
    select * into v_f from public.compliance_filings where id = v_fid;
    -- El 107 no lleva la cédula de la persona sustituida (seg-1).
    v_out := v_out || jsonb_build_object('ruc', v_le.ruc, 'legal_name', v_le.legal_name, 'year', v_year,
      'filing_id', v_fid, 'filing_status', v_f.status, 'version', v_f.version,
      'row', v_row - array['employee_id', 'disabledId', 'disabledIdType']);
  end loop;
  if jsonb_array_length(v_out) = 0 then
    return jsonb_build_object('ok', false, 'error', 'not_found',
      'message', 'No hay un anexo RDEP aprobado de ese año para esa persona.');
  end if;
  if not v_own then
    perform public.log_audit('payroll.tax_certificate_read', 'employee', v_emp::text, jsonb_build_object('year', v_year));
  end if;
  return jsonb_build_object('ok', true, 'certificates', v_out);
end $$;

revoke all on function public.tax_certificate(jsonb) from public, anon, authenticated;
grant execute on function public.tax_certificate(jsonb) to authenticated;
comment on function public.tax_certificate(jsonb) is
  'G14b: el formulario 107 de una persona y un año, de un anexo RDEP aprobado (uno por RUC). La propia sin permiso extra; la de otra persona con payroll.review o payroll.approve, y deja payroll.tax_certificate_read. Desde D110 (20261103122000), un mensaje por caso: sin año, sin persona válida o sin ficha propia.';

-- 3) El aviso de las reservas de días pasados, en singular con una.
create or replace function public.reservations_closeout_daily()
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_after      constant interval := interval '12 hours';
  c_refund_ttl constant interval := interval '72 hours';
  c_leftover   constant interval := interval '90 days';
  v_sales   int := 0;
  v_open    int := 0;
  v_expired int := 0;
  v_tenant  record;
begin
  -- Las cuentas cobradas y no entregadas: a «Ventas sin comprobante»,
  -- solo si se van a facturar (F-195: Facturación encendida o el emisor en
  -- producción, como orders_auto_invoice).
  insert into public.uninvoiced_sales (order_id, tenant_id, branch_id, error, message)
  select o.id, b.tenant_id, o.branch_id, 'reserva_sin_entregar',
         'La cuenta de una reserva se cobró pero no se marcó «Entregado»: márcala en Órdenes para que se facture, o cancélala.'
    from public.orders o
    join public.branches b on b.id = o.branch_id
    join public.reservation_accounts a on a.id = o.reservation_account_id
    join public.reservations r on r.id = a.reservation_id
   where o.order_type = 'reserva' and o.payment_status = 'pagada' and o.status not in ('entregado', 'cancelada')
     and r.reserved_at < now() - c_after
     and not exists (select 1 from public.electronic_invoices i where i.order_id = o.id)
     and (public.is_module_enabled('module_facturacion')
          or exists (select 1 from public.sri_issuer_settings s
                      where s.legal_entity_id = b.legal_entity_id and s.environment = 2))
  on conflict (order_id) do nothing;
  get diagnostics v_sales = row_count;
  -- Las devoluciones pedidas que nadie decidió.
  update public.reservation_refund_requests
     set status = 'vencida', decided_at = now(),
         decision_note = 'Nadie la autorizó ni la rechazó en 72 horas: si todavía hace falta, se pide de nuevo.'
   where status = 'pendiente' and requested_at < now() - c_refund_ttl;
  get diagnostics v_expired = row_count;
  -- Las reservas de días pasados sin cerrar, o cerradas con anticipo sin
  -- resolver (F-189): un aviso por negocio.
  for v_tenant in
    select r.tenant_id, count(*) as n
      from public.reservations r
     where r.reserved_at < now() - c_after
       and (r.status = 'abierta'
            or (r.status = 'cerrada' and r.reserved_at > now() - c_leftover
                and public.reservation_advance_unused(r.id) > 0))
       -- Un aviso al día, no uno por corrida.
       and not exists (select 1 from public.automation_notices x
                        where x.tenant_id = r.tenant_id and x.jobname = 'reservations-closeout-daily'
                          and x.created_at > now() - interval '20 hours')
     group by r.tenant_id
  loop
    insert into public.automation_notices (tenant_id, jobname, message)
    values (v_tenant.tenant_id, 'reservations-closeout-daily',
            -- D110: con una sola reserva, en singular.
            left(case when v_tenant.n = 1
                      then 'Hay 1 reserva de días pasados sin cerrar o con anticipo sin resolver: márcala «Entregado», ciérrala como «No llegó» o devuelve el anticipo (Órdenes → Reservas).'
                      else format('Hay %s reservas de días pasados sin cerrar o con anticipo sin resolver: márcalas «Entregado», ciérralas como «No llegó» o devuelve el anticipo (Órdenes → Reservas).', v_tenant.n)
                 end, 300));
    v_open := v_open + v_tenant.n;
  end loop;
  return jsonb_build_object('ok', true, 'uninvoiced', v_sales, 'open_past', v_open, 'refunds_expired', v_expired);
end $$;

revoke all on function public.reservations_closeout_daily() from public, anon, authenticated;
comment on function public.reservations_closeout_daily() is
  'F-162 (B11.5): la tarea reservations-closeout-daily: las cuentas de reserva cobradas y no entregadas de días pasados van a «Ventas sin comprobante» si se van a facturar (F-195), las reservas pasadas sin cerrar o cerradas con anticipo sin resolver (F-189) dejan un aviso (desde D110, en singular con una sola) y las devoluciones del anticipo pedidas hace más de 72 horas vencen.';
