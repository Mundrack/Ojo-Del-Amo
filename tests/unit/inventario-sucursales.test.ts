import { describe, expect, it } from "vitest";
import {
  parseBranchStock,
  parseInventoryBranches,
  pickInventoryBranch,
  stockBranches,
  transferTargets,
} from "@/lib/inventory-branches-pure";

/**
 * D117: lo que el panel hace con el stock por sucursal. La base decide (el
 * permiso en cada sucursal, la misma empresa y el stock, en `transfer_stock` y
 * `adjust_stock`); aquí, que con una sola sucursal la pantalla sea la de
 * siempre, que elija bien la sucursal que se ve y que solo ofrezca trasladar a
 * otra de la misma empresa que la sesión administra.
 */
const MAIN = "6e3a97b0-5654-411c-b669-289a15b71bce";
const B = "7f4ba8c1-6765-422d-a77a-39ac26c82cdf";
const C = "8a5cb9d2-7876-433e-988b-4abd37d93de0";
const CLOSED = "9b6dcae3-8987-444f-899c-5bce48e04ef1";
const E1 = "3505b81a-66e3-49e0-8f5e-9aae9c612b50";
const E2 = "4616c92b-77f4-4af1-9a6f-0bbfad723c61";

const raw = {
  ok: true,
  all: true,
  branches: [
    {
      id: MAIN,
      name: "Matriz",
      status: "active",
      is_default: true,
      legal_entity_id: E1,
      can_manage: true,
    },
    {
      id: B,
      name: "Norte",
      status: "planned",
      is_default: false,
      legal_entity_id: E1,
      can_manage: true,
    },
    {
      id: C,
      name: "Otra empresa",
      status: "active",
      is_default: false,
      legal_entity_id: E2,
      can_manage: true,
    },
    {
      id: CLOSED,
      name: "Cerrada",
      status: "closed",
      is_default: false,
      legal_entity_id: E1,
      can_manage: true,
    },
    { id: "no-es-uuid", name: "Mala" },
  ],
};

describe("D117 · el selector de sucursal de Inventario", () => {
  it("lee las sucursales, descarta lo que no sirve y la cerrada no tiene stock", () => {
    const list = parseInventoryBranches(raw);
    expect(list?.branches.map((b) => b.id)).toEqual([MAIN, B, C, CLOSED]);
    expect(list?.all).toBe(true);
    expect(stockBranches(list).map((b) => b.id)).toEqual([MAIN, B, C]);
    expect(parseInventoryBranches({ ok: false, error: "forbidden" })).toBeNull();
  });

  // D117 (docs/09), con lo que pidió su verificación: el caso «una sola
  // sucursal» es el de quien ve todo el negocio (`all`), como el dueño; antes
  // la lista se armaba sin `all` y el caso de quien lleva una sola sucursal
  // quedaba sin probar.
  it("quien ve todo el negocio con una sola sucursal (o solo una abierta) no elige ninguna: la pantalla de siempre", () => {
    const one = parseInventoryBranches({
      ok: true,
      all: true,
      branches: [raw.branches[0]],
    });
    expect(pickInventoryBranch(one, MAIN)).toBeNull();
    const withClosed = parseInventoryBranches({
      ok: true,
      all: true,
      branches: [raw.branches[0], raw.branches[3]],
    });
    expect(pickInventoryBranch(withClosed, CLOSED)).toBeNull();
    expect(pickInventoryBranch(null, MAIN)).toBeNull();
  });

  it("quien lleva el inventario de una sola sucursal ve esa (el total del negocio no lo lee)", () => {
    const onlyB = parseInventoryBranches({
      ok: true,
      all: false,
      branches: [raw.branches[1]],
    });
    expect(pickInventoryBranch(onlyB, undefined)?.id).toBe(B);
    expect(pickInventoryBranch(onlyB, MAIN)?.id).toBe(B);
    // Sin ninguna abierta a la vista, ninguna.
    const onlyClosed = parseInventoryBranches({
      ok: true,
      all: false,
      branches: [raw.branches[3]],
    });
    expect(pickInventoryBranch(onlyClosed, CLOSED)).toBeNull();
  });

  it("la pedida si la ve; si no (o una cerrada), la principal", () => {
    const list = parseInventoryBranches(raw);
    expect(pickInventoryBranch(list, B)?.id).toBe(B);
    expect(pickInventoryBranch(list, undefined)?.id).toBe(MAIN);
    expect(pickInventoryBranch(list, "cualquier-cosa")?.id).toBe(MAIN);
    expect(pickInventoryBranch(list, CLOSED)?.id).toBe(MAIN);
  });

  it("solo traslada a otra de la misma empresa, no cerrada y que administra", () => {
    const list = parseInventoryBranches(raw);
    const main = pickInventoryBranch(list, MAIN);
    expect(transferTargets(list, main).map((b) => b.id)).toEqual([B]);
    const readOnly = parseInventoryBranches({
      ok: true,
      branches: [{ ...raw.branches[0], can_manage: false }, raw.branches[1]],
    });
    expect(transferTargets(readOnly, pickInventoryBranch(readOnly, MAIN))).toEqual([]);
    expect(transferTargets(list, null)).toEqual([]);
  });

  it("el catálogo de una sucursal trae su cantidad, su promedio y el mínimo que rige", () => {
    const rows = parseBranchStock({
      ok: true,
      branch: B,
      items: [
        {
          id: "i1",
          name: "Cordero",
          unit: "kg",
          category: "carnes",
          quantity: 4,
          avg_cost: 2.5,
          min_quantity: 2,
          archived_at: null,
        },
        {
          id: "i2",
          name: "Sal",
          unit: "kg",
          quantity: 0,
          avg_cost: 0,
          min_quantity: null,
        },
        { name: "sin id" },
      ],
    });
    expect(rows).toEqual([
      {
        id: "i1",
        name: "Cordero",
        unit: "kg",
        category: "carnes",
        quantity: 4,
        avg_cost: 2.5,
        min_quantity: 2,
        archived_at: null,
      },
      {
        id: "i2",
        name: "Sal",
        unit: "kg",
        category: null,
        quantity: 0,
        avg_cost: 0,
        min_quantity: null,
        archived_at: null,
      },
    ]);
    expect(parseBranchStock({ ok: false, error: "forbidden" })).toBeNull();
  });
});
