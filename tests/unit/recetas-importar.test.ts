import { describe, expect, it } from "vitest";
import {
  normalizeName,
  parseCombo,
  parseQuantity,
  parseRecipeCsv,
} from "@/lib/recipes-csv-pure";
import {
  dishesWithoutRecipe,
  exportRecipeCsv,
  planRecipes,
} from "@/lib/recipes-import-pure";

/** El importador de recetas (B10.2, Q-B10.3): CSV del dueño → `set_recipe`. */
const DISHES = [
  {
    id: "d1",
    name: "Piña Lamb",
    active: true,
    targetBatch: 10,
    variants: [
      { key: "normal", label: "Normal" },
      { key: "doble", label: "Doble" },
    ],
    hasCombo: true,
  },
  { id: "d2", name: "Oveja Negra", active: true, targetBatch: 0 },
  { id: "d3", name: "Limonada", active: true, targetBatch: 5 },
  { id: "d4", name: "Plato de temporada", active: false, targetBatch: 0 },
];
const INVENTORY = [
  { id: "i1", name: "Pan brioche", unit: "u" },
  { id: "i2", name: "Carne de cordero", unit: "kg" },
  { id: "i3", name: "Piña", unit: "kg" },
  { id: "i4", name: "Limón", unit: "kg" },
  { id: "i5", name: "Papas", unit: "kg" },
];
/** Lo que trae cada fila de la receta del plato (sin variante ni combo). */
const BASE = { variant_key: null, combo: false, variant: null };

function plan(csv: string) {
  const parsed = parseRecipeCsv(csv);
  expect(parsed.errors).toEqual([]);
  return planRecipes(parsed.rows, DISHES, INVENTORY);
}

