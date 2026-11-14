import { describe, expect, it } from "vitest";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";

/**
 * D68 (migración 20261029270000; F-278, F-279): las provisiones de la nómina
 * se liquidan contra su pasivo. G12 escribe el gasto del mes en el rol (las
 * vacaciones gozadas y, el mes del pago de un décimo acumulado, lo pagado
 * menos lo provisionado) y las funciones contables solo lo leen. Lo que
 * hacen lo prueban `scripts/sql/verificar-contabilidad.sql` §2 (2d, 2f, 2g)
 * y `verificar-rol-general.sql` §1-§4; esto cuida que al copiar las
 * versiones vigentes no cambiara nada más que lo de D68 y que sigan internas.
 */
const D68 = "20261029270000_provisiones_de_nomina.sql";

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

/** La versión anterior con los reemplazos (cada uno una vez), en código normalizado. */
function apply(previous: string, changes: [string, string][]): string {
  let out = code(previous);
  for (const [from, to] of changes) {
    expect(count(out, code(from)), from).toBe(1);
    out = out.replace(code(from), () => code(to));
  }
  return out;
}

describe("payroll_calculate_slip v2 (D68)", () => {
  const NAME = "payroll_calculate_slip";
  const V1 = "20261013060000_g12_nomina_mensual.sql";
  const CHANGES: [string, string][] = [
    [
      "v_slip uuid; begin",
      `v_slip uuid; v_salary numeric; v_vac_units numeric := 0; v_vac_taken numeric := 0;
       v_prov13 numeric := 0; v_prov14 numeric := 0; v_paid13 numeric; v_paid14 numeric; v_settle numeric; begin`,
    ],
    [
      "'amount', v_amt, 'formula', format('%s × %s días / 30', v_p.base_salary, trim_scale(v_paid)));",
      `'amount', v_amt, 'formula', format('%s × %s días / 30', v_p.base_salary, trim_scale(v_paid)));
       v_salary := v_amt;
       select coalesce(sum(public.payroll_day_units(g.d::date) * coalesce((
                select max(case l.paid_by when 'empleador' then 1
                                          when 'mixto' then coalesce(l.employer_pct, 0) / 100 else 0 end)
                  from public.employee_leaves l
                 where l.employee_id = p_employee and l.kind = 'vacaciones'
                   and g.d::date between l.starts_on and l.ends_on), 0)), 0)
         into v_vac_units
         from generate_series(v_start::timestamp, v_stop::timestamp, interval '1 day') g(d);
       v_vac_units := round(least(v_vac_units, v_paid), 2);
       v_vac_taken := least(round(v_p.base_salary * v_vac_units / c_month_days, 2), v_salary);`,
    ],
    [
      "select coalesce(sum(s.gross), 0) into v_pending",
      `select coalesce(sum(s.gross), 0),
              coalesce(sum((select sum(l.amount) from public.payroll_lines l
                             where l.slip_id = s.id and l.concept = 'd13_provision')), 0)
         into v_pending, v_prov13`,
    ],
    [
      `if v_pending + v_cur > 0 then v_lines := v_lines || jsonb_build_object('concept', 'd13_accumulated', 'side', 'income',
        'amount', round((v_pending + v_cur) / c_year_months, 2),`,
      `if v_pending + v_cur > 0 then v_paid13 := round((v_pending + v_cur) / c_year_months, 2);
       v_lines := v_lines || jsonb_build_object('concept', 'd13_accumulated', 'side', 'income', 'amount', v_paid13,`,
    ],
    [
      "else format('%s acumulado antes de pasar a mensual / 12', v_pending) end); end if;",
      `else format('%s acumulado antes de pasar a mensual / 12', v_pending) end);
       v_settle := v_paid13 - v_prov13;
       v_lines := v_lines || jsonb_build_object('concept', 'd13_settlement', 'side', 'employer', 'amount', v_settle,
         'formula', format('%s pagado − %s provisionado antes (D68)', v_paid13, v_prov13));
       v_d13 := case when v_p.d13_mode = 'monthly' then v_d13 + v_settle else v_settle end;
       end if;`,
    ],
    [
      "* coalesce((s.snapshot->>'hours_per_week')::numeric, v_weekly) / v_weekly), 0) into v_pending",
      `* coalesce((s.snapshot->>'hours_per_week')::numeric, v_weekly) / v_weekly), 0),
       coalesce(sum((select sum(l.amount) from public.payroll_lines l
                      where l.slip_id = s.id and l.concept = 'd14_provision')), 0)
       into v_pending, v_prov14`,
    ],
    [
      `if v_pending + v_cur > 0 then v_lines := v_lines || jsonb_build_object('concept', 'd14_accumulated', 'side', 'income',
        'amount', round(v_sbu * (v_pending + v_cur) / c_year_months, 2),`,
      `if v_pending + v_cur > 0 then v_paid14 := round(v_sbu * (v_pending + v_cur) / c_year_months, 2);
       v_lines := v_lines || jsonb_build_object('concept', 'd14_accumulated', 'side', 'income', 'amount', v_paid14,`,
    ],
    [
      "trim_scale(round(v_pending, 4))) end); end if;",
      `trim_scale(round(v_pending, 4))) end);
       v_settle := v_paid14 - v_prov14;
       v_lines := v_lines || jsonb_build_object('concept', 'd14_settlement', 'side', 'employer', 'amount', v_settle,
         'formula', format('%s pagado − %s provisionado antes (D68)', v_paid14, v_prov14));
       v_d14 := case when v_p.d14_mode = 'monthly' then v_d14 + v_settle else v_settle end;
       end if;`,
    ],
    [
      "'amount', round(v_gross / v_pct, 2), 'formula', format('%s / %s', v_gross, trim_scale(v_pct)));",
      `'amount', round(v_gross / v_pct, 2), 'formula', format('%s / %s', v_gross, trim_scale(v_pct)));
       if v_vac_taken > 0 then
         v_lines := v_lines || jsonb_build_object('concept', 'vacation_taken', 'side', 'employer',
           'quantity', v_vac_units, 'amount', v_vac_taken,
           'formula', format('%s × %s días / 30: vacaciones gozadas, salen de la provisión (D68)',
                             v_p.base_salary, trim_scale(v_vac_units)));
       end if;`,
    ],
    [
      "not in ('d13_provision', 'd14_provision', 'reserve_fund_iess')), 0)",
      `not in ('d13_provision', 'd14_provision', 'reserve_fund_iess',
               'd13_settlement', 'd14_settlement', 'vacation_taken')), 0)`,
    ],
    [
      "v_gross + v_d13 + v_d14 + v_fr + v_employer, v_warn, v_block)",
      "v_gross - v_vac_taken + v_d13 + v_d14 + v_fr + v_employer, v_warn, v_block)",
    ],
  ];

  it("la de D68 vino justo después de la v1 de G12 (desde D114 la vigente es la v3)", () => {
    // Cambió con D114 (docs/09; 20261104100000): la v3 suma enero sin
    // retención del IR sobre esta v2, y nomina-confirmada-con-la-ley.test.ts
    // cuida que sea la v2 con ese cambio y nada más.
    const files = migrationFiles.filter((f) =>
      migrationText(f).includes(`create or replace function public.${NAME}(`)
    );
    expect(files.slice(-3)).toEqual([
      V1,
      D68,
      "20261104100000_nomina_confirmada_con_la_ley.sql",
    ]);
  });

  it("es la v1 con los cambios de D68, y nada más", () => {
    expect(code(bodyIn(D68, NAME))).toBe(apply(bodyIn(V1, NAME), CHANGES));
  });

  it("la liquidación va en conceptos propios: el MDT y la liquidación leen d1x_provision como mes por pagar", () => {
    const fn = code(bodyIn(D68, NAME));
    expect(count(fn, "'concept', 'd13_provision'")).toBe(1);
    expect(count(fn, "'concept', 'd14_provision'")).toBe(1);
    expect(fn).toContain("'concept', 'd13_settlement'");
    expect(fn).toContain("'concept', 'd14_settlement'");
  });
});

