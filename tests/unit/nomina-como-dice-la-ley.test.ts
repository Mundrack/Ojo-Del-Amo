import { describe, expect, it } from "vitest";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";

/**
 * La nómina como dice la ley (frente del 30-oct; D65, D66 y D67). Cada
 * función de las migraciones 20261029250000 (F-293, F-294, F-297),
 * 20261029255000 y 20261029258000 (F-296) es la versión anterior con su
 * cambio, y nada más. Lo que hacen lo prueba
 * `scripts/sql/verificar-nomina-revision.sql` §3 a §7 (sin las migraciones
 * falla, y también con quince mutantes); esto cuida que al copiarlas no
 * cambiara nada más (D83: una copia de otra versión desharía en silencio lo
 * que vino después).
 */
const LEY = "20261029250000_nomina_como_dice_la_ley.sql";
const DIGNO = "20261029255000_salario_digno_ejercicio_anterior.sql";
const CALENDARIO = "20261029258000_plazo_salario_digno_en_el_calendario.sql";
const G11 = "20261013050000_g11_horarios_y_novedades.sql";
const G12 = "20261013060000_g12_nomina_mensual.sql";
const G13 = "20261013070000_g13_liquidaciones_vacaciones_utilidades.sql";
const G14A = "20261013080000_g14a_calendario_y_declaraciones.sql";
/** D116: la v3 de employee_hours_detail y calculate_payroll (feriados por la sucursal del día). */
const SUCURSALES = "20261104110000_sucursales_bien_separadas.sql";

/** El cuerpo de una función en una migración dada (hasta su primer `revoke`, como `latestFunctionBody`). */
function bodyIn(file: string, name: string): string {
  const sql = migrationText(file);
  const start = sql.lastIndexOf(`create or replace function public.${name}(`);
  if (start < 0) throw new Error(`${file} no define ${name}`);
  const end = sql.indexOf("\nrevoke", start);
  return sql.slice(start, end < 0 ? undefined : end);
}

/** El código sin las líneas que son solo comentario y con los espacios juntos. */
function code(sql: string): string {
  return sql
    .split("\n")
    .filter((line) => !/^\s*--/.test(line))
    .join("\n")
    .replace(/\s+/g, " ")
    .trim();
}

/** Cuántas veces aparece un texto en otro. */
function count(text: string, part: string): number {
  return text.split(part).length - 1;
}

/** Las dos últimas migraciones que definen la función. */
function lastTwo(name: string): string[] {
  return migrationFiles
    .filter((f) =>
      migrationText(f).includes(`create or replace function public.${name}(`)
    )
    .slice(-2);
}

/** La v nueva (en `file`) es la anterior con estos reemplazos (cada «antes», una sola vez). */
function expectSameBut(
  file: string,
  name: string,
  previous: string,
  swaps: [string, string][]
) {
  const before = code(bodyIn(previous, name));
  let expected = before;
  for (const [from, to] of swaps) {
    expect(count(before, code(from)), from).toBe(1);
    expected = expected.replace(code(from), () => code(to));
  }
  expect(code(bodyIn(file, name))).toBe(expected);
}

/** La vigente es la de `file` y la anterior la de `previous`. */
function expectLatest(file: string, name: string, previous: string) {
  expect(lastTwo(name)).toEqual([previous, file]);
  expect(code(latestFunctionBody(name))).toBe(code(bodyIn(file, name)));
}

/**
 * La de `file` va justo después de la de `previous` y antes de la de `next`,
 * que la vuelve a definir con su propia prueba (D83). D116 (4-nov) definió
 * después employee_hours_detail y calculate_payroll: la vigente la cuida
 * `sucursales-separadas-sql.test.ts`.
 */
function expectBetween(file: string, name: string, previous: string, next: string) {
  const chain = migrationFiles.filter((f) =>
    migrationText(f).includes(`create or replace function public.${name}(`)
  );
  const at = chain.indexOf(file);
  expect(at, `${file} no define ${name}`).toBeGreaterThan(0);
  expect(chain.slice(at - 1, at + 2)).toEqual([previous, file, next]);
}

