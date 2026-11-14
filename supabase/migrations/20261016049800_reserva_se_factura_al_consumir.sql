-- =====================================================================
-- R4 · La reserva se factura al consumirse, no al cobrar el anticipo
-- =====================================================================
-- El dueño (20-oct): «cuando es anticipo no se factura, se hará una vez que
-- la cuenta esté terminada». La investigación (docs/investigacion/sri/
-- devoluciones-y-anticipos.md §4) concluye que es legal con condiciones:
-- comer en el local es un servicio (LRTI art. 61: se factura al prestarlo, si
-- el local lo elige siempre y lo deja escrito); una sola factura por el total
-- al consumir; el anticipo es un pasivo hasta entonces. Domicilio y retiro se
-- siguen facturando al cobrar. El contador lo confirma (fila 2 de su lista).
--
-- 1) orders_auto_invoice v3: una reserva no se factura al cobrarla; se
--    factura cuando pasa a «entregado» (el disparador ya corre en los cambios
--    de estado de un pedido cobrado).
-- 2) La contabilidad lo acompaña: el anticipo va a «Anticipos de clientes»
--    (customer_advances, cuenta 2.1.16) hasta que se entrega; entonces pasa a
--    ventas e IVA (acct_order_target v2).
-- Idempotente: se puede correr dos veces.
-- =====================================================================

create or replace function public.orders_auto_invoice()
returns trigger
language plpgsql security definer
set search_path = public
as $$
declare
  -- La marca de la semilla de demostración (DEMO_CLIENT_REF_PREFIX de
  -- lib/demo/plan.ts; la misma de demo_set_delivery_locations).
  c_demo_min    constant uuid := 'de300000-d3a0-4000-8000-000000000000';
  c_demo_max    constant uuid := 'de300000-d3a0-4000-8000-ffffffffffff';
  c_error_max   constant int := 40;
  c_message_max constant int := 300;
  v_order       public.orders%rowtype;
  v_result      jsonb;
  v_reactivated boolean;
  v_served      boolean;
begin
  -- Reactivar un pedido cobrado (cancelada → nueva o preparando, con el pago
  -- en pagada) también lo factura: mientras estuvo cancelado no se facturó, o
  -- su venta sin comprobante quedó «cancelada» (revisión de 3.1).
  v_reactivated := tg_op = 'UPDATE' and old.status = 'cancelada' and new.status <> 'cancelada';
  -- R4 (el dueño, 20-oct; LRTI art. 61, docs/investigacion/sri/
  -- devoluciones-y-anticipos.md): una reserva es un servicio en el local y se
  -- factura al prestarlo, una sola vez y por el total, cuando se entrega; el
  -- anticipo no se factura. Si se cancela antes, no queda factura que anular.
  v_served := tg_op = 'UPDATE' and new.order_type = 'reserva'
              and new.status = 'entregado' and old.status is distinct from 'entregado';
  if new.payment_status <> 'pagada'
     or (tg_op = 'UPDATE' and old.payment_status = 'pagada' and not v_reactivated and not v_served)
     or not public.is_module_enabled('module_facturacion') then
    return null;
  end if;
  if new.order_type = 'reserva' and new.status <> 'entregado' then
    return null;
  end if;
  -- La semilla de demostración no se factura. Su marca (client_ref) la
  -- manda el navegador y create_order la acepta de cualquiera (la semilla
  -- crea los pedidos web como invitado), así que sola no basta: también
  -- tiene que registrar el cobro el dueño, y hacerlo como la semilla, al
  -- crear el pedido ya cobrado o en el mismo cambio que le fija su fecha
  -- real (created_at, que solo el dueño cambia; finalPatch de
  -- lib/demo/order-payload.ts). «Cobrar» en el panel nunca cambia la fecha:
  -- un pedido con la marca puesta a mano se factura (revisión de 3.1).
  if new.client_ref between c_demo_min and c_demo_max
     and public.is_admin()
     and (tg_op = 'INSERT' or new.created_at is distinct from old.created_at) then
    return null;
  end if;
  -- El pedido como quedó al final de la transacción (pudo cancelarse,
  -- revertirse o borrarse después del cobro).
  select * into v_order from public.orders where id = new.id;
  if not found or v_order.payment_status <> 'pagada' or v_order.status = 'cancelada'
     or (v_order.order_type = 'reserva' and v_order.status <> 'entregado')
     or exists (select 1 from public.electronic_invoices where order_id = new.id and doc_type = '01') then
    return null;
  end if;

  begin
    perform set_config('ojo.invoice_auto', '1', true);
    v_result := public.prepare_invoice(new.id);
    perform set_config('ojo.invoice_auto', '', true);
  exception when others then
    perform set_config('ojo.invoice_auto', '', true);
    raise warning 'factura automática del pedido % falló: % / %', new.id, sqlstate, sqlerrm;
    v_result := jsonb_build_object('ok', false, 'error', 'internal_error',
      'message', 'La base no pudo preparar la factura: el detalle quedó en su registro.');
  end;

  if coalesce((v_result->>'ok')::boolean, false) then
    -- Envío inmediato (3.1), con esta factura primero. Si pg_net o Vault
    -- fallan, el reloj de respaldo la manda en menos de un minuto: el cobro
    -- sigue.
    begin
      perform public.sri_dispatch_now(public.try_uuid(v_result->>'invoice_id'));
    exception when others then
      raise warning 'envío inmediato de la factura del pedido % falló: % / %', new.id, sqlstate, sqlerrm;
    end;
  elsif coalesce(v_result->>'error', '') <> 'duplicate' then
    -- «Venta cobrada sin comprobante», con el mensaje real de la base. No se
    -- reintenta sola (la fecha de emisión sería otra): se emite a mano.
    begin
      insert into public.uninvoiced_sales as u (order_id, tenant_id, branch_id, error, message)
      values (new.id,
              coalesce((select b.tenant_id from public.branches b where b.id = v_order.branch_id),
                       public.current_tenant_id()),
              v_order.branch_id,
              left(coalesce(nullif(v_result->>'error', ''), 'internal_error'), c_error_max),
              left(coalesce(nullif(btrim(v_result->>'message'), ''), 'No se pudo preparar la factura.'),
                   c_message_max))
      on conflict (order_id) do update
        set error = excluded.error, message = excluded.message, branch_id = excluded.branch_id,
            attempts = u.attempts + 1, last_attempt_at = now(),
            resolved_at = null, resolution = null, resolved_by = null, note = null;
    exception when others then
      raise warning 'venta sin comprobante del pedido %: % / %', new.id, sqlstate, sqlerrm;
    end;
  end if;
  return null;
