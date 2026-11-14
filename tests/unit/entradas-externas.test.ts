import { describe, expect, it } from "vitest";
import {
  MAX_RANGE_DAYS,
  parseDateKey,
  parseDateRange,
  parseOrderType,
  parseUuid,
} from "@/lib/validation";
import { rowsOrDegraded } from "@/lib/query-result";
import { RECEIPT_TYPES, receiptExtensionFor } from "@/lib/receipts-pure";
import { specialtyPrice } from "@/lib/specialties-pure";
import {
  firstIncompleteRecipeRow,
  isPositivePrice,
  parseQuantityInput,
} from "@/lib/admin-forms-pure";
import type { MenuItem } from "@/lib/types";
import { latestFunctionBody } from "./migraciones";

/**
 * Regla S11 (docs/00, H06d): toda entrada externa pasa por una función
 * nombrada que devuelve null o el valor por defecto, nunca lanza.
 */
describe("parseUuid (rutas-errores-4, -14)", () => {
  it("acepta un uuid y lo devuelve en minúsculas, como lo guarda Postgres", () => {
    expect(parseUuid("123E4567-E89B-12D3-A456-426614174ABC")).toBe(
      "123e4567-e89b-12d3-a456-426614174abc"
    );
  });
  it("rechaza lo que no es un uuid sin lanzar", () => {
    for (const bad of [
      "abc",
      "",
      null,
      undefined,
      "123e4567-e89b-12d3-a456",
      "x".repeat(36),
    ])
      expect(parseUuid(bad)).toBeNull();
  });
});

describe("parseDateKey y parseDateRange (rutas-errores-3)", () => {
  it("acepta solo fechas reales con la forma YYYY-MM-DD", () => {
    expect(parseDateKey("2026-10-09")).toBe("2026-10-09");
    expect(parseDateKey("2024-02-29")).toBe("2024-02-29");
    for (const bad of ["abc", "2026-13-45", "2026-02-30", "2026-1-9", "09/10/2026", null])
      expect(parseDateKey(bad)).toBeNull();
  });
  it("un rango necesita orden y un tope de días; si no, null y la página cae al mes", () => {
    expect(parseDateRange("2026-10-01", "2026-10-09")).toEqual({
      from: "2026-10-01",
      to: "2026-10-09",
      days: 9,
    });
    expect(parseDateRange("2026-10-09", "2026-10-01")).toBeNull();
    expect(parseDateRange("1900-01-01", "2026-10-09")).toBeNull();
    expect(parseDateRange("abc", "xyz")).toBeNull();
    expect(parseDateRange("2025-01-01", "2026-12-31", MAX_RANGE_DAYS)).toBeNull();
  });
});

describe("parseOrderType (rutas-errores-9)", () => {
  it("un ?tipo= desconocido cae al tipo de la casa", () => {
    expect(parseOrderType("domicilio")).toBe("domicilio");
    expect(parseOrderType("delivery")).toBe("restaurante");
    expect(parseOrderType(null)).toBe("restaurante");
  });
});

describe("rowsOrDegraded (regla C11: fallo ≠ vacío; rutas-errores-7)", () => {
  it("una consulta caída devuelve filas vacías marcadas como degradadas", () => {
    expect(rowsOrDegraded("x", { data: null, error: { message: "boom" } })).toEqual({
      rows: [],
      degraded: true,
    });
  });
  it("una consulta vacía de verdad no está degradada", () => {
    expect(rowsOrDegraded("x", { data: [], error: null })).toEqual({
      rows: [],
      degraded: false,
    });
    expect(rowsOrDegraded("x", { data: [{ id: 1 }], error: null }).rows).toHaveLength(1);
  });
});

describe("comprobante: extensión por tipo MIME (validacion-entradas-8)", () => {
  it("F-174: la ruta la da la base, con la extensión del tipo y no del nombre", () => {
    const body = latestFunctionBody("reserve_receipt_upload");
    for (const mime of RECEIPT_TYPES)
      expect(body).toContain(`when '${mime}' then '${receiptExtensionFor(mime)}'`);
    expect(body).not.toContain("image/gif");
  });
  it("los tipos aceptados y sus extensiones coinciden con la policy del bucket", () => {
    expect(RECEIPT_TYPES).toEqual([
      "image/jpeg",
      "image/png",
      "image/webp",
      "application/pdf",
    ]);
    expect(receiptExtensionFor("image/jpeg")).toBe("jpg");
    expect(receiptExtensionFor("text/plain")).toBeNull();
  });
});

describe("portada: precio de cada especialidad desde la carta (clean-code-1)", () => {
  const item = (
    name: string,
    price: number | null,
    variants: MenuItem["variants"] = null
  ) => ({ id: "x", name, price, variants }) as unknown as MenuItem;
  it("usa el precio real y «desde» cuando hay variantes", () => {
    expect(specialtyPrice([item("Rack de Cordero", 16.5)], "rack de cordero")).toEqual({
      value: 16.5,
      from: false,
    });
    const oveja = item("Oveja Negra", null, [
      { key: "normal", label: "Normal", price: 5.5 },
      { key: "doble", label: "Doble", price: 8 },
    ]);
    expect(specialtyPrice([oveja], "Oveja Negra")).toEqual({ value: 5.5, from: true });
  });
  it("sin el plato en la carta no inventa un precio", () => {
    expect(specialtyPrice([item("Otro", 3)], "Yaguarlocro")).toBeNull();
    expect(specialtyPrice([item("Gratis", 0)], "Gratis")).toBeNull();
  });
});

describe("formularios del panel (validacion-entradas-4, -5, -7)", () => {
  it("el stock escrito a mano no acepta vacío, letras ni negativos", () => {
    expect(parseQuantityInput("12.5")).toBe(12.5);
    expect(parseQuantityInput(" 0 ")).toBe(0);
    for (const bad of ["", "abc", "-1", "1e400"])
      expect(parseQuantityInput(bad)).toBeNull();
  });
  it("un plato o una variante necesitan precio mayor que cero", () => {
    expect(isPositivePrice("16.50")).toBe(true);
    expect(isPositivePrice(5)).toBe(true);
    for (const bad of ["", "0", "-2", "abc", 0]) expect(isPositivePrice(bad)).toBe(false);
  });
  it("una fila de receta a medias no se omite en silencio: se señala", () => {
    expect(
      firstIncompleteRecipeRow([
        { inventory_item_id: "a", quantity_needed: 1 },
        { inventory_item_id: "b", quantity_needed: "" },
      ])
    ).toBe(1);
    expect(
      firstIncompleteRecipeRow([{ inventory_item_id: "", quantity_needed: 2 }])
    ).toBe(0);
    expect(
      firstIncompleteRecipeRow([{ inventory_item_id: "a", quantity_needed: "0.5" }])
    ).toBe(-1);
  });
});
