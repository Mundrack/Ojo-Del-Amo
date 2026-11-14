import { describe, expect, it } from "vitest";
import { parseLosses } from "@/lib/finance-losses-pure";

/**
 * F-354 (D107): Finanzas → Pérdidas lee `finance_losses` con `parseLosses`
 * (`lib/finance-advanced.ts`), y no tenía ninguna prueba. Los anulados llegan
 * en su propia lista y la pantalla los muestra como un tipo más.
 */
const REMAKE = { count: 2, units: 3, cost: 4.5, refunded: 0 };

describe("parseLosses (Finanzas → Pérdidas)", () => {
  it("sin anulados deja los tipos como vienen de la base", () => {
    const dish = {
      menu_item_id: "m1",
      name: "Rack de Cordero",
      remakes: 1,
      courtesies: 0,
      removals: 0,
      cost: 4.5,
      refunded: 0,
    };
    const report = parseLosses({
      kinds: { remake: REMAKE },
      dishes: [dish],
      reasons: [],
      shifts: [],
      voids: [],
    });
    expect(report.kinds).toEqual({ remake: REMAKE });
    expect(report.kinds.void).toBeUndefined();
    expect(report.dishes).toEqual([dish]);
  });

  it("los anulados suman sus pedidos y su costo, redondeado a centavos", () => {
    const report = parseLosses({
      kinds: { remake: REMAKE },
      voids: [
        { reason_code: "cliente", orders: 2, cost: 1.25 },
        { reason_code: null, orders: 1, cost: 2.1 },
      ],
    });
    expect(report.kinds.void).toEqual({ count: 3, units: 0, cost: 3.35, refunded: 0 });
    expect(report.kinds.remake).toEqual(REMAKE);
    expect(report.voids).toHaveLength(2);
    // 0,1 + 0,2 no da 0,3 en coma flotante: el costo se redondea a centavos.
    const float = parseLosses({
      voids: [
        { reason_code: "a", orders: 1, cost: 0.1 },
        { reason_code: "b", orders: 1, cost: 0.2 },
      ],
    });
    expect(float.kinds.void?.cost).toBe(0.3);
  });

  it("lo que no trae la respuesta queda vacío", () => {
    expect(parseLosses({})).toEqual({
      kinds: {},
      dishes: [],
      reasons: [],
      shifts: [],
      voids: [],
    });
  });

  it("no cambia el objeto que devolvió la base", () => {
    const kinds = { remake: REMAKE };
    parseLosses({ kinds, voids: [{ reason_code: "x", orders: 1, cost: 1 }] });
    expect(kinds).toEqual({ remake: REMAKE });
    expect("void" in kinds).toBe(false);
  });
});
