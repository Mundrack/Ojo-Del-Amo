-- =====================================================================
-- D102 · El ejercicio se cierra completo y en orden (F-281, F-282; lote 2b
-- de los arreglos, frente «Contabilidad recontra revisada», 3-nov-2026; con
-- la autorización completa del dueño del 30-oct y su respuesta 7: «lo que
-- diga la ley… revisado, contrastado y recontra revisado»).
--
-- 1) F-281 · acct_close_year v2 = v1 (20261013120000:1874): el saldo de cada
--    cuenta de resultados incluye los cierres ya aprobados del ejercicio,
--    así que lo que se arma es exactamente lo que falta cerrar. Si después
--    de aprobar el cierre se aprobó algo más de diciembre, volver a armarlo
--    deja un complemento solo con eso («Cierre del ejercicio AAAA
--    (complemento)»); antes respondía «Ese ejercicio ya tiene su asiento de
--    cierre» y esos resultados quedaban fuera de 3.3 para siempre. Sin nada
--    que cerrar, «ya está completo». Si lo que falta suma cero (un ingreso y
--    un gasto iguales), el asiento va sin la línea del resultado: una línea
--    en cero no se puede guardar (debe o haber), y la v1 fallaba ahí con el
--    error de Postgres.
-- 2) F-282 · acct_set_period_status v2 = v1 (20261013110000:1301): un mes no
--    cierra con su nómina sin cerrar ni con salidas del mes en borrador o
--    revisadas (su asiento nacería el primer día abierto del mes siguiente:
--    el gasto en un mes y el asiento en otro). Diciembre, además, no cierra
--    sin las utilidades del ejercicio aprobadas, si el RUC lleva
--    contabilidad ese ejercicio y tuvo nóminas cerradas en el año, ni con
--    cuentas de resultados con saldo al 31 de diciembre (el cierre del
--    ejercicio armado y aprobado, con su complemento si hizo falta).
-- 3) F-282 · acct_sync_source v2 = v1 (20261013120000:421): un origen que no
--    puede ir a su fecha (su mes ya cerró, o es anterior al inicio de los
--    libros) lo dice en sus avisos, sin datos personales;
--    acct_rebuild_entry_lines los junta en el asiento y la pantalla de
--    Asientos los muestra.
--
-- Norma (docs/dueno/informes/revision-2026-10-30/contabilidad-segunda-revision.md):
-- Código del Trabajo arts. 97 (el 15 % de las utilidades líquidas) y 105 (se
-- liquidan hasta el 31 de marzo del año siguiente y se pagan en quince
-- días); LRTI art. 7 (el ejercicio impositivo va del 1 de enero al 31 de
-- diciembre).
-- Cada mes recoge lo que pasó en él (devengo); la participación de los
-- trabajadores es gasto del ejercicio en que se ganó la utilidad.
--
-- Idempotente (create or replace), sin datos. Los permisos no cambian.
-- Reversible con una migración que vuelva a crear acct_close_year v1
-- (20261013120000:1874), acct_set_period_status v1 (20261013110000:1301) y
-- acct_sync_source v1 (20261013120000:421).
-- =====================================================================

