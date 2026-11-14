import { describe, expect, it } from "vitest";
import {
  groupDayOrders,
  modalTotals,
  parseDayDetail,
  parseRangeBreakdown,
  recurringBetween,
  sharePct,
  sumTotals,
  type DayOrder,
  type RecurringExpense,
} from "@/lib/finance-modal-pure";
import { amountOnDay } from "@/lib/finance-pure";
import { dateKeysBetween } from "@/lib/finance-periods-pure";
import { fetchDayDetail, fetchRangeBreakdown } from "@/lib/services/finance";

/** Modales de Finanzas (H31a): lectura de las RPC y cuentas en el navegador. */

const expense = (over: Partial<RecurringExpense>): RecurringExpense => ({
  id: "e1",
  name: "Arriendo",
  amount: 310,
  frequency: "mensual",
  start_date: "2026-01-01",
  end_date: null,
  bill_day: null,
  ...over,
});

const order = (over: Partial<DayOrder>): DayOrder => ({
  id: "o1",
  created_at: "2026-10-10T18:00:00Z",
  customer_name: "Cliente de prueba",
  table_number: null,
  order_type: "restaurante",
  payment_status: "pagada",
  payment_method: "efectivo",
  status: "entregado",
  total: 10,
  ...over,
});

describe("parseRangeBreakdown", () => {
  it("lee números aunque lleguen como texto y conserva los grupos", () => {
    const parsed = parseRangeBreakdown({
      ok: true,
      revenue: "38277.60",
      orders: 1442,
      by_type: [{ key: "domicilio", orders: 2, total: "15.5" }],
      by_payment: [],
      stock: 14280.47,
      purchases: 3,
    });
    expect(parsed).toEqual({
      revenue: 38277.6,
      orders: 1442,
      byType: [{ key: "domicilio", orders: 2, total: 15.5 }],
      byPayment: [],
      stock: 14280.47,
      purchases: 3,
    });
  });

  it("devuelve null con un rechazo o una respuesta rara", () => {
    expect(
      parseRangeBreakdown({ ok: false, error: "forbidden", message: "x" })
    ).toBeNull();
    expect(parseRangeBreakdown(null)).toBeNull();
    expect(parseRangeBreakdown("ok")).toBeNull();
  });
});

describe("parseDayDetail", () => {
  it("se queda solo con las columnas del modal (nada de contacto)", () => {
    const parsed = parseDayDetail({
      ok: true,
      orders: [
        {
          id: "o1",
          created_at: "2026-10-10T18:00:00Z",
          customer_name: "Ana",
          customer_phone: "0999999999",
          table_number: 4,
          order_type: "restaurante",
          payment_status: "pendiente",
          payment_method: null,
          status: "nueva",
          total: "12.50",
        },
      ],
      purchases: [
        { id: "p1", item_name: "Papas", quantity: "2.5", unit: "kg", total: 4 },
      ],
    });
    expect(parsed?.orders[0]).not.toHaveProperty("customer_phone");
    expect(parsed?.orders[0]).toMatchObject({
      table_number: 4,
      payment_method: null,
      total: 12.5,
    });
    expect(parsed?.purchases[0]).toMatchObject({ quantity: 2.5, total: 4 });
  });

  it("devuelve null si la RPC no respondió ok", () => {
    expect(parseDayDetail({ ok: false })).toBeNull();
  });
});

describe("recurringBetween", () => {
  it("suma día por día lo mismo que amountOnDay", () => {
    const list = [
      expense({ id: "a", bill_day: 5 }),
      expense({ id: "b", amount: 70, frequency: "semanal" }),
      expense({ id: "c", amount: 365, frequency: "anual" }),
    ];
    const keys = dateKeysBetween("2026-10-01", "2026-10-10");
    const expected = list.reduce(
      (s, e) => s + keys.reduce((d, k) => d + amountOnDay(e, k), 0),
      0
    );
    const result = recurringBetween(list, "2026-10-01", "2026-10-10");
    expect(result.total).toBeCloseTo(expected, 10);
    // Arriendo con día de pago 5: entra completo; semanal 70 → 10 por día.
    expect(result.items.map((i) => [i.expense.id, i.amount])).toEqual([
      ["a", 310],
      ["b", 100],
      ["c", 10],
    ]);
  });

  it("no lista lo que no aporta, pero sí lo cuenta en el total", () => {
    const tiny = expense({ id: "t", amount: 0.1, frequency: "anual" });
    const outside = expense({ id: "o", start_date: "2027-01-01" });
    const result = recurringBetween([tiny, outside], "2026-10-10", "2026-10-10");
    expect(result.items).toEqual([]);
    expect(result.total).toBeGreaterThan(0);
  });

  it("un pago único solo cae en su día", () => {
    const once = expense({ frequency: "unico", start_date: "2026-10-03", amount: 50 });
    expect(recurringBetween([once], "2026-10-01", "2026-10-02").total).toBe(0);
    expect(recurringBetween([once], "2026-10-03", "2026-10-03").total).toBe(50);
  });
});

describe("modalTotals, sumTotals y sharePct", () => {
  it("neto = ingresos − (stock + recurrentes)", () => {
    expect(modalTotals(100, 30, 20)).toEqual({
      revenue: 100,
      stock: 30,
      recurring: 20,
      expenses: 50,
      net: 50,
    });
  });

  it("suma totales y calcula porcentajes sin dividir para cero", () => {
    expect(sumTotals([{ total: 1.5 }, { total: 2 }])).toBe(3.5);
    expect(sharePct(25, 200)).toBe(12.5);
    expect(sharePct(5, 0)).toBe(0);
  });
});

describe("groupDayOrders", () => {
  const orders = [
    order({ id: "1", order_type: "restaurante", payment_method: "efectivo", total: 10 }),
    order({ id: "2", order_type: "domicilio", payment_method: null, total: 30 }),
    order({ id: "3", order_type: "restaurante", payment_method: "tarjeta", total: 5 }),
  ];

  it("agrupa por tipo, del grupo mayor al menor, en orden de hora dentro del grupo", () => {
    const groups = groupDayOrders(orders, "type");
    expect(groups.map((g) => [g.key, g.total, g.orders.map((o) => o.id)])).toEqual([
      ["domicilio", 30, ["2"]],
      ["restaurante", 15, ["1", "3"]],
    ]);
  });

  it("por pago, la forma sin definir cae en «pendiente»", () => {
    const keys = groupDayOrders(orders, "payment").map((g) => g.key);
    expect(keys).toEqual(["pendiente", "efectivo", "tarjeta"]);
  });
});

describe("servicio de Finanzas", () => {
  const fake = (data: unknown, error: unknown = null) =>
    ({ rpc: async () => ({ data, error }) }) as never;

  it("muestra el mensaje del servidor sin reescribirlo", async () => {
    const read = await fetchRangeBreakdown(
      fake({ ok: false, error: "invalid_input", message: "El rango no es válido." }),
      "2026-10-01",
      "2026-10-10"
    );
    expect(read).toEqual({ ok: false, message: "El rango no es válido." });
  });

  it("con un error de red usa el mensaje amable", async () => {
    const read = await fetchDayDetail(
      fake(null, { name: "TypeError", message: "Failed to fetch" }),
      "2026-10-10"
    );
    expect(read.ok).toBe(false);
    expect(read.ok ? "" : read.message).not.toContain("Failed to fetch");
  });

  it("con ok:true entrega los datos ya leídos", async () => {
    const read = await fetchDayDetail(fake({ ok: true, orders: [], purchases: [] }), "x");
    expect(read).toEqual({ ok: true, data: { orders: [], purchases: [] } });
  });
});