end $$;
revoke all on function public.orders_auto_invoice() from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 2) El anticipo, a «Anticipos de clientes» hasta que se consume
-- ---------------------------------------------------------------------
insert into public.ledger_roles (key, expected_type, is_suspense, family, sort_order)
values ('customer_advances', 'liability', false, 'sales', 58)
on conflict (key) do update set expected_type = excluded.expected_type, family = excluded.family,
  sort_order = excluded.sort_order;

-- acct_seed_chart v3: la cuenta 2.1.16 (solo agrega lo que falta).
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
      ('2.1.16', 'Anticipos de clientes', '2.1', 'liability', 'current', true, 'customer_advances'),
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

-- acct_order_target v2: la reserva cobrada y sin entregar, a anticipos.
create or replace function public.acct_order_target(p_order uuid)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  c_tolerance constant numeric := 0.05;
  v_o      public.orders%rowtype;
  v_inv    public.electronic_invoices%rowtype;
  v_branch uuid;
  v_bname  text;
  v_entity uuid;
  v_date   date;
  v_code   text;
  v_money  text;
  v_reg    uuid;
  v_lines  jsonb := '[]'::jsonb;
  v_warn   jsonb := '[]'::jsonb;
  v_l      record;
  v_ref    record;
  v_sum    numeric := 0;
  v_tax    numeric := 0;
  v_diff   numeric;