describe("El importador de recetas (B10.2)", () => {
  it("compara los nombres sin mayúsculas, tildes ni espacios de más", () => {
    expect(normalizeName("  PIÑA   lamb ")).toBe("pina lamb");
    expect(normalizeName("Limón")).toBe(normalizeName("limon"));
  });

  it("lee «;» de Excel en español o «,», con comillas, BOM y la columna objetivo opcional", () => {
    const semi = parseRecipeCsv(
      '﻿plato;insumo;cantidad\r\n"Piña Lamb";Pan brioche;1\r\n\r\n'
    );
    expect(semi.errors).toEqual([]);
    expect(semi.rows).toEqual([
      {
        line: 2,
        dish: "Piña Lamb",
        ingredient: "Pan brioche",
        quantity: "1",
        target: "",
        variant: "",
        combo: "",
      },
    ]);
    const comma = parseRecipeCsv(
      'Ingrediente,Plato,Cantidad,Objetivo\n"Carne, de cordero",Oveja Negra,"0,2",8'
    );
    expect(comma.rows[0]).toMatchObject({
      dish: "Oveja Negra",
      ingredient: "Carne, de cordero",
      quantity: "0,2",
      target: "8",
    });
    expect(parseRecipeCsv("plato;cantidad\nx;1").errors[0]).toMatch(/insumo/);
  });

  it("acepta coma o punto decimal y rechaza lo que no es mayor que 0", () => {
    expect(parseQuantity("0,2")).toBe(0.2);
    expect(parseQuantity("1.5")).toBe(1.5);
    for (const bad of ["", "0", "-1", "dos"]) expect(parseQuantity(bad)).toBeNull();
  });

  it("arma la receta de cada plato con los ids y el objetivo (o el que ya tenía)", () => {
    const { plans, errors, warnings } = plan(
      "plato;insumo;cantidad;objetivo\npiña lamb;pan brioche;1;12\nPiña Lamb;Carne de cordero;0,18;\nOveja negra;Carne de cordero;0,2;"
    );
    expect(errors).toEqual([]);
    expect(warnings).toEqual([]);
    expect(plans).toEqual([
      {
        menuItemId: "d1",
        dish: "Piña Lamb",
        targetBatch: 12,
        rows: [
          {
            inventory_item_id: "i1",
            quantity_needed: 1,
            ingredient: "Pan brioche",
            unit: "u",
            ...BASE,
          },
          {
            inventory_item_id: "i2",
            quantity_needed: 0.18,
            ingredient: "Carne de cordero",
            unit: "kg",
            ...BASE,
          },
        ],
      },
      {
        menuItemId: "d2",
        dish: "Oveja Negra",
        targetBatch: 0,
        rows: [
          {
            inventory_item_id: "i2",
            quantity_needed: 0.2,
            ingredient: "Carne de cordero",
            unit: "kg",
            ...BASE,
          },
        ],
      },
    ]);
  });

  it("junta los errores: nombre que no existe (con sugerencia), cantidad, repetido y dos objetivos", () => {
    const { errors } = plan(
      [
        "plato;insumo;cantidad;objetivo",
        "Piña;Pan brioche;1;",
        "Oveja Negra;Queso;1;",
        "Oveja Negra;Pan brioche;cero;",
        "Limonada;Limón;0,1;5",
        "Limonada;limon;0,1;5",
        "Piña Lamb;Pan brioche;1;3",
        "Piña Lamb;Piña;0,05;4",
        ";Pan brioche;1;",
      ].join("\n")
    );
    expect(errors).toEqual([
      "Línea 2: no hay un plato «Piña». ¿Quisiste decir «Piña Lamb»?",
      "Línea 3: no hay un insumo «Queso».",
      "Línea 4: la cantidad «cero» no es un número mayor que 0.",
      "Línea 6: «Limón» está dos veces en «Limonada».",
      "Línea 8: «Piña Lamb» tiene dos objetivos distintos (3 y 4).",
      "Línea 9: falta el plato.",
    ]);
  });

  it("un plato sin insumos no se toca; si su objetivo cambió, avisa que no se guarda solo", () => {
    const { plans, warnings } = plan(
      "plato;insumo;cantidad;objetivo\nLimonada;;;9\nOveja Negra;;;0"
    );
    expect(plans).toEqual([]);
    expect(warnings).toEqual([
      "«Limonada»: el objetivo 9 no se guarda sin su receta en el archivo (se queda en 5).",
    ]);
  });

  it("los platos activos sin receta y el CSV de hoy, que se vuelve a importar igual", () => {
    expect(dishesWithoutRecipe(DISHES, new Set(["d1"]))).toEqual([
      "Oveja Negra",
      "Limonada",
    ]);
    const csv = exportRecipeCsv(DISHES, [
      { menuItemId: "d1", ingredient: "Pan brioche", quantity: 1 },
      { menuItemId: "d1", ingredient: "Carne de cordero", quantity: 0.18 },
    ]);
    expect(csv).toBe(
      "plato;insumo;cantidad;objetivo;variante;combo\nPiña Lamb;Pan brioche;1;10;;\nPiña Lamb;Carne de cordero;0,18;10;;\nOveja Negra;;;0;;\nLimonada;;;5;;\n"
    );
    const again = plan(csv);
    expect(again.errors).toEqual([]);
    expect(again.warnings).toEqual([]);
    expect(again.plans.map((p) => [p.dish, p.rows.length, p.targetBatch])).toEqual([
      ["Piña Lamb", 2, 10],
    ]);
  });

  it("F-133: la receta propia de una variante y lo que agrega el combo", () => {
    expect([
      parseCombo("Sí"),
      parseCombo(""),
      parseCombo("no"),
      parseCombo("tal vez"),
    ]).toEqual([true, false, false, null]);
    const { plans, errors } = plan(
      [
        "plato;insumo;cantidad;variante;combo",
        "Piña Lamb;Carne de cordero;0,18;;",
        "Piña Lamb;Carne de cordero;0,36;doble;",
        "Piña Lamb;Papas;0,2;;sí",
      ].join("\n")
    );
    expect(errors).toEqual([]);
    expect(
      plans[0].rows.map((r) => [r.ingredient, r.quantity_needed, r.variant_key, r.combo])
    ).toEqual([
      ["Carne de cordero", 0.18, null, false],
      ["Carne de cordero", 0.36, "doble", false],
      ["Papas", 0.2, null, true],
    ]);
  });

  it("F-133: rechaza una variante ajena, un combo con variante o de un plato sin combo, y la repetida en la misma receta", () => {
    const { errors } = plan(
      [
        "plato;insumo;cantidad;variante;combo",
        "Piña Lamb;Papas;1;Triple;",
        "Piña Lamb;Papas;1;Doble;sí",
        "Oveja Negra;Papas;1;;sí",
        "Piña Lamb;Papas;1;;quizá",
        "Piña Lamb;Papas;1;doble;",
        "Piña Lamb;papas;2;Doble;",
      ].join("\n")
    );
    expect(errors).toEqual([
      "Línea 2: «Triple» no es una variante de «Piña Lamb» (las suyas: «Normal», «Doble»).",
      "Línea 3: lo que agrega el combo es uno solo para «Piña Lamb», sin variante.",
      "Línea 4: «Oveja Negra» no tiene combo.",
      "Línea 5: en «combo» va «sí» o nada, no «quizá».",
      "Línea 7: «Papas» está dos veces en «Piña Lamb».",
    ]);
  });

  it("F-133: el CSV de hoy lleva la variante y el combo, y se vuelve a importar igual", () => {
    const csv = exportRecipeCsv(DISHES.slice(0, 1), [
      {
        menuItemId: "d1",
        ingredient: "Carne de cordero",
        quantity: 0.36,
        variant: "Doble",
      },
      { menuItemId: "d1", ingredient: "Papas", quantity: 0.2, combo: true },
    ]);
    expect(csv).toBe(
      "plato;insumo;cantidad;objetivo;variante;combo\nPiña Lamb;Carne de cordero;0,36;10;Doble;\nPiña Lamb;Papas;0,2;10;;sí\n"
    );
    const again = plan(csv);
    expect(again.errors).toEqual([]);
    expect(again.plans[0].rows.map((r) => [r.variant_key, r.combo])).toEqual([
      ["doble", false],
      [null, true],
    ]);
  });
});
