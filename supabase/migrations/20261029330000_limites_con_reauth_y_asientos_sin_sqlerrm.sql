-- =====================================================================
-- Seguridad transversal (30-oct): el interruptor de los límites de intentos
-- pide la reautenticación fuerte (D79; F-351) y Contabilidad no recibe el
-- texto de Postgres de un asiento que no se pudo generar (F-360; C6 de
-- docs/00).
--
-- 1) `setting_needs_strong_auth` v3 = la v2 (20261029180000) más una rama:
--    ponerle una fecha a `rate_limits_disabled_until` la pide. Hasta aquí
--    `set_app_setting` la guardaba con ok:true desde una sesión del dueño en
--    aal2 sin contraseña, código ni motivo, y mientras esa fecha sea futura
--    `rate_limits_active()` apaga los límites de intentos del público
--    (create_order, seguimiento, comprobantes): con una sesión robada se
--    apagaba la defensa contra la fuerza bruta de toda la web. Volver a
--    encenderlos (null) no la pide, como bajar un tope de la IA nunca espera.
--    `set_app_setting` no cambia: con eso exige el motivo y
--    `recent_strong_auth()` y deja `config.sensitive_setting_changed` con el
--    antes, el después y el motivo. La suite de verificación pausa los
--    límites con service_role (scripts/verificar-esquema.mjs, pauseLimits).
-- 2) `acct_generate_core` v9 = la v8 de 20261029278000 (D70: recorre los
--    gastos fijos anulados que quedaron en los libros y no exige los roles
--    retirados) con su bloque de excepción cambiado (y la constante de su
--    texto): cada error de la lista `errors[]` lleva `code` (el sqlstate) y
--    su `message` es el propio del error si es P0001 (ya redactado para la
--    persona) o, si no, «No se pudo generar el asiento de este origen
--    (código …): avisa al desarrollador.». El `sqlerrm` de lo imprevisto va
--    al registro del servidor (`raise warning`), con el tope de 50 de la
--    lista. Lo leen el panel (Contabilidad → Resumen), el cierre del mes
--    (`acct_before_close`) y la corrida diaria (`last_sync_result`). Ningún
--    asiento, cuenta ni monto cambia. Va después de la de D70 y usa su
--    columna `ledger_roles.retired_at`: hasta la verificación del 3-nov se
--    armaba sobre la v7 y, aplicada después de D70, habría deshecho sus
--    arreglos de los libros (D83).
--
-- Si otra migración anterior a esta redefine `setting_needs_strong_auth` o
-- `acct_generate_core`, la versión de aquí se rehace sobre aquella: las
-- pruebas reauth-limites-de-intentos.test.ts y asientos-sin-sqlerrm.test.ts
-- exigen que cada una sea la anterior con solo su cambio.
-- Idempotente (create or replace, revoke, comment) y no destructiva: no
-- cambia datos ni firmas. Se revierte volviendo a crear la v2 de
-- `setting_needs_strong_auth` (20261029180000) y la v8 de
-- `acct_generate_core` (20261029278000) en una migración nueva.
-- =====================================================================

