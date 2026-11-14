import { describe, expect, it } from "vitest";
import {
  breakEvenGap,
  cashflowCsv,
  cashflowPoints,
  defaultDayRange,
  defaultMonthRange,
  dishesCsv,
  neighbourMonths,
  parseMonthKey,
  pnlCsv,
  PNL_LINES,
  type PnlLine,
  type PnlMonth,
} from "@/lib/finance-advanced-pure";

/**
 * Finanzas avanzadas (H35/H36): lo puro de las pantallas. Las cuentas
 * (IVA, costo de ventas, equilibrio, proyección) las prueba
 * scripts/sql/verificar-finanzas.sql con el caso de junio de 2025.
 */
const month = (m: string, over: Partial<PnlMonth> = {}): PnlMonth => ({
  month: m,
  orders: 3,
  by_channel: { restaurante: 40, domicilio: 10 },
  gross_sales: 51.5,
  delivery_income: 1.5,
  vat: 6.73,
  net_sales: 44.77,
  cogs: 12.5,
  gross_margin: 32.27,
  gross_margin_pct: 72.1,
  expenses: [{ name: "Arriendo", amount: 300 }],
  expenses_total: 300,
  purchases_expensed: 25,
  waste: 1.25,
  adjustments: 0,
  courtesies: 0,
  delivery_cost: 2,
  payroll: 0,
  // D73: la línea «Salidas y utilidades» (PnlMonth es Record<PnlLine, number>).
  settlements: 0,
  depreciation: 0,
  operating_total: 328.25,
  operating_result: -295.98,
  other_income: 0,
  result: -295.98,
  ...over,
});

describe("rangos por defecto y el mes", () => {
  it("los últimos 6 meses completos y los últimos 30 días", () => {
    expect(defaultMonthRange("2026-10-13")).toEqual({
      from: "2026-05-01",
      to: "2026-10-31",
    });
    expect(defaultMonthRange("2026-02-10")).toEqual({
      from: "2025-09-01",
      to: "2026-02-28",
    });
    expect(defaultDayRange("2026-10-13")).toEqual({
      from: "2026-09-14",
      to: "2026-10-13",
    });
  });

  it("acepta solo YYYY-MM y navega al mes anterior y siguiente", () => {
    expect(parseMonthKey("2026-03", "2026-10-13")).toBe("2026-03");
    expect(parseMonthKey("2026-13", "2026-10-13")).toBe("2026-10");
    expect(parseMonthKey(null, "2026-10-13")).toBe("2026-10");
    expect(neighbourMonths("2026-01")).toEqual({ prev: "2025-12", next: "2026-02" });
    expect(neighbourMonths("2026-12")).toEqual({ prev: "2026-11", next: "2027-01" });
  });
});

