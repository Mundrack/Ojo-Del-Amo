import { describe, expect, it } from "vitest";
import { csvAmount as accountingCsvAmount } from "@/lib/accounting-reports-pure";
import { csvAmount, csvNumber, csvSafeText } from "@/lib/csv-pure";
import {
  cashflowCsv,
  dishesCsv,
  householdCsv,
  pnlCsv,
  PNL_LINES,
  type CashflowDay,
  type DishMargin,
  type HouseholdMonth,
  type PnlLine,
  type PnlMonth,
} from "@/lib/finance-advanced-pure";
import { lossesCsv, type LossesReport } from "@/lib/finance-losses-pure";
import {
  MOVEMENT_KINDS,
  movementsCsv,
  type InventoryMovement,
  type MovementKind,
} from "@/lib/inventory-pure";

/**
 * F-300 (D99, docs/09): los CSV de Finanzas (resultados, platos, pérdidas,
 * flujo y hogar) y los movimientos de Inventario llevan la coma decimal, como
 * los de Contabilidad y el rol general (docs/36 §6, D54), con los ayudantes
 * de `lib/csv-pure.ts`: con el punto, un Excel con la coma decimal no abre
 * esas cifras como números. Los montos van con dos decimales (`csvAmount`);
 * las cantidades, los conteos, los porcentajes y los costos unitarios, con
 * los decimales de la base (`csvNumber`: hasta tres en un stock, hasta cuatro
 * en un costo promedio). Los casos son los de `finanzas-avanzadas.test.ts` e
 * `inventario-movimientos.test.ts`, más un plato con receta y una venta con
 * cuatro decimales de costo.
 */

/** Un mes del estado de resultados (el de `finanzas-avanzadas.test.ts`). */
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
  settlements: 0,
  depreciation: 0,
  operating_total: 328.25,
  operating_result: -295.98,
  other_income: 0,
  result: -295.98,
  ...over,
});
const PNL_LABELS = Object.fromEntries(
  PNL_LINES.map((l) => [l, l.toUpperCase()])
) as Record<PnlLine, string>;

