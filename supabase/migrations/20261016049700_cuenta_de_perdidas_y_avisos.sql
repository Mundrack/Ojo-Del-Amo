-- =====================================================================
-- R5 · La cuenta de pérdidas configurable · F-16b · los avisos de las tareas
-- =====================================================================
-- R5 (el dueño, 20-oct): «las pérdidas van a la cuenta del restaurante, pero
-- eso se puede configurar». La merma de un pedido (anularlo en preparación;
-- desde P5, corregir un plato) va a la función contable nueva
-- «Cortesías y pérdidas de servicio» (service_losses), con su cuenta 5.3.05
-- en el plan provisional. El dueño (o el contador) elige otra en
-- Contabilidad → Plan de cuentas → cuentas por función. Según la
-- investigación (docs/investigacion/sri/devoluciones-y-anticipos.md), en el
-- régimen general es un gasto no deducible: lo confirma el contador.
--
-- F-16b (docs/41): lo que una tarea programada no puede hacer (cancelar un
-- pedido vencido, la conservación) queda en automation_notices y lo muestra
-- Configuración → Automatizaciones; antes solo quedaba un WARNING en el log.
-- Idempotente: se puede correr dos veces.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) R5 · la función contable y su cuenta
-- ---------------------------------------------------------------------
insert into public.ledger_roles (key, expected_type, is_suspense, family, sort_order)
values ('service_losses', 'expense', false, 'expenses', 57)
on conflict (key) do update set expected_type = excluded.expected_type, family = excluded.family,
  sort_order = excluded.sort_order;

-- acct_seed_chart v2: la cuenta 5.3.05 (solo agrega lo que falta).
create or replace function public.acct_seed_chart(p_tenant uuid)
returns void
language plpgsql security definer
set search_path = public
as $$
declare
  v_a record;
  v_id uuid;
