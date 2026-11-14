import { describe, expect, it } from "vitest";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";

/**
 * D54 (migración 20261029210000; F-298): el gasto del mes de los décimos y
 * los fondos de un rol vive en `payroll_slip_month_costs`, y
 * `acct_payroll_target` v2 es la v1 con esas tres cifras tomadas de ahí, y
 * nada más. Lo que hacen lo prueba `scripts/sql/verificar-rol-general.sql`
 * (con la gemela de la regla) y el ensayo con rollback del 29-oct comparó el
 * asiento de la v1 y la v2 en doce nóminas: el mismo texto. Esto cuida que al
 * copiar la v1 no cambiara nada más y que lo interno siga sin EXECUTE.
 */
const V_NEW = "20261029210000_rol_general.sql";
const V1 = "20261013120000_g16b_asientos_automaticos.sql";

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

/** Las migraciones que definen la función. */
function definedIn(name: string): string[] {
  return migrationFiles.filter((f) =>
    migrationText(f).includes(`create or replace function public.${name}(`)
  );
}

describe("acct_payroll_target v2 (D54, F-298)", () => {
  const NAME = "acct_payroll_target";
  const RULE = `v_d13 := case when v_s.d13_m > 0 then v_s.d13_m when v_s.d13_prov > 0 then v_s.d13_prov
                    else round(v_s.gross / c_year_months, 2) end;
      v_fr := v_s.rf_m + v_s.rf_iess;
      v_emp := v_s.iess_e + v_s.iece + v_s.secap + v_s.vac;
      v_d14 := v_s.employer_cost - v_s.gross - v_emp - v_d13 - v_fr;`;
  const CALL = `select mc.d13, mc.d14, mc.reserve_fund into strict v_d13, v_d14, v_fr
        from public.payroll_slip_month_costs(v_s.id) mc;`;
  const UNUSED = [`c_year_months constant int := 12;`, `v_emp numeric;`];

  it("la v2 es la de la migración de D54, y la anterior es la v1 de G16b", () => {
    // D68 (docs/09; migración 20261029270000): la v3 lee también las
    // vacaciones gozadas; que sea la v2 con eso y nada más lo cuida
    // provisiones-de-nomina.test.ts. Antes: [V1, V_NEW] y la vigente, la v2.
    expect(definedIn(NAME)).toEqual([
      V1,
      V_NEW,
      "20261029270000_provisiones_de_nomina.sql",
    ]);
    expect(code(latestFunctionBody(NAME))).not.toBe(code(bodyIn(V_NEW, NAME)));
  });

  it("es la v1 con las tres cifras de payroll_slip_month_costs (sin sus dos variables), y nada más", () => {
    const v1 = code(bodyIn(V1, NAME));
    expect(count(v1, code(RULE))).toBe(1);
    let expected = v1.replace(code(RULE), () => code(CALL));
    for (const line of UNUSED) {
      expect(count(expected, `${line} `)).toBe(1);
      expected = expected.replace(`${line} `, "");
    }
    expect(code(bodyIn(V_NEW, NAME))).toBe(expected);
  });

  it("payroll_slip_month_costs tiene la regla que estaba en la v1", () => {
    const fn = code(bodyIn(V_NEW, "payroll_slip_month_costs"));
    expect(fn).toContain(
      code(`d13 := case when v_s.d13_m > 0 then v_s.d13_m when v_s.d13_prov > 0 then v_s.d13_prov
              else round(v_s.gross / c_year_months, 2) end;`)
    );
    expect(fn).toContain(code(`reserve_fund := v_s.rf_m + v_s.rf_iess;`));
    expect(fn).toContain(
      code(
        `d14 := v_s.employer_cost - v_s.gross - (v_s.iess_e + v_s.iece + v_s.secap + v_s.vac) - d13 - reserve_fund;`
      )
    );
    expect(fn).toContain("c_year_months constant int := 12;");
  });

  it("las dos siguen internas y la del rol general es solo para authenticated", () => {
    const sql = migrationText(V_NEW);
    for (const sig of ["payroll_slip_month_costs(uuid)", "acct_payroll_target(text)"]) {
      expect(sql).toContain(
        `revoke all on function public.${sig} from public, anon, authenticated;`
      );
      expect(sql).not.toContain(`grant execute on function public.${sig}`);
    }
    expect(sql).toContain(
      "revoke all on function public.payroll_run_export(jsonb) from public, anon, authenticated;"
    );
    expect(sql).toContain(
      "grant execute on function public.payroll_run_export(jsonb) to authenticated;"
    );
    expect(count(sql, "security definer")).toBe(3);
    expect(count(sql, "set search_path = public")).toBe(3);
  });
});

describe("payroll_run_export (D54)", () => {
  const fn = code(bodyIn(V_NEW, "payroll_run_export"));

  it("el motivo es de 5 a 200 caracteres, como el archivo de una declaración", () => {
    expect(fn).toContain("c_reason_min constant int := 5;");
    expect(fn).toContain("c_reason_max constant int := 200;");
    expect(fn).toContain("v_reason text := btrim(coalesce(p->>'reason', ''));");
  });

  it("valida antes de leer, con la guardia de lectura de nómina, y anota sin datos personales", () => {
    expect(fn).toContain("v_guard jsonb := public.payroll_read_guard();");
    expect(fn).toContain("public.try_uuid(p->>'run_id')");
    expect(fn).toContain(
      code(`perform public.log_audit('payroll.run.exported', 'payroll_run', v_run.id::text,
    jsonb_build_object('period', v_run.period, 'status', v_run.status, 'reason', v_reason,
                       'slips', jsonb_array_length(v_slips)));`)
    );
    // La guardia, la nómina, el motivo y «vieja» van antes de la bitácora.
    const audit = fn.indexOf("log_audit(");
    for (const step of [
      "v_guard is not null",
      "'not_found'",
      "'invalid_input'",
      "'invalid_state'",
    ])
      expect(fn.indexOf(step), step).toBeLessThan(audit);
  });
});
