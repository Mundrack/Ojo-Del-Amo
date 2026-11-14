-- =====================================================================
-- La bitácora decide «hogar» por el registro, y los cambios de rubro caen
-- en el área de finanzas (D60; F-315 y los comentarios SQL de F-363;
-- 29-oct).
--
-- Hasta aquí `audit_log_list` le escondía a quien no es el dueño una fila
-- del hogar solo si el detalle traía `scope = 'hogar'` (o la foto de lo
-- borrado). `end_expense` no lo guardaba: Contabilidad (audit.view +
-- finance.view) leía el nombre y el monto de un gasto del hogar que el dueño
-- terminaba (sonda `modulos-inventario-gerencia-1.sql`, paso a3). Y
-- `set_expense_category` anotaba `expense.category_changed`, en singular,
-- que `audit_action_area` no conocía: caía en el área del dueño y
-- Contabilidad no veía los cambios de rubro ni del local (contra docs/25
-- §6.4). La bitácora es inmutable (`audit_log_immutable`): las filas viejas
-- no se corrigen con un UPDATE, así que el filtro tiene que decidir mirando
-- el gasto o la compra del destino.
--
-- Qué cambia (las firmas y los permisos de cada función, igual):
-- 1) `end_expense` v3 = v2 (20261027130000) con `'scope', v_e.scope` en el
--    detalle de `expenses.ended`.
-- 2) `set_expense_category` v2 = v1 (20261027630000) con la acción en plural,
--    `expenses.category_changed`, sobre `expenses` (como las otras tres de
--    los gastos) y `'scope', v_e.scope` en el detalle.
-- 3) `audit_action_area` v2 = v1 (20261027270000) con `expense` → finance:
--    las filas viejas de `set_expense_category` caen en el área de
--    finanzas.
-- 4) `audit_log_list` v5 = v4 (20261027270000) con la condición del hogar
--    ampliada: además del `scope` del detalle o de la foto, esconde la fila
--    si su destino es un gasto (`expenses`/`expense`) o una compra
--    (`purchases`/`purchase`) del hogar. Cubre las filas viejas sin `scope`.
--    El id se lee con `try_uuid` (valida antes de convertir), y la compra
--    se llama `pu`: `p` es el parámetro. Medido en la base local del
--    dueño: la lista de Contabilidad tarda lo mismo (≈ 10 ms).
-- 5) Los comentarios de `end_expense`, `void_expense` y `void_purchase`
--    decían «Solo admin»; desde DR34 (20261027130000) también pueden
--    `expenses.manage` (y, en las compras, `inventory.manage`), y el hogar
--    es solo del dueño (F-363). Las funciones de anular no se tocan.
--
-- Idempotente (create or replace, comment on) y no destructiva: no cambia
-- ni borra ninguna fila.
-- =====================================================================

-- 1) end_expense v3: el detalle lleva el scope del gasto.
create or replace function public.end_expense(p_id uuid, p_last_day date)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_e public.expenses%rowtype;
begin
  -- DR34 (B9.1): el dueño o quien administra los gastos, los del local (el
  -- hogar es del dueño: para los demás no existe).
  if not (public.is_admin()
          or public.has_tenant_permission('expenses.manage')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'Solo el dueño o quien administra los gastos cambia los gastos.');
  end if;
  if p_id is null or p_last_day is null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Falta el gasto o su último día.');
  end if;
  select * into v_e from public.expenses where id = p_id for update;
  if not found or (v_e.scope = 'hogar' and not public.is_admin()) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'El gasto ya no existe.');
  end if;
  if v_e.voided_at is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ese gasto está anulado.');
  end if;
  if p_last_day < v_e.start_date then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'El último día no puede ser antes de que empiece el gasto (' || to_char(v_e.start_date, 'DD/MM/YYYY') || ').');
  end if;
  update public.expenses set end_date = p_last_day where id = p_id;
  -- D60 (F-315): con el scope, la bitácora no le muestra un gasto del hogar
  -- a quien no es el dueño.
  insert into public.audit_log (tenant_id, actor, action, target_type, target_id, detail)
  values (public.current_tenant_id(), auth.uid(), 'expenses.ended', 'expenses', p_id::text,
          jsonb_build_object('name', v_e.name, 'amount', v_e.amount, 'frequency', v_e.frequency,
                             'scope', v_e.scope, 'from', v_e.end_date, 'to', p_last_day));
  return jsonb_build_object('ok', true,
    'message', 'Listo: el gasto cuenta hasta el ' || to_char(p_last_day, 'DD/MM/YYYY') || '. Lo anterior queda en Finanzas.');
