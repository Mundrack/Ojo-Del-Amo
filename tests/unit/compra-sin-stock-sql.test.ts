import { describe, expect, it } from "vitest";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";

/**
 * D120 (migración 20261104150000): con el inventario perpetuo, solo la
 * compra que sumó al stock entra al inventario de los libros. Lo que hace lo
 * prueba `scripts/sql/verificar-contabilidad.sql` §18 (sin la migración
 * falla en 18a); esto cuida que `acct_purchase_target` v4 sea la v3 de D117
 * con su cambio, y nada más (si partiera de otra versión, desharía en
 * silencio lo que vino después), y que siga siendo interna. D121: al integrar
 * el lote 6, la de D120 se armó sobre la v3 de D117 (que copiaba la misma v2)
 * y esta prueba compara con la v3 en vez de la v2; el cambio de D120 es el
 * mismo.
 */
const NEW = "20261104150000_compra_sin_stock_al_costo.sql";
const V3 = "20261104125000_stock_por_sucursal_lecturas_y_libros.sql";

/** El cuerpo de una función en una migración, hasta su `end $$;`. */
function bodyIn(file: string, name: string): string {
  const sql = migrationText(file);
  const start = sql.lastIndexOf(`create or replace function public.${name}(`);
  if (start < 0) throw new Error(`${file} no define ${name}`);
  const close = "\nend $$;";
  const end = sql.indexOf(close, start);
  if (end < 0) throw new Error(`${file}: ${name} sin su end $$;`);
  return sql.slice(start, end + close.length);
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

describe("D120 · acct_purchase_target v4", () => {
  it("es la vigente y la anterior es la v3 de D117 (D121)", () => {
    const chain = migrationFiles.filter((f) =>
      migrationText(f).includes("create or replace function public.acct_purchase_target(")
    );
    expect(chain.slice(-2)).toEqual([V3, NEW]);
    // latestFunctionBody corta en el primer `revoke`, que en la migración
    // nueva viene justo después del `end $$;`.
    expect(code(latestFunctionBody("acct_purchase_target"))).toBe(
      code(bodyIn(NEW, "acct_purchase_target"))
    );
  });

  it("solo cambia la regla del inventario: la compra tiene que haber sumado al stock", () => {
    const from =
      "when v_method = 'perpetual' and v_p.inventory_item_id is not null then 'food_inventory'";
    const to =
      "when v_method = 'perpetual' and v_p.inventory_item_id is not null and v_p.stock_applied is true then 'food_inventory'";
    const previous = code(bodyIn(V3, "acct_purchase_target"));
    expect(previous.split(from).length - 1).toBe(1);
    expect(code(bodyIn(NEW, "acct_purchase_target"))).toBe(previous.replace(from, to));
  });

  it("sigue siendo interna: sin EXECUTE para public, anon ni authenticated", () => {
    const sql = migrationText(NEW);
    expect(sql).toContain(
      "revoke all on function public.acct_purchase_target(uuid) from public, anon, authenticated;"
    );
    expect(sql).not.toMatch(
      /grant\s+execute\s+on\s+function\s+public\.acct_purchase_target/i
    );
    expect(sql).toMatch(/set search_path = public/);
  });
});
