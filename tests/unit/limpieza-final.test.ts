import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { DEMO_CLIENT_REF_PREFIX } from "@/lib/demo/rng";

/**
 * B10.3 (F-53): la limpieza final solo borra con la palabra que escribe el
 * dueño. Lo demás (el lote exacto, los conteos y lo que queda) lo prueba
 * `verificar-limpieza-final.sql` con filas sintéticas.
 */
const sql = readFileSync("scripts/sql/limpieza-final.sql", "utf8");

describe("la limpieza final (B10.3)", () => {
  // F-18 (docs/41): «quitar de la base la exención de la semilla R37 y
  // retirar su sembrador; B5 (demo:operacion) la reemplaza». Antes la
  // limpieza reconocía la semilla por las marcas de lib/demo (la rama B); su
  // marca la puede poner cualquiera al crear un pedido, y ese pedido se
  // factura: borrarlo dejaría huérfana una factura real y devolvería stock.
  it("ya no borra por la marca ni por la nota de la semilla R37 (F-18)", () => {
    expect(sql).not.toContain("semilla_r37");
    expect(sql).not.toContain(DEMO_CLIENT_REF_PREFIX);
    expect(sql).not.toContain("npm run demo:borrar");
  });

  it("borra solo con LIMPIAR y compara los conteos con el lote", () => {
    expect(sql).toContain("c_palabra constant text := 'LIMPIAR'");
    expect(sql).toContain("Los conteos no coinciden con el lote");
  });

  it("los pedidos de la prueba de domicilio, solo si se llaman así", () => {
    expect(sql).toContain("o.customer_name like 'PRUEBA Claude · domicilio %'");
    expect(sql).toContain("d.alias = 'PRUEBA Claude · motorizado'");
  });
});
