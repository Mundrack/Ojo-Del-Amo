import { describe, expect, it } from "vitest";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";

/**
 * D53 (F-255, migración 20261029130000): `order_status_guard` v6 es la v5
 * (`20261027110000`) con otra condición en la rama 4.4, y nada más. Lo que
 * hace lo prueba `scripts/sql/verificar-reserva-stock.sql` §5; esto cuida que
 * no cambie nada más de una función que cubren tres suites.
 */
const V5 = "20261027110000_orden_global_del_stock.sql";
const V6 = "20261029130000_reserva_descuenta_en_cocina.sql";
const D117 = "20261104120000_stock_por_sucursal_saldos_y_consumos.sql";
const BEFORE = `if new.stock_deferred and new.stock_consumed is null
     and new.status in ('preparando', 'motorizado', 'retirada', 'entregado') then`;
const AFTER = `if new.stock_consumed is null
     and new.status in ('preparando', 'motorizado', 'retirada', 'entregado')
     and (new.stock_deferred
          or (new.order_type = 'reserva' and old.status in ('nueva', 'cancelada'))) then`;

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

describe("order_status_guard v6 (D53, F-255)", () => {
  // D117 (4-nov, stock por sucursal; regla de D83): la v7 es esta v6 con el
  // stock de la sucursal del pedido, y stock-por-sucursal-sql.test.ts fija la
  // vigente. Aquí queda el lugar de la v6 en la cadena.
  it("la v6 es la de la migración nueva, entre la v5 y la v7 de D117", () => {
    const defining = migrationFiles.filter((f) =>
      migrationText(f).includes("create or replace function public.order_status_guard(")
    );
    expect(defining.at(-1)).toBe(D117);
    expect(defining.at(-2)).toBe(V6);
    expect(defining.at(-3)).toBe(V5);
    expect(code(latestFunctionBody("order_status_guard"))).toBe(
      code(bodyIn(D117, "order_status_guard"))
    );
  });

  it("es la v5 con la condición nueva de la rama 4.4, y nada más", () => {
    const v5 = code(bodyIn(V5, "order_status_guard"));
    expect(v5.split(code(BEFORE)).length - 1).toBe(1);
    expect(code(bodyIn(V6, "order_status_guard"))).toBe(
      v5.replace(code(BEFORE), () => code(AFTER))
    );
  });
});
