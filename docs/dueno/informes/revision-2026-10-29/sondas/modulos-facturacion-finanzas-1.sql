-- =====================================================================
-- Sonda modulos-facturacion-finanzas-1 · E5 (plan maestro del 29-oct,
-- §7.1 y §7.2). Solo con
--   node ../herramientas-claude/sonda-rollback.mjs <este archivo>
-- que abre una transacción y SIEMPRE la deshace. Datos: solo «PRUEBA …»
-- creados aquí (cuentas @ci.test). No imprime nombres, RUC ni correos de
-- nadie: solo montos, conteos y códigos.
--
-- A) Las cifras del mes con la base del dueño, como las arma cada pantalla:
--    Inicio (daily_points + monthlyBurn sin fechas), Finanzas → Resumen
--    (daily_points + amountOnDay, cuyo gemelo SQL es expense_amount_between),
--    Gastos → Restaurante (monthlyBurn de lo que sigue corriendo) y
--    Finanzas → Resultados (finance_pnl).
-- B) Guardar Configuración → Facturación tal como lo manda IssuerForm (sin
--    sender_email ni copy_email) borra esos dos campos.
-- C) save_tax_rate_period acepta un porcentaje con el código del SRI de
--    otra tarifa (15 % con el código 2, que en la Tabla 17 es el 12 %).
-- =====================================================================

create or replace function pg_temp.mk_owner() returns uuid language plpgsql as $$
declare v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, 'prueba-e5-fin-' || v_id || '@ci.test');
  update public.profiles set role = 'admin' where id = v_id;
  return v_id;
end $$;
create or replace function pg_temp.as_weak(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims',
    json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
$$;
create or replace function pg_temp.as_strong(p_uid uuid) returns void language plpgsql as $$
declare v_factor uuid := gen_random_uuid(); v_session uuid := gen_random_uuid();
begin
  insert into auth.mfa_factors (id, user_id, friendly_name, factor_type, status, created_at, updated_at)
  values (v_factor, p_uid, 'PRUEBA ' || v_factor, 'totp', 'verified', now() - interval '48 hours', now());
  insert into auth.sessions (id, user_id, created_at, updated_at, factor_id, aal)
  values (v_session, p_uid, now(), now(), v_factor, 'aal2');
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2',
    'session_id', v_session,
    'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', floor(extract(epoch from now()))),
                            json_build_object('method', 'password', 'timestamp', floor(extract(epoch from now())))))::text,
    true);
end $$;
-- monthlyBurn de lib/finance-pure.ts:18-28, copiado tal cual (semanal ×30/7,
-- mensual ×1, anual ÷12, único 0) sobre las filas que se le pasen.
create or replace function pg_temp.burn(p_only_running boolean) returns numeric language sql stable as $$
  select coalesce(round(sum(case e.frequency when 'semanal' then e.amount * 30 / 7
                                             when 'mensual' then e.amount
                                             when 'anual' then e.amount / 12 else 0 end), 2), 0)
    from public.expenses e
   where e.scope = 'restaurante' and e.voided_at is null
     and (not p_only_running or e.end_date is null
          or e.end_date >= (now() at time zone 'America/Guayaquil')::date);
$$;

do $$
declare
  v_owner  uuid := pg_temp.mk_owner();
  v_today  date := (now() at time zone 'America/Guayaquil')::date;
  v_month  date := date_trunc('month', (now() at time zone 'America/Guayaquil'))::date;
  v_rev    numeric; v_col numeric; v_pur numeric;
  v_fixed_to_date numeric;
  v_pnl    jsonb;
  v_m      jsonb;
