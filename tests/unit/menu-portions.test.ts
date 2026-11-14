import { describe, expect, it } from "vitest";
import type { CartLine } from "@/lib/cart-store";
import {
  dishSoldOut,
  forBranch,
  optionPortions,
  parseBranchPortions,
  parseBranchSoldOut,
  parseMenuPortions,
  parseSoldOut,
  portionLimitsApply,
  soldOutLimiter,
  unitsInLines,
  unitsLeft,
  type MenuPortions,
} from "@/lib/menu-portions-pure";

/**
 * Platos agotados al elegir (28-oct): lo que el panel hace con
 * `menu_portions_available()`. La base decide al guardar (`create_order`);
 * aquí solo se prueba que el panel lea bien las porciones, reste lo que ya
 * va en la orden y nunca ponga tope a una reserva, y (F-244) que la web lea
 * bien el sí o no de `menu_sold_out()`.
 */
const TBONE = "tbone";
const BURGER = "burger";
const PORTIONS: MenuPortions = {
  [TBONE]: { base: 2 },
  [BURGER]: {
    base: 5,
    combo: 3,
    variants: { normal: { base: 5, combo: 3 }, doble: { base: 1, combo: 0 } },
  },
  agotado: { base: 0 },
  "solo-combo": { base: null, combo: 4 },
};

function line(
  menuItemId: string,
  quantity: number,
  variantKey: string | null = null,
  combo = false
): CartLine {
  return {
    id: `${menuItemId}-${variantKey}-${quantity}`,
    menu_item_id: menuItemId,
    name: menuItemId,
    variant_label: variantKey,
    variant_key: variantKey,
    unit_price: 10,
    combo_extra_price: 0,
    quantity,
    combo,
  };
}

describe("parseMenuPortions", () => {
  it("toma las porciones de {ok:true, portions}", () => {
    expect(parseMenuPortions({ ok: true, portions: PORTIONS })).toEqual(PORTIONS);
  });

  it("devuelve null si la base negó o la respuesta no sirve (el panel sigue como antes)", () => {
    expect(parseMenuPortions({ ok: false, error: "forbidden", message: "x" })).toBeNull();
    expect(parseMenuPortions(null)).toBeNull();
    expect(parseMenuPortions("x")).toBeNull();
    expect(parseMenuPortions({ ok: true })).toBeNull();
  });
});

describe("optionPortions: las porciones de una línea", () => {
  it("sin variante, la del plato; en combo, la del combo", () => {
    expect(optionPortions(PORTIONS, TBONE, null, false)).toBe(2);
    expect(optionPortions(PORTIONS, BURGER, null, true)).toBe(3);
  });

  it("con variante, la de esa variante (con y sin combo)", () => {
    expect(optionPortions(PORTIONS, BURGER, "doble", false)).toBe(1);
    expect(optionPortions(PORTIONS, BURGER, "doble", true)).toBe(0);
  });

  it("sin límite (null) si el plato no tiene receta, la opción tampoco o no se leyó nada", () => {
    expect(optionPortions(PORTIONS, "sin-receta", null, false)).toBeNull();
    expect(optionPortions(PORTIONS, "solo-combo", null, false)).toBeNull();
    expect(optionPortions(PORTIONS, BURGER, "triple", false)).toBeNull();
    expect(optionPortions(null, TBONE, null, false)).toBeNull();
  });

  it("un plato sin combo pedido en combo usa la porción de la base", () => {
    expect(optionPortions(PORTIONS, TBONE, null, true)).toBe(2);
  });
});

describe("lo que ya va en la orden contra lo que queda", () => {
  const lines = [
    line(TBONE, 1),
    line(BURGER, 2, "normal"),
    line(BURGER, 1, "normal", true),
    line(BURGER, 1, "doble"),
  ];

  it("cuenta las unidades del mismo plato y la misma variante, con o sin combo", () => {
    expect(unitsInLines(lines, TBONE, null)).toBe(1);
    expect(unitsInLines(lines, BURGER, "normal")).toBe(3);
    expect(unitsInLines(lines, BURGER, "doble")).toBe(1);
    expect(unitsInLines(lines, BURGER, null)).toBe(0);
  });

  it("resta lo que va en la orden y nunca baja de 0", () => {
    expect(unitsLeft(PORTIONS, lines, TBONE, null, false)).toBe(1);
    expect(unitsLeft(PORTIONS, lines, BURGER, "normal", false)).toBe(2);
    expect(unitsLeft(PORTIONS, lines, BURGER, "normal", true)).toBe(0);
    expect(unitsLeft(PORTIONS, lines, BURGER, "doble", false)).toBe(0);
    expect(unitsLeft(PORTIONS, [line(TBONE, 5)], TBONE, null, false)).toBe(0);
  });

  it("sin límite, null aunque haya líneas", () => {
    expect(
      unitsLeft(PORTIONS, [line("sin-receta", 40)], "sin-receta", null, false)
    ).toBeNull();
  });
});

describe("dishSoldOut: la tarjeta «Agotado»", () => {
  it("un plato sin porciones, o con todas ya en la orden, está agotado", () => {
    expect(dishSoldOut(PORTIONS, [], { id: "agotado" })).toBe(true);
    expect(dishSoldOut(PORTIONS, [line(TBONE, 2)], { id: TBONE })).toBe(true);
    expect(dishSoldOut(PORTIONS, [line(TBONE, 1)], { id: TBONE })).toBe(false);
  });

  it("con variantes, solo si ninguna da para una más", () => {
    const item = {
      id: BURGER,
      variants: [
        { key: "normal", label: "Normal", price: 6 },
        { key: "doble", label: "Doble", price: 8 },
      ],
    };
    expect(dishSoldOut(PORTIONS, [line(BURGER, 1, "doble")], item)).toBe(false);
    expect(
      dishSoldOut(PORTIONS, [line(BURGER, 1, "doble"), line(BURGER, 5, "normal")], item)
    ).toBe(true);
  });

  it("sin receta o sin porciones leídas, nunca está agotado", () => {
    expect(dishSoldOut(PORTIONS, [], { id: "sin-receta" })).toBe(false);
    expect(dishSoldOut(null, [], { id: "agotado" })).toBe(false);
  });
});