describe("payroll_slip_month_costs v2 (D68)", () => {
  const NAME = "payroll_slip_month_costs";
  const D54 = "20261029210000_rol_general.sql";

  it("la vigente es la de D68 y lee el rol: cada cifra es la suma de sus líneas", () => {
    expect(lastTwo(NAME)).toEqual([D54, D68]);
    const fn = code(latestFunctionBody(NAME));
    expect(fn).toBe(code(bodyIn(D68, NAME)));
    expect(fn).toContain(
      "returns table (d13 numeric, d14 numeric, reserve_fund numeric, vacation_taken numeric)"
    );
    for (const filter of [
      "l.concept in ('d13_monthly', 'd13_provision', 'd13_settlement')",
      "l.concept in ('d14_monthly', 'd14_provision', 'd14_settlement')",
      "l.concept in ('reserve_fund_monthly', 'reserve_fund_iess')",
      "l.concept = 'vacation_taken'",
    ])
      expect(fn).toContain(filter);
    // La regla de G16b (la doceava parte, lo que queda del costo) ya no está aquí.
    expect(fn).not.toContain("round(v_s.gross / c_year_months, 2)");
    expect(fn).not.toContain("employer_cost");
  });

  it("cambia de forma: se borra antes de crearla otra vez", () => {
    const sql = migrationText(D68);
    const drop = sql.indexOf(
      "drop function if exists public.payroll_slip_month_costs(uuid);"
    );
    expect(drop).toBeGreaterThan(-1);
    expect(drop).toBeLessThan(sql.indexOf(`create or replace function public.${NAME}(`));
  });
});

