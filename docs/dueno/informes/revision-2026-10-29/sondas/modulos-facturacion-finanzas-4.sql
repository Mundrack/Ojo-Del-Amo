-- =====================================================================
-- Sonda modulos-facturacion-finanzas-4 · E5 (plan maestro del 29-oct,
-- §7.2). Solo con
--   node ../herramientas-claude/sonda-rollback.mjs <este archivo>
-- que abre una transacción y SIEMPRE la deshace. Datos: una cuenta
-- @ci.test; el régimen de la entidad se cambia SOLO dentro de esta
-- transacción (se deshace) para ver el IVA que la base del dueño tendría
-- en régimen general.
--
-- Qué mide: con IVA general, cuánto del «Utilidad del mes» del Resumen (y
-- de lo que compara la meta «Cubrir los costos») es IVA que se le debe al
-- SRI. Resultados (finance_pnl) lo resta con la regla de la factura
-- (finance_vat_between); el Resumen y el Inicio no (daily_points.revenue).
-- =====================================================================

do $$
declare
  v_owner uuid := gen_random_uuid();
  v_today date := (now() at time zone 'America/Guayaquil')::date;
  v_month date := date_trunc('month', (now() at time zone 'America/Guayaquil'))::date;
  v_rev   numeric; v_pur numeric; v_fixed numeric;
  v_pnl0  jsonb; v_pnl1 jsonb;
begin
  insert into auth.users (id, email) values (v_owner, 'prueba-e5-fin4-' || v_owner || '@ci.test');
  update public.profiles set role = 'admin' where id = v_owner;
  perform set_config('request.jwt.claims',
    json_build_object('sub', v_owner, 'role', 'authenticated', 'aal', 'aal2')::text, true);

  set local role authenticated;
  select coalesce(sum(revenue), 0), coalesce(sum(purchases), 0) into v_rev, v_pur
    from public.daily_points(v_month, v_today);
  v_pnl0 := public.finance_pnl(v_month, v_today)->'months'->0;
  reset role;
  select coalesce(sum(public.expense_amount_between(e.id, v_month, v_today)), 0) into v_fixed
    from public.expenses e where e.scope = 'restaurante';
  raise notice '0) hoy (RIMPE negocio popular): ventas del mes % · IVA de Resultados % · «Utilidad del mes» del Resumen %',
    v_rev, v_pnl0->>'vat', round(v_rev - v_pur - v_fixed, 2);

  -- Solo en esta transacción: la entidad en régimen general (IVA 15 %, código 4).
  update public.legal_entities set regime = 'general';
  set local role authenticated;
  v_pnl1 := public.finance_pnl(v_month, v_today)->'months'->0;
  select coalesce(sum(revenue), 0) into v_rev from public.daily_points(v_month, v_today);
  reset role;
  raise notice '1) régimen general: ventas del mes (Resumen e Inicio, igual que antes) % · IVA incluido (Resultados) % = %%% de lo vendido',
    v_rev, v_pnl1->>'vat', round((v_pnl1->>'vat')::numeric / nullif(v_rev, 0) * 100, 1);
  raise notice '2) «Utilidad del mes» del Resumen sigue en % · Resultados pasa de % a %',
    round(v_rev - v_pur - v_fixed, 2), v_pnl0->>'result', v_pnl1->>'result';
end $$;
