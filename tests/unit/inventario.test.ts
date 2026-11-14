import { describe, expect, it } from "vitest";
import {
  computedMinimums,
  coverageTone,
  effectiveMinimum,
  groupByCategory,
  levelCounts,
  productionRequirements,
  recipesByDish,
  stockLevel,
  type ProductionDish,
  type StockItem,
} from "@/lib/inventory-pure";

/** Reglas del inventario (H31b): una sola copia de los rangos de alerta. */

const item = (over: Partial<StockItem>): StockItem => ({
  id: "i1",
  name: "Papas",
  unit: "kg",
  quantity: 10,
  min_quantity: null,
  category: "verduras",
  ...over,
});
const dish = (over: Partial<ProductionDish>): ProductionDish => ({
  id: "d1",
  name: "Rack de Cordero",
  category: "especialidades",
  target_batch: 0,
  ...over,
});

describe("stockLevel", () => {
  it("usa los rangos de 30 %, 70 % y 100 % del mínimo", () => {
    expect(stockLevel(0, 10)).toBe("empty");
    expect(stockLevel(2, 10)).toBe("critical");
    expect(stockLevel(3, 10)).toBe("low");
    expect(stockLevel(6.9, 10)).toBe("low");
    expect(stockLevel(7, 10)).toBe("warning");
    expect(stockLevel(10, 10)).toBe("ok");
  });

  it("sin mínimo solo importa si está en cero", () => {
    expect(stockLevel(0, null)).toBe("empty");
    expect(stockLevel(0.1, null)).toBe("ok");
    expect(stockLevel(1, 0)).toBe("ok");
  });
});

describe("effectiveMinimum", () => {
  it("toma el mayor entre el manual y el de las recetas", () => {
    expect(effectiveMinimum(10, 6)).toBe(10);
    expect(effectiveMinimum(null, 6)).toBe(6);
    expect(effectiveMinimum(2, 6)).toBe(6);
    expect(effectiveMinimum(null, 0)).toBeNull();
    expect(effectiveMinimum(0, 0)).toBeNull();
  });
});

describe("computedMinimums y recipesByDish", () => {
  const recipes = [
    { menu_item_id: "d1", inventory_item_id: "i1", quantity_needed: 2 },
    { menu_item_id: "d2", inventory_item_id: "i1", quantity_needed: 0.5 },
    { menu_item_id: "d2", inventory_item_id: "i2", quantity_needed: 1 },
    { menu_item_id: "d3", inventory_item_id: "i2", quantity_needed: 4 },
  ];
  const dishes = [
    dish({ id: "d1", target_batch: 3 }),
    dish({ id: "d2", target_batch: 4 }),
    dish({ id: "d3", target_batch: 0 }),
  ];

  it("suma receta × objetivo por insumo y omite los platos sin objetivo", () => {
    const out = computedMinimums(recipes, dishes);
    expect(out.get("i1")).toBe(2 * 3 + 0.5 * 4);
    expect(out.get("i2")).toBe(4);
  });

  it("agrupa las líneas de receta por plato, con su variante y su combo (F-133)", () => {
    const byDish = recipesByDish(recipes);
    expect(Object.keys(byDish)).toEqual(["d1", "d2", "d3"]);
    expect(byDish.d2).toEqual([
      { inventory_item_id: "i1", quantity_needed: 0.5, variant_key: null, combo: false },
      { inventory_item_id: "i2", quantity_needed: 1, variant_key: null, combo: false },
    ]);
  });

  it("el mínimo cuenta solo la receta del plato, no la de sus variantes ni la del combo (F-133)", () => {
    const withParts = [
      ...recipes,
      {
        menu_item_id: "d1",
        inventory_item_id: "i1",
        quantity_needed: 5,
        variant_key: "doble",
      },
      { menu_item_id: "d1", inventory_item_id: "i2", quantity_needed: 7, combo: true },
    ];
    const out = computedMinimums(withParts, dishes);
    expect(out.get("i1")).toBe(2 * 3 + 0.5 * 4);
    expect(out.get("i2")).toBe(4);
  });
});

describe("groupByCategory y levelCounts", () => {
  const items = [
    item({ id: "a", quantity: 0, category: "verduras" }),
    item({ id: "b", quantity: 1, min_quantity: 10, category: null }),
    item({ id: "c", quantity: 5, min_quantity: 10, category: "verduras" }),
    item({ id: "d", quantity: 8, category: "salsas" }),
  ];

  it("agrupa en el orden de llegada y usa «otros» sin categoría", () => {
    const groups = groupByCategory(items);
    expect(Array.from(groups.keys())).toEqual(["verduras", "otros", "salsas"]);
    expect(groups.get("verduras")?.map((i) => i.id)).toEqual(["a", "c"]);
  });

  it("cuenta sin stock, crítico y bajo; el mínimo de las recetas también cuenta", () => {
    expect(levelCounts(items, new Map())).toEqual({ empty: 1, critical: 1, low: 1 });
    // «d» pasa a «ojo» (8 de 10) por el mínimo calculado.
    expect(levelCounts(items, new Map([["d", 10]]))).toEqual({
      empty: 1,
      critical: 1,
      low: 2,
    });
  });
});

describe("productionRequirements y coverageTone", () => {
  const inventory = [item({ id: "i1", quantity: 3 }), item({ id: "i2", quantity: 50 })];

  it("multiplica la receta por el objetivo y ordena de peor a mejor cobertura", () => {
    const rows = productionRequirements(
      {
        d1: { target: 3, recipe: [{ inventory_item_id: "i1", quantity_needed: 2 }] },
        d2: { target: 2, recipe: [{ inventory_item_id: "i2", quantity_needed: 5 }] },
        d3: { target: 0, recipe: [{ inventory_item_id: "i1", quantity_needed: 9 }] },
      },
      inventory
    );
    expect(rows.map((r) => [r.id, r.needed, r.missing])).toEqual([
      ["i1", 6, 3],
      ["i2", 10, 0],
    ]);
    expect(rows[0].coverage).toBe(0.5);
  });

  it("una receta con un insumo que ya no existe queda sin nombre", () => {
    const rows = productionRequirements(
      { d1: { target: 1, recipe: [{ inventory_item_id: "x", quantity_needed: 1 }] } },
      inventory
    );
    expect(rows[0]).toMatchObject({ id: "x", name: null, current: 0, coverage: 0 });
  });

  it("colorea la cobertura", () => {
    expect(coverageTone(1)).toBe("ok");
    expect(coverageTone(0.4)).toBe("warn");
    expect(coverageTone(0)).toBe("danger");
  });
});
