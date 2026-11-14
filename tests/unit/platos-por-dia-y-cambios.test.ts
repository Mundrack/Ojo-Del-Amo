import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import {
  isOnDay,
  localDateWeekday,
  quitoWeekday,
  sortedWeekdays,
  weekdaysPayload,
} from "@/lib/menu-days-pure";
import {
  modifiersPrice,
  sanitizeModifiers,
  setExtra,
  toggleAdd,
  toggleRemove,
  type MenuComponent,
} from "@/lib/customization-pure";
import {
  draftsToPayload,
  emptyComponentDraft,
  invalidComponentPart,
  normalizeSwapGroup,
} from "@/lib/customization-drafts-pure";
import { emptyMenuItemDraft, draftToPayload } from "@/lib/menu-item-draft-pure";
import { formatWeekdayList } from "@/lib/utils";

/**
 * D126 (platos solo ciertos días) y D127 (cambios sin costo), la dueña el
 * 5-nov: el Yaguarlocro solo sábados y domingos; y en las hamburguesas, si
 * quitan el tocino, un queso más sin pagar. La regla vive en `create_order`
 * v32 (verificar-carta-por-dias.sql y verificar-personalizacion.sql §5);
 * aquí, lo que la web y el panel anticipan, que tiene que dar lo mismo.
 */
const SATURDAY = 6;
const SUNDAY = 0;
const WEDNESDAY = 3;

describe("D126: el día del plato", () => {
  it("el día de hoy es el de Quito, no el de UTC (desde las 19:00 ya es mañana en UTC)", () => {
    // 02:00 UTC del viernes 6-nov son las 21:00 del jueves 5-nov en Quito.
    expect(quitoWeekday(new Date("2026-11-06T02:00:00Z"))).toBe(4);
    expect(quitoWeekday(new Date("2026-11-07T17:00:00Z"))).toBe(SATURDAY);
  });

  it("el día de una reserva sale de la fecha que se tecleó (ya es de Ecuador)", () => {
    expect(localDateWeekday("2026-11-07T13:00")).toBe(SATURDAY);
    expect(localDateWeekday("2026-11-08")).toBe(SUNDAY);
    expect(localDateWeekday("")).toBeNull();
    expect(localDateWeekday("mañana")).toBeNull();
  });

  it("sin días se vende siempre; con días, solo esos", () => {
    const yaguarlocro = { available_weekdays: [SATURDAY, SUNDAY] };
    expect(isOnDay(yaguarlocro, SATURDAY)).toBe(true);
    expect(isOnDay(yaguarlocro, WEDNESDAY)).toBe(false);
    expect(isOnDay({ available_weekdays: null }, WEDNESDAY)).toBe(true);
    expect(isOnDay({}, WEDNESDAY)).toBe(true);
  });

  it("los días se muestran de lunes a domingo, con el nombre del idioma", () => {
    const days = sortedWeekdays({ available_weekdays: [SUNDAY, SATURDAY] });
    expect(days).toEqual([SATURDAY, SUNDAY]);
    expect(formatWeekdayList(days, "es")).toBe("sábado y domingo");
    expect(formatWeekdayList(days, "en")).toBe("Saturday and Sunday");
    expect(sortedWeekdays({ available_weekdays: [0, 1, 2, 3, 4, 5, 6] })).toEqual([]);
  });

  it("se guarda null si son todos o ninguno; si no, sin repetir y en orden", () => {
    expect(weekdaysPayload([])).toBeNull();
    expect(weekdaysPayload([0, 1, 2, 3, 4, 5, 6])).toBeNull();
    expect(weekdaysPayload([SUNDAY, SATURDAY, SATURDAY])).toEqual([SATURDAY, SUNDAY]);
    const draft = { ...emptyMenuItemDraft(), available_weekdays: [SUNDAY, SATURDAY] };
    expect(draftToPayload(draft).available_weekdays).toEqual([SATURDAY, SUNDAY]);
    expect(draftToPayload(emptyMenuItemDraft()).available_weekdays).toBeNull();
  });

  it("la web lo apaga y el panel avisa (la base solo frena al público)", () => {
    const card = readFileSync("components/public/guided/DishCard.tsx", "utf8");
    const panel = readFileSync("components/admin/order/guided/PanelMenu.tsx", "utf8");
    const web = readFileSync("components/public/guided/GuidedOrder.tsx", "utf8");
    expect(card).toMatch(/const off = soldOut \|\| notOnDay === "block";/);
    expect(panel).toMatch(/\("warn" as const\)/);
    expect(web).toMatch(/\("block" as const\)/);
  });
});

