import { describe, expect, it } from "vitest";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";

/**
 * D58 (migración 20261029200000; F-316): anular una compra deshace también
 * su aporte al costo promedio. `inventory_apply` v3 es la v2 con la rama de
 * la salida de una compra con costo, y `void_purchase` v3 es la v2 con el
 * precio de la compra en esa salida, y nada más. Lo que hacen lo prueba
 * `scripts/sql/verificar-anular.sql` §4 y §4b; esto cuida que al copiarlas no
 * cambiara nada más.
 */
const V_NEW = "20261029200000_anular_compra_promedio.sql";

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

/**
 * D117 (4-nov, stock por sucursal; regla de D83): 20261104120000 vuelve a
 * definir las dos funciones sobre estas v3, y su prueba
 * (stock-por-sucursal-sql.test.ts) fija la vigente. Aquí queda el lugar de
 * cada v3 en la cadena: después de la v2 y justo antes de la de D117.
 */
const D117 = "20261104120000_stock_por_sucursal_saldos_y_consumos.sql";

/** Las tres últimas migraciones que definen la función. */
function lastThree(name: string): string[] {
  return migrationFiles
    .filter((f) =>
      migrationText(f).includes(`create or replace function public.${name}(`)
    )
    .slice(-3);
}

describe("inventory_apply v3 (D58, F-316)", () => {
  const NAME = "inventory_apply";
  const V2 = "20261016050000_corregir_y_cortesia.sql";
  const OUT = `else
    v_cost := v_it.avg_cost;
    v_avg := v_it.avg_cost;
  end if;`;
  const BRANCH = `elsif p_kind = 'compra' and nullif(round(p_unit_cost, 4), 0) is not null then
    v_cost := round(p_unit_cost, 4);
    v_avg := case when v_bal > 0
                  then greatest(round((coalesce(v_it.quantity, 0) * v_it.avg_cost + v_qty * v_cost) / v_bal, 4), 0)
                  else v_it.avg_cost end;`;

  it("la v3 es la de la migración nueva, entre la v2 y la v4 de D117", () => {
    expect(lastThree(NAME)).toEqual([V2, V_NEW, D117]);
    expect(code(latestFunctionBody(NAME))).toBe(code(bodyIn(D117, NAME)));
  });

  it("es la v2 con la rama de la compra anulada antes de las demás salidas, y nada más", () => {
    const v2 = code(bodyIn(V2, NAME));
    expect(count(v2, code(OUT))).toBe(1);
    expect(code(bodyIn(V_NEW, NAME))).toBe(
      v2.replace(code(OUT), () => `${code(BRANCH)} ${code(OUT)}`)
    );
  });

  it("como la entrada, un costo nulo o 0 no mueve el promedio, y el promedio tiene piso 0", () => {
    const branch = code(BRANCH);
    expect(branch).toContain("nullif(round(p_unit_cost, 4), 0) is not null");
    expect(branch).toContain("greatest(");
    expect(branch).toContain("case when v_bal > 0");
  });

  it("sigue interna: nadie la ejecuta por la API", () => {
    const sql = migrationText(V_NEW);
    expect(sql).toContain(
      `revoke all on function public.${NAME}(uuid, text, numeric, numeric, uuid, uuid, text, timestamptz) from public, anon, authenticated;`
    );
    expect(sql).not.toMatch(/grant execute on function public\.inventory_apply/);
  });
});

describe("void_purchase v3 (D58, F-316)", () => {
  const NAME = "void_purchase";
  const V2 = "20261027130000_carta_y_gastos_por_permiso.sql";
  const CALL_BEFORE = `v_move := public.inventory_apply(v_p.inventory_item_id, 'compra', -least(v_stock, v_p.quantity), null, null,`;
  const CALL_AFTER = `v_move := public.inventory_apply(v_p.inventory_item_id, 'compra', -least(v_stock, v_p.quantity), v_p.unit_price, null,`;

  it("la v3 es la de la migración nueva, entre la de DR34 y la v4 de D117", () => {
    // D128: la v5 (las compras por paquete) se arma sobre la v4 de D117; que
    // la vigente sea esa lo cuida compras-por-paquete.test.ts.
    const chain = migrationFiles.filter((f) =>
      migrationText(f).includes(`create or replace function public.${NAME}(`)
    );
    const at = chain.indexOf(V_NEW);
    expect(chain.slice(at - 1, at + 2)).toEqual([V2, V_NEW, D117]);
    expect(chain.at(-1)).toBe("20261105120000_compras_por_paquete.sql");
  });

  it("es la v2 con el precio de la compra en la salida del stock, y nada más", () => {
    const v2 = code(bodyIn(V2, NAME));
    expect(count(v2, code(CALL_BEFORE))).toBe(1);
    expect(code(bodyIn(V_NEW, NAME))).toBe(
      v2.replace(code(CALL_BEFORE), () => code(CALL_AFTER))
    );
  });

  it("los permisos no cambian y el comentario dice quién y qué deshace (F-363)", () => {
    const sql = migrationText(V_NEW);
    expect(sql).toContain(
      `revoke all on function public.${NAME}(uuid, text) from public, anon, authenticated;`
    );
    expect(sql).toContain(
      `grant execute on function public.${NAME}(uuid, text) to authenticated;`
    );
    const m =
      /comment on function public\.void_purchase\(uuid, text\) is\s+'([^']*)'/.exec(sql);
    expect(m).not.toBeNull();
    expect(m?.[1]).toMatch(/D58/);
    expect(m?.[1]).toMatch(/inventory\.manage/);
    expect(m?.[1]).not.toMatch(/Solo admin/);
  });
});
