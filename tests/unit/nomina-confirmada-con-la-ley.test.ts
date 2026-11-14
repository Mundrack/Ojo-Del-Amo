import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";
import { KIND_LABELS } from "@/supabase/functions/compliance-reminders/text";

/**
 * La nómina confirmada con la ley (frente del 4-nov-2026; D114 y D115). Cada
 * función de las migraciones 20261104100000 y 20261104105000 es la versión
 * anterior con su cambio, y nada más. Lo que hacen lo prueba
 * `scripts/sql/verificar-nomina-revision.sql` §8 a §14 (sin las migraciones
 * falla, y también con los mutantes de D114); esto cuida que al copiarlas no
 * cambiara nada más (D83: una copia de otra versión desharía en silencio lo
 * que vino después) y que sigan internas.
 */
const D114 = "20261104100000_nomina_confirmada_con_la_ley.sql";
const D115 = "20261104105000_formulario_107_de_salida.sql";
const D68 = "20261029270000_provisiones_de_nomina.sql";
const CALENDARIO = "20261029258000_plazo_salario_digno_en_el_calendario.sql";
const G09 = "20261013030000_g09_ficha_del_empleado.sql";
const G11 = "20261013050000_g11_horarios_y_novedades.sql";
const G13 = "20261013070000_g13_liquidaciones_vacaciones_utilidades.sql";
const G14A = "20261013080000_g14a_calendario_y_declaraciones.sql";
const IR_Y_JORNADA = "20261027610000_nomina_tabla_ir_y_jornada.sql";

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