describe("F-293 (D65): la enfermedad, repartida por omisión", () => {
  it("leave_payers v2 pone primero el reparto de la ley, y nada más", () => {
    expectLatest(LEY, "leave_payers", G11);
    expectSameBut(LEY, "leave_payers", G11, [
      [
        `"enfermedad": ["empleador", "iess", "mixto"]`,
        `"enfermedad": ["iess", "empleador", "mixto"]`,
      ],
    ]);
  });

  it("employee_schedule_overview v2 manda los días y la parte del empleador, y nada más", () => {
    expectLatest(LEY, "employee_schedule_overview", G11);
    expectSameBut(LEY, "employee_schedule_overview", G11, [
      [
        `'maternity_employer_pct', public.legal_param('maternity_employer_pct', v_from),`,
        `'maternity_employer_pct', public.legal_param('maternity_employer_pct', v_from),
         'sick_employer_days', public.legal_param('sick_employer_days', v_from),
         'sick_employer_pct', public.legal_param('sick_employer_pct', v_from),`,
      ],
    ]);
  });
});

describe("F-294 (D66): las suspensiones de jornada", () => {
  it("is_non_working_day es interna: feriado o suspensión, sin versión, ninguna", () => {
    const sql = migrationText(LEY);
    expect(code(bodyIn(LEY, "is_non_working_day"))).toBe(
      code(`create or replace function public.is_non_working_day(p_day date, p_scope text default 'EC')
returns boolean
language sql stable security definer
set search_path = public
as $$
  select public.is_holiday(p_day, p_scope)
      or coalesce(public.legal_param('work_suspension_days', p_day) ? to_char(p_day, 'YYYY-MM-DD'), false);
$$;`)
    );
    expect(sql).toContain(
      "revoke all on function public.is_non_working_day(date, text) from public, anon, authenticated;"
    );
    expect(sql).not.toMatch(/grant execute on function public\.is_non_working_day/);
  });

  it("classify_work_hours v2 y employee_hours_detail v2 cambian is_holiday por is_non_working_day, y nada más", () => {
    expectLatest(LEY, "classify_work_hours", G11);
    expectSameBut(LEY, "classify_work_hours", G11, [
      [
        "public.is_holiday(v_day, p_holiday_scope)",
        "public.is_non_working_day(v_day, p_holiday_scope)",
      ],
      [
        "public.is_holiday(v_day + 1, p_holiday_scope)",
        "public.is_non_working_day(v_day + 1, p_holiday_scope)",
      ],
    ]);
    expectBetween(LEY, "employee_hours_detail", G11, SUCURSALES);
    expectSameBut(LEY, "employee_hours_detail", G11, [
      [
        "public.is_holiday(v_day, v_hscope)",
        "public.is_non_working_day(v_day, v_hscope)",
      ],
      [
        "public.is_holiday(v_day + 1, v_hscope)",
        "public.is_non_working_day(v_day + 1, v_hscope)",
      ],
    ]);
  });

  it("los plazos no cambian: is_holiday e is_business_day no se redefinen", () => {
    const sql = migrationText(LEY);
    expect(sql).not.toContain("create or replace function public.is_holiday(");
    expect(sql).not.toContain("create or replace function public.is_business_day(");
  });

  it("payroll_pending_notices v2 y payroll_inputs_fingerprint v2 suman la clave, y nada más", () => {
    expectLatest(LEY, "payroll_pending_notices", G12);
    expectSameBut(LEY, "payroll_pending_notices", G12, [
      [
        "array['d14_period_start_month', 'local_holidays']",
        "array['d14_period_start_month', 'local_holidays', 'work_suspension_days']",
      ],
    ]);
    expectLatest(LEY, "payroll_inputs_fingerprint", G12);
    expectSameBut(LEY, "payroll_inputs_fingerprint", G12, [
      [
        "public.legal_versions_signature(public.payroll_param_keys() || array['d14_period_start_month', 'local_holidays'],",
        "public.legal_versions_signature(public.payroll_param_keys() || array['d14_period_start_month', 'local_holidays', 'work_suspension_days'],",
      ],
    ]);
  });

  it("la clave no entra en payroll_param_keys: sin versión, la nómina no se bloquea", () => {
    expect(migrationText(LEY)).not.toContain(
      "create or replace function public.payroll_param_keys("
    );
  });
});

