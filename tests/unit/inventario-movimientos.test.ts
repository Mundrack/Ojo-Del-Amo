import { describe, expect, it } from "vitest";
import {
  itemValue,
  movementsCsv,
  stockValue,
  type InventoryMovement,
} from "@/lib/inventory-pure";

/**
 * Movimientos de inventario (H34): lo puro del panel. El costo promedio y
 * los saldos los calcula la base (scripts/sql/verificar-inventario.sql).
 */
const movement: InventoryMovement = {
  id: 7,
  at: "2026-10-13T17:00:00Z",
  item_id: "11111111-1111-4111-8111-111111111111",
  item: 'Queso "maduro"; rallado',
  unit: "kg",
  kind: "venta",
  quantity: -0.5,
  unit_cost: 2.5,
  total_cost: -1.25,
  balance_after: 9.5,
  avg_cost_after: 2.5,
  purchase_id: null,
  order_id: null,
  reason: null,
  actor_email: null,
};

describe("stockValue e itemValue", () => {
  it("valora cada insumo al costo promedio y suma a 2 decimales", () => {
    expect(itemValue({ quantity: 3, avg_cost: 2.5 })).toBe(7.5);
    expect(itemValue({ quantity: 3 })).toBe(0);
    expect(
      stockValue([
        { quantity: 10, avg_cost: 2.5 },
        { quantity: 0.333, avg_cost: 3 },
        { quantity: 5, avg_cost: 0 },
      ])
    ).toBe(26);
    expect(stockValue([])).toBe(0);
  });

  it("redondea el total, no cada insumo: la misma cifra que inventory_valuation (revisión visual del 3-nov)", () => {
    // inventory_valuation hace round(sum(quantity * avg_cost), 2). Redondear
    // cada insumo antes de sumar daba 0,99 en Stock frente a 1,00 en
    // Movimientos (en la base del dueño, 49,78 frente a 49,80).
    const items = [
      { quantity: 0.333, avg_cost: 1 },
      { quantity: 0.333, avg_cost: 1 },
      { quantity: 0.333, avg_cost: 1 },
    ];
    expect(stockValue(items)).toBe(1);
    expect(stockValue([{ quantity: 0.009, avg_cost: 6.73 }])).toBe(0.06);
  });
});

describe("movementsCsv", () => {
  it("usa «;», traduce el tipo y escapa comillas y separadores", () => {
    const csv = movementsCsv(
      [
        movement,
        {
          ...movement,
          id: 8,
          kind: "merma",
          reason: "se dañó; húmedo",
          actor_email: "a@b.ec",
        },
      ],
      {
        compra: "Compra",
        venta: "Venta",
        ajuste: "Ajuste",
        merma: "Merma",
        devolucion: "Devolución",
        apertura: "Apertura",
        cortesia: "Cortesía",
        // D117: el tipo nuevo de los traslados entre sucursales.
        traslado: "Traslado",
      },
      [
        "Cuándo",
        "Insumo",
        "Tipo",
        "Cantidad",
        "Unidad",
        "Costo",
        "Total",
        "Saldo",
        "Promedio",
        "Motivo",
        "Quién",
      ]
    );
    const lines = csv.split("\n");
    expect(lines[0]).toBe(
      "Cuándo;Insumo;Tipo;Cantidad;Unidad;Costo;Total;Saldo;Promedio;Motivo;Quién"
    );
    // D99 (F-300, docs/09): las cantidades y los costos con la coma decimal y
    // los decimales de la base; antes, «-0.5;kg;2.5;-1.25;9.5;2.5».
    expect(lines[1]).toBe(
      '2026-10-13T17:00:00Z;"Queso ""maduro""; rallado";Venta;-0,5;kg;2,5;-1,25;9,5;2,5;;'
    );
    expect(lines[2]).toContain(
      'Merma;-0,5;kg;2,5;-1,25;9,5;2,5;"se dañó; húmedo";a@b.ec'
    );
  });

  it("neutraliza el texto que empieza como fórmula y deja los números (F-288)", () => {
    const csv = movementsCsv(
      [{ ...movement, item: "@insumo", reason: '=HYPERLINK("https://x.test")' }],
      {
        compra: "Compra",
        venta: "Venta",
        ajuste: "Ajuste",
        merma: "Merma",
        devolucion: "Devolución",
        apertura: "Apertura",
        cortesia: "Cortesía",
        // D117: el tipo nuevo de los traslados entre sucursales.
        traslado: "Traslado",
      },
      ["Cuándo", "Insumo", "Tipo", "Cantidad", "Motivo"]
    );
    // D99 (F-300, docs/09): los números con la coma decimal; antes,
    // «-0.5;kg;2.5;-1.25;9.5;2.5». Los negativos siguen sin «'».
    expect(csv.split("\n")[1]).toBe(
      "2026-10-13T17:00:00Z;'@insumo;Venta;-0,5;kg;2,5;-1,25;9,5;2,5;" +
        '"\'=HYPERLINK(""https://x.test"")";'
    );
  });
});

describe("D117 · el CSV con la sucursal", () => {
  const LABELS = {
    compra: "Compra",
    venta: "Venta",
    ajuste: "Ajuste",
    merma: "Merma",
    devolucion: "Devolución",
    apertura: "Apertura",
    cortesia: "Cortesía",
    traslado: "Traslado",
  };
  const HEADER = ["Cuándo", "Insumo", "Tipo", "Cantidad", "Unidad", "Costo", "Total"];

  it("con una sola sucursal, el CSV de siempre (sin la columna)", () => {
    const row = { ...movement, branch: "Matriz" };
    expect(movementsCsv([row], LABELS, HEADER)).toBe(
      movementsCsv([movement], LABELS, HEADER)
    );
  });

  it("con dos o más, la sucursal va después del insumo; el traslado con su tipo", () => {
    const row = { ...movement, kind: "traslado" as const, branch: "Norte; local 2" };
    const [head, line] = movementsCsv(
      [row],
      LABELS,
      ["Cuándo", "Insumo", "Sucursal", ...HEADER.slice(2)],
      true
    ).split("\n");
    expect(head).toBe("Cuándo;Insumo;Sucursal;Tipo;Cantidad;Unidad;Costo;Total");
    expect(line).toContain(`;"Queso ""maduro""; rallado";"Norte; local 2";Traslado;`);
  });
});