begin
  insert into public.accounting_settings (tenant_id) values (p_tenant) on conflict (tenant_id) do nothing;
  -- Agrega solo lo que falta: una cuenta cuyo código ya existe no se toca
  -- (el contador puede haberla cambiado) y un rol ya asignado tampoco. Así
  -- una migración posterior suma sus cuentas nuevas a los planes de siempre.
  for v_a in
    select * from (values
      ('1', 'Activo', null, 'asset', 'current', false, null),
      ('1.1', 'Activo corriente', '1', 'asset', 'current', false, null),
      ('1.1.01', 'Caja', '1.1', 'asset', 'current', true, 'cash_on_hand'),
      ('1.1.02', 'Efectivo por depositar', '1.1', 'asset', 'current', true, 'cash_in_transit'),
      ('1.1.03', 'Bancos', '1.1', 'asset', 'current', true, 'bank'),
      ('1.1.04', 'Tarjetas por cobrar', '1.1', 'asset', 'current', true, 'card_receivables'),
      ('1.1.05', 'Anticipos a empleados', '1.1', 'asset', 'current', true, 'employee_advances'),
      ('1.1.06', 'Inventario de alimentos y bebidas', '1.1', 'asset', 'current', true, 'food_inventory'),
      ('1.1.07', 'IVA en compras (crédito tributario)', '1.1', 'asset', 'current', true, 'vat_credit'),
      ('1.1.90', 'Cobros por identificar', '1.1', 'asset', 'current', true, 'unidentified_receipts'),
      ('1.1.91', 'Movimientos de caja por clasificar', '1.1', 'asset', 'current', true, 'cash_unclassified'),
      ('1.2', 'Activo no corriente', '1', 'asset', 'non_current', false, null),
      ('1.2.01', 'Propiedad, planta y equipo', '1.2', 'asset', 'non_current', true, null),
      ('1.2.02', 'Activo por impuesto diferido', '1.2', 'asset', 'non_current', true, 'deferred_tax_asset'),
      ('2', 'Pasivo', null, 'liability', 'current', false, null),
      ('2.1', 'Pasivo corriente', '2', 'liability', 'current', false, null),
      ('2.1.01', 'Proveedores por pagar', '2.1', 'liability', 'current', true, 'suppliers_payable'),
      ('2.1.02', 'Compras por conciliar', '2.1', 'liability', 'current', true, 'purchases_clearing'),
      ('2.1.03', 'Gastos por pagar', '2.1', 'liability', 'current', true, 'expenses_payable'),
      ('2.1.04', 'Motorizados por pagar', '2.1', 'liability', 'current', true, 'drivers_payable'),
      ('2.1.05', 'IVA en ventas por pagar', '2.1', 'liability', 'current', true, 'vat_payable'),
      ('2.1.06', 'Retenciones del IR en relación de dependencia por pagar', '2.1', 'liability', 'current', true,
       'ir_withholding_payable'),
      ('2.1.07', 'IESS por pagar', '2.1', 'liability', 'current', true, 'iess_payable'),
      ('2.1.08', 'Sueldos por pagar', '2.1', 'liability', 'current', true, 'salaries_payable'),
      ('2.1.09', 'Décimo tercero por pagar', '2.1', 'liability', 'current', true, 'd13_payable'),
      ('2.1.10', 'Décimo cuarto por pagar', '2.1', 'liability', 'current', true, 'd14_payable'),
      ('2.1.11', 'Provisión de vacaciones', '2.1', 'liability', 'current', true, 'vacation_provision'),
      ('2.1.12', 'Descuentos de nómina por pagar', '2.1', 'liability', 'current', true, 'payroll_other_payable'),
      ('2.1.13', 'Propinas y 10 % por distribuir', '2.1', 'liability', 'current', true, 'tips_payable'),
      ('2.1.14', 'Valores por devolver a clientes', '2.1', 'liability', 'current', true, 'customer_refunds_payable'),
      ('2.1.15', 'Participación de trabajadores por pagar', '2.1', 'liability', 'current', true,
       'profit_sharing_payable'),
      ('3', 'Patrimonio', null, 'equity', 'equity', false, null),
      ('3.1', 'Capital o patrimonio del propietario', '3', 'equity', 'equity', true, 'opening_balance_equity'),
      ('3.2', 'Resultados acumulados', '3', 'equity', 'equity', true, 'retained_earnings'),
      ('3.3', 'Resultado del ejercicio', '3', 'equity', 'equity', true, 'current_year_result'),
      ('4', 'Ingresos', null, 'income', 'operating_income', false, null),
      ('4.1', 'Ingresos de actividades ordinarias', '4', 'income', 'operating_income', false, null),
      ('4.1.01', 'Ventas con tarifa general de IVA', '4.1', 'income', 'operating_income', true, 'sales_revenue_taxed'),
      ('4.1.02', 'Ventas con tarifa 0 %', '4.1', 'income', 'operating_income', true, 'sales_revenue_zero'),
      ('4.1.03', 'Ventas no objeto o exentas de IVA', '4.1', 'income', 'operating_income', true, 'sales_revenue_exempt'),
      ('4.1.04', 'Ingresos por servicio de entrega', '4.1', 'income', 'operating_income', true, 'delivery_revenue'),
      ('4.1.09', '(−) Devoluciones en ventas', '4.1', 'income', 'operating_income', true, 'sales_returns'),
      ('4.2', 'Otros ingresos', '4', 'income', 'other_income', false, null),
      ('4.2.01', 'Sobrantes de caja', '4.2', 'income', 'other_income', true, 'cash_overage'),
      ('4.2.02', 'Ingreso por impuesto diferido', '4.2', 'income', 'other_income', true, 'deferred_tax_income'),
      ('4.2.03', 'Multas del reglamento interno', '4.2', 'income', 'other_income', true, 'other_income_fines'),
      ('5', 'Costos y gastos', null, 'expense', 'operating_expense', false, null),
      ('5.1', 'Costo de ventas', '5', 'expense', 'cost_of_sales', false, null),
      ('5.1.01', 'Costo de alimentos y bebidas', '5.1', 'expense', 'cost_of_sales', true, 'cost_of_sales_food'),
      ('5.2', 'Gastos de personal', '5', 'expense', 'operating_expense', false, null),
      ('5.2.01', 'Sueldos y salarios', '5.2', 'expense', 'operating_expense', true, 'payroll_salaries'),
      ('5.2.02', 'Aporte patronal al IESS', '5.2', 'expense', 'operating_expense', true, 'payroll_employer_iess'),
      ('5.2.03', 'IECE y SECAP', '5.2', 'expense', 'operating_expense', true, 'payroll_iece_secap'),
      ('5.2.04', 'Décimo tercero', '5.2', 'expense', 'operating_expense', true, 'payroll_d13'),
      ('5.2.05', 'Décimo cuarto', '5.2', 'expense', 'operating_expense', true, 'payroll_d14'),
      ('5.2.06', 'Fondos de reserva', '5.2', 'expense', 'operating_expense', true, 'payroll_reserve_fund'),
      ('5.2.07', 'Vacaciones', '5.2', 'expense', 'operating_expense', true, 'payroll_vacation'),
      ('5.2.08', 'Indemnizaciones y desahucio', '5.2', 'expense', 'operating_expense', true, 'severance_expense'),
      ('5.2.09', 'Participación de trabajadores en las utilidades', '5.2', 'expense', 'operating_expense', true,
       'profit_sharing_expense'),
      ('5.2.10', 'Compensación del salario digno', '5.2', 'expense', 'operating_expense', true,
       'dignified_wage_expense'),
      ('5.3', 'Otros gastos de operación', '5', 'expense', 'operating_expense', false, null),
      ('5.3.01', 'Gastos por clasificar', '5.3', 'expense', 'operating_expense', true, 'expense_unclassified'),
      ('5.3.02', 'Envíos a domicilio', '5.3', 'expense', 'operating_expense', true, 'delivery_expense'),
      ('5.3.03', 'Faltantes de caja', '5.3', 'expense', 'operating_expense', true, 'cash_shortage'),
      ('5.3.04', 'Diferencias de redondeo', '5.3', 'expense', 'operating_expense', true, 'rounding_differences'),
      ('5.3.05', 'Cortesías y pérdidas de servicio', '5.3', 'expense', 'operating_expense', true,
       'service_losses'),
      ('5.5', 'Otros gastos', '5', 'expense', 'other_expense', false, null),
      ('5.5.01', 'Pérdida o ganancia en venta de activos', '5.5', 'expense', 'other_expense', true, 'gain_loss_ppe')
    ) as x(code, name, parent_code, type, section, postable, role)
  loop
    select id into v_id from public.ledger_accounts where tenant_id = p_tenant and code = v_a.code;
    if v_id is null then
      continue when v_a.parent_code is not null
                    and not exists (select 1 from public.ledger_accounts
                                     where tenant_id = p_tenant and code = v_a.parent_code and not is_postable);
      insert into public.ledger_accounts (tenant_id, code, name, parent_id, type, section, is_postable, is_suspense, seeded)
      values (p_tenant, v_a.code, v_a.name,
              (select id from public.ledger_accounts where tenant_id = p_tenant and code = v_a.parent_code),
              v_a.type, v_a.section, v_a.postable,
              coalesce((select is_suspense from public.ledger_roles where key = v_a.role), false), true)
      returning id into v_id;
    end if;
    if v_a.role is not null then
      insert into public.ledger_role_accounts (tenant_id, role, account_id)
      select p_tenant, v_a.role, v_id
       where exists (select 1 from public.ledger_accounts a join public.ledger_roles r on r.key = v_a.role
                      where a.id = v_id and a.type = r.expected_type and a.is_postable and a.active)
      on conflict (tenant_id, role) do nothing;
    end if;
  end loop;