describe("calculate_payroll v2 (F-294 y F-297)", () => {
  it("es la v1 con la versión de las suspensiones y el aviso de la sucursal sin cantón, y nada más", () => {
    expectBetween(LEY, "calculate_payroll", G12, SUCURSALES);
    expectSameBut(LEY, "calculate_payroll", G12, [
      [
        `v_params := v_params || jsonb_build_object('local_holidays@' || v_r.scope,
           public.legal_param_full('local_holidays', v_run.period, v_r.scope));
         end loop;`,
        `v_params := v_params || jsonb_build_object('local_holidays@' || v_r.scope,
           public.legal_param_full('local_holidays', v_run.period, v_r.scope));
         end loop;
         if public.legal_param_full('work_suspension_days', v_run.period) is not null then
           v_params := v_params || jsonb_build_object('work_suspension_days@EC',
             public.legal_param_full('work_suspension_days', v_run.period));
         end if;`,
      ],
      [
        `v_r.canton, extract(year from v_run.period)::int));
         end if;
         end loop;`,
        `v_r.canton, extract(year from v_run.period)::int));
         end if;
         end loop;
         for v_r in select distinct b.name from public.employees e join public.branches b on b.id = e.branch_id
           where e.tenant_id = v_run.tenant_id and b.holiday_canton is null and e.hired_on <= v_to
             and (e.terminated_on is null or e.terminated_on >= v_run.period)
             and exists (select 1 from public.legal_parameter_versions v
                          where v.key = 'local_holidays' and v.status = 'approved'
                            and v.scope like public.labor_scope(b.id) || '-%'
                            and v.applies_from <= v_to and coalesce(v.applies_to, 'infinity'::date) >= v_run.period)
           order by b.name loop
           v_warn := v_warn || to_jsonb(format(
             'La sucursal %s no tiene cantón de feriados locales: sus feriados locales (la fundación de la ciudad, por ejemplo) se pagarían como días normales. Elígelo en RRHH → Personal → «Región laboral de cada sucursal».',
             v_r.name));
         end loop;`,
      ],
    ]);
  });
});