describe("portionLimitsApply: la reserva nunca se bloquea", () => {
  it("vale en mesa, para llevar y a domicilio", () => {
    expect(portionLimitsApply("restaurante")).toBe(true);
    expect(portionLimitsApply("para_llevar")).toBe(true);
    expect(portionLimitsApply("domicilio")).toBe(true);
  });

  it("no vale en una reserva (su stock se descuenta el día que la cocina la empieza) ni sin tipo", () => {
    expect(portionLimitsApply("reserva")).toBe(false);
    expect(portionLimitsApply(null)).toBe(false);
  });
});

describe("la web: sí o no por plato (F-244, menu_sold_out)", () => {
  const SOLD = "33333333-3333-4333-8333-333333333333";
  const OTHER = "44444444-4444-4444-8444-444444444444";

  it("parseSoldOut toma los ids de {ok:true, sold_out} y descarta lo que no es un uuid", () => {
    const set = parseSoldOut({ ok: true, sold_out: [SOLD, "no-uuid", 7, null] });
    expect(set && [...set]).toEqual([SOLD]);
    expect(parseSoldOut({ ok: true, sold_out: [] })?.size).toBe(0);
    // Un uuid en mayúsculas se compara como lo guarda la carta (minúsculas).
    expect(parseSoldOut({ ok: true, sold_out: [SOLD.toUpperCase()] })?.has(SOLD)).toBe(
      true
    );
  });

  it("un rechazo (el tope de intentos) o una respuesta sin forma da null: la web sigue como antes", () => {
    expect(
      parseSoldOut({ ok: false, error: "rate_limited", message: "Espera un minuto." })
    ).toBeNull();
    expect(parseSoldOut({ ok: true })).toBeNull();
    expect(parseSoldOut({ ok: true, sold_out: SOLD })).toBeNull();
    expect(parseSoldOut(null)).toBeNull();
    expect(parseSoldOut("x")).toBeNull();
  });

  it("soldOutLimiter: el plato agotado no da ninguna unidad en ninguna opción; los demás, sin tope", () => {
    const set = new Set([SOLD]);
    const limiter = soldOutLimiter(set, SOLD);
    expect(limiter?.(null, false)).toBe(0);
    expect(limiter?.("doble", false)).toBe(0);
    expect(limiter?.("normal", true)).toBe(0);
    expect(soldOutLimiter(set, OTHER)).toBeUndefined();
  });
});

describe("D117 · cada sucursal con su stock: porciones y agotado por sucursal", () => {
  const MAIN = "6e3a97b0-5654-411c-b669-289a15b71bce";
  const B = "7f4ba8c1-6765-422d-c77a-39ac26c82cdf";
  const DISH = "550b76ee-7f9a-45e9-bdb5-539601dd769e";
  const OTHER_DISH = "95feff7d-7841-40ea-921d-a2152c06dea8";

  it("las porciones: la principal en portions y cada sucursal en by_branch", () => {
    const raw = {
      ok: true,
      portions: { [DISH]: { base: 4 } },
      by_branch: {
        [MAIN]: { [DISH]: { base: 4 } },
        [B]: { [DISH]: { base: 0 } },
        "no-es-uuid": {},
      },
    };
    const all = parseBranchPortions(raw);
    expect(forBranch(all, B)?.[DISH]?.base).toBe(0);
    expect(forBranch(all, MAIN)?.[DISH]?.base).toBe(4);
    // Sin sucursal o con una que la base no trajo: lo de la principal.
    expect(forBranch(all, null)?.[DISH]?.base).toBe(4);
    expect(forBranch(all, "8a5cb9d2-7876-433e-d88b-4abd37d93de0")?.[DISH]?.base).toBe(4);
    expect(Object.keys(all?.byBranch ?? {})).toEqual([MAIN, B]);
  });

  it("una respuesta de antes de D117 (sin by_branch) se lee igual que antes", () => {
    const all = parseBranchPortions({ ok: true, portions: { [DISH]: { base: 2 } } });
    expect(forBranch(all, B)).toEqual(
      parseMenuPortions({ ok: true, portions: { [DISH]: { base: 2 } } })
    );
    expect(parseBranchPortions({ ok: false, error: "forbidden" })).toBeNull();
    expect(forBranch(null, B)).toBeNull();
  });

  it("lo agotado: el de la sucursal elegida; los ids que no son uuid se descartan", () => {
    const all = parseBranchSoldOut({
      ok: true,
      sold_out: [OTHER_DISH],
      by_branch: { [MAIN]: [OTHER_DISH], [B]: [DISH, OTHER_DISH, "x"] },
    });
    expect([...(forBranch(all, B) ?? [])]).toEqual([DISH, OTHER_DISH]);
    expect([...(forBranch(all, null) ?? [])]).toEqual([OTHER_DISH]);
    expect(parseBranchSoldOut({ ok: false, error: "rate_limited" })).toBeNull();
    expect(forBranch(parseBranchSoldOut({ ok: true, sold_out: [] }), B)?.size).toBe(0);
  });
});