end $$;
revoke all on function public.acct_seed_chart(uuid) from public, anon, authenticated;

do $$
declare t record;
begin
  for t in select id from public.tenants loop
    perform public.acct_seed_chart(t.id);
  end loop;
end $$;

-- acct_inventory_day_target v2: la merma de un pedido, a service_losses.
create or replace function public.acct_inventory_day_target(p_id text)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_day    date := public.try_date(p_id);
  v_branch uuid := public.default_branch_id();
  v_entity uuid := (select b.legal_entity_id from public.branches b where b.id = public.default_branch_id());
  v_method text := coalesce((select inventory_method from public.accounting_settings
                              where tenant_id = public.current_tenant_id()), 'periodic');
  v_tf     timestamptz;
  v_tt     timestamptz;
  v_cogs   numeric;
  v_loss   numeric;
  v_lines  jsonb := '[]'::jsonb;
begin
  if v_day is null or v_method <> 'perpetual' then
    return null;
  end if;
  v_tf := v_day::timestamp at time zone 'America/Guayaquil';
  v_tt := (v_day + 1)::timestamp at time zone 'America/Guayaquil';
  -- Lo que salió (ventas y mermas) menos lo que volvió (devoluciones y
  -- ajustes hacia arriba), al costo de cada movimiento.
  -- R5 (P4c): la merma de un pedido (anulado o, desde P5, corregido) es
  -- pérdida de servicio y va a «Cortesías y pérdidas de servicio»; lo demás,
  -- al costo de ventas.
  select coalesce(round(-sum(m.total_cost) filter (where not (m.kind = 'merma' and m.order_id is not null)), 2), 0),
         coalesce(round(-sum(m.total_cost) filter (where m.kind = 'merma' and m.order_id is not null), 2), 0)
    into v_cogs, v_loss
    from public.inventory_movements m
   where m.tenant_id = public.current_tenant_id()
     and m.kind in ('venta', 'merma', 'ajuste', 'devolucion')
     and m.at >= v_tf and m.at < v_tt;
  if v_cogs <> 0 then
    v_lines := v_lines || jsonb_build_array(
      jsonb_build_object('key', 'cost_of_sales_food', 'branch_id', v_branch, 'amt', v_cogs));
  end if;
  if v_loss <> 0 then
    v_lines := v_lines || jsonb_build_array(
      jsonb_build_object('key', 'service_losses', 'branch_id', v_branch, 'amt', v_loss));
  end if;
  if v_cogs + v_loss <> 0 then
    v_lines := v_lines || jsonb_build_array(
      jsonb_build_object('key', 'food_inventory', 'branch_id', v_branch, 'amt', -(v_cogs + v_loss)));
  end if;
  return jsonb_build_object('entity', v_entity, 'branch', v_branch, 'family', 'inventory',
    'group', 'inventory:' || v_branch, 'memo', 'Costo de ventas del {date}',
    'date', v_day, 'change_date', null, 'lines', v_lines,
    'state', jsonb_build_object('cogs', v_cogs, 'loss', v_loss, 'method', v_method));
