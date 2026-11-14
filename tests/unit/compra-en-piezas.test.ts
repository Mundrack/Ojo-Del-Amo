import { describe, expect, it } from "vitest";
import { UNITS } from "@/lib/purchase-catalog";
import { latestFunctionBody } from "./migraciones";

/**
 * D109 (hallazgo 55 de la revisión visual del 3-nov): la compra sugerida de
 * lo que se cuenta por piezas es entera y hacia arriba
 * (`inventory_coverage_rows` v4, 20261103120000). El cálculo lo prueba
 * `scripts/sql/verificar-compra-en-piezas.sql`; aquí, que la lista de la base
 * son las unidades de conteo del catálogo de compras.
 */
describe("La compra sugerida de lo que se cuenta por piezas es entera (D109)", () => {
  const body = latestFunctionBody("inventory_coverage_rows");
  const pieces = /when i\.unit in \(([^)]*)\)\s+then ceil\(round\(n\.need, 3\)\)/.exec(
    body
  );

  it("la base redondea hacia arriba las unidades de conteo del catálogo de compras", () => {
    expect(pieces, "inventory_coverage_rows v4").not.toBeNull();
    const units = (pieces?.[1] ?? "").split(",").map((u) => u.trim().replace(/'/g, ""));
    expect(units).toEqual(["unidad", "botella", "paquete", "docena"]);
    for (const unit of units) expect(UNITS).toContain(unit);
    for (const measure of ["kg", "g", "litro", "ml"])
      expect(units).not.toContain(measure);
    // Lo demás sigue con tres decimales.
    expect(body).toMatch(/else round\(n\.need, 3\)/);
  });
});