-- 1) El cierre del ejercicio, con su complemento.
create or replace function public.acct_close_year(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_guard  jsonb := public.acct_guard('accounting.close');
  v_year   int := public.try_int(p->>'year');
  v_entity uuid := public.acct_entity(public.try_uuid(p->>'legal_entity_id'));
  v_start  date := (select start_date from public.accounting_settings where tenant_id = public.current_tenant_id());
  v_from   date;
  v_to     date;
  v_result uuid;
  v_id     uuid;
  v_n      int;
  v_total  numeric;
  v_has_posted boolean;
begin
  if v_guard is not null then return v_guard; end if;
  if v_entity is null or v_start is null then
    return jsonb_build_object('ok', false, 'error', 'not_configured',
      'message', 'Primero el dueño pone la fecha de inicio de los libros.');
  end if;
  if v_year is null or v_year < extract(year from v_start) or v_year > extract(year from now() at time zone 'America/Guayaquil') then
    return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige un ejercicio con libros.');
  end if;
  v_from := greatest(make_date(v_year, 1, 1), v_start);
  v_to := make_date(v_year, 12, 31);
  if exists (select 1 from generate_series(v_from::timestamp, (v_to - interval '1 month')::timestamp, interval '1 month') g
              where not public.acct_period_closed(v_entity, g::date)) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Cierra primero los meses de enero a noviembre del ejercicio.');
  end if;
  if public.acct_period_closed(v_entity, v_to) then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Diciembre ya está cerrado: reábrelo para armar el cierre del ejercicio.');
  end if;
  if exists (select 1 from public.journal_entries where legal_entity_id = v_entity and status = 'draft'
                and entry_date between v_from and v_to and family <> 'closing') then
    return jsonb_build_object('ok', false, 'error', 'invalid_state',
      'message', 'Aprueba o borra los borradores del ejercicio antes de armar el cierre.');
  end if;
  -- D102 (F-281): con un cierre ya aprobado, lo que se arma es su complemento
  -- (los saldos de abajo ya restan lo cerrado).
  v_has_posted := exists (select 1 from public.journal_entries where legal_entity_id = v_entity and family = 'closing'
                             and entry_date = v_to and status = 'posted');
  select m.account_id into v_result from public.ledger_role_accounts m
   where m.tenant_id = public.current_tenant_id() and m.role = 'current_year_result';
  if v_result is null then
    return jsonb_build_object('ok', false, 'error', 'not_configured',
      'message', 'Asigna una cuenta al rol «resultado del ejercicio» (Contabilidad → Plan de cuentas).');
  end if;
  delete from public.journal_entries where legal_entity_id = v_entity and family = 'closing' and entry_date = v_to
    and status = 'draft';
  insert into public.journal_entries (legal_entity_id, entry_date, family, origin, memo, created_by)
  values (v_entity, v_to, 'closing', 'manual',
          case when v_has_posted then format('Cierre del ejercicio %s (complemento)', v_year)
               else format('Cierre del ejercicio %s', v_year) end, auth.uid())
  returning id into v_id;
  -- Cada cuenta de resultados al revés de su saldo, con los cierres ya
  -- aprobados (D102); la diferencia, al resultado.
  insert into public.journal_lines (tenant_id, entry_id, line_no, account_id, debit, credit)
  select public.current_tenant_id(), v_id, row_number() over (order by a.code)::smallint, a.id,
         greatest(x.bal, 0), greatest(-x.bal, 0)
    from (select l.account_id, sum(l.credit - l.debit) as bal
            from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
            join public.ledger_accounts a on a.id = l.account_id
           where e.legal_entity_id = v_entity and e.status = 'posted' and a.type in ('income', 'expense')
             and e.entry_date between make_date(v_year, 1, 1) and v_to
           group by l.account_id having sum(l.credit - l.debit) <> 0) x
    join public.ledger_accounts a on a.id = x.account_id;
  get diagnostics v_n = row_count;
  if v_n = 0 then
    delete from public.journal_entries where id = v_id;
    return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message',
      case when v_has_posted
           then format('El cierre del ejercicio %s ya está completo: no quedan resultados sin cerrar.', v_year)
           else 'No hay resultados que cerrar en ese ejercicio.' end);
  end if;
  select sum(debit - credit) into v_total from public.journal_lines where entry_id = v_id;
  -- D102: lo que falta puede sumar cero (un ingreso y un gasto iguales que
  -- llegaron tarde): entonces no hay línea del resultado, que no puede ir en
  -- cero (una línea va al debe o al haber), y el asiento ya cuadra.
  if v_total <> 0 then
    insert into public.journal_lines (tenant_id, entry_id, line_no, account_id, debit, credit)
    values (public.current_tenant_id(), v_id, (v_n + 1)::smallint, v_result, greatest(-v_total, 0), greatest(v_total, 0));
  end if;
  perform public.log_audit('accounting.year_closed', 'journal_entry', v_id::text,
    jsonb_build_object('year', v_year, 'result', v_total, 'complement', v_has_posted));
  return jsonb_build_object('ok', true, 'id', v_id, 'result', v_total);