/** La vigente es la de `file` y la anterior, la de `previous`. */
function expectLatest(file: string, name: string, previous: string) {
  const files = migrationFiles.filter((f) =>
    migrationText(f).includes(`create or replace function public.${name}(`)
  );
  expect(files.slice(-2)).toEqual([previous, file]);
  expect(code(latestFunctionBody(name))).toBe(code(bodyIn(file, name)));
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

describe("D114: el IR de enero (RLRTI art. 104)", () => {
  it("payroll_calculate_slip v3 es la v2 de D68 con enero sin retención y lo presunto sin enero, y nada más", () => {
    expectLatest(D114, "payroll_calculate_slip", D68);
    expectSameBut(D114, "payroll_calculate_slip", D68, [
      [
        "v_settle numeric; begin",
        `v_settle numeric; c_untaxed_month constant int := 1; v_jan_worked int := 0; v_jan_before int := 0; begin`,
      ],
      [
        `v_amt := v_p.base_salary
           + case when v_p.contract_type in ('eventual', 'ocasional')
                  then round(v_sbu * v_factor * public.legal_num('temporary_contract_surcharge_pct', v_from) / 100, 2)
                  else 0 end;`,
        "v_amt := public.payroll_monthly_remuneration(p_employee, v_from);",
      ],
      [
        "v_worked_m := v_prev_n + v_before + 1 + v_future;",
        `v_worked_m := v_prev_n + v_before + 1 + v_future;
         if v_first_m = c_untaxed_month then
           v_jan_worked := 1;
           if v_before > 0 and not exists (
                select 1 from public.payroll_slips s join public.payroll_runs r on r.id = s.run_id
                 where s.employee_id = p_employee and r.status = 'closed'
                   and r.period = date_trunc('year', v_from::timestamp)::date) then
             v_jan_before := 1;
           end if;
         end if;`,
      ],
      [
        `if v_before > 0 and v_worked_m > 0 then
           v_presumed := round(greatest(0, v_due_rec - v_ir_withheld) * v_before / v_worked_m, 2);
         end if;`,
        `if v_before > v_jan_before and v_worked_m > v_jan_worked then
           v_presumed := round(greatest(0, v_due_rec - v_ir_withheld) * (v_before - v_jan_before)
                               / (v_worked_m - v_jan_worked), 2);
         end if;`,
      ],
      [
        `v_warn := v_warn || to_jsonb('El impuesto a la renta lo retiene el otro empleador (paga más): aquí no se retiene.'::text);
         else`,
        `v_warn := v_warn || to_jsonb('El impuesto a la renta lo retiene el otro empleador (paga más): aquí no se retiene.'::text);
         elsif extract(month from v_from) = c_untaxed_month then
           if v_due > v_withheld then
             v_warn := v_warn || to_jsonb(case when v_leaving
               then 'Sale en enero: el impuesto a la renta no se retiene en enero (RLRTI art. 104); lo que corresponda va en su formulario 107.'
               else 'Enero no lleva retención del impuesto a la renta (RLRTI art. 104): el impuesto del año se reparte desde febrero.' end);
           end if;
         else`,
      ],
    ]);
  });

  it("payroll_monthly_remuneration es la regla que la v2 tenía escrita para el IR (sueldo más el recargo del eventual)", () => {
    const fn = code(bodyIn(D114, "payroll_monthly_remuneration"));
    expect(fn).toContain(
      "select p.base_salary + case when p.contract_type in ('eventual', 'ocasional')"
    );
    expect(fn).toContain(
      "round(public.legal_num('sbu', p_on) * (p.hours_per_week / public.legal_num('weekly_hours', p_on)) * public.legal_num('temporary_contract_surcharge_pct', p_on) / 100, 2)"
    );
    // Una sola copia de la regla: la v3 de G12 y la salida la llaman.
    expect(code(bodyIn(D114, "payroll_calculate_slip"))).not.toContain(
      "* public.legal_num('temporary_contract_surcharge_pct', v_from) / 100, 2) else 0 end"
    );
    expect(code(bodyIn(D114, "termination_compute"))).toContain(
      "v_month_r := public.payroll_monthly_remuneration(p_employee, p_on);"
    );
  });
});

describe("D114: las cargas, la protección, la salida y las novedades", () => {
  it("employee_dependents_count v2 cuenta al hijo por el año en que cumple 21 (RLRTI art. 34), y nada más", () => {
    expectLatest(D114, "employee_dependents_count", G09);
    expectSameBut(D114, "employee_dependents_count", G09, [
      [
        "and (d.disability or public.age_on(d.birth_date, p_on) <= 21))",
        `and (d.disability
              or extract(year from p_on)::int - extract(year from d.birth_date)::int <= 21))`,
      ],
    ]);
  });

  it("employee_protected_status v2 suma a quien mantiene a una persona con discapacidad (LOPD art. 56), y nada más", () => {
    expectLatest(D114, "employee_protected_status", G13);
    expectSameBut(D114, "employee_protected_status", G13, [
      [
        "from public.employee_sensitive s where s.employee_id = p_employee), false);",
        `from public.employee_sensitive s where s.employee_id = p_employee), false)
         or exists (select 1 from public.employee_dependents d
                     where d.employee_id = p_employee and d.disability);`,
      ],
    ]);
  });

  it("termination_compute v3 toma la última mejor remuneración (precedente de la Corte Nacional), y nada más", () => {
    expectLatest(D114, "termination_compute", IR_Y_JORNADA);
    expectSameBut(D114, "termination_compute", IR_Y_JORNADA, [
      ["v_closed text; begin", "v_closed text; v_month_r numeric; begin"],
      [
        "v_r := coalesce(v_r, v_p.base_salary);",
        `v_month_r := public.payroll_monthly_remuneration(p_employee, p_on);
         if v_r is not null and v_month_r > v_r then
           v_notes := v_notes || to_jsonb(format(
             'Remuneración de referencia: la del mes de la salida (%s), mayor que la del último mes completo con rol (%s): la última mejor remuneración (Corte Nacional, triple reiteración n.º 2, RO Supl. 745, 17-feb-2025).',
             v_month_r, v_r));
           v_r_source := 'record';
         end if;
         v_r := greatest(v_r, v_month_r);`,
      ],
    ]);
  });

  it("save_employee_leave v2 avisa del tiempo de espera del IESS (LSS art. 107) sin bloquear, y nada más", () => {
    expectLatest(D114, "save_employee_leave", G11);
    expectSameBut(D114, "save_employee_leave", G11, [
      [
        "v_warn jsonb := '[]'::jsonb; begin",
        "v_warn jsonb := '[]'::jsonb; v_since date; v_wait int; begin",
      ],
      [
        "v_sick := public.legal_num('sick_employer_days', v_from)::int;",
        `if (v_kind = 'enfermedad' and v_paid = 'iess') or (v_kind = 'maternidad' and coalesce(v_pct, 0) < 100) then
           select ep.iess_affiliated_on into v_since from public.employee_payroll ep where ep.employee_id = v_emp.id;
           v_since := greatest(v_emp.hired_on, coalesce(v_since, v_emp.hired_on));
           v_wait := public.legal_num(case v_kind when 'enfermedad' then 'iess_sick_waiting_months'
                                                  else 'iess_maternity_waiting_months' end, v_from)::int;
           if v_from < (v_since + make_interval(months => v_wait))::date then
             v_warn := v_warn || to_jsonb(case v_kind
               when 'enfermedad' then format(
                 'Empieza antes de %s meses de aportes al IESS en este trabajo: si no suma %s aportes mensuales seguidos (con los de empleadores anteriores), el IESS no paga el subsidio y el empleador paga el %s %% de la remuneración, hasta %s meses al año (LSS arts. 106 y 107; CT art. 42 num. 19). En ese caso, regístrala como «Mixto» con %s %%.',
                 v_wait, v_wait, trim_scale(public.legal_num('sick_uninsured_employer_pct', v_from)),
                 trim_scale(public.legal_num('sick_uninsured_max_months', v_from)),
                 trim_scale(public.legal_num('sick_uninsured_employer_pct', v_from)))
               else format(
                 'Empieza antes de %s meses de aportes al IESS en este trabajo: si no suma %s aportes mensuales seguidos antes del parto (con los de empleadores anteriores), el IESS no paga el subsidio y el empleador paga la remuneración completa (LSS arts. 106 y 107; CT art. 153). En ese caso, regístrala con 100 %% para el empleador.',
                 v_wait, v_wait) end);
           end if;
         end if;
         v_sick := public.legal_num('sick_employer_days', v_from)::int;`,
      ],
    ]);
  });

  it("los parámetros nuevos nacen con su ley y la cita anterior queda guardada", () => {
    const sql = migrationText(D114);
    for (const key of [
      "iess_sick_waiting_months",
      "iess_maternity_waiting_months",
      "sick_uninsured_employer_pct",
      "sick_uninsured_max_months",
    ])
      expect(sql).toContain(`('${key}', `);
    // Las citas se corrigen solo si siguen siendo las sembradas (no pisan la consola).
    expect(sql).toContain("and legal_basis = v_c.old_basis;");
    expect(sql).toContain("'D114 (4-nov-2026): cita corregida; antes «'");
    // El 30 de abril reemplaza a la versión del mismo día, sin borrarla.
    expect(sql).toContain(`'["2026-01-02", "2026-04-30", "2026-06-26", "2026-11-20"]'`);
    expect(sql).toMatch(/set status = 'superseded'/);
    expect(sql).not.toMatch(/delete from public\.legal_parameter_versions/);
  });
});

describe("D115: el formulario 107 de quien sale (RLRTI art. 96)", () => {
  it("compliance_dates v3 suma la clase con sri_107_exit_days, sin traslado, y nada más", () => {
    expectLatest(D115, "compliance_dates", CALENDARIO);
    expectSameBut(D115, "compliance_dates", CALENDARIO, [
      [
        "'decimos_request_hire', 'liquidation_payment') then",
        "'decimos_request_hire', 'liquidation_payment', 'sri_107_exit') then",
      ],
      [
        `v_param := 'liquidation_payment_days';
         v_nominal := v_start + public.legal_num(v_param, v_on)::int;
         else`,
        `v_param := 'liquidation_payment_days';
         v_nominal := v_start + public.legal_num(v_param, v_on)::int;
         elsif p_kind = 'sri_107_exit' then
           v_param := 'sri_107_exit_days';
           v_nominal := v_start + public.legal_num(v_param, v_on)::int;
         else`,
      ],
    ]);
  });

  it("compliance_employee_sync v2 la suma a cada salida (no a los traslados), y nada más", () => {
    expectLatest(D115, "compliance_employee_sync", G14A);
    expectSameBut(D115, "compliance_employee_sync", G14A, [
      [
        "c_exit_kinds constant text[] := array['iess_exit', 'mdt_finiquito', 'liquidation_payment'];",
        "c_exit_kinds constant text[] := array['iess_exit', 'mdt_finiquito', 'liquidation_payment', 'sri_107_exit'];",
      ],
    ]);
  });

  it("la clase nace en el catálogo, del SRI y de un evento, con su nombre en el correo y en el panel", () => {
    const sql = migrationText(D115);
    expect(sql).toMatch(
      /insert into public\.compliance_kinds \(code, authority, recurrence, receipt, has_filing, legal_basis, sort_order\) values\n {2}\('sri_107_exit', 'sri', 'event', 'optional', false,/
    );
    const es = JSON.parse(readFileSync("messages/es.json", "utf8"));
    expect(KIND_LABELS.sri_107_exit).toBe(es.admin.hr.filings.kinds.sri_107_exit);
  });
});

describe("D114 y D115: seguridad", () => {
  const INTERNAL: [string, string][] = [
    [D114, "payroll_monthly_remuneration(uuid, date)"],
    [D114, "payroll_calculate_slip(uuid, uuid)"],
    [D114, "employee_dependents_count(uuid, text, date)"],
    [D114, "employee_protected_status(uuid)"],
    [D114, "termination_compute(uuid, date, text, jsonb)"],
    [D115, "compliance_dates(text, uuid, text, date, text)"],
    [D115, "compliance_employee_sync(uuid)"],
  ];

  it("las internas: revoke de public, anon y authenticated, sin grant, con su comentario", () => {
    for (const [file, sig] of INTERNAL) {
      const sql = migrationText(file);
      expect(sql).toContain(
        `revoke all on function public.${sig} from public, anon, authenticated;`
      );
      expect(sql).not.toContain(`grant execute on function public.${sig}`);
      expect(sql).toContain(`comment on function public.${sig} is`);
    }
  });

  it("save_employee_leave sigue siendo la RPC de RRHH: revocada a todos y otorgada solo a authenticated", () => {
    const sql = migrationText(D114);
    expect(sql).toContain(
      "revoke all on function public.save_employee_leave(jsonb) from public, anon, authenticated;"
    );
    expect(sql).toContain(
      "grant execute on function public.save_employee_leave(jsonb) to authenticated;"
    );
    expect(count(sql, "grant execute")).toBe(1);
    expect(migrationText(D115)).not.toMatch(/grant execute/);
  });

  it("cada función fija search_path y es security definer", () => {
    expect(count(migrationText(D114), "security definer")).toBe(6);
    expect(count(migrationText(D114), "set search_path = public")).toBe(6);
    expect(count(migrationText(D115), "security definer")).toBe(2);
    expect(count(migrationText(D115), "set search_path = public")).toBe(2);
  });
});
