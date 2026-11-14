-- =====================================================================
-- F-149 (B10.1): Finanzas → Hogar es solo del dueño.
--
-- DR34 (23-oct) dejó el hogar (sus gastos y compras) solo para el dueño, y
-- así lo cumplen Gastos → Hogar y las funciones de gastos y compras
-- (20261027130000). Pero finance_household, que arma Finanzas → Hogar,
-- seguía con finance_guard(): cualquiera con finance.view (Contabilidad)
-- leía cuánto gasta el hogar del dueño cada mes. Ahora exige is_admin(),
-- como lo demás del hogar; la pantalla y su pestaña también se esconden.
--
-- CREATE OR REPLACE conserva los permisos de la función (se repiten tal
-- cual). Idempotente y no destructiva.
-- =====================================================================

create or replace function public.finance_household(p_from date, p_to date)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_err   text := public.finance_months_error(p_from, p_to);
  v_pnl   jsonb;
  v_rows  jsonb;
begin
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'forbidden', 'message', 'El hogar es solo del dueño.');
  end if;
  if v_err is not null then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', v_err);
  end if;
  v_pnl := public.finance_pnl(p_from, p_to);
  if v_pnl->>'ok' is distinct from 'true' then return v_pnl; end if;
  select coalesce(jsonb_agg(jsonb_build_object(
           'month', m->>'month',
           'operating_result', (m->>'operating_result')::numeric,
           'household_expenses', x.exp, 'household_purchases', x.pur,
           'household_total', round(x.exp + x.pur, 2),
           'after_household', round((m->>'operating_result')::numeric - x.exp - x.pur, 2)
         ) order by m->>'month'), '[]'::jsonb)
    into v_rows
    from jsonb_array_elements(v_pnl->'months') m
    cross join lateral (
      select coalesce(round(sum(public.expense_amount_between(e.id, to_date(m->>'month', 'YYYY-MM'),
               (to_date(m->>'month', 'YYYY-MM') + interval '1 month - 1 day')::date)), 2), 0) as exp
        from public.expenses e where e.scope = 'hogar') h1
    cross join lateral (
      select coalesce(round(sum(pu.total), 2), 0) as pur from public.purchases pu
       where pu.scope = 'hogar' and pu.voided_at is null
         and pu.purchased_at >= (to_date(m->>'month', 'YYYY-MM')::timestamp at time zone 'America/Guayaquil')
         and pu.purchased_at <  ((to_date(m->>'month', 'YYYY-MM') + interval '1 month')::timestamp at time zone 'America/Guayaquil')) h2
    cross join lateral (select h1.exp, h2.pur) x;
  return jsonb_build_object('ok', true, 'from', p_from, 'to', p_to, 'months', v_rows);
end $$;

revoke all on function public.finance_household(date, date) from public, anon;
grant execute on function public.finance_household(date, date) to authenticated;