end $$;
revoke all on function public.acct_close_year(jsonb) from public, anon;
grant execute on function public.acct_close_year(jsonb) to authenticated;
comment on function public.acct_close_year(jsonb) is
  'G16b v2 (D102; F-281): el asiento de cierre del ejercicio al 31 de diciembre, con enero a noviembre cerrados y diciembre abierto y sin borradores. Los saldos incluyen los cierres ya aprobados: rearmado después de aprobar algo más de diciembre, nace un complemento solo con lo que faltaba; sin nada que cerrar, «ya está completo». Pide accounting.close.';

-- 2) Cerrar un mes: la nómina y las salidas del mes, y en diciembre las
--    utilidades y el cierre del ejercicio.
create or replace function public.acct_set_period_status(p jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  c_december constant int := 12;
  v_guard   jsonb := public.acct_guard('accounting.close');
  v_entity  uuid := public.acct_entity(public.try_uuid(p->>'legal_entity_id'));
  v_period  date := public.try_date(p->>'period');
  v_action  text := p->>'action';
  v_reason  text := btrim(coalesce(p->>'reason', ''));
  v_start   date := (select start_date from public.accounting_settings where tenant_id = public.current_tenant_id());
  v_end     date;
  v_drafts  int;
  v_susp    text;
  v_n       int;
  v_run     text;
  v_year    int;
  v_open    numeric;
  v_cur     public.accounting_periods%rowtype;
begin
  if v_guard is not null then return v_guard; end if;
  if v_entity is null or (p->>'legal_entity_id' is not null
                          and v_entity is distinct from public.try_uuid(p->>'legal_entity_id')) then
    return jsonb_build_object('ok', false, 'error', 'not_found', 'message', 'Ese RUC no existe.');
  end if;
  if v_start is null then
    return jsonb_build_object('ok', false, 'error', 'not_configured',
      'message', 'Primero el dueño pone la fecha de inicio de los libros.');
  end if;
  if v_period is null or v_period <> date_trunc('month', v_period)::date or v_period < v_start then
    return jsonb_build_object('ok', false, 'error', 'invalid_input',
      'message', 'Elige un mes desde el inicio de los libros (su primer día).');
  end if;
  v_end := (v_period + interval '1 month')::date - 1;
  select * into v_cur from public.accounting_periods where legal_entity_id = v_entity and period = v_period for update;
  if v_action = 'close' then
    if v_cur.status = 'closed' then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ese mes ya está cerrado.');
    end if;
    if v_end >= (now() at time zone 'America/Guayaquil')::date then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Un mes se cierra cuando ya terminó.');
    end if;
    if v_period > v_start and not public.acct_period_closed(v_entity, (v_period - interval '1 month')::date) then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'Los meses se cierran en orden: primero el anterior.');
    end if;
    -- D102 (F-282): la nómina y las salidas del mes entran a los libros en su
    -- mes; sin cerrarlas, su asiento nacería el primer día abierto del mes
    -- siguiente y su conciliación no cuadraría en ninguno de los dos. Una
    -- nómina es de todo el negocio: cuenta si tiene roles de este RUC o si
    -- todavía no tiene ninguno.
    select case r.status when 'draft' then 'en borrador' when 'reviewed' then 'revisada por RRHH'
                         else 'aprobada por contabilidad' end
      into v_run
      from public.payroll_runs r
     where r.tenant_id = public.current_tenant_id() and r.period = v_period and r.status <> 'closed'
       and (not exists (select 1 from public.payroll_slips s where s.run_id = r.id)
            or exists (select 1 from public.payroll_slips s join public.branches b on b.id = s.branch_id
                        where s.run_id = r.id
                          and coalesce(public.try_uuid(s.snapshot->>'legal_entity_id'), b.legal_entity_id) = v_entity));
    if v_run is not null then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', format('La nómina de %s todavía no está cerrada (%s): ciérrala en RRHH → Nómina, o bórrala si no va, antes de cerrar el mes; así su asiento queda en su mes.',
                          to_char(v_period, 'MM/YYYY'), v_run));
    end if;
    select count(*) into v_n from public.employee_terminations t
     where t.tenant_id = public.current_tenant_id() and t.status in ('draft', 'reviewed')
       and t.terminated_on between v_period and v_end
       and coalesce(public.try_uuid(t.snapshot->>'legal_entity_id'),
                    public.employee_entity_on(t.employee_id, t.terminated_on)) = v_entity;
    if v_n > 0 then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', format('%s de ese mes sin aprobar (RRHH → Anual y salidas → Salidas): apruébalas o cancélalas antes de cerrar el mes; así su asiento queda en su mes.',
                          case when v_n = 1 then 'Hay una salida' else format('Hay %s salidas', v_n) end));
    end if;
    v_susp := public.acct_before_close(v_entity, v_period, v_end);
    if v_susp is not null then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', v_susp);
    end if;
    select count(*) into v_drafts from public.journal_entries
     where legal_entity_id = v_entity and status = 'draft' and entry_date between v_period and v_end;
    if v_drafts > 0 then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', format('Quedan %s asientos en borrador de ese mes: apruébalos o bórralos.', v_drafts));
    end if;
    select string_agg(a.code || ' ' || a.name, ', ' order by a.code) into v_susp
      from public.ledger_accounts a
     where a.tenant_id = public.current_tenant_id() and a.is_suspense
       and public.acct_account_balance(a.id, v_entity, v_end) <> 0;
    if v_susp is not null then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', format('Hay saldo por clasificar en: %s. Clasifícalo antes de cerrar.', v_susp));
    end if;
    if extract(month from v_period)::int = c_december then
      v_year := extract(year from v_period)::int;
      -- D102 (F-282): las utilidades son gasto del ejercicio en que se ganaron
      -- (CT art. 97) y su asiento va al 31 de diciembre: si el RUC lleva
      -- contabilidad ese ejercicio y tuvo nóminas cerradas en el año,
      -- diciembre no cierra sin ellas aprobadas (con pérdida, con utilidad
      -- líquida 0).
      if public.entity_keeps_books(v_entity, v_year)
         and exists (select 1 from public.payroll_runs r
                       join public.payroll_slips s on s.run_id = r.id
                       join public.branches b on b.id = s.branch_id
                      where r.tenant_id = public.current_tenant_id() and r.status = 'closed'
                        and extract(year from r.period)::int = v_year
                        and coalesce(public.try_uuid(s.snapshot->>'legal_entity_id'), b.legal_entity_id) = v_entity)
         and not exists (select 1 from public.profit_sharing_runs ps
                          where ps.legal_entity_id = v_entity and ps.fiscal_year = v_year
                            and ps.status in ('approved', 'paid')) then
        return jsonb_build_object('ok', false, 'error', 'invalid_state',
          'message', format('Antes de cerrar diciembre, liquida y aprueba las utilidades de %s (RRHH → Anual y salidas → Utilidades; con pérdida, con utilidad líquida 0): su asiento va al 31 de diciembre y entra en el cierre del ejercicio.',
                            v_year));
      end if;
      -- D102 (F-281): diciembre cierra con el ejercicio cerrado: ninguna cuenta
      -- de resultados con saldo al 31 de diciembre (cuenta por cuenta).
      select count(*), coalesce(sum(x.bal), 0) into v_n, v_open
        from (select sum(l.credit - l.debit) as bal
                from public.journal_lines l
                join public.journal_entries e on e.id = l.entry_id
                join public.ledger_accounts a on a.id = l.account_id
               where e.legal_entity_id = v_entity and e.status = 'posted' and a.type in ('income', 'expense')
                 and e.entry_date between make_date(v_year, 1, 1) and v_end
               group by l.account_id having sum(l.credit - l.debit) <> 0) x;
      if v_n > 0 then
        return jsonb_build_object('ok', false, 'error', 'invalid_state',
          'message', format('Arma y aprueba el cierre del ejercicio %s antes de cerrar diciembre (Periodos → Cierre del ejercicio): %s al 31 de diciembre (resultado sin cerrar: %s).',
                            v_year,
                            case when v_n = 1 then 'una cuenta de resultados tiene saldo'
                                 else format('%s cuentas de resultados tienen saldo', v_n) end,
                            replace(to_char(v_open, 'FM999999990.00'), '.', ',')));
      end if;
    end if;
    v_n := public.acct_number_period(v_entity, v_period);
    insert into public.accounting_periods (tenant_id, legal_entity_id, period, status, closed_at, closed_by)
    values (public.current_tenant_id(), v_entity, v_period, 'closed', now(), auth.uid())
    on conflict (legal_entity_id, period) do update set status = 'closed', closed_at = now(), closed_by = auth.uid();
    perform public.log_audit('accounting.period_closed', 'accounting_period', v_entity::text || ':' || v_period,
      jsonb_build_object('numbered', v_n));
    return jsonb_build_object('ok', true, 'numbered', v_n);
  elsif v_action = 'reopen' then
    if coalesce(v_cur.status, 'open') <> 'closed' then
      return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'Ese mes no está cerrado.');
    end if;
    if exists (select 1 from public.accounting_periods p2
                where p2.legal_entity_id = v_entity and p2.period > v_period and p2.status = 'closed') then
      return jsonb_build_object('ok', false, 'error', 'invalid_state',
        'message', 'Solo se reabre el último mes cerrado.');
    end if;
    if char_length(v_reason) not between 3 and 300 then
      return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Escribe por qué se reabre (de 3 a 300 caracteres).');
    end if;
    perform 1 from public.journal_counters
     where legal_entity_id = v_entity and fiscal_year = extract(year from v_period)::smallint for update;
    perform set_config('ojo.acct_numbering', 'on', true);
    update public.journal_entries set number = null
     where legal_entity_id = v_entity and status = 'posted' and number is not null
       and entry_date between v_period and v_end;
    perform set_config('ojo.acct_numbering', '', true);
    update public.journal_counters
       set last_number = coalesce((select max(e.number) from public.journal_entries e
                                    where e.legal_entity_id = v_entity
                                      and e.fiscal_year = extract(year from v_period)::smallint), 0)
     where legal_entity_id = v_entity and fiscal_year = extract(year from v_period)::smallint;
    update public.accounting_periods set status = 'open', reopened_at = now(), reopened_by = auth.uid(),
           reopen_reason = v_reason
     where legal_entity_id = v_entity and period = v_period;
    perform public.log_audit('accounting.period_reopened', 'accounting_period', v_entity::text || ':' || v_period,
      jsonb_build_object('reason', v_reason));
    return jsonb_build_object('ok', true);
  end if;
  return jsonb_build_object('ok', false, 'error', 'invalid_input', 'message', 'Elige cerrar o reabrir.');