-- 1) Apagar los límites de intentos del público pide la reautenticación fuerte (D79).
create or replace function public.setting_needs_strong_auth(p_key text, p_old jsonb, p_new jsonb)
returns boolean
language sql
immutable
set search_path = public
as $$
  select case
    when p_key in ('contact_retention_days', 'billing_retention_years', 'driver_retention_days')
      then p_new is distinct from p_old
    when p_key in ('ai_weekly_budget_usd', 'ai_monthly_budget_usd', 'ai_translation_monthly_cap_usd',
                   'ai_image_weekly_budget_usd', 'ai_video_monthly_budget_usd')
      -- Sin valor guardado cuenta como 0: el primero que se pone es una subida.
      then jsonb_typeof(p_new) = 'number'
           and (p_old is null or jsonb_typeof(p_old) <> 'number'
                or (p_new #>> '{}')::numeric > (p_old #>> '{}')::numeric)
    when p_key in ('admin_mfa_required', 'staff_mfa_required')
      -- D56: solo al apagarla (de true a otra cosa); encenderla no la pide.
      then p_old is not distinct from 'true'::jsonb
           and p_new is distinct from 'true'::jsonb
    when p_key = 'rate_limits_disabled_until'
      -- D79 (F-351): ponerle una fecha (apagar los límites de intentos del
      -- público) la pide; volver a encenderlos (null) no, como bajar un tope.
      then p_new is not null and jsonb_typeof(p_new) <> 'null'
    else false
  end;
$$;

revoke all on function public.setting_needs_strong_auth(text, jsonb, jsonb) from public, anon, authenticated;
comment on function public.setting_needs_strong_auth(text, jsonb, jsonb) is
  'S15 (B9.1): si cambiar ese ajuste pide la reautenticación fuerte: los plazos de conservación siempre que cambian; los topes de la IA solo al subirlos. D56 (20261029180000): admin_mfa_required y staff_mfa_required al apagarse (de true a otra cosa). D79 (20261029330000): rate_limits_disabled_until al ponerle una fecha (apaga los límites de intentos); null no.';

-- 2) Los asientos que no se pudieron generar no muestran el texto de Postgres (F-360).
create or replace function public.acct_generate_core(p_from date, p_to date, p_after text default null,
                                                     p_limit int default null)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_max_errors constant int := 50;
  -- F-360: lo que ve Contabilidad cuando un origen falla por algo imprevisto.
  c_unexpected constant text := 'No se pudo generar el asiento de este origen (código %s): avisa al desarrollador.';
  v_s         public.accounting_settings%rowtype;
  v_after_t   text := split_part(p_after, ':', 1);
  v_after_id  text := substr(p_after, strpos(p_after, ':') + 1);
  v_last      text;
  v_more      boolean := false;
  v_done      int := 0;
  v_today     date := (now() at time zone 'America/Guayaquil')::date;
  v_tenant    uuid := public.current_tenant_id();
  v_from      date;
  v_to        date;
  v_tf        timestamptz;
  v_tt        timestamptz;
  v_missing   text;
  v_src       record;
  v_r         text;
  v_j         jsonb;
  v_touched   uuid[] := '{}';
  v_synced    int := 0;
  v_unchanged int := 0;
  v_skipped   int := 0;
  v_nerr      int := 0;
  v_errors    jsonb := '[]'::jsonb;
begin
  select * into v_s from public.accounting_settings where tenant_id = v_tenant;
  if v_s.start_date is null then
    return jsonb_build_object('ok', false, 'error', 'not_configured',
      'message', 'Primero el dueño pone la fecha de inicio de los libros (Contabilidad → Periodos).');
  end if;
  -- D70 (F-290): un rol retirado (retired_at) no se exige.
  select string_agg(r.key, ', ' order by r.sort_order) into v_missing from public.ledger_roles r
   where r.retired_at is null
     and not exists (select 1 from public.ledger_role_accounts m where m.tenant_id = v_tenant and m.role = r.key);
  if v_missing is not null then
    return jsonb_build_object('ok', false, 'error', 'not_configured',
      'message', format('Asigna una cuenta a cada rol del sistema (Contabilidad → Plan de cuentas): falta %s.', v_missing));
  end if;
  -- Una corrida a la vez (la del cron, la del botón y la del cierre).
  perform pg_advisory_xact_lock(hashtext('ojo.acct_generate:' || v_tenant::text));
  v_from := greatest(p_from, v_s.start_date);
  v_to := least(p_to, v_today);
  if v_to >= v_from then
    v_tf := v_from::timestamp at time zone 'America/Guayaquil';
    v_tt := (v_to + 1)::timestamp at time zone 'America/Guayaquil';
    for v_src in
      with months as (
        select g::date as m from generate_series(date_trunc('month', v_from::timestamp),
                                                 date_trunc('month', v_to::timestamp), interval '1 month') g
         where (g + interval '1 month')::date - 1 <= v_to)
      select x.t, x.id from (
        select 'order'::text as t, o.id::text as id from public.orders o
         where o.payment_status <> 'pendiente'
           and coalesce(o.paid_at, o.created_at) >= v_tf and coalesce(o.paid_at, o.created_at) < v_tt
        union select 'order', e.order_id::text from public.order_events e
         where e.at >= v_tf and e.at < v_tt
           and (exists (select 1 from public.orders o where o.id = e.order_id)
                or exists (select 1 from public.journal_source_postings sp
                            where sp.tenant_id = v_tenant and sp.source_type = 'order'
                              and sp.source_id = e.order_id::text))
        union select 'driver_cost', d.order_id::text from public.order_delivery d
         where d.tenant_id = v_tenant and d.dispatched_at >= v_tf and d.dispatched_at < v_tt
        union select 'driver_cost', e.order_id::text from public.order_events e
         where e.at >= v_tf and e.at < v_tt and e.event in ('estado', 'eliminado')
           and (exists (select 1 from public.order_delivery d
                         where d.order_id = e.order_id and d.dispatched_at is not null)
                or exists (select 1 from public.journal_source_postings sp
                            where sp.tenant_id = v_tenant and sp.source_type = 'driver_cost'
                              and sp.source_id = e.order_id::text))) x
       -- Un pedido aprobado después de su último cambio (eventos y facturas) no cambió
       -- (estrictamente después: en una misma transacción now() no avanza).
       where x.t <> 'order'
          or not exists (select 1 from public.journal_source_postings sp
                           join public.journal_entries je on je.id = sp.entry_id and je.status = 'posted'
                          where sp.tenant_id = v_tenant and sp.source_type = 'order' and sp.source_id = x.id
                            and sp.created_at > greatest(
                                  coalesce((select max(ev.at) from public.order_events ev
                                             where ev.order_id = public.try_uuid(x.id)), sp.created_at),
                                  coalesce((select max(greatest(i.created_at, i.authorized_at))
                                              from public.electronic_invoices i
                                             where i.order_id = public.try_uuid(x.id)), sp.created_at)))
      -- 6.1 B: los pagos de las reservas verificados o revisados en el rango.
      union select 'reservation_payment', p.id::text from public.reservation_payments p
        join public.reservations r on r.id = p.reservation_id
       where r.tenant_id = v_tenant
         and ((p.verified_at >= v_tf and p.verified_at < v_tt) or (p.created_at >= v_tf and p.created_at < v_tt))
      -- B11.5: las devoluciones del anticipo decididas y lo retenido en el rango.
      union select 'reservation_refund', q.id::text from public.reservation_refund_requests q
       where q.tenant_id = v_tenant and q.decided_at >= v_tf and q.decided_at < v_tt
      union select 'reservation_retained', r.id::text from public.reservations r
       where r.tenant_id = v_tenant and r.advance_retained_at >= v_tf and r.advance_retained_at < v_tt
      union select 'cash_movement', m.id::text from public.cash_movements m
       where m.tenant_id = v_tenant
         and ((m.created_at >= v_tf and m.created_at < v_tt) or (m.approved_at >= v_tf and m.approved_at < v_tt)
              or (m.rejected_at >= v_tf and m.rejected_at < v_tt))
      union select 'cash_close', s.id::text from public.cash_sessions s
       where s.tenant_id = v_tenant and s.status = 'closed' and s.closed_at >= v_tf and s.closed_at < v_tt
      union select 'purchase', p.id::text from public.purchases p
       where (p.purchased_at >= v_tf and p.purchased_at < v_tt) or (p.created_at >= v_tf and p.created_at < v_tt)
      union select 'expense', e.id::text || ':' || to_char(mo.m, 'YYYY-MM') from public.expenses e cross join months mo
       where e.scope = 'restaurante' and e.voided_at is null and e.start_date <= (mo.m + interval '1 month')::date - 1
         and (e.end_date is null or e.end_date >= mo.m)
      union select 'expense', sp.source_id from public.journal_source_postings sp cross join months mo
       where sp.tenant_id = v_tenant and sp.source_type = 'expense' and split_part(sp.source_id, ':', 2) = to_char(mo.m, 'YYYY-MM')
      union select 'payroll_run', r.id::text || ':' || coalesce(sl.snapshot->>'legal_entity_id', b.legal_entity_id::text)
        from public.payroll_runs r join public.payroll_slips sl on sl.run_id = r.id
        join public.branches b on b.id = sl.branch_id
       where r.tenant_id = v_tenant and r.status = 'closed'
         and ((r.period + interval '1 month')::date - 1 between v_from and v_to
              or (r.closed_at >= v_tf and r.closed_at < v_tt))
      union select 'termination', t.id::text from public.employee_terminations t
       where t.tenant_id = v_tenant and t.status in ('approved', 'paid', 'cancelled')
         and (t.terminated_on between v_from and v_to or (t.approved_at >= v_tf and t.approved_at < v_tt)
              or (t.paid_at >= v_tf and t.paid_at < v_tt) or (t.cancelled_at >= v_tf and t.cancelled_at < v_tt))
      union select 'profit_sharing', r.id::text from public.profit_sharing_runs r
       where r.tenant_id = v_tenant and r.status in ('approved', 'paid')
         and (make_date(r.fiscal_year, 12, 31) between v_from and v_to
              or (r.approved_at >= v_tf and r.approved_at < v_tt))
      -- G15b: los meses de depreciación cerrados (por su último día o por
      -- cuándo se cerraron), las bajas y los cierres del ejercicio.
      union select 'depreciation_period', dp.id::text from public.depreciation_periods dp
       where dp.tenant_id = v_tenant
         and (((dp.period + interval '1 month' - interval '1 day')::date between v_from and v_to)
              or (dp.closed_at >= v_tf and dp.closed_at < v_tt))
      union select 'asset_event', 'disposal:' || d.asset_id from public.asset_disposals d
       where d.tenant_id = v_tenant
         and (d.disposed_on between v_from and v_to or (d.created_at >= v_tf and d.created_at < v_tt))
      union select 'asset_event', 'deferred:' || y.id from public.asset_year_closes y
       where y.tenant_id = v_tenant
         and (make_date(y.fiscal_year, 12, 31) between v_from and v_to
              or (y.closed_at >= v_tf and y.closed_at < v_tt))
      -- H34: los días con salidas o devoluciones de inventario (costo de ventas).
      union select 'inventory_day', to_char(m.at at time zone 'America/Guayaquil', 'YYYY-MM-DD')
        from public.inventory_movements m
       where m.tenant_id = v_tenant and m.kind in ('venta', 'merma', 'ajuste', 'devolucion', 'cortesia')
         and m.at >= v_tf and m.at < v_tt
      -- Lo pendiente se recalcula siempre (una cuenta reasignada, un cambio).
      union select sp.source_type, sp.source_id from public.journal_source_postings sp
        join public.journal_entries e on e.id = sp.entry_id
       where e.tenant_id = v_tenant and e.status = 'draft'
      -- Lo que contabilidad clasificó en el rango (de un gasto, cada mes que tenga).
      union select x.source_type, x.source_id::text from public.journal_source_accounts x
       where x.tenant_id = v_tenant and x.source_type <> 'expense' and x.set_at >= v_tf and x.set_at < v_tt
      union select 'expense', sp.source_id from public.journal_source_postings sp
        join public.journal_source_accounts x on x.tenant_id = sp.tenant_id and x.source_type = 'expense'
                                             and split_part(sp.source_id, ':', 1) = x.source_id::text
       where sp.tenant_id = v_tenant and sp.source_type = 'expense' and x.set_at >= v_tf and x.set_at < v_tt
      -- Lo borrado (o la compra anulada, R6b-2, o el gasto fijo anulado, D70)
      -- que quedó en los libros se revierte con lo guardado.
      union select sp.source_type, sp.source_id from public.journal_source_postings sp
       where sp.tenant_id = v_tenant
         and ((sp.source_type = 'order' and not exists (select 1 from public.orders o where o.id = public.try_uuid(sp.source_id)))
              or (sp.source_type = 'driver_cost'
                  and not exists (select 1 from public.order_delivery d where d.order_id = public.try_uuid(sp.source_id)))
              or (sp.source_type = 'purchase'
                  and not exists (select 1 from public.purchases p where p.id = public.try_uuid(sp.source_id)
                                                                      and p.voided_at is null))
              or (sp.source_type = 'cash_movement'
                  and not exists (select 1 from public.cash_movements m where m.id = public.try_uuid(sp.source_id)))
              or (sp.source_type = 'expense'
                  and exists (select 1 from public.expenses x
                               where x.id = public.try_uuid(split_part(sp.source_id, ':', 1))
                                 and x.voided_at is not null)))
      order by 1, 2
    loop
      continue when p_after is not null and (v_src.t, v_src.id) <= (v_after_t, v_after_id);
      if p_limit is not null and v_done >= p_limit then
        v_more := true;
        exit;
      end if;
      v_done := v_done + 1;
      v_last := v_src.t || ':' || v_src.id;
      begin
        v_j := public.acct_sync_one(v_src.t, v_src.id, true);
        v_r := v_j->>'result';
        v_touched := v_touched || array(select (x #>> '{}')::uuid
                                          from jsonb_array_elements(coalesce(v_j->'touched', '[]'::jsonb)) x);
        if v_r = 'synced' then v_synced := v_synced + 1;
        elsif v_r = 'unchanged' then v_unchanged := v_unchanged + 1;
        else v_skipped := v_skipped + 1; end if;
      exception when others then
        v_nerr := v_nerr + 1;
        if v_nerr <= c_max_errors then
          -- F-360 (C6): el texto de Postgres no llega a Contabilidad. Un error
          -- propio (P0001) ya viene redactado para la persona y va tal cual;
          -- lo imprevisto lleva un texto propio con su código (sqlstate) y el
          -- detalle técnico va al registro del servidor, no a la respuesta.
          if sqlstate <> 'P0001' then
            raise warning 'acct_generate_core: % % falló: % / %', v_src.t, v_src.id, sqlstate, sqlerrm;
          end if;
          v_errors := v_errors || jsonb_build_object('source_type', v_src.t, 'source_id', v_src.id,
            'code', sqlstate,
            'message', case when sqlstate = 'P0001' then sqlerrm else format(c_unexpected, sqlstate) end);
        end if;
      end;
    end loop;
    -- Las líneas de cada borrador tocado, una sola vez (no por cada origen).
    perform public.acct_rebuild_entry_lines(x) from (select distinct unnest(v_touched) as x) u;
  end if;
  return jsonb_build_object('ok', true, 'from', v_from, 'to', v_to, 'synced', v_synced, 'unchanged', v_unchanged,
    'skipped', v_skipped, 'error_count', v_nerr, 'errors', v_errors,
    'next', case when v_more then v_last end,
    'drafts', (select count(*) from public.journal_entries
                where tenant_id = v_tenant and origin = 'auto' and status = 'draft'));
end $$;

revoke all on function public.acct_generate_core(date, date, text, int) from public, anon, authenticated;
comment on function public.acct_generate_core(date, date, text, int) is
  'G16b v9 (20261029330000, F-360, sobre la v8 de D70): pasa a borradores los orígenes de un rango (lo usan acct_generate, acct_generate_scheduled y acct_before_close). Recorre también los gastos fijos anulados que quedaron en los libros (se revierten) y no exige los roles retirados (D70). Cada error de errors[] lleva code (sqlstate) y un message propio cuando no es P0001; el sqlerrm va al registro del servidor. Interna.';