describe("acct_payroll_target v3 (D68)", () => {
  const NAME = "acct_payroll_target";
  const V2 = "20261029210000_rol_general.sql";
  const CHANGES: [string, string][] = [
    [
      "v_fr numeric; v_check numeric;",
      "v_fr numeric; v_vt numeric; v_rest numeric; v_check numeric;",
    ],
    [
      `select mc.d13, mc.d14, mc.reserve_fund into strict v_d13, v_d14, v_fr
         from public.payroll_slip_month_costs(v_s.id) mc;
       if (v_s.d14_m > 0 and v_d14 <> v_s.d14_m) or (v_s.d14_prov > 0 and v_d14 <> v_s.d14_prov) then`,
      `select mc.d13, mc.d14, mc.reserve_fund, mc.vacation_taken into strict v_d13, v_d14, v_fr, v_vt
         from public.payroll_slip_month_costs(v_s.id) mc;
       v_rest := v_s.employer_cost - (v_s.gross - v_vt) - (v_s.iess_e + v_s.iece + v_s.secap + v_s.vac) - v_d13 - v_fr;
       if v_rest <> v_d14 or v_vt < 0 or v_vt > v_s.gross then`,
    ],
    ["if v_d14 < 0 or v_check <> 0 then", "if v_check <> 0 then"],
    [
      "'payroll_salaries', 'branch_id', v_s.branch_id, 'amt', v_s.gross)",
      "'payroll_salaries', 'branch_id', v_s.branch_id, 'amt', v_s.gross - v_vt)",
    ],
    [
      "'vacation_provision', 'branch_id', v_s.branch_id, 'amt', -v_s.vac)",
      "'vacation_provision', 'branch_id', v_s.branch_id, 'amt', v_vt - v_s.vac)",
    ],
  ];

  it("la vigente es la de D68, y la anterior es la v2 de D54", () => {
    expect(lastTwo(NAME)).toEqual([V2, D68]);
    expect(code(latestFunctionBody(NAME))).toBe(code(bodyIn(D68, NAME)));
  });

  it("es la v2 con la cuarta cifra, la guarda del costo y las dos líneas de las vacaciones, y nada más", () => {
    expect(code(bodyIn(D68, NAME))).toBe(apply(bodyIn(V2, NAME), CHANGES));
  });
});

describe("acct_termination_target v2 (D68)", () => {
  const NAME = "acct_termination_target";
  const V1 = "20261013120000_g16b_asientos_automaticos.sql";

  it("la vigente es la de D68, y la anterior es la v1 de G16b", () => {
    expect(lastTwo(NAME)).toEqual([V1, D68]);
    expect(code(latestFunctionBody(NAME))).toBe(code(bodyIn(D68, NAME)));
  });

  it("cada provisión sale por lo provisionado y la diferencia es gasto", () => {
    const fn = code(bodyIn(D68, NAME));
    for (const line of [
      "'key', 'd13_payable', 'branch_id', v_branch, 'amt', v_prov13)",
      "'key', 'payroll_d13', 'branch_id', v_branch, 'amt', v_sum.d13 - v_prov13)",
      "'key', 'd14_payable', 'branch_id', v_branch, 'amt', v_prov14)",
      "'key', 'payroll_d14', 'branch_id', v_branch, 'amt', v_sum.d14 - v_prov14)",
      "'key', 'vacation_provision', 'branch_id', v_branch, 'amt', v_prov_vac)",
      "'key', 'payroll_vacation', 'branch_id', v_branch, 'amt', v_sum.vac - v_prov_vac)",
    ])
      expect(fn).toContain(line);
    // Las fechas de las líneas se validan antes de usarlas (sin castear a ciegas).
    expect(fn).toContain("min(public.try_date(meta->>'from'))");
    expect(fn).not.toMatch(/meta->>'(from|to)'\)::date/);
    // Solo lo que está en los libros de este RUC: nóminas cerradas del RUC de la salida.
    expect(fn).toContain("r.status = 'closed'");
    expect(fn).toContain(
      "(select b.legal_entity_id from public.branches b where b.id = s.branch_id)) = v_entity"
    );
  });
});

describe("la migración de D68: seguridad", () => {
  const sql = migrationText(D68);
  const FUNCTIONS = [
    "payroll_calculate_slip(uuid, uuid)",
    "payroll_slip_month_costs(uuid)",
    "acct_payroll_target(text)",
    "acct_termination_target(uuid)",
  ];

  it("las cuatro son internas: revoke de public, anon y authenticated, sin grant", () => {
    for (const sig of FUNCTIONS) {
      expect(sql).toContain(
        `revoke all on function public.${sig} from public, anon, authenticated;`
      );
      expect(sql).not.toContain(`grant execute on function public.${sig}`);
      expect(sql).toContain(`comment on function public.${sig} is`);
    }
    expect(count(sql, "security definer")).toBe(4);
    expect(count(sql, "set search_path = public")).toBe(4);
  });
});