end $$;
revoke all on function public.acct_set_period_status(jsonb) from public, anon;
grant execute on function public.acct_set_period_status(jsonb) to authenticated;
comment on function public.acct_set_period_status(jsonb) is
  'G16a v2 (D102; F-281, F-282): cierra o reabre un mes de un RUC. Cerrar pide el mes terminado, el anterior cerrado, la nómina del mes cerrada y sus salidas aprobadas o canceladas, todo pasado a borradores y aprobado y nada por clasificar; diciembre, además, las utilidades del ejercicio aprobadas (si el RUC lleva contabilidad y tuvo nóminas) y el cierre del ejercicio completo. Pide accounting.close.';

-- 3) El motor de los asientos automáticos: el aviso de la fecha movida.
create or replace function public.acct_sync_source(p_entity uuid, p_type text, p_id text, p_t jsonb, p_lines jsonb)
returns jsonb
language plpgsql security definer
set search_path = public
as $$
declare
  v_today   date := (now() at time zone 'America/Guayaquil')::date;
  v_delta   jsonb;
  v_posted  boolean;
  v_date    date;
  v_entry   uuid;
  v_branch  uuid;
  v_same    boolean;
  v_rev     int;
  v_touched uuid[] := '{}';
  v_p       record;
  v_wanted  date;
  v_state   jsonb := coalesce(p_t->'state', '{}'::jsonb);
