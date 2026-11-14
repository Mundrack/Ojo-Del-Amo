import { describe, expect, it } from "vitest";
import {
  componentAbilities,
  effectiveAllergens,
  modifiersKey,
  modifiersPrice,
  sanitizeModifiers,
  setExtra,
  sortedModifiers,
  toggleAdd,
  toggleRemove,
  toOrderModifiers,
  type MenuComponent,
} from "@/lib/customization-pure";
import {
  draftsToPayload,
  emptyComponentDraft,
  firstInvalidComponent,
} from "@/lib/customization-drafts-pure";
import { pickerUnitPrice } from "@/lib/order-flow-pure";
import type { Allergen } from "@/lib/types";

/**
 * Personalización por ingredientes (H28): lo puro del selector y del
 * editor. El precio y el stock reales los fija create_order
 * (scripts/sql/verificar-personalizacion.sql).
 */
const component = (over: Partial<MenuComponent>): MenuComponent => ({
  id: "c-1",
  name: "Lechuga",
  layer_key: null,
  default_included: true,
  removable: true,
  addable: false,
  extra_price: 0,
  max_extra: 0,
  inventory_item_id: null,
  quantity_needed: 0,
  sort_order: 1,
  allergens: [],
  is_active: true,
  ...over,
});
const lettuce = component({});
const egg = component({
  id: "c-2",
  name: "Huevo",
  default_included: false,
  removable: false,
  addable: true,
  extra_price: 1,
  sort_order: 2,
  allergens: ["huevo"],
});
const cheese = component({
  id: "c-3",
  name: "Queso",
  extra_price: 0.75,
  max_extra: 2,
  sort_order: 3,
  allergens: ["lacteos"],
});

describe("qué admite cada ingrediente y cómo se alternan los cambios", () => {
  it("incluido se quita o pide extra; opcional se agrega", () => {
    expect(componentAbilities(lettuce)).toEqual({
      remove: true,
      add: false,
      extra: false,
    });
    expect(componentAbilities(egg)).toEqual({ remove: false, add: true, extra: false });
    expect(componentAbilities(cheese)).toEqual({ remove: true, add: false, extra: true });
  });

  it("quitar, agregar y los extras dentro del tope; quitar borra los extras", () => {
    let mods = toggleRemove([], lettuce);
    expect(mods).toEqual([
      { component_id: "c-1", action: "remove", name: "Lechuga", price_delta: 0 },
    ]);
    expect(toggleRemove(mods, lettuce)).toEqual([]);
    mods = toggleAdd(mods, egg);
    expect(mods.find((m) => m.component_id === "c-2")?.price_delta).toBe(1);
    mods = setExtra(mods, cheese, 5);
    expect(mods.filter((m) => m.action === "extra")).toHaveLength(2);
    expect(modifiersPrice(mods)).toBe(2.5);
    mods = toggleRemove(mods, cheese);
    expect(mods.filter((m) => m.component_id === "c-3")).toEqual([
      { component_id: "c-3", action: "remove", name: "Queso", price_delta: 0 },
    ]);
    expect(setExtra(mods, cheese, 1)).toEqual(mods);
  });

  it("el precio del selector suma los extras y la clave ignora el orden", () => {
    const mods = [...toggleAdd([], egg), ...setExtra([], cheese, 1)];
    expect(
      pickerUnitPrice({ price: 8, combo_extra_price: null }, null, false, mods)
    ).toBe(9.75);
    expect(modifiersKey(mods)).toBe(modifiersKey([...mods].reverse()));
    expect(toOrderModifiers(mods)).toEqual([
      { component_id: "c-2", action: "add" },
      { component_id: "c-3", action: "extra" },
    ]);
    expect(
      sortedModifiers([...mods].reverse(), [lettuce, egg, cheese]).map((m) => m.name)
    ).toEqual(["Huevo", "Queso"]);
  });
});

describe("alérgenos con los cambios", () => {
  it("quitar el queso saca los lácteos; agregar el huevo lo suma; lo compartido se queda", () => {
    const item = {
      allergens: ["gluten", "lacteos"] as Allergen[],
      components: [lettuce, egg, cheese],
    };
    expect(effectiveAllergens(item, [])).toEqual(["gluten", "lacteos"]);
    expect(effectiveAllergens(item, toggleRemove([], cheese))).toEqual(["gluten"]);
    expect(effectiveAllergens(item, toggleAdd([], egg))).toEqual([
      "gluten",
      "lacteos",
      "huevo",
    ]);
    const salsa = component({
      id: "c-4",
      name: "Salsa",
      allergens: ["lacteos"],
      sort_order: 4,
    });
    expect(
      effectiveAllergens(
        { ...item, components: [...item.components, salsa] },
        toggleRemove([], cheese)
      )
    ).toEqual(["gluten", "lacteos"]);
  });
});

describe("localStorage y el editor", () => {
  it("solo pasan cambios con la forma esperada", () => {
    expect(
      sanitizeModifiers([
        { component_id: "c-1", action: "remove", name: "Lechuga", price_delta: 0 },
        { component_id: "c-2", action: "fly", name: "x", price_delta: 1 },
        { component_id: 3, action: "add", name: "x", price_delta: 1 },
        { component_id: "c-3", action: "extra", name: "Queso", price_delta: "-2" },
      ])
    ).toEqual([
      { component_id: "c-1", action: "remove", name: "Lechuga", price_delta: 0 },
      { component_id: "c-3", action: "extra", name: "Queso", price_delta: 0 },
    ]);
    expect(sanitizeModifiers("x")).toEqual([]);
  });

  it("el borrador se valida y viaja con su orden", () => {
    const ok = {
      ...emptyComponentDraft(),
      name: "Tocino",
      extra_price: "1.5",
      max_extra: "1",
    };
    expect(firstInvalidComponent([ok, { ...ok, name: "X" }])).toBe(1);
    expect(firstInvalidComponent([{ ...ok, max_extra: "4" }])).toBe(0);
    expect(firstInvalidComponent([{ ...ok, extra_price: "-1" }])).toBe(0);
    expect(draftsToPayload([ok])).toEqual([
      {
        id: null,
        name: "Tocino",
        layer_key: null,
        default_included: true,
        removable: true,
        addable: false,
        extra_price: 1.5,
        max_extra: 1,
        inventory_item_id: null,
        quantity_needed: 0,
        sort_order: 1,
        allergens: [],
      },
    ]);
  });
});
