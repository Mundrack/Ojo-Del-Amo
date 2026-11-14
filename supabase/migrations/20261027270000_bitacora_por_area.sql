-- =====================================================================
-- B9.3 (auditoría final parte 6): la bitácora, cada uno la de su área.
--
-- docs/25 §6.2 dice «Bitácora: el dueño toda; RRHH y Contabilidad, la de
-- su área», pero audit_log_list le daba todas las filas a quien tuviera
-- audit.view: RRHH leía la configuración, los secretos guardados, la caja y
-- la facturación; Contabilidad, las fichas y las cuentas del personal y las
-- compras del hogar (con su detalle).
--
-- Ahora cada fila tiene un área según su acción (audit_action_area: lo que
-- va antes del primer punto, que en las fotos de lo borrado es la tabla), y
-- quien no es el dueño ve las filas de las áreas que le abren sus permisos
-- en todo el negocio (audit_areas_for_me) y las que hizo él mismo:
--   hr          fichas, documentos, permisos y turnos   hr.manage, hr.sensitive
--   payroll     nómina y utilidades                     hr.manage, payroll.review, payroll.approve
--   staff       cuentas, roles y permisos temporales    staff.manage
--   accounting  libros contables                        accounting.*
--   assets      activos                                 assets.*
--   finance     gastos y compras del local              finance.view, expenses.manage
--   cash        turnos y movimientos de caja            finance.view, cash.operate
--   invoices    facturación electrónica                 invoices.view, invoices.send, accounting.view
--   orders      pedidos y reservas                      orders.*, payments.*
--   inventory   insumos                                 inventory.view, inventory.manage
--   menu        carta                                   menu.manage
--   marketing   marketing                               marketing.view
--   customers   fichas de clientes                      customers.view
-- Lo demás (configuración, integraciones, sucursales y cajas, parámetros
-- legales, datos, autoridades y cualquier acción nueva sin área) es solo
-- del dueño: si alguien agrega una acción, nace cerrada. Los gastos y las
-- compras del hogar (scope «hogar» en el detalle o en la foto) también son
-- solo del dueño (DR34, F-150). hr.view no abre la bitácora de RRHH: es la
-- vista del equipo por sucursal (D31) y la bitácora no se parte por
-- sucursal. El detalle de RRHH y nómina se sigue ocultando como antes (G09).
--
-- Idempotente y no destructiva.
-- =====================================================================

create or replace function public.audit_action_area(p_action text)
returns text
language sql immutable
set search_path = public
as $$
  select case split_part(coalesce(p_action, ''), '.', 1)
    when 'hr' then 'hr'
    when 'employee_leaves' then 'hr'
    when 'employee_termination_lines' then 'hr'
    when 'work_shifts' then 'hr'
    when 'payroll' then 'payroll'
    when 'payroll_adjustments' then 'payroll'
    when 'payroll_runs' then 'payroll'
    when 'profit_sharing_runs' then 'payroll'
    when 'staff' then 'staff'
    when 'profile' then 'staff'
    when 'roles' then 'staff'
    when 'accounting' then 'accounting'
    when 'journal_entries' then 'accounting'
    when 'journal_source_accounts' then 'accounting'
    when 'assets' then 'assets'
    when 'expenses' then 'finance'
    when 'purchases' then 'finance'
    when 'cash' then 'cash'
    when 'sri' then 'invoices'
    when 'electronic_invoices' then 'invoices'
    when 'tax_rate_periods' then 'invoices'
    when 'orders' then 'orders'
    when 'reservation' then 'orders'
    when 'inventory_items' then 'inventory'
    when 'menu' then 'menu'
    when 'menu_items' then 'menu'
    when 'menu_categories' then 'menu'
    when 'menu_item_models' then 'menu'
    when 'marketing' then 'marketing'
    when 'mkt_saved_queries' then 'marketing'
    when 'competitors' then 'marketing'
    when 'customers' then 'customers'
    when 'account' then 'customers'
    else 'owner'
  end;
$$;

revoke all on function public.audit_action_area(text) from public, anon, authenticated;