exception when others then
  raise warning 'end_expense falló: % / %', sqlstate, sqlerrm;
  return jsonb_build_object('ok', false, 'error', 'internal_error', 'message', 'No se pudo cambiar el gasto.');
end $$;
revoke all on function public.end_expense(uuid, date) from public, anon, authenticated;
grant execute on function public.end_expense(uuid, date) to authenticated;
comment on function public.end_expense(uuid, date) is
  'R6b-2: «ya no se paga»: fija el último día de un gasto fijo (lo anterior queda en Finanzas). El dueño o quien tiene expenses.manage (DR34); el hogar, solo el dueño. Deja «expenses.ended» en la bitácora con el scope del gasto (D60).';

-- 2) set_expense_category v2: la acción en plural y el scope en el detalle.
create or replace function public.set_expense_category(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_e        public.expenses%rowtype;
  v_category text := p->>'category';
begin
  if p is null or jsonb_typeof(p) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Faltan los datos.');
  end if;
  if not (public.is_admin() or public.has_tenant_permission('expenses.manage')) then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'No tienes permiso para cambiar gastos.');
  end if;
  if v_category is null
     or v_category not in ('arriendo', 'servicios', 'honorarios', 'publicidad', 'mantenimiento', 'impuestos', 'otros') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige una categoría de la lista.');
  end if;
  select * into v_e from public.expenses where id = public.try_uuid(p->>'expense_id') for update;
  if not found or (v_e.scope = 'hogar' and not public.is_admin()) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese gasto no existe.');
  end if;
  update public.expenses set category = v_category where id = v_e.id;
  -- D60 (F-315): `expenses.*` como las demás de los gastos (área finanzas) y
  -- con el scope, para que el hogar siga siendo solo del dueño.
  perform public.log_audit('expenses.category_changed', 'expenses', v_e.id::text,
    jsonb_build_object('from', v_e.category, 'to', v_category, 'scope', v_e.scope));
  return jsonb_build_object('ok', true, 'id', v_e.id, 'category', v_category);
end $$;
revoke all on function public.set_expense_category(jsonb) from public, anon, authenticated;
grant execute on function public.set_expense_category(jsonb) to authenticated;
comment on function public.set_expense_category(jsonb) is
  'F-214: cambia el rubro de un gasto fijo (expenses.manage o el dueño; el hogar, solo el dueño), con huella en la bitácora: «expenses.category_changed» con el scope del gasto (D60).';

-- 3) audit_action_area v2: las filas viejas en singular van a finanzas.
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
    -- D60: `expense.category_changed`, como lo anotaba set_expense_category v1.
    when 'expense' then 'finance'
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

-- 4) audit_log_list v5: el hogar se decide también por el registro.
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
                and coalesce(a.detail->>'scope', a.detail->'row'->>'scope', '') <> 'hogar'
                -- D60 (F-315): y el registro del destino, para las filas que
                -- no guardaron el scope (end_expense hasta la v2, las viejas
                -- de set_expense_category). `pu`: `p` es el parámetro.
                and not exists (select 1 from public.expenses e
                                 where a.target_type in ('expenses', 'expense')
                                   and e.id = public.try_uuid(a.target_id)
                                   and e.scope = 'hogar')
                and not exists (select 1 from public.purchases pu
                                 where a.target_type in ('purchases', 'purchase')
                                   and pu.id = public.try_uuid(a.target_id)
                                   and pu.scope = 'hogar')))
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

revoke all on function public.audit_log_list(jsonb) from public, anon, authenticated;
grant execute on function public.audit_log_list(jsonb) to authenticated;
comment on function public.audit_log_list(jsonb) is
  'G01 y B9.3: la bitácora de 50 en 50, con filtros. El dueño la ve toda; quien tiene audit.view, la de su área y lo que hizo. Lo del hogar es solo del dueño: por el scope del detalle o de la foto y, desde D60, por el gasto o la compra del destino.';

-- 5) Los comentarios de las funciones de anular (F-363): ya no son solo del
--    dueño (DR34). Las funciones no cambian.
comment on function public.void_expense(uuid, text) is
  'R6b-2: «fue un error»: anula un gasto fijo con su motivo; sale de Finanzas y de los borradores contables (lo contabilizado se queda). El dueño o quien tiene expenses.manage (DR34); el hogar, solo el dueño. Deja «expenses.voided» en la bitácora con el scope del gasto.';
comment on function public.void_purchase(uuid, text) is
  'R6b-2: anula una compra con su motivo (no se borra): devuelve su stock como compra en negativo (F-51), sale de Finanzas y el motor contable la revierte. El dueño o quien tiene expenses.manage o inventory.manage (DR34); el hogar, solo el dueño. Deja «purchases.voided» en la bitácora con el scope de la compra.';