describe("F-296 (D67): el salario digno con las utilidades del ejercicio anterior", () => {
  it("profit_sharing_param_keys v2 suma el plazo de la compensación, y nada más", () => {
    expectLatest(DIGNO, "profit_sharing_param_keys", G13);
    expectSameBut(DIGNO, "profit_sharing_param_keys", G13, [
      [
        "'sbu', 'weekly_hours'];",
        "'sbu', 'weekly_hours', 'dignified_wage_payment_deadline'];",
      ],
    ]);
  });

  it("profit_sharing_inputs_fingerprint v2 suma el plazo y las corridas del ejercicio anterior del RUC, y nada más", () => {
    expectLatest(DIGNO, "profit_sharing_inputs_fingerprint", G13);
    expectSameBut(DIGNO, "profit_sharing_inputs_fingerprint", G13, [
      [
        `public.legal_versions_signature(array['profit_share_days_pct', 'profit_share_dependents_pct', 'dignified_wage',
           'dignified_wage_cap_pct', 'sbu', 'weekly_hours', 'reserve_fund_pct',
           'reserve_fund_from_month'],`,
        `(select count(*) || ':' || coalesce(string_agg(pr.id::text || pr.status || coalesce(pr.paid_on::text, ''),
           ',' order by pr.id), '')
           from public.profit_sharing_runs pr
          where pr.legal_entity_id = r.legal_entity_id and pr.fiscal_year = r.fiscal_year - 1),
         public.legal_versions_signature(array['profit_share_days_pct', 'profit_share_dependents_pct', 'dignified_wage',
           'dignified_wage_cap_pct', 'sbu', 'weekly_hours', 'reserve_fund_pct',
           'reserve_fund_from_month', 'dignified_wage_payment_deadline'],`,
      ],
    ]);
  });

  it("profit_sharing_compute v2 cambia solo el ingreso, sus avisos y la versión del plazo", () => {
    expectLatest(DIGNO, "profit_sharing_compute", G13);
    expectSameBut(DIGNO, "profit_sharing_compute", G13, [
      ["v_top uuid; begin", "v_top uuid; v_prior numeric; v_prior_year int; begin"],
      [
        "v_to := make_date(v_run.fiscal_year, 12, 31);",
        "v_to := make_date(v_run.fiscal_year, 12, 31); v_prior_year := v_run.fiscal_year - 1;",
      ],
      [
        "v_income := round(v_earn + v_earn / c_year_months + v_sbu * v_units / c_year_months + v_fr + v_r.share_total, 2);",
        `select coalesce(sum(pl.share_total), 0) into v_prior
           from public.profit_sharing_lines pl join public.profit_sharing_runs pr on pr.id = pl.run_id
          where pl.employee_id = v_r.employee_id and pr.legal_entity_id = v_run.legal_entity_id
            and pr.fiscal_year = v_prior_year and pr.status = 'paid' and pr.paid_on between v_from and v_to;
         v_income := round(v_earn + v_earn / c_year_months + v_sbu * v_units / c_year_months + v_fr + v_prior, 2);`,
      ],
      [
        "'profit_share', v_r.share_total),",
        "'profit_share', v_prior, 'profit_share_year', v_prior_year),",
      ],
      [
        `v_warn := v_warn || to_jsonb('La compensación del salario digno pasaba del tope: se prorrateó.'::text);
         end if;`,
        `v_warn := v_warn || to_jsonb('La compensación del salario digno pasaba del tope: se prorrateó.'::text);
         end if;
         if v_comp_sum > 0 then
           if not exists (select 1 from public.profit_sharing_runs pr
                           where pr.legal_entity_id = v_run.legal_entity_id and pr.fiscal_year = v_prior_year
                             and pr.status = 'paid' and pr.paid_on between v_from and v_to) then
             v_warn := v_warn || to_jsonb(format(
               'Salario digno: no consta un pago de utilidades de %s hecho en %s por este RUC; si se pagaron fuera del sistema, el ingreso de cada persona las omite y la compensación sale mayor (art. 5 e del Acuerdo MDT-2026-087).',
               v_prior_year, v_run.fiscal_year));
           end if;
           v_warn := v_warn || to_jsonb(format(
             'La compensación del salario digno se paga hasta el %s, antes que las utilidades (en 2026 lo fijó el art. 7 del Acuerdo MDT-2026-087; el acuerdo de cada año lo confirma).',
             to_char(public.legal_month_day('dignified_wage_payment_deadline', v_to, 'EC', v_run.fiscal_year + 1),
                     'DD/MM/YYYY')));
         end if;`,
      ],
      [
        "'dignified_wage_cap_pct', public.legal_param_full('dignified_wage_cap_pct', v_to),",
        `'dignified_wage_cap_pct', public.legal_param_full('dignified_wage_cap_pct', v_to),
         'dignified_wage_payment_deadline', public.legal_param_full('dignified_wage_payment_deadline', v_to),`,
      ],
    ]);
  });
});

