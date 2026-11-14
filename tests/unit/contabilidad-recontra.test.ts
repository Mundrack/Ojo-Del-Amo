import { describe, expect, it } from "vitest";
import { migrationText } from "./migraciones";
import { code, count, sameButChanges } from "./migraciones-cambios";

/**
 * Lote 2b «Contabilidad recontra revisada» (docs/09 D102): cada función se
 * volvió a crear desde su versión vigente con su cambio, y nada más. Lo que
 * hacen lo prueba `scripts/sql/verificar-contabilidad.sql` §15; esto cuida
 * que al copiar la versión anterior no cambiara nada más y que los permisos
 * sigan iguales.
 */
const G16A = "20261013110000_g16a_contabilidad_nucleo.sql";
const G16B = "20261013120000_g16b_asientos_automaticos.sql";
const D102 = "20261030160000_cierre_del_ejercicio_completo_y_en_orden.sql";

describe("D102 · el ejercicio se cierra completo y en orden (F-281, F-282)", () => {
  sameButChanges("acct_close_year", G16B, D102, [
    ["v_total  numeric;\nbegin", "v_total  numeric;\n  v_has_posted boolean;\nbegin"],
    [
      `if exists (select 1 from public.journal_entries where legal_entity_id = v_entity and family = 'closing'
                and entry_date = v_to and status <> 'draft') then
    return jsonb_build_object('ok', false, 'error', 'duplicate', 'message', 'Ese ejercicio ya tiene su asiento de cierre.');
  end if;`,
      `v_has_posted := exists (select 1 from public.journal_entries where legal_entity_id = v_entity and family = 'closing'
                             and entry_date = v_to and status = 'posted');`,
    ],
    [
      "values (v_entity, v_to, 'closing', 'manual', format('Cierre del ejercicio %s', v_year), auth.uid())",
      `values (v_entity, v_to, 'closing', 'manual',
          case when v_has_posted then format('Cierre del ejercicio %s (complemento)', v_year)
               else format('Cierre del ejercicio %s', v_year) end, auth.uid())`,
    ],
    [
      "and e.entry_date between make_date(v_year, 1, 1) and v_to and e.family <> 'closing'",
      "and e.entry_date between make_date(v_year, 1, 1) and v_to",
    ],
    [
      "return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message', 'No hay resultados que cerrar en ese ejercicio.');",
      `return jsonb_build_object('ok', false, 'error', 'invalid_state', 'message',
      case when v_has_posted
           then format('El cierre del ejercicio %s ya está completo: no quedan resultados sin cerrar.', v_year)
           else 'No hay resultados que cerrar en ese ejercicio.' end);`,
    ],
    [
      `insert into public.journal_lines (tenant_id, entry_id, line_no, account_id, debit, credit)
  values (public.current_tenant_id(), v_id, (v_n + 1)::smallint, v_result, greatest(-v_total, 0), greatest(v_total, 0));`,
      `if v_total <> 0 then
    insert into public.journal_lines (tenant_id, entry_id, line_no, account_id, debit, credit)
    values (public.current_tenant_id(), v_id, (v_n + 1)::smallint, v_result, greatest(-v_total, 0), greatest(v_total, 0));
  end if;`,
    ],
    [
      "jsonb_build_object('year', v_year, 'result', v_total));",
      "jsonb_build_object('year', v_year, 'result', v_total, 'complement', v_has_posted));",
    ],
  ]);

  sameButChanges("acct_set_period_status", G16A, D102, [
    [
      "declare\n  v_guard   jsonb := public.acct_guard('accounting.close');",
      "declare\n  c_december constant int := 12;\n  v_guard   jsonb := public.acct_guard('accounting.close');",
    ],
    [
      "v_n       int;\n  v_cur     public.accounting_periods%rowtype;",
      `v_n       int;
  v_run     text;
  v_year    int;
  v_open    numeric;
  v_cur     public.accounting_periods%rowtype;`,
    ],
    [
      `'message', 'Los meses se cierran en orden: primero el anterior.');
    end if;
    v_susp := public.acct_before_close(v_entity, v_period, v_end);`,
      `'message', 'Los meses se cierran en orden: primero el anterior.');
    end if;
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
    v_susp := public.acct_before_close(v_entity, v_period, v_end);`,
    ],
    [
      `'message', format('Hay saldo por clasificar en: %s. Clasifícalo antes de cerrar.', v_susp));
    end if;
    v_n := public.acct_number_period(v_entity, v_period);`,
      `'message', format('Hay saldo por clasificar en: %s. Clasifícalo antes de cerrar.', v_susp));
    end if;
    if extract(month from v_period)::int = c_december then
      v_year := extract(year from v_period)::int;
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
    v_n := public.acct_number_period(v_entity, v_period);`,
    ],
  ]);

  sameButChanges("acct_sync_source", G16B, D102, [
    [
      "v_p       record;\nbegin",
      "v_p       record;\n  v_wanted  date;\n  v_state   jsonb := coalesce(p_t->'state', '{}'::jsonb);\nbegin",
    ],
    [
      `v_date := public.acct_first_open_day(p_entity,
                case when v_posted then coalesce(public.try_date(p_t->>'change_date'), public.try_date(p_t->>'date'), v_today)
                     else coalesce(public.try_date(p_t->>'date'), v_today) end);`,
      `v_wanted := case when v_posted then coalesce(public.try_date(p_t->>'change_date'), public.try_date(p_t->>'date'), v_today)
                     else coalesce(public.try_date(p_t->>'date'), v_today) end;
    v_date := public.acct_first_open_day(p_entity, v_wanted);
    if v_date <> v_wanted then
      v_state := v_state || jsonb_build_object('warnings', coalesce(v_state->'warnings', '[]'::jsonb) || to_jsonb(
        case when v_wanted < (select s.start_date from public.accounting_settings s
                               where s.tenant_id = public.current_tenant_id())
             then format('Este origen es del %s, antes del inicio de los libros: su asiento va el %s.',
                         to_char(v_wanted, 'DD/MM/YYYY'), to_char(v_date, 'DD/MM/YYYY'))
             else format('Este origen es del %s, pero ese mes ya está cerrado en los libros: su asiento va el %s, el primer día abierto.',
                         to_char(v_wanted, 'DD/MM/YYYY'), to_char(v_date, 'DD/MM/YYYY')) end));
    end if;`,
    ],
    ["set state = coalesce(p_t->'state', '{}'::jsonb)", "set state = v_state"],
    [
      "is distinct from coalesce(p_t->'state'->'warnings', '[]'::jsonb);",
      "is distinct from coalesce(v_state->'warnings', '[]'::jsonb);",
    ],
    [
      "v_delta,\n          coalesce(p_t->'state', '{}'::jsonb)\n",
      "v_delta,\n          v_state\n",
    ],
  ]);

  it("los permisos no cambian: las dos de la API, solo authenticated; la interna, de nadie", () => {
    const sql = migrationText(D102);
    for (const sig of ["acct_close_year(jsonb)", "acct_set_period_status(jsonb)"]) {
      expect(sql).toContain(`revoke all on function public.${sig} from public, anon;`);
      expect(sql).toContain(`grant execute on function public.${sig} to authenticated;`);
    }
    expect(sql).toContain(
      "revoke all on function public.acct_sync_source(uuid, text, text, jsonb, jsonb) from public, anon, authenticated;"
    );
    expect(sql).not.toContain("grant execute on function public.acct_sync_source");
    expect(count(sql, "security definer")).toBe(3);
    expect(count(sql, "set search_path = public")).toBe(3);
    expect(count(sql, "comment on function public.")).toBe(3);
    expect(count(sql, "(D102;")).toBe(3);
  });

  it("no trae su propia transacción ni borra nada que no sea un borrador vacío", () => {
    const sql = code(migrationText(D102));
    expect(sql).not.toMatch(/(^|;)\s*(begin|commit|rollback)\s*;/i);
    expect(sql).not.toMatch(/\bdrop\s+(table|function|trigger|column)\b/i);
    expect(sql).not.toMatch(/\btruncate\b/i);
  });
});