begin
  -- ---------------------------------------------------------------- A
  perform pg_temp.as_weak(v_owner);
  set local role authenticated;
  select coalesce(sum(revenue), 0), coalesce(sum(collected), 0), coalesce(sum(purchases), 0)
    into v_rev, v_col, v_pur
    from public.daily_points(v_month, v_today);
  v_pnl := public.finance_pnl(v_month, v_today);
  reset role;
  select coalesce(sum(public.expense_amount_between(e.id, v_month, v_today)), 0) into v_fixed_to_date
    from public.expenses e where e.scope = 'restaurante';
  v_m := v_pnl->'months'->0;
  raise notice 'A0 hoy % · mes desde % · ventas del mes (daily_points) % · cobrado % · compras %',
    v_today, v_month, v_rev, v_col, v_pur;
  raise notice 'A1 Inicio «Ganancia neta mes» = ventas − compras − monthlyBurn(todo, sin fechas %) = %',
    pg_temp.burn(false), round(v_rev - v_pur - pg_temp.burn(false), 2);
  raise notice 'A2 Finanzas → Resumen «Utilidad del mes» = ventas − compras − fijos prorrateados al día (%) = %',
    v_fixed_to_date, round(v_rev - v_pur - v_fixed_to_date, 2);
  raise notice 'A3 Gastos → Restaurante «costo mensual» (runningExpenses) = % · Finanzas «Fijos mensuales» de la meta = %',
    pg_temp.burn(true), pg_temp.burn(false);
  raise notice 'A4 Finanzas → Resultados (finance_pnl del mes): ventas % · IVA % · costo de ventas % · gastos % · compras sin stock % · motorizados % · nómina % · resultado %',
    v_m->>'gross_sales', v_m->>'vat', v_m->>'cogs', v_m->>'expenses_total', v_m->>'purchases_expensed',
    v_m->>'delivery_cost', v_m->>'payroll', v_m->>'result';

  -- ---------------------------------------------------------------- B
  -- El correo de salida y la copia, puestos por la API (el panel no tiene
  -- dónde ponerlos), y después el «Guardar» del formulario sin cambiar nada.
  update public.sri_issuer_settings set sender_email = 'prueba-remitente@ci.test', copy_email = 'prueba-copia@ci.test';
  perform pg_temp.as_weak(v_owner);
  set local role authenticated;
  raise notice 'B1 save_sri_issuer con el payload de IssuerForm (sin cambios): %',
    (select public.save_sri_issuer(jsonb_build_object(
       'legal_entity_id', s.legal_entity_id, 'trade_name', coalesce(s.trade_name, ''),
       'head_office_address', s.head_office_address, 'special_taxpayer', coalesce(s.special_taxpayer, ''),
       'withholding_agent', coalesce(s.withholding_agent, ''), 'tourism_registry', s.tourism_registry,
       'luaf_until', s.luaf_until, 'service_charge_pct', s.service_charge_pct,
       'final_consumer_cap', s.final_consumer_cap, 'card_payment_code', s.card_payment_code,
       'provider_ruc', coalesce(s.provider_ruc, ''), 'cert_warning_days', s.cert_warning_days, 'environment', 1))
       from public.sri_issuer_settings s limit 1);
  reset role;
  raise notice 'B2 después de guardar: sender_email nulo = % · copy_email nulo = %',
    (select bool_and(sender_email is null) from public.sri_issuer_settings),
    (select bool_and(copy_email is null) from public.sri_issuer_settings);

  -- ---------------------------------------------------------------- C
  perform pg_temp.as_strong(v_owner);
  set local role authenticated;
  raise notice 'C1 save_tax_rate_period 15 %% con código 2: %',
    public.save_tax_rate_period(jsonb_build_object('starts_on', '2030-01-01', 'rate', 15, 'sri_code', '2',
      'tourism_only', false, 'decree', 'PRUEBA', 'reason', 'PRUEBA sonda E5'));
  raise notice 'C2 otro periodo general que se cruza (20 %% código 4): %',
    public.save_tax_rate_period(jsonb_build_object('starts_on', '2030-06-01', 'rate', 20, 'sri_code', '4',
      'tourism_only', false, 'decree', 'PRUEBA', 'reason', 'PRUEBA sonda E5'));
  reset role;
  perform pg_temp.as_weak(v_owner);
  raise notice 'C3 sri_tax_rate(general, 2030-03-01, régimen general) = % · (2030-07-01) = %',
    (select row(rate, code)::text from public.sri_tax_rate('general', '2030-03-01', 'general', false)),
    (select row(rate, code)::text from public.sri_tax_rate('general', '2030-07-01', 'general', false));
end $$;