begin
  with tgt as (
    select l->>'key' as key, coalesce(l->>'branch_id', '') as branch_id, coalesce(l->>'register_id', '') as register_id,
           sum((l->>'amt')::numeric) as amt
      from jsonb_array_elements(coalesce(p_lines, '[]'::jsonb)) l
     group by 1, 2, 3),
  pst as (
    select l->>'key' as key, coalesce(l->>'branch_id', '') as branch_id, coalesce(l->>'register_id', '') as register_id,
           sum(coalesce((l->>'debit')::numeric, 0) - coalesce((l->>'credit')::numeric, 0)) as amt
      from public.journal_source_postings sp
      join public.journal_entries e on e.id = sp.entry_id and e.status = 'posted'
      cross join jsonb_array_elements(sp.lines) l
     where sp.legal_entity_id = p_entity and sp.source_type = p_type and sp.source_id = p_id
     group by 1, 2, 3),
  d as (
    select coalesce(t.key, p.key) as key, coalesce(t.branch_id, p.branch_id) as branch_id,
           coalesce(t.register_id, p.register_id) as register_id,
           coalesce(t.amt, 0) - coalesce(p.amt, 0) as amt
      from tgt t full join pst p
        on p.key = t.key and p.branch_id = t.branch_id and p.register_id = t.register_id)
  select coalesce(jsonb_agg(jsonb_build_object('key', d.key, 'branch_id', nullif(d.branch_id, ''),
                                               'register_id', nullif(d.register_id, ''),
                                               'debit', greatest(d.amt, 0), 'credit', greatest(-d.amt, 0))
                            order by d.key, d.branch_id, d.register_id), '[]'::jsonb)
    into v_delta
    from d where d.amt <> 0;

  if v_delta <> '[]'::jsonb then
    select exists (select 1 from public.journal_source_postings sp
                    join public.journal_entries e on e.id = sp.entry_id and e.status = 'posted'
                   where sp.legal_entity_id = p_entity and sp.source_type = p_type and sp.source_id = p_id)
      into v_posted;
    -- Un cambio después de aprobar lleva la fecha del cambio (un reembolso es
    -- otro hecho); una reclasificación, la del hecho original (si su mes
    -- sigue abierto): corrige cómo se registró, no cuándo pasó.
    v_wanted := case when v_posted then coalesce(public.try_date(p_t->>'change_date'), public.try_date(p_t->>'date'), v_today)
                     else coalesce(public.try_date(p_t->>'date'), v_today) end;
    v_date := public.acct_first_open_day(p_entity, v_wanted);
    -- D102 (F-282): un origen que no puede ir a su fecha lo dice en sus avisos
    -- (sin datos personales); el asiento los junta y la pantalla los muestra.
    if v_date <> v_wanted then
      v_state := v_state || jsonb_build_object('warnings', coalesce(v_state->'warnings', '[]'::jsonb) || to_jsonb(
        case when v_wanted < (select s.start_date from public.accounting_settings s
                               where s.tenant_id = public.current_tenant_id())
             then format('Este origen es del %s, antes del inicio de los libros: su asiento va el %s.',
                         to_char(v_wanted, 'DD/MM/YYYY'), to_char(v_date, 'DD/MM/YYYY'))
             else format('Este origen es del %s, pero ese mes ya está cerrado en los libros: su asiento va el %s, el primer día abierto.',
                         to_char(v_wanted, 'DD/MM/YYYY'), to_char(v_date, 'DD/MM/YYYY')) end));
    end if;
    v_branch := case when exists (select 1 from public.branches b
                                   where b.id = public.try_uuid(p_t->>'branch') and b.legal_entity_id = p_entity)
                     then public.try_uuid(p_t->>'branch') end;
    v_entry := public.acct_upsert_auto_entry(p_entity, p_t->>'family', (p_t->>'group') || ':' || v_date, v_date,
                 v_branch, replace(coalesce(p_t->>'memo', 'Asiento automático del {date}'), '{date}',
                                   to_char(v_date, 'DD/MM/YYYY')));
    -- ¿Lo pendiente ya es esto mismo? Entonces no se toca nada.
    select count(*) = 1 and bool_and(sp.entry_id = v_entry and sp.lines = v_delta and sp.effective_date = v_date)
      into v_same
      from public.journal_source_postings sp join public.journal_entries e on e.id = sp.entry_id
     where sp.legal_entity_id = p_entity and sp.source_type = p_type and sp.source_id = p_id and e.status = 'draft';
    if coalesce(v_same, false) then
      -- Solo cambió lo que se dice del origen (sus avisos): se actualiza sin rehacer cifras.
      update public.journal_source_postings sp
         set state = v_state
                     || jsonb_build_object('family', p_t->>'family', 'group', p_t->>'group', 'memo', p_t->>'memo',
                                           'branch', p_t->>'branch')
       where sp.legal_entity_id = p_entity and sp.source_type = p_type and sp.source_id = p_id
         and sp.entry_id = v_entry
         and coalesce(sp.state->'warnings', '[]'::jsonb) is distinct from coalesce(v_state->'warnings', '[]'::jsonb);
      if found then
        v_touched := v_touched || v_entry;
      end if;
      return jsonb_build_object('result', 'unchanged', 'touched', to_jsonb(v_touched));
    end if;
  end if;
  -- Lo pendiente se rehace siempre.
  for v_p in select sp.id, sp.entry_id from public.journal_source_postings sp
               join public.journal_entries e on e.id = sp.entry_id and e.status = 'draft'
              where sp.legal_entity_id = p_entity and sp.source_type = p_type and sp.source_id = p_id
              for update of e loop
    v_touched := v_touched || v_p.entry_id;
    delete from public.journal_source_postings where id = v_p.id;
  end loop;
  if v_delta = '[]'::jsonb then
    return jsonb_build_object('result', case when cardinality(v_touched) = 0 then 'unchanged' else 'synced' end,
                              'touched', to_jsonb(v_touched));
  end if;
  select coalesce(max(revision), 0) + 1 into v_rev from public.journal_source_postings
   where legal_entity_id = p_entity and source_type = p_type and source_id = p_id;
  insert into public.journal_source_postings (tenant_id, legal_entity_id, source_type, source_id, revision, entry_id,
                                              effective_date, lines, state)
  values (public.current_tenant_id(), p_entity, p_type, p_id, v_rev, v_entry, v_date, v_delta,
          v_state
            || jsonb_build_object('family', p_t->>'family', 'group', p_t->>'group', 'memo', p_t->>'memo',
                                  'branch', p_t->>'branch'));
  return jsonb_build_object('result', 'synced', 'touched', to_jsonb(v_touched || v_entry));
end $$;
revoke all on function public.acct_sync_source(uuid, text, text, jsonb, jsonb) from public, anon, authenticated;
comment on function public.acct_sync_source(uuid, text, text, jsonb, jsonb) is
  'G16b v2 (D102; F-282): el motor de los asientos automáticos: deja en un borrador lo que un origen debería tener en los libros menos lo ya aprobado. Si el origen no puede ir a su fecha (su mes cerró o es anterior al inicio de los libros), nace el primer día abierto y lo dice en sus avisos. Interna.';