create or replace function public.audit_areas_for_me()
returns text[]
language sql stable security definer
set search_path = public
as $$
  select array_remove(array[
    case when public.has_tenant_permission('hr.manage') or public.has_tenant_permission('hr.sensitive')
         then 'hr' end,
    case when public.has_tenant_permission('hr.manage') or public.has_tenant_permission('payroll.review')
           or public.has_tenant_permission('payroll.approve')
         then 'payroll' end,
    case when public.has_tenant_permission('staff.manage') then 'staff' end,
    case when public.has_tenant_permission('accounting.view') or public.has_tenant_permission('accounting.manage')
           or public.has_tenant_permission('accounting.approve') or public.has_tenant_permission('accounting.close')
         then 'accounting' end,
    case when public.has_tenant_permission('assets.view') or public.has_tenant_permission('assets.manage')
           or public.has_tenant_permission('assets.close')
         then 'assets' end,
    case when public.has_tenant_permission('finance.view') or public.has_tenant_permission('expenses.manage')
         then 'finance' end,
    case when public.has_tenant_permission('finance.view') or public.has_tenant_permission('cash.operate')
         then 'cash' end,
    case when public.has_tenant_permission('invoices.view') or public.has_tenant_permission('invoices.send')
           or public.has_tenant_permission('accounting.view')
         then 'invoices' end,
    case when exists (select 1 from public.permissions p
                       where p.area = 'orders' and public.has_tenant_permission(p.key))
         then 'orders' end,
    case when public.has_tenant_permission('inventory.view') or public.has_tenant_permission('inventory.manage')
         then 'inventory' end,
    case when public.has_tenant_permission('menu.manage') then 'menu' end,
    case when public.has_tenant_permission('marketing.view') then 'marketing' end,
    case when public.has_tenant_permission('customers.view') then 'customers' end
  ]::text[], null);
$$;

revoke all on function public.audit_areas_for_me() from public, anon, authenticated;

create or replace function public.audit_log_list(p jsonb default '{}'::jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  c_page constant int := 50;
  v_actor  uuid;
  v_action text;
  v_from   date;
  v_to     date;
  v_before bigint;
  v_rows   jsonb;
  v_count  int;
  -- El detalle de RRHH y nómina (sueldos, ajustes, motivos) solo para quien
  -- puede ver esos datos (G09, D31); lo sensible, con hr.sensitive.
  v_hr_ok        boolean := public.is_admin() or (public.has_confidentiality()
                              and (public.has_tenant_permission('hr.manage')
                                   or public.has_tenant_permission('payroll.review')
                                   or public.has_tenant_permission('payroll.approve')));
  v_sensitive_ok boolean := public.is_admin() or public.has_tenant_permission('hr.sensitive');
  -- B9.3: el dueño ve toda la bitácora; los demás, la de su área y lo suyo.
  v_admin  boolean := public.is_admin();
  v_areas  text[] := case when public.is_admin() then '{}'::text[] else public.audit_areas_for_me() end;
  v_me     uuid := auth.uid();
begin
  if not public.audit_log_can_view() then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para ver la bitácora.');
  end if;
  if p is null or jsonb_typeof(p) <> 'object' then
    p := '{}'::jsonb;
  end if;
  v_actor  := public.try_uuid(p->>'actor');
  v_action := nullif(trim(coalesce(p->>'action', '')), '');
  v_from   := public.try_date(p->>'from');
  v_to     := public.try_date(p->>'to');
  if (p->>'actor' is not null and p->>'actor' <> '' and v_actor is null)
     or (v_action is not null and v_action !~ '^[a-z_.]{1,80}$')
     or (p->>'from' is not null and p->>'from' <> '' and v_from is null)
     or (p->>'to' is not null and p->>'to' <> '' and v_to is null)
     or (v_from is not null and v_to is not null and v_from > v_to)
     or (p->>'before' is not null and p->>'before' !~ '^[0-9]{1,18}$') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Los filtros de la bitácora no son válidos.');
  end if;
  v_before := (p->>'before')::bigint;

  with page as (
    select a.id, a.created_at, a.actor, pr.email as actor_email, a.action,
           a.target_type, a.target_id, a.detail
      from public.audit_log a
      left join public.profiles pr on pr.id = a.actor
     where a.tenant_id = public.current_tenant_id()
       and (v_admin
            or a.actor = v_me
            or (public.audit_action_area(a.action) = any (v_areas)
                and coalesce(a.detail->>'scope', a.detail->'row'->>'scope', '') <> 'hogar'))
       and (v_actor is null or a.actor = v_actor)
       and (v_action is null or a.action like v_action || '%')
       and (v_from is null or a.created_at >= (v_from::timestamp at time zone 'America/Guayaquil'))
       and (v_to is null or a.created_at < ((v_to + 1)::timestamp at time zone 'America/Guayaquil'))
       and (v_before is null or a.id < v_before)
     order by a.id desc
     limit c_page + 1
  )
  select coalesce(jsonb_agg(
           case when (page.action like 'hr.%' or page.action like 'payroll.%')
                     and not (v_hr_ok and (page.action not like 'hr.sensitive%' or v_sensitive_ok))
                then to_jsonb(page) || jsonb_build_object('detail', null)
                else to_jsonb(page) end
           order by page.id desc), '[]'::jsonb), count(*)
    into v_rows, v_count
    from page;

  return jsonb_build_object(
    'ok', true,
    'rows', case when v_count > c_page then v_rows - c_page else v_rows end,
    'next_cursor', case when v_count > c_page then (v_rows -> (c_page - 1) ->> 'id') end
  );
end $$;

revoke all on function public.audit_log_list(jsonb) from public, anon;
grant execute on function public.audit_log_list(jsonb) to authenticated;
