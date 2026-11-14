-- =====================================================================
-- Caja: la persona de una cuenta que ya no existe (revisión visual del
-- 3-nov, lote 4; F-80).
--
-- cash_voids_report escribía «—» cuando la persona de una anulación, de una
-- alerta o del resumen por persona ya no tenía perfil (su cuenta se borró:
-- las de las pruebas automáticas o, a los 5 años de la salida, la del ex
-- personal con hr_anonymize_expired), y el panel lo pintaba tal cual
-- («—: 3 anulaciones…»). Un texto fijo de la base no se traduce ni dice qué
-- pasó.
--
-- cash_voids_report v3: «person» es el nombre o el correo, o null si no hay
-- perfil, y «person_deleted» dice si había una persona cuya cuenta ya no
-- existe (en las alertas la persona es obligatoria: null es siempre una
-- cuenta borrada). El panel escribe «Cuenta eliminada» o «Sin persona
-- registrada» en el idioma de quien mira. Lo demás, igual que la v2
-- (20261027330000_sucursal_por_fila.sql).
--
-- Idempotente y no destructiva: solo reemplaza la función.
-- =====================================================================

create or replace function public.cash_voids_report(p jsonb)
returns jsonb
language plpgsql stable security definer
set search_path = public
as $$
declare
  v_days  int := coalesce(public.try_int(p->>'days'), 30);
  v_since timestamptz;
  -- F-158: las personas y las alertas son de todo el negocio.
  v_all   boolean := public.has_tenant_permission('finance.view');
begin
  if not public.has_permission('finance.view') then
    return jsonb_build_object('ok', false, 'error', 'forbidden',
      'message', 'No tienes permiso para ver las anulaciones de caja.');
  end if;
  if v_days not between 1 and 180 then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'El periodo va de 1 a 180 días.');
  end if;
  v_since := now() - make_interval(days => v_days);
  return jsonb_build_object(
    'ok', true,
    'days', v_days,
    'alert_count', coalesce(public.try_int((select value #>> '{}' from public.app_settings where key = 'cash_alert_count')), 3),
    'alert_days', coalesce(public.try_int((select value #>> '{}' from public.app_settings where key = 'cash_alert_days')), 7),
    'events', coalesce((
      select jsonb_agg(jsonb_build_object(
               'at', v.at, 'kind', v.kind, 'order_code', left(v.order_id::text, 6), 'total', v.total,
               'person', coalesce(nullif(pr.full_name, ''), pr.email),
               'person_deleted', v.person is not null and pr.id is null,
               'branch', b.name, 'register', r.name, 'note', v.note)
             order by v.at desc)
        from (select * from public.cash_voids(v_since) order by at desc limit 300) v
        left join public.profiles pr on pr.id = v.person
        left join public.branches b on b.id = v.branch_id
        left join public.cash_sessions s on s.id = v.cash_session_id
        left join public.cash_registers r on r.id = s.cash_register_id
       where (v.branch_id is null and v_all)
          or (b.tenant_id = public.current_tenant_id() and public.has_permission('finance.view', v.branch_id))), '[]'::jsonb),
    'people', coalesce((
      select jsonb_agg(jsonb_build_object(
               'person', coalesce(nullif(pr.full_name, ''), pr.email),
               'person_deleted', x.person is not null and pr.id is null,
               'events', x.events, 'amount', x.amount, 'owner', pr.role = 'admin')
             order by x.events desc)
        from (select person, count(*) as events, sum(total) as amount
                from public.cash_voids(v_since) group by person) x
        left join public.profiles pr on pr.id = x.person
       where v_all), '[]'::jsonb),
    'alerts', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', a.id, 'kind', a.kind, 'person', coalesce(nullif(pr.full_name, ''), pr.email),
               'person_deleted', pr.id is null,
               'events', a.events, 'amount', a.amount, 'window_days', a.window_days,
               'threshold', a.threshold, 'first_at', a.first_at, 'last_at', a.last_at,
               'reviewed_at', a.reviewed_at, 'review_note', a.review_note,
               'own', a.person_id = auth.uid())
             order by a.reviewed_at nulls first, a.last_at desc)
        from public.cash_alerts a left join public.profiles pr on pr.id = a.person_id
       where a.tenant_id = public.current_tenant_id() and v_all
         and (a.reviewed_at is null or a.reviewed_at >= now() - interval '90 days')), '[]'::jsonb));
end $$;

revoke all on function public.cash_voids_report(jsonb) from public, anon, authenticated;
grant execute on function public.cash_voids_report(jsonb) to authenticated;
comment on function public.cash_voids_report(jsonb) is
  'G05b: las anulaciones en efectivo de los últimos días (1 a 180), el resumen por persona y las alertas de caja, con finance.view (F-158: cada anulación en su sucursal; personas y alertas, en todo el negocio). Desde el 4-nov (v3) «person» es null y «person_deleted» true si la cuenta ya no existe: el panel lo dice en su idioma.';