const G15B = "20261013140000_g15b_activos_bajas_diferido_reportes.sql";
const D104 = "20261030165000_depreciacion_en_su_grupo.sql";

describe("D104 · la depreciación en su propio grupo del plan (F-286)", () => {
  sameButChanges("asset_seed_accounts", G15B, D104, [
    [
      `('5.2.11', 'Depreciación de propiedad, planta y equipo', '5.2', 'expense', 'operating_expense', true,
       'depreciation_expense'),`,
      `('5.4', 'Depreciaciones y amortizaciones', '5', 'expense', 'operating_expense', false, null),
      ('5.4.01', 'Depreciación de propiedad, planta y equipo', '5.4', 'expense', 'operating_expense', true,
       'depreciation_expense'),`,
    ],
    [
      ") as x(code, name, parent_code, type, section, postable, role)\n  loop",
      ") as x(code, name, parent_code, type, section, postable, role)\n    order by string_to_array(x.code, '.')::int[]\n  loop",
    ],
    [
      `insert into public.ledger_role_accounts (tenant_id, role, account_id)
    select p_tenant, v_a.role, v_id
     where exists (select 1 from public.ledger_accounts a join public.ledger_roles r on r.key = v_a.role
                    where a.id = v_id and a.type = r.expected_type and a.is_postable and a.active)
    on conflict (tenant_id, role) do nothing;`,
      `if v_a.role is not null then
      insert into public.ledger_role_accounts (tenant_id, role, account_id)
      select p_tenant, v_a.role, v_id
       where exists (select 1 from public.ledger_accounts a join public.ledger_roles r on r.key = v_a.role
                      where a.id = v_id and a.type = r.expected_type and a.is_postable and a.active)
      on conflict (tenant_id, role) do nothing;
    end if;`,
    ],
  ]);

  it("el traslado mueve la misma cuenta, solo si está en 5.2.11 bajo 5.2, y no toca un 5.4 ajeno", () => {
    const sql = code(migrationText(D104));
    expect(sql).toContain(
      code(
        "where m.role = 'depreciation_expense' and a.code = '5.2.11' and p.code = '5.2'\n       and not exists (select 1 from public.ledger_accounts x where x.tenant_id = a.tenant_id and x.code = '5.4.01')"
      )
    );
    expect(sql).toContain(
      code(
        "update public.ledger_accounts set code = '5.4.01', parent_id = v_group where id = v_t.account_id;"
      )
    );
    expect(sql).toContain(
      code(
        "elsif exists (select 1 from public.ledger_accounts where id = v_group and (is_postable or type <> 'expense')) then"
      )
    );
    expect(sql).not.toMatch(/\bdelete\s+from\b|\bjournal_lines\b|\bdrop\s+/i);
  });

  it("los permisos no cambian: la función es interna", () => {
    const sql = migrationText(D104);
    expect(sql).toContain(
      "revoke all on function public.asset_seed_accounts(uuid) from public, anon, authenticated;"
    );
    expect(sql).not.toContain("grant execute on function public.asset_seed_accounts");
    expect(count(sql, "security definer")).toBe(1);
    expect(count(sql, "set search_path = public")).toBe(1);
    expect(sql).toContain("'G15b v2 (D104; F-286)");
  });
});