begin
  select * into v_o from public.orders where id = p_order;
  if not found then
    return null;
  end if;
  v_branch := coalesce(v_o.branch_id, public.default_branch_id());
  select b.legal_entity_id, b.name into v_entity, v_bname from public.branches b where b.id = v_branch;
  v_date := (coalesce(v_o.paid_at, v_o.created_at) at time zone 'America/Guayaquil')::date;
  v_code := upper(left(v_o.id::text, 8));
  if v_o.payment_status = 'pagada' then
    v_money := case when v_o.cash_session_id is not null or v_o.payment_method = 'efectivo' then 'cash_on_hand'
                    when v_o.payment_method = 'transferencia' then 'bank'
                    when v_o.payment_method = 'tarjeta' then 'card_receivables'
                    else 'unidentified_receipts' end;
    v_reg := case when v_money = 'cash_on_hand'
                  then (select s.cash_register_id from public.cash_sessions s where s.id = v_o.cash_session_id) end;
    if v_o.cash_session_id is not null and v_o.payment_method <> 'efectivo' then
      v_warn := v_warn || to_jsonb(format(
        'El pedido %s se cobró en efectivo en un turno y después cambió a %s: la caja lo sigue esperando; si el dinero llegó por otro medio, reclasifica la diferencia del cierre.',
        v_code, v_o.payment_method));
    elsif v_money = 'unidentified_receipts' then
      v_warn := v_warn || to_jsonb(format('El pedido %s está cobrado sin forma de pago: queda en «cobros por identificar».', v_code));
    end if;
    v_lines := v_lines || jsonb_build_object('key', v_money, 'branch_id', v_branch, 'register_id', v_reg, 'amt', v_o.total);
    if v_o.status = 'cancelada' then
      v_lines := v_lines || jsonb_build_object('key', 'customer_refunds_payable', 'branch_id', v_branch, 'amt', -v_o.total);
    elsif v_o.order_type = 'reserva' and v_o.status <> 'entregado' then
      -- R4 (21-oct): el anticipo de una reserva que todavía no se consume es un
      -- pasivo; no hay venta ni IVA hasta que se entrega y se factura. Al
      -- entregarla, el motor deja la diferencia el día del cambio: el anticipo
      -- pasa a ventas e IVA, con la fecha de la factura.
      v_lines := v_lines || jsonb_build_object('key', 'customer_advances', 'branch_id', v_branch, 'amt', -v_o.total);
    else
      -- Con una factura autorizada en producción, sus cifras (los libros = lo declarado).
      select * into v_inv from public.electronic_invoices i
       where i.order_id = p_order and i.doc_type = '01' and i.environment = 2 and i.status = 'autorizada'
       order by i.created_at desc limit 1;
      if v_inv.id is not null then
        for v_l in select l.main_code, l.rate_code, l.tax_base, l.tax_value
                     from public.electronic_invoice_lines l where l.invoice_id = v_inv.id loop
          v_lines := v_lines || jsonb_build_object(
            'key', public.acct_revenue_role(case when v_l.main_code = 'ENVIO' then 'delivery' else 'item' end, v_l.rate_code),
            'branch_id', v_branch, 'amt', -v_l.tax_base);
          v_sum := v_sum + v_l.tax_base;
          v_tax := v_tax + v_l.tax_value;
        end loop;
        if v_inv.tip > 0 then
          v_warn := v_warn || to_jsonb(format(
            'La factura del pedido %s lleva %s de servicio que no está en el total del pedido: revísalo con el contador.',
            v_code, v_inv.tip));
        end if;
      else
        for v_l in select * from public.order_tax_lines(p_order, v_date) loop
          if v_l.rate is null then
            raise exception 'No hay una tarifa de IVA vigente el % para el pedido %.', to_char(v_date, 'DD/MM/YYYY'), v_code
              using errcode = 'P0001';
          end if;
          v_lines := v_lines || jsonb_build_object('key', public.acct_revenue_role(v_l.kind, v_l.rate_code),
                                                   'branch_id', v_branch, 'amt', -v_l.base);
          v_sum := v_sum + v_l.base;
          v_tax := v_tax + v_l.tax;
        end loop;
      end if;
      if v_tax <> 0 then
        v_lines := v_lines || jsonb_build_object('key', 'vat_payable', 'branch_id', v_branch, 'amt', -v_tax);
      end if;
      -- El centavo: lo cobrado menos la suma de las líneas (docs/22 §3.9).
      v_diff := v_o.total - v_sum - v_tax;
      if v_diff <> 0 then
        v_lines := v_lines || jsonb_build_object('key', 'rounding_differences', 'branch_id', v_branch, 'amt', -v_diff);
        if abs(v_diff) > c_tolerance then
          v_warn := v_warn || to_jsonb(format('El pedido %s no cuadra con sus platos por %s: revísalo.', v_code, v_diff));
        end if;
      end if;
    end if;
  elsif v_o.payment_status = 'reembolsada' and v_o.payment_method = 'efectivo' then
    select e.cash_session_id, e.at into v_ref from public.order_events e
     where e.order_id = p_order and e.event = 'pago' and e.to_payment = 'reembolsada'
     order by e.at desc limit 1;
    if v_ref.cash_session_id is not null
       and exists (select 1 from public.cash_sessions s
                    where s.id = v_ref.cash_session_id and s.status = 'closed' and s.closed_at <= v_ref.at) then
      v_reg := (select s.cash_register_id from public.cash_sessions s where s.id = v_ref.cash_session_id);
      v_lines := jsonb_build_array(
        jsonb_build_object('key', 'cash_on_hand', 'branch_id', v_branch, 'register_id', v_reg, 'amt', v_o.total),
        jsonb_build_object('key', 'customer_refunds_payable', 'branch_id', v_branch, 'amt', -v_o.total));
    end if;
  end if;
  return jsonb_build_object('entity', v_entity, 'branch', v_branch, 'family', 'sales', 'group', 'sales:' || v_branch,
    'memo', 'Ventas cobradas y cambios del {date} · ' || coalesce(v_bname, ''), 'date', v_date,
    'change_date', (select (max(e.at) at time zone 'America/Guayaquil')::date from public.order_events e
                     where e.order_id = p_order),
    'lines', v_lines,
    'state', jsonb_build_object('code', v_code, 'total', v_o.total, 'method', v_o.payment_method,
                                'payment_status', v_o.payment_status, 'status', v_o.status,
                                'paid_at', v_o.paid_at, 'warnings', v_warn));
end $$;
revoke all on function public.acct_order_target(uuid) from public, anon, authenticated;
