-- =====================================================================
-- F-150 (B9.3, auditoría final parte 6): el hogar tampoco se lee desde
-- Finanzas.
--
-- F-149 cerró Finanzas → Hogar (finance_household), pero quedaban tres
-- puertas para quien tiene finance.view (Contabilidad):
--   1. expenses_read_by_permission le dejaba leer todos los gastos, también
--      los del hogar («Finanzas lo ve entero», 20261027130000);
--   2. purchases_read_by_permission, igual con las compras;
--   3. household_purchase_totals (con finance_guard) le daba las compras del
--      hogar por día, que el Resumen de Finanzas muestra en «Hogar» y en el
--      desglose.
-- DR34 dejó el hogar solo para el dueño. Ahora las dos policies dan a
-- finance.view solo lo del local (scope = 'restaurante') y
-- household_purchase_totals exige is_admin(). El dueño sigue leyendo todo
-- por expenses_admin_all y purchases_admin_all.
--
-- CREATE OR REPLACE conserva los permisos de la función (se repiten tal
-- cual). Idempotente y no destructiva.
-- =====================================================================

drop policy if exists expenses_read_by_permission on public.expenses;
create policy expenses_read_by_permission on public.expenses
  for select to authenticated
  using (scope = 'restaurante'
         and ((select public.has_tenant_permission('finance.view'))
              or (select public.has_tenant_permission('expenses.manage'))));

drop policy if exists purchases_read_by_permission on public.purchases;
create policy purchases_read_by_permission on public.purchases
  for select to authenticated
  using (scope = 'restaurante'
         and ((select public.has_tenant_permission('finance.view'))
              or (select public.has_tenant_permission('expenses.manage'))
              or (select public.has_tenant_permission('inventory.view'))
              or (select public.has_tenant_permission('inventory.manage'))));

create or replace function public.household_purchase_totals(p_from date, p_to date)
returns table (day date, total numeric)
language sql stable security definer
set search_path = public
as $$
  select (purchased_at at time zone 'America/Guayaquil')::date as day, sum(total) as total
  from public.purchases
  -- F-150: el hogar es solo del dueño (DR34); quien ve las finanzas no lo lee.
  where public.is_admin()
    and scope = 'hogar' and voided_at is null
    and purchased_at >= (p_from::timestamp at time zone 'America/Guayaquil')
    and purchased_at <  ((p_to + 1)::timestamp at time zone 'America/Guayaquil')
  group by 1
  order by 1;
$$;

revoke all on function public.household_purchase_totals(date, date) from public, anon;
grant execute on function public.household_purchase_totals(date, date) to authenticated;