/** Un día del flujo con la nómina estimada (el de `finanzas-avanzadas.test.ts`). */
const DAY: CashflowDay = {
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

/** Un mes del hogar, con cifras que cuadran: −295,98 − (205 + 12,50). */
const HOUSEHOLD: HouseholdMonth = {
  month: "2025-06",
  operating_result: -295.98,
  household_expenses: 205,
  household_purchases: 12.5,
  household_total: 217.5,
  after_household: -513.48,
};

/** Un plato sin receta (el de `finanzas-avanzadas.test.ts`) y uno con receta. */
const NO_RECIPE: DishMargin = {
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
};
/**
 * Con receta, como lo arma `finance_dish_margin`: el costo con cuatro
 * decimales, el margen con dos y el margen % con uno (10 − 6,4523 = 3,55;
 * 35,5 %; 5 × 6,4523 = 32,26; 50 − 32,26 = 17,74).
 */
const WITH_RECIPE: DishMargin = {
  ...NO_RECIPE,
  id: "y",
  name: "Costillar",
  has_recipe: true,
  recipe_cost: 6.4523,
  margin: 3.55,
  margin_pct: 35.5,
  cogs: 32.26,
  contribution: 17.74,
};
const DISH_HEADER = ["P", "C", "Pr", "Co", "M", "%", "U", "I", "Cv", "Ct"];

const LOSSES: LossesReport["dishes"] = [
  {
    menu_item_id: null,
    name: "Nombre",
    remakes: 2,
    courtesies: 1,
    removals: 0,
    cost: 12.5,
    refunded: 3,
  },
];

/** El movimiento de `inventario-movimientos.test.ts`. */
const MOVEMENT: InventoryMovement = {
  id: 7,
  at: "2026-10-13T17:00:00Z",
  item_id: "11111111-1111-4111-8111-111111111111",
  item: "Queso",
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
const KIND_LABELS = Object.fromEntries(MOVEMENT_KINDS.map((k) => [k, k])) as Record<
  MovementKind,
  string
>;
const MOVEMENT_HEADER = ["W", "I", "K", "Q", "U", "Uc", "T", "B", "A", "R", "E"];

/** Lee el CSV («;», comillas dobles) en filas de celdas. */
function parse(text: string): string[][] {
  const rows: string[][] = [];
  let row: string[] = [];
  let cell = "";
  let quoted = false;
  for (let i = 0; i < text.length; i++) {
    const ch = text[i];
    if (quoted) {
      if (ch === '"' && text[i + 1] === '"') {
        cell += '"';
        i++;
      } else if (ch === '"') quoted = false;
      else cell += ch;
    } else if (ch === '"') quoted = true;
    else if (ch === ";") {
      row.push(cell);
      cell = "";
    } else if (ch === "\n") {
      row.push(cell);
      rows.push(row);
      row = [];
      cell = "";
    } else cell += ch;
  }
  row.push(cell);
  rows.push(row);
  return rows;
}

describe("los ayudantes de lib/csv-pure.ts (D99)", () => {
  it("csvAmount: dos decimales y la coma, sin miles", () => {
    expect(csvAmount(1234.5)).toBe("1234,50");
    expect(csvAmount(-1.5)).toBe("-1,50");
    expect(csvAmount(0)).toBe("0,00");
    expect(csvAmount(2.3456)).toBe("2,35");
  });

  it("csvNumber: la coma y los decimales que trae la base, sin redondear", () => {
    expect(csvNumber(-0.5)).toBe("-0,5");
    expect(csvNumber(2.3333)).toBe("2,3333");
    expect(csvNumber(-0.125)).toBe("-0,125");
    expect(csvNumber(5)).toBe("5");
  });

  it("un negativo con coma sigue siendo un número para csvSafeText (S17)", () => {
    expect(csvSafeText(csvNumber(-0.5))).toBe("-0,5");
    expect(csvSafeText(csvAmount(-751.4))).toBe("-751,40");
  });

  it("hay un solo csvAmount: el de Contabilidad es el mismo de csv-pure", () => {
    expect(accountingCsvAmount).toBe(csvAmount);
  });
});

describe("los CSV de Finanzas con la coma decimal (F-300)", () => {
  it("el flujo de caja: cada monto con la coma, también la nómina que falta", () => {
    const rows = parse(
      cashflowCsv([DAY, { ...DAY, day: "2025-07-01", payroll: undefined }], [])
    ).slice(1);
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
    expect(rows[1][5]).toBe("0,00");
  });

  it("el estado de resultados: una columna por mes, con la coma", () => {
    const lines = pnlCsv(
      [month("2025-06"), month("2025-07", { net_sales: 100 })],
      PNL_LABELS,
      "Línea"
    ).split("\n");
    expect(lines[0]).toBe("Línea;2025-06;2025-07");
    expect(lines[4]).toBe("NET_SALES;44,77;100,00");
    expect(lines.at(-1)).toBe("RESULT;-295,98;-295,98");
  });

  it("el hogar: las cinco cifras del mes con la coma", () => {
    expect(householdCsv([HOUSEHOLD], ["M", "R", "G", "C", "T", "D"]).split("\n")[1]).toBe(
      "2025-06;-295,98;205,00;12,50;217,50;-513,48"
    );
  });

  it("el margen por plato: los montos con dos decimales y el costo de la receta con sus cuatro", () => {
    const lines = dishesCsv([NO_RECIPE, WITH_RECIPE], DISH_HEADER).split("\n");
    expect(lines[1]).toBe('"Rack ""especial""; de la casa";carnes;10,00;;;;5;50,00;;');
    expect(lines[2]).toBe("Costillar;carnes;10,00;6,4523;3,55;35,5;5;50,00;32,26;17,74");
  });

  it("las pérdidas por plato: los conteos tal cual y los montos con la coma", () => {
    expect(lossesCsv(LOSSES, ["N", "R", "C", "Q", "Co", "D"]).split("\n")[1]).toBe(
      "Nombre;2;1;0;12,50;3,00"
    );
  });
});

describe("los movimientos de Inventario con la coma decimal (F-300)", () => {
  it("las cantidades y los costos con la coma y sus decimales; el negativo sin «'»", () => {
    // Otra venta al promedio de 2,3333: 0,125 × 2,3333 = 0,2917 (cuatro
    // decimales, como total_cost) y el saldo con tres (balance_after).
    const sale = {
      ...MOVEMENT,
      id: 8,
      quantity: -0.125,
      unit_cost: 2.3333,
      total_cost: -0.2917,
      balance_after: 9.375,
      avg_cost_after: 2.3333,
    };
    const lines = movementsCsv([MOVEMENT, sale], KIND_LABELS, MOVEMENT_HEADER).split(
      "\n"
    );
    expect(lines[1]).toBe("2026-10-13T17:00:00Z;Queso;venta;-0,5;kg;2,5;-1,25;9,5;2,5;;");
    expect(lines[2]).toBe(
      "2026-10-13T17:00:00Z;Queso;venta;-0,125;kg;2,3333;-0,2917;9,375;2,3333;;"
    );
  });
});

describe("ninguna cifra de estos CSV sale con punto (D99)", () => {
  const NUMBER_CELL = /^-?\d+(,\d+)?$/;
  /** Cada CSV con las columnas que llevan cifras. */
  const files: [string, string, number[]][] = [
    ["flujo", cashflowCsv([DAY], []), [1, 2, 3, 4, 5, 6, 7, 8, 9]],
    ["resultados", pnlCsv([month("2025-06")], PNL_LABELS, "Línea"), [1]],
    ["hogar", householdCsv([HOUSEHOLD], []), [1, 2, 3, 4, 5]],
    [
      "platos",
      dishesCsv([NO_RECIPE, WITH_RECIPE], DISH_HEADER),
      [2, 3, 4, 5, 6, 7, 8, 9],
    ],
    ["pérdidas", lossesCsv(LOSSES, []), [1, 2, 3, 4, 5]],
    [
      "movimientos",
      movementsCsv([MOVEMENT], KIND_LABELS, MOVEMENT_HEADER),
      [3, 5, 6, 7, 8],
    ],
  ];

  it.each(files)("%s", (_name, csv, columns) => {
    const rows = parse(csv).slice(1);
    expect(rows.length).toBeGreaterThan(0);
    for (const row of rows)
      for (const c of columns)
        if (row[c] !== "")
          expect(row[c], `columna ${c}: «${row[c]}»`).toMatch(NUMBER_CELL);
  });
});
