import { describe, expect, it } from "vitest";
import { AUDIT_ACTIONS } from "@/lib/audit-actions-pure";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";

/**
 * D60 (migración 20261029190000; F-315): la bitácora decide «hogar» por el
 * registro. `end_expense` v3, `set_expense_category` v2, `audit_action_area`
 * v2 y `audit_log_list` v5 son la versión anterior con su cambio, y nada más.
 * Lo que hacen lo prueba `scripts/sql/verificar-bitacora-por-area.sql` §6;
 * esto cuida que al copiarlas no cambiara nada más.
 */
const V_NEW = "20261029190000_bitacora_hogar_por_registro.sql";
const GASTOS = "20261027130000_carta_y_gastos_por_permiso.sql";
const RUBROS = "20261027630000_finanzas_decisiones.sql";
const AREAS = "20261027270000_bitacora_por_area.sql";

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

/** Las migraciones que definen la función, en orden. */
function definitions(name: string): string[] {
  return migrationFiles.filter((f) =>
    migrationText(f).includes(`create or replace function public.${name}(`)
  );
}

/** Las dos últimas migraciones que definen la función. */
function lastTwo(name: string): string[] {
  return definitions(name).slice(-2);
}

/**
 * D91 (F-324): «Gastos, Inventario y Activos» vuelve a definir `end_expense`
 * después, con el último día contra los meses que Contabilidad cerró; su v4
 * se arma sobre esta v3 y la cuida `gastos-inventario-sql.test.ts`.
 */
const D91 = "20261030040000_gastos_inventario_reglas.sql";

/** La v nueva es la anterior con estos reemplazos (cada «antes», una sola vez). */
function expectSameBut(name: string, previous: string, swaps: [string, string][]) {
  const before = code(bodyIn(previous, name));
  let expected = before;
  for (const [from, to] of swaps) {
    expect(count(before, code(from)), from).toBe(1);
    expected = expected.replace(code(from), () => code(to));
  }
  expect(code(bodyIn(V_NEW, name))).toBe(expected);
}

describe("end_expense v3 (D60, F-315)", () => {
  // Cambia por D91 con la regla de D83 (docs/09): cuando otro arreglo vuelve a
  // definir la función, esta prueba fija el lugar de la v3 en la cadena (la
  // anterior, la suya y la siguiente) y la vigente la cuida la del último.
  // Antes pedía que la v3 fuera la vigente.
  it("va justo después de la de DR34 y antes de la de D91 (D83)", () => {
    const chain = definitions("end_expense");
    const at = chain.indexOf(V_NEW);
    expect(at, `${V_NEW} no define end_expense`).toBeGreaterThan(0);
    expect(chain.slice(at - 1, at + 2)).toEqual([GASTOS, V_NEW, D91]);
  });

  it("es la v2 con el scope en el detalle de expenses.ended, y nada más", () => {
    expectSameBut("end_expense", GASTOS, [
      [
        "'from', v_e.end_date, 'to', p_last_day));",
        "'scope', v_e.scope, 'from', v_e.end_date, 'to', p_last_day));",
      ],
    ]);
  });
});

describe("set_expense_category v2 (D60, F-315)", () => {
  it("la vigente es la nueva y la anterior es la de F-214", () => {
    expect(lastTwo("set_expense_category")).toEqual([RUBROS, V_NEW]);
    expect(code(latestFunctionBody("set_expense_category"))).toBe(
      code(bodyIn(V_NEW, "set_expense_category"))
    );
  });

  it("es la v1 con la acción en plural, sobre expenses y con el scope, y nada más", () => {
    expectSameBut("set_expense_category", RUBROS, [
      [
        `perform public.log_audit('expense.category_changed', 'expense', v_e.id::text,
    jsonb_build_object('from', v_e.category, 'to', v_category));`,
        `perform public.log_audit('expenses.category_changed', 'expenses', v_e.id::text,
    jsonb_build_object('from', v_e.category, 'to', v_category, 'scope', v_e.scope));`,
      ],
    ]);
  });

  it("la acción nueva tiene su texto en la bitácora (AUDIT_ACTIONS)", () => {
    expect(AUDIT_ACTIONS as readonly string[]).toContain("expenses.category_changed");
  });
});

describe("audit_action_area v2 (D60)", () => {
  it("es la v1 con las filas viejas en singular en finanzas, y nada más", () => {
    expect(lastTwo("audit_action_area")).toEqual([AREAS, V_NEW]);
    expectSameBut("audit_action_area", AREAS, [
      [
        "when 'expenses' then 'finance'",
        "when 'expenses' then 'finance' when 'expense' then 'finance'",
      ],
    ]);
  });
});

describe("audit_log_list v5 (D60, F-315)", () => {
  const BEFORE = `and coalesce(a.detail->>'scope', a.detail->'row'->>'scope', '') <> 'hogar'))`;
  const AFTER = `and coalesce(a.detail->>'scope', a.detail->'row'->>'scope', '') <> 'hogar'
                and not exists (select 1 from public.expenses e
                                 where a.target_type in ('expenses', 'expense')
                                   and e.id = public.try_uuid(a.target_id)
                                   and e.scope = 'hogar')
                and not exists (select 1 from public.purchases pu
                                 where a.target_type in ('purchases', 'purchase')
                                   and pu.id = public.try_uuid(a.target_id)
                                   and pu.scope = 'hogar')))`;

  it("la vigente es la nueva y la anterior es la de B9.3", () => {
    expect(lastTwo("audit_log_list")).toEqual([AREAS, V_NEW]);
    expect(code(latestFunctionBody("audit_log_list"))).toBe(
      code(bodyIn(V_NEW, "audit_log_list"))
    );
  });

  it("es la v4 con el gasto o la compra del destino en la condición del hogar, y nada más", () => {
    expectSameBut("audit_log_list", AREAS, [[BEFORE, AFTER]]);
  });
});

describe("permisos y comentarios (F-363)", () => {
  const sql = migrationText(V_NEW);

  it("los permisos no cambian: revoke de public, anon y authenticated, y grant solo a quien la usa", () => {
    for (const fn of [
      "end_expense(uuid, date)",
      "set_expense_category(jsonb)",
      "audit_log_list(jsonb)",
    ]) {
      expect(sql).toContain(
        `revoke all on function public.${fn} from public, anon, authenticated;`
      );
      expect(sql).toContain(`grant execute on function public.${fn} to authenticated;`);
    }
    expect(sql).toContain(
      "revoke all on function public.audit_action_area(text) from public, anon, authenticated;"
    );
    expect(sql).not.toMatch(/grant execute on function public\.audit_action_area/);
  });

  it("los comentarios de terminar y anular ya no dicen «Solo admin»", () => {
    for (const fn of [
      "end_expense(uuid, date)",
      "void_expense(uuid, text)",
      "void_purchase(uuid, text)",
    ]) {
      const m = new RegExp(
        `comment on function public\\.${fn.replace(/[().]/g, "\\$&")} is\\s+'([^']*)'`
      ).exec(sql);
      expect(m, fn).not.toBeNull();
      expect(m?.[1], fn).not.toMatch(/Solo admin/);
      expect(m?.[1], fn).toMatch(/expenses\.manage/);
    }
  });
});