function component(patch: Partial<MenuComponent>): MenuComponent {
  return {
    id: "c",
    name: "c",
    layer_key: null,
    default_included: true,
    removable: true,
    addable: false,
    extra_price: 0,
    max_extra: 0,
    inventory_item_id: null,
    quantity_needed: 0,
    sort_order: 0,
    allergens: [],
    is_active: true,
    ...patch,
  };
}

const GROUP = "tocino_queso";
const tocino = component({
  id: "tocino",
  name: "Tocino",
  extra_price: 0.9,
  max_extra: 1,
  swap_group: GROUP,
});
const queso = component({
  id: "queso",
  name: "Queso",
  extra_price: 0.8,
  max_extra: 2,
  swap_group: GROUP,
});
const aguacate = component({
  id: "aguacate",
  name: "Aguacate",
  default_included: false,
  removable: false,
  addable: true,
  extra_price: 1.5,
  swap_group: GROUP,
});
const huevo = component({
  id: "huevo",
  name: "Huevo",
  default_included: false,
  removable: false,
  addable: true,
  extra_price: 1,
});
const pan = component({ id: "pan", name: "Pan" });

describe("D127: los cambios sin costo, la gemela de create_order v32", () => {
  it("sin tocino y con un queso extra, el queso sale gratis", () => {
    const mods = setExtra(toggleRemove([], tocino), queso, 1);
    expect(modifiersPrice(mods)).toBe(0);
  });

  it("con dos extras por un solo quitar, se cobra uno", () => {
    const mods = setExtra(toggleRemove([], tocino), queso, 2);
    expect(modifiersPrice(mods)).toBeCloseTo(0.8, 10);
  });

  it("el gratis es el más caro del grupo", () => {
    const mods = toggleAdd(setExtra(toggleRemove([], tocino), queso, 1), aguacate);
    expect(modifiersPrice(mods)).toBeCloseTo(0.8, 10);
  });

  it("otro grupo, o sin grupo, se cobra; quitar el pan no regala nada", () => {
    expect(modifiersPrice(toggleAdd(toggleRemove([], tocino), huevo))).toBe(1);
    expect(modifiersPrice(setExtra(toggleRemove([], pan), queso, 1))).toBeCloseTo(
      0.8,
      10
    );
    expect(modifiersPrice(setExtra([], queso, 1))).toBeCloseTo(0.8, 10);
  });

  it("un carrito guardado antes de D127 (sin grupo) se cobra entero; la base decide", () => {
    const saved = sanitizeModifiers([
      { component_id: "tocino", action: "remove", name: "Tocino", price_delta: 0 },
      { component_id: "queso", action: "extra", name: "Queso", price_delta: 0.8 },
    ]);
    expect(modifiersPrice(saved)).toBeCloseTo(0.8, 10);
    const withGroup = sanitizeModifiers([
      {
        component_id: "tocino",
        action: "remove",
        name: "Tocino",
        price_delta: 0,
        swap_group: GROUP,
      },
      {
        component_id: "queso",
        action: "extra",
        name: "Queso",
        price_delta: 0.8,
        swap_group: GROUP,
      },
    ]);
    expect(modifiersPrice(withGroup)).toBe(0);
  });

  it("la base ordena igual: el más caro primero (extra_price desc)", () => {
    const sql = readFileSync(
      "supabase/migrations/20261105110000_platos_por_dia_y_cambios_sin_costo.sql",
      "utf8"
    );
    expect(sql).toContain(
      "order by c.extra_price desc, c.sort_order, md.n) as swap_rank"
    );
  });
});

describe("D127: el grupo en el editor del panel", () => {
  it("se guarda en minúsculas, sin tildes y con guion bajo", () => {
    expect(normalizeSwapGroup(" Tocino o Quesó ")).toBe("tocino_o_queso");
    expect(normalizeSwapGroup("")).toBe("");
  });

  it("viaja solo si tiene grupo, y uno de más de 30 no sirve", () => {
    const draft = { ...emptyComponentDraft(), name: "Tocino" };
    expect(draftsToPayload([draft])[0]).not.toHaveProperty("swap_group");
    expect(draftsToPayload([{ ...draft, swap_group: "Tocino Queso" }])[0]).toMatchObject({
      swap_group: "tocino_queso",
    });
    expect(invalidComponentPart({ ...draft, swap_group: "x".repeat(31) })).toBe(
      "swap_group"
    );
    expect(invalidComponentPart({ ...draft, swap_group: "tocino queso" })).toBeNull();
  });
});