describe("F-296 (D67): la compensación del salario digno en el calendario", () => {
  it("compliance_dates v2 suma la clase con su plazo, y nada más", () => {
    // Cambió con D115 (docs/09; 20261104105000): la vigente es la v3, que
    // suma el 107 de quien sale sobre esta v2 (lo cuida
    // nomina-confirmada-con-la-ley.test.ts); aquí, que la v2 vino justo
    // después de la de G14a.
    expect(
      migrationFiles
        .filter((f) =>
          migrationText(f).includes("create or replace function public.compliance_dates(")
        )
        .slice(-3)
    ).toEqual([G14A, CALENDARIO, "20261104105000_formulario_107_de_salida.sql"]);
    expectSameBut(CALENDARIO, "compliance_dates", G14A, [
      [
        "elsif p_kind in ('sri_rdep', 'sri_107', 'profit_sharing_payment', 'mdt_profit_sharing_registration') then",
        "elsif p_kind in ('sri_rdep', 'sri_107', 'profit_sharing_payment', 'mdt_profit_sharing_registration', 'dignified_wage_payment') then",
      ],
      [
        `elsif p_kind = 'profit_sharing_payment' then
           v_param := 'profit_sharing_payment_deadline';
           v_nominal := public.legal_month_day(v_param, v_on, 'EC', v_year);`,
        `elsif p_kind = 'profit_sharing_payment' then
           v_param := 'profit_sharing_payment_deadline';
           v_nominal := public.legal_month_day(v_param, v_on, 'EC', v_year);
         elsif p_kind = 'dignified_wage_payment' then
           v_param := 'dignified_wage_payment_deadline';
           v_nominal := public.legal_month_day(v_param, v_on, 'EC', v_year);`,
      ],
    ]);
  });

  it("compliance_sync v2 la lleva en la lista anual, solo con contabilidad, y nada más", () => {
    expectLatest(CALENDARIO, "compliance_sync", G14A);
    expectSameBut(CALENDARIO, "compliance_sync", G14A, [
      [
        `foreach v_kind in array array['sri_rdep', 'sri_107', 'sri_gp_collection', 'decimos_request',
           'profit_sharing_payment', 'mdt_profit_sharing_registration'] loop`,
        `foreach v_kind in array array['sri_rdep', 'sri_107', 'sri_gp_collection', 'decimos_request',
           'dignified_wage_payment', 'profit_sharing_payment', 'mdt_profit_sharing_registration'] loop`,
      ],
      [
        "continue when v_kind in ('profit_sharing_payment', 'mdt_profit_sharing_registration')",
        "continue when v_kind in ('dignified_wage_payment', 'profit_sharing_payment', 'mdt_profit_sharing_registration')",
      ],
    ]);
  });

  it("la clase nace en el catálogo, del empleador y anual, y las dos funciones siguen internas", () => {
    const sql = migrationText(CALENDARIO);
    expect(sql).toMatch(
      /insert into public\.compliance_kinds \(code, authority, recurrence, receipt, has_filing, legal_basis, sort_order\) values\n {2}\('dignified_wage_payment', 'employer', 'annual', 'optional', false,/
    );
    expect(sql).toContain("on conflict (code) do update");
    for (const fn of [
      "compliance_dates(text, uuid, text, date, text)",
      "compliance_sync(date, date)",
    ])
      expect(sql).toContain(
        `revoke all on function public.${fn} from public, anon, authenticated;`
      );
    expect(sql).not.toMatch(/grant execute/);
  });
});

describe("permisos y datos de las dos migraciones", () => {
  it("las internas siguen sin EXECUTE para la API y las de la API, solo para authenticated", () => {
    const ley = migrationText(LEY);
    const digno = migrationText(DIGNO);
    for (const fn of [
      "leave_payers()",
      "classify_work_hours(timestamptz, timestamptz, numeric, smallint[], text)",
      "employee_hours_detail(uuid, date, date)",
      "payroll_pending_notices(uuid)",
      "payroll_inputs_fingerprint(uuid)",
    ])
      expect(ley).toContain(
        `revoke all on function public.${fn} from public, anon, authenticated;`
      );
    for (const fn of ["employee_schedule_overview(jsonb)", "calculate_payroll(jsonb)"]) {
      expect(ley).toContain(
        `revoke all on function public.${fn} from public, anon, authenticated;`
      );
      expect(ley).toContain(`grant execute on function public.${fn} to authenticated;`);
    }
    for (const fn of [
      "profit_sharing_param_keys()",
      "profit_sharing_inputs_fingerprint(uuid)",
      "profit_sharing_compute(uuid)",
    ])
      expect(digno).toContain(
        `revoke all on function public.${fn} from public, anon, authenticated;`
      );
    expect(`${ley}\n${digno}`).not.toMatch(/grant execute[^;]*\bto (anon|public)\b/);
  });

  it("las dos versiones legales nacen aprobadas, provisionales, con fuente y con su aviso a cada negocio", () => {
    for (const [file, key] of [
      [LEY, "work_suspension_days"],
      [DIGNO, "dignified_wage_payment_deadline"],
    ]) {
      const sql = migrationText(file);
      expect(sql, file).toContain(
        `insert into public.legal_parameters (key, label, value_kind, unit, affects)\nvalues ('${key}',`
      );
      expect(sql, file).toMatch(/'approved', true, '/);
      expect(sql, file).toMatch(/'https:\/\/[^']+\.pdf'/);
      expect(sql, file).toContain(
        "insert into public.legal_param_notices (tenant_id, version_id)\n  select t.id, v_id from public.tenants t\n  on conflict do nothing;"
      );
    }
  });
});