end $$;
revoke all on function public.acct_inventory_day_target(text) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 2) F-16b · los avisos de las tareas
-- ---------------------------------------------------------------------
create table if not exists public.automation_notices (
  id         bigint generated always as identity primary key,
  tenant_id  uuid not null default public.current_tenant_id()
             references public.tenants(id) on delete cascade,
  jobname    text not null check (char_length(jobname) between 1 and 80),
  ref_id     uuid,
  message    text not null check (char_length(message) between 1 and 300),
  created_at timestamptz not null default now()
);
create index if not exists automation_notices_job_idx on public.automation_notices (tenant_id, jobname, created_at desc);
alter table public.automation_notices enable row level security;
revoke all on public.automation_notices from anon;
revoke insert, update, delete, truncate on public.automation_notices from authenticated;
drop policy if exists automation_notices_admin_select on public.automation_notices;
create policy automation_notices_admin_select on public.automation_notices
  for select to authenticated using ((select public.is_admin()));
comment on table public.automation_notices is
  'F-16b: lo que una tarea programada no pudo hacer (un pedido que no se canceló, la conservación que falló). Lo muestra Configuración → Automatizaciones (list_automations).';

create or replace function public.cancel_expired_unpaid()
returns int
language plpgsql security definer
set search_path = public
as $$
declare
  -- Una tanda por corrida: lo que quede, en la siguiente (15 minutos). Corta
  -- (revisión de P4): cada cancelación bloquea sus insumos al devolverlos y la
  -- corrida es una sola transacción; así compite poco con create_order.
  c_batch constant int := 25;
  v_days  int := greatest(coalesce((select public.try_int(value #>> '{}') from public.app_settings
                                     where key = 'abandoned_new_days'), 3), 1);
  v_id    uuid;
  v_count int := 0;
begin
  for v_id in
    select id from public.orders
     where status = 'nueva' and payment_status = 'pendiente' and anonymized_at is null
       -- Revisión de P4: una transferencia con comprobante ya pagó aunque nadie
       -- la haya verificado (eso es de 6.4); y un pedido reactivado cuenta
       -- desde su último cambio de estado.
       and payment_receipt_url is null
       and greatest(created_at, coalesce(reservation_at, created_at), coalesce(state_changed_at, created_at))
           < now() - make_interval(days => v_days)
     order by created_at, id
     limit c_batch
       for update skip locked
  loop
    begin
      -- El motivo llega al evento por log_order_event (como en cancel_order).
      perform set_config('ojo.order_reason', 'payment_not_received', true);
      perform set_config('ojo.order_reason_note',
        format('Anulado solo: pasaron %s días sin pago (Configuración → Datos).', v_days), true);
      update public.orders
         set status = 'cancelada', cancel_kind = 'cancel', cancel_reason_code = 'payment_not_received'
       where id = v_id and status = 'nueva' and payment_status = 'pendiente';
      v_count := v_count + 1;
    exception when others then
      raise warning 'cancel_expired_unpaid no pudo cancelar %: % / %', v_id, sqlstate, sqlerrm;
      -- F-16b: que llegue al panel (Configuración → Automatizaciones).
      insert into public.automation_notices (jobname, ref_id, message)
      values ('unpaid-expiry', v_id, left(format('No se pudo cancelar el pedido %s: %s', upper(left(v_id::text, 8)), sqlerrm), 300));
    end;
  end loop;
  perform set_config('ojo.order_reason', '', true);
  perform set_config('ojo.order_reason_note', '', true);
  return v_count;
end $$;
revoke all on function public.cancel_expired_unpaid() from public, anon, authenticated;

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
  v_uid        uuid := auth.uid();
  v_run_id     bigint;
  v_ids        uuid[];
  v_billing    int := 0;
  v_receipts   int := 0;
  v_cancelled  int := 0;
  v_other_days int;
  v_id         uuid;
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
    for v_id in
      select id from public.orders
       where anonymized_at is null
         and status in ('preparando', 'motorizado', 'retirada')
         -- Revisión de P4: solo los que no se cobraron. Uno cobrado y olvidado
         -- en la cocina se cerraba como cancelado y cobrado, sin devolución, y
         -- desde P4 ya no había cómo arreglarlo: lo resuelve una persona.
         and payment_status = 'pendiente'
         and greatest(created_at, coalesce(reservation_at, created_at)) < now() - make_interval(days => greatest(v_other_days, 1))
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

    insert into public.order_events (order_id, event, actor, note)
    select unnest(v_ids), 'anonimizado', v_uid,
           format('Conservación (%s): datos de contacto retirados a los %s días', p_source, p_contact_days);

    -- d) Facturación, pasados los años de obligación tributaria.
    update public.orders
       set customer_name = 'Cliente', billing_name = null, billing_id = null,
           billing_email = null, billing_address = null
     where billing_type = 'factura'
       and created_at < now() - make_interval(years => p_billing_years)
       and (customer_name <> 'Cliente' or billing_name is not null or billing_id is not null
            or billing_email is not null or billing_address is not null);
    get diagnostics v_billing = row_count;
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
         receipts_queued = v_receipts
   where id = v_run_id;

  return jsonb_build_object('ok', true,
    'run_id', v_run_id,
    'abandoned_cancelled', v_cancelled,
    'contact_anonymized', coalesce(array_length(v_ids, 1), 0),
    'billing_anonymized', v_billing, 'receipts_queued', v_receipts);