describe("CSV y gráfico", () => {
  it("el estado de resultados sale con una columna por mes y una fila por línea", () => {
    const labels = Object.fromEntries(
      PNL_LINES.map((l) => [l, l.toUpperCase()])
    ) as Record<PnlLine, string>;
    const csv = pnlCsv(
      [month("2025-06"), month("2025-07", { net_sales: 100 })],
      labels,
      "Línea"
    );
    const lines = csv.split("\n");
    expect(lines[0]).toBe("Línea;2025-06;2025-07");
    expect(lines).toHaveLength(PNL_LINES.length + 1);
    // D99 (F-300, docs/09): los montos con la coma decimal y dos decimales;
    // antes, «44.77;100» y «-295.98».
    expect(lines[4]).toBe("NET_SALES;44,77;100,00");
    // F-212: después del resultado operativo, los otros ingresos y el resultado del mes.
    expect(lines[lines.length - 1]).toBe("RESULT;-295,98;-295,98");
  });

  it("D73 (F-283): «Salidas y utilidades» va justo después de la nómina y antes de la depreciación", () => {
    const labels = Object.fromEntries(
      PNL_LINES.map((l) => [l, l.toUpperCase()])
    ) as Record<PnlLine, string>;
    const lines = pnlCsv([month("2025-06", { settlements: 100 })], labels, "Línea").split(
      "\n"
    );
    // D99 (F-300, docs/09): los montos con la coma decimal y dos decimales;
    // antes, «100» y «0».
    const at = lines.indexOf("SETTLEMENTS;100,00");
    expect(at).toBeGreaterThan(0);
    expect(lines[at - 1]).toBe("PAYROLL;0,00");
    expect(lines[at + 1]).toBe("DEPRECIATION;0,00");
  });

  it("D73 (F-258, F-283): el CSV del flujo trae la nómina estimada después de los motorizados", () => {
    const day = {
      day: "2025-06-30",
      by_method: {},
      inflow: 0,
      purchases: 0,
      expenses: 10,
      drivers: 2,
      payroll: 724.4,
      refunds: 15,
      outflow: 751.4,
      net: -751.4,
      balance: -751.4,
    };
    const header = ["D", "E", "C", "G", "M", "N", "Dv", "S", "Nt", "Sd"];
    const rows = cashflowCsv(
      [day, { ...day, day: "2025-07-01", payroll: undefined }],
      header
    )
      .split("\n")
      .slice(1)
      .map((r) => r.split(";"));
    // D99 (F-300, docs/09): los montos con la coma decimal y dos decimales;
    // antes, «0», «10», «724.4» y «-751.4».
    expect(rows[0]).toEqual([
      "2025-06-30",
      "0,00",
      "0,00",
      "10,00",
      "2,00",
      "724,40",
      "15,00",
      "751,40",
      "-751,40",
      "-751,40",
    ]);
    // Sin la columna (un flujo de antes de D73), 0 (D99: «0,00»).
    expect(rows[1][5]).toBe("0,00");
  });

  it("el margen por plato escapa el nombre y deja vacío lo que no se conoce", () => {
    const csv = dishesCsv(
      [
        {
          id: "x",
          name: 'Rack "especial"; de la casa',
          category: "carnes",
          active: true,
          price: 10,
          has_recipe: false,
          cost_incomplete: false,
          recipe_cost: null,
          margin: null,
          margin_pct: null,
          units: 5,
          revenue: 50,
          cogs: null,
          contribution: null,
        },
      ],
      [
        "Plato",
        "Cat",
        "Precio",
        "Costo",
        "Margen",
        "%",
        "U",
        "Ingreso",
        "Costo v.",
        "Contr.",
      ]
    );
    // D99 (F-300, docs/09): el precio y el ingreso con la coma decimal y dos
    // decimales, y las unidades como las cuenta la base; antes, «10» y «50».
    expect(csv.split("\n")[1]).toBe(
      '"Rack ""especial""; de la casa";carnes;10,00;;;;5;50,00;;'
    );
  });

  it("los días del flujo se vuelven puntos del gráfico de barras", () => {
    expect(
      cashflowPoints([
        {
          day: "2025-06-10",
          by_method: { efectivo: 20 },
          inflow: 20,
          purchases: 0,
          expenses: 10,
          drivers: 0,
          outflow: 10,
          net: 10,
          balance: 10,
        },
      ])
    ).toEqual([{ date: "2025-06-10", revenue: 20, expenses: 10, household: 0, net: 10 }]);
  });
});

describe("breakEvenGap", () => {
  it("cuánto falta para el equilibrio, 0 si ya se cubrió o no hay margen", () => {
    const base = {
      fixed_costs: 327,
      gross_margin_pct: 72.1,
      avg_unit_price: 10,
      dishes_needed: 46,
      reached: false,
    };
    expect(breakEvenGap({ ...base, sales_needed: 453.67, net_sales: 44.77 })).toBe(408.9);
    expect(
      breakEvenGap({ ...base, sales_needed: 400, net_sales: 500, reached: true })
    ).toBe(0);
    expect(
      breakEvenGap({ ...base, sales_needed: null, net_sales: 0, reached: null })
    ).toBe(0);
  });
});
