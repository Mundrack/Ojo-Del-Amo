import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import {
  INVENTORY_TABS,
  PRODUCTION_DEFAULT_WEEKS,
  parseProductionPossible,
  productionCoverage,
} from "@/lib/production-possible-pure";
import { buildSectionTabs } from "@/lib/section-tabs-pure";
import es from "@/messages/es.json";
import en from "@/messages/en.json";

/**
 * D48 (F-307, pedido 5a): lo puro de «Producción posible». La cifra la
 * calcula la base y la prueba `scripts/sql/verificar-produccion-posible.sql`;
 * aquí, que la pantalla lea lo que la base devuelve (y trate como fallo lo
 * que no tiene forma, C11), la cobertura de la tarjeta de Finanzas y las
 * pestañas de Inventario.
 */

/** Lo que devolvió la función en el ensayo, §2 de la suite (3 Rack y 1 Hamburguesa). */
const RESPONSE = {
  ok: true,
  weeks: 8,
  sample: {
    from: "2026-09-03",
    to: "2026-10-28",
    portions: 4,
    unavailable_portions: 0,
    fallback_equal_shares: false,
  },
  achievable: { net: 20.0, portions: 4 },
  days_covered: 56.0,
  first_to_run_out: { id: "i1", name: "PRUEBA A8 i1", unit: "u", quantity: 10.0 },
  dishes: [
    {
      id: "m1",
      net: 15.0,
      name: "Rack",
      achievable: 3,
      possible_alone: 3,
      unit_price_net: 5.0,
    },
    {
      id: "m2",
      net: 5.0,
      name: "Hamburguesa",
      achievable: 1,
      possible_alone: 2,
      unit_price_net: 5.0,
    },
  ],
};

describe("la respuesta de inventory_production_possible", () => {
  it("se lee con sus números", () => {
    const p = parseProductionPossible(RESPONSE);
    expect(p).toEqual({
      weeks: 8,
      sample: {
        from: "2026-09-03",
        to: "2026-10-28",
        portions: 4,
        unavailablePortions: 0,
        fallbackEqualShares: false,
      },
      achievable: { portions: 4, net: 20 },
      firstToRunOut: { id: "i1", name: "PRUEBA A8 i1", unit: "u", quantity: 10 },
      daysCovered: 56,
      dishes: [
        {
          id: "m1",
          name: "Rack",
          possibleAlone: 3,
          achievable: 3,
          unitPriceNet: 5,
          net: 15,
        },
        {
          id: "m2",
          name: "Hamburguesa",
          possibleAlone: 2,
          achievable: 1,
          unitPriceNet: 5,
          net: 5,
        },
      ],
    });
  });

  it("sin ventas: partes iguales, sin días y quizá sin insumo que se acabe", () => {
    const p = parseProductionPossible({
      ...RESPONSE,
      sample: { ...RESPONSE.sample, portions: 0, fallback_equal_shares: true },
      days_covered: null,
      first_to_run_out: null,
      dishes: [],
    });
    expect(p?.sample.fallbackEqualShares).toBe(true);
    expect(p?.daysCovered).toBeNull();
    expect(p?.firstToRunOut).toBeNull();
    expect(p?.dishes).toEqual([]);
  });

  it("los números que llegan como texto (numeric de Postgres) también se leen", () => {
    const p = parseProductionPossible({
      ...RESPONSE,
      achievable: { net: "160.85", portions: "42" },
    });
    expect(p?.achievable).toEqual({ portions: 42, net: 160.85 });
  });

  it("un «no» de la base o una respuesta sin forma no se lee (la pantalla avisa)", () => {
    expect(
      parseProductionPossible({ ok: false, error: "forbidden", message: "No" })
    ).toBeNull();
    expect(parseProductionPossible(null)).toBeNull();
    expect(parseProductionPossible({ ...RESPONSE, dishes: "x" })).toBeNull();
    expect(
      parseProductionPossible({ ...RESPONSE, achievable: { net: "x", portions: 4 } })
    ).toBeNull();
    expect(
      parseProductionPossible({
        ...RESPONSE,
        dishes: [{ ...RESPONSE.dishes[0], net: null }],
      })
    ).toBeNull();
    expect(
      parseProductionPossible({ ...RESPONSE, first_to_run_out: { name: "x" } })
    ).toBeNull();
  });
});

describe("la cobertura de la tarjeta de Finanzas (F-307)", () => {
  it("compara la venta alcanzable con los fijos del restaurante más la nómina", () => {
    // La base del dueño el 29-oct: 160,85 frente a 3 320,00 de fijos y sin nómina.
    expect(productionCoverage(160.85, 3320, 0)).toBeCloseTo(0.0484, 4);
    expect(productionCoverage(1000, 600, 400)).toBe(1);
  });

  it("sin costos que cubrir no hay cobertura", () => {
    expect(productionCoverage(50, 0, 0)).toBeNull();
  });
});

describe("las pestañas de Inventario", () => {
  const tabs = (path: string) =>
    buildSectionTabs(INVENTORY_TABS, {
      base: "/admin/inventario",
      path,
      label: (k) => k,
    });

  it("el stock, los movimientos y la producción posible, con su enlace", () => {
    expect(tabs("/admin/inventario").map((t) => [t.key, t.href])).toEqual([
      ["stock", "/admin/inventario"],
      ["movements", "/admin/inventario/movimientos"],
      ["possible", "/admin/inventario/produccion"],
    ]);
  });

  it("en cada pantalla está activa la suya, y solo una", () => {
    for (const [path, key] of [
      ["/admin/inventario", "stock"],
      ["/admin/inventario/movimientos", "movements"],
      ["/admin/inventario/produccion", "possible"],
    ]) {
      expect(
        tabs(path)
          .filter((t) => t.active)
          .map((t) => t.key),
        path
      ).toEqual([key]);
    }
  });

  it("cada pestaña tiene su texto en español e inglés", () => {
    for (const { key } of INVENTORY_TABS) {
      expect(es.admin.inventory.nav[key], key).toBeTruthy();
      expect(en.admin.inventory.nav[key], key).toBeTruthy();
    }
  });

  it("las semanas por defecto son las de la función de la base", () => {
    const sql = readFileSync(
      "supabase/migrations/20261029220000_inventory_production_possible.sql",
      "utf8"
    );
    expect(sql).toContain(
      `inventory_production_possible(p_weeks integer default ${PRODUCTION_DEFAULT_WEEKS})`
    );
    expect(sql).toContain(`c_default_weeks constant int := ${PRODUCTION_DEFAULT_WEEKS};`);
  });
});