end;
$fn$;
revoke all on function public.run_scheduled_retention(text, int, int) from public, anon, authenticated;

create or replace function public.list_automations()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  c_message_max constant int := 300;
  c_other_order constant int := 1000;
  v_rows jsonb;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'Solo el dueño ve las automatizaciones.');
  end if;
  begin
    with job_rows as (
      select j.jobid, j.jobname, j.schedule, j.active
        from cron.job j
       where j.username = current_user and j.database = current_database()
    ), last_runs as (
      select distinct on (d.jobid) d.jobid, d.status, d.start_time, d.end_time, d.return_message
        from cron.job_run_details d
       where d.jobid in (select jr.jobid from job_rows jr)
       order by d.jobid, d.runid desc
    ), notices as (
      -- F-16b: lo que la tarea no pudo hacer en los últimos 7 días (las 5 más nuevas).
      select n.jobname,
             jsonb_agg(jsonb_build_object('at', n.created_at, 'message', n.message)
                       order by n.created_at desc) filter (where n.rn <= 5) as items,
             count(*) as total
        from (select x.*, row_number() over (partition by x.jobname order by x.created_at desc) as rn
                from public.automation_notices x
               where x.created_at >= now() - interval '7 days'
                 and x.tenant_id = public.current_tenant_id()) n
       group by n.jobname
    ), cat as (
      select c.* from public.automation_catalog() c
    ), listed as (
      select c.jobname, c.title, c.description, c.category, c.pausable, c.schedule_kind, c.sort_order,
             j.jobid, j.schedule, j.active
        from cat c
        left join job_rows j on j.jobname = c.jobname
      union all
      select coalesce(j.jobname, 'job-' || j.jobid), coalesce(j.jobname, 'job-' || j.jobid), null::text,
             'other', false, 'fixed', c_other_order, j.jobid, j.schedule, j.active
        from job_rows j
       where j.jobname is null or j.jobname not in (select c2.jobname from cat c2)
    )
    select coalesce(jsonb_agg(jsonb_build_object(
             'jobname', r.jobname,
             'title', r.title,
             'description', r.description,
             'category', r.category,
             'pausable', r.pausable,
             'schedule_kind', r.schedule_kind,
             'exists', r.jobid is not null,
             'schedule', r.schedule,
             'active', coalesce(r.active, false),
             'last_run', case when l.jobid is null then null else jsonb_build_object(
               'status', l.status,
               'start_time', l.start_time,
               'end_time', l.end_time,
               'message', left(l.return_message, c_message_max)) end,
             'notices', coalesce(nt.items, '[]'::jsonb),
             'notices_total', coalesce(nt.total, 0))
           order by r.sort_order, r.jobname), '[]'::jsonb)
      into v_rows
      from listed r
      left join last_runs l on l.jobid = r.jobid
      left join notices nt on nt.jobname = r.jobname;
  exception when undefined_table or invalid_schema_name then
    return jsonb_build_object('ok', false, 'error', 'not_configured',
      'message', 'Las tareas programadas (pg_cron) no están disponibles en esta base.');
  end;
  return jsonb_build_object('ok', true, 'data', v_rows);
end $$;
revoke all on function public.list_automations() from public, anon;
grant execute on function public.list_automations() to authenticated;
