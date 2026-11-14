import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import {
  cashflowMethod,
  dishesCsv,
  dishNetPrice,
  dishNetRevenue,
  wholeMonthRange,
  type DishMargin,
  type PnlMonth,
} from "@/lib/finance-advanced-pure";
import {
  pnlCategoryTotal,
  pnlExpenseAmount,
  pnlExpenseGroups,
} from "@/lib/finance-pnl-pure";
import { calendarPeriods } from "@/lib/finance-periods-pure";
import { EXPENSE_CATEGORIES } from "@/lib/expense-categories-pure";
import es from "@/messages/es.json";
import en from "@/messages/en.json";

/**
 * D119 (lote 6, frente r2: «Finanzas: cada cifra cuadra con la base»), lo que
 * se ve en pantalla. Lo que calcula la base lo prueban
 * `verificar-finanzas.sql` §21 y `verificar-perdidas-reporte.sql` §4.
 */
const source = (path: string) => readFileSync(join(process.cwd(), path), "utf8");

const month = (expenses: PnlMonth["expenses"]): PnlMonth =>
  ({
    month: "2026-10",
    orders: 0,
    by_channel: {},
    gross_margin_pct: null,
    expenses,
  }) as unknown as PnlMonth;

describe("Resultados: el detalle de gastos por rubro (D119)", () => {
  // El escenario de la revisión: «Arriendo» de 620 hasta el 15-oct y de 930
  // desde el 16 (el flujo de «Ya no se paga» y un gasto nuevo con el mismo
  // nombre), y la luz.
  const oct = month([
    { name: "Arriendo", amount: 480, category: "arriendo" },
    { name: "Arriendo", amount: 300, category: "arriendo" },
    { name: "Luz", amount: 90, category: "servicios" },
  ]);

  it("la fila de un nombre suma todos sus gastos del mes, como el subtotal del rubro", () => {
    expect(pnlExpenseAmount(oct, "arriendo", "Arriendo")).toBe(780);
    expect(pnlCategoryTotal(oct, "arriendo")).toBe(780);
    expect(pnlExpenseAmount(oct, "servicios", "Luz")).toBe(90);
  });

  it("cada nombre aparece una vez en su rubro, y un mismo nombre en otro rubro va aparte", () => {
    const nov = month([
      { name: "Arriendo", amount: 930, category: "arriendo" },
      { name: "Arriendo", amount: 50, category: "otros" },
      { name: "Sin rubro", amount: 10 },
    ]);
    const groups = pnlExpenseGroups([oct, nov], EXPENSE_CATEGORIES);
    expect(groups.find((g) => g.category === "arriendo")?.names).toEqual(["Arriendo"]);
    expect(groups.find((g) => g.category === "otros")?.names).toEqual([
      "Arriendo",
      "Sin rubro",
    ]);
    expect(pnlExpenseAmount(nov, "arriendo", "Arriendo")).toBe(930);
    expect(pnlExpenseAmount(nov, "otros", "Arriendo")).toBe(50);
    expect(pnlExpenseAmount(nov, "otros", "Sin rubro")).toBe(10);
    expect(groups.map((g) => g.category)).toEqual(
      EXPENSE_CATEGORIES.filter((c) => ["arriendo", "servicios", "otros"].includes(c))
    );
  });

  it("la tabla usa la suma, no el primero que encuentra", () => {
    const table = source("components/admin/finance/advanced/PnlTable.tsx");
    expect(table).toMatch(/pnlExpenseAmount\(m, g\.category, name\)/);
    expect(table).not.toMatch(/expenses\.find\(/);
  });
});

describe("Resultados y Hogar por meses completos (D119)", () => {
  it("un rango dentro de los meses se lleva a los meses completos y lo dice", () => {
    expect(wholeMonthRange({ from: "2026-10-15", to: "2026-10-20" })).toEqual({
      from: "2026-10-01",
      to: "2026-10-31",
      adjusted: true,
    });
    expect(wholeMonthRange({ from: "2028-01-15", to: "2028-02-10" })).toEqual({
      from: "2028-01-01",
      to: "2028-02-29",
      adjusted: true,
    });
    expect(wholeMonthRange({ from: "2026-05-01", to: "2026-10-31" })).toEqual({
      from: "2026-05-01",
      to: "2026-10-31",
      adjusted: false,
    });
  });

  it("las dos pantallas lo usan y avisan con su texto", () => {
    for (const page of [
      "app/admin/(panel)/finanzas/resultados/page.tsx",
      "app/admin/(panel)/finanzas/hogar/page.tsx",
    ]) {
      const text = source(page);
      expect(text).toMatch(/wholeMonthRange\(/);
      expect(text).toMatch(/range\.adjusted && \(/);
      expect(text).toMatch(/tAdv\("whole_months"/);
    }
    expect(es.admin.finance.advanced.whole_months).toMatch(/\{from\}.*\{to\}/);
  });
});

describe("Flujo de caja: el ritmo y las formas de pago (D119)", () => {
  it("la forma de pago de cada día tiene su texto; una desconocida va como «otro»", () => {
    for (const k of [
      "efectivo",
      "tarjeta",
      "transferencia",
      "pendiente",
      "otro",
    ] as const) {
      expect(cashflowMethod(k)).toBe(k);
      expect(es.admin.finance.cashflow.methods[k]).toBeTruthy();
    }
    expect(cashflowMethod("bitcoin")).toBe("otro");
    const view = source("components/admin/finance/advanced/CashflowView.tsx");
    expect(view).toMatch(/t\(`methods\.\$\{cashflowMethod\(k\)\}`\)/);
    expect(view).not.toMatch(/`\$\{k\} \$\{money\(v\)\}`/);
  });

  it("la tarjeta del ritmo dice los días que promedia y que va sin los gastos", () => {
    expect(es.admin.finance.cashflow.cards.trend).toMatch(/sin gastos/);
    expect(es.admin.finance.cashflow.cards.trend).toMatch(/\{days, plural/);
    expect(es.admin.finance.cashflow.cards.trend).not.toMatch(/4 semanas/);
    expect(source("components/admin/finance/advanced/CashflowView.tsx")).toMatch(
      /t\("cards\.trend", \{ days: report\.trend_days \}\)/
    );
    expect(source("lib/finance-advanced.ts")).toMatch(
      /trend_days: Number\(r\.trend_days \?\? 0\)/
    );
  });
});

describe("Contraste: el periodo anterior hasta el mismo día (D119)", () => {
  it("el 4-nov compara del 1 al 4 de noviembre con del 1 al 4 de octubre", () => {
    expect(calendarPeriods("month", "2026-11-04")).toMatchObject({
      currentStart: "2026-11-01",
      currentEnd: "2026-11-04",
      previousStart: "2026-10-01",
      previousEnd: "2026-10-04",
    });
  });

  it("el 31 de marzo, con febrero entero; el año, hasta el mismo día del año pasado", () => {
    expect(calendarPeriods("month", "2026-03-31")).toMatchObject({
      previousStart: "2026-02-01",
      previousEnd: "2026-02-28",
    });
    expect(calendarPeriods("year", "2026-11-04")).toMatchObject({
      currentStart: "2026-01-01",
      currentEnd: "2026-11-04",
      previousStart: "2025-01-01",
      previousEnd: "2025-11-04",
    });
    expect(calendarPeriods("year", "2028-02-29")).toMatchObject({
      previousStart: "2027-01-01",
      previousEnd: "2027-02-28",
    });
  });

  it("la pantalla lo dice", () => {
    expect(es.admin.finance.compare.context_month).toMatch(/mismos días/);
    expect(es.admin.finance.compare.context_year).toMatch(/mismos días/);
  });
});

describe("El mes en curso en Resultados y en la Proyección (D119)", () => {
  it("Resultados avisa que el mes en curso resta los gastos del mes entero y cuenta las reservas futuras", () => {
    const table = source("components/admin/finance/advanced/PnlTable.tsx");
    expect(table).toMatch(/months\.some\(\(m\) => m\.month === currentMonth\)/);
    expect(table).toMatch(/t\("current_month_note"/);
    expect(es.admin.finance.pnl.current_month_note).toMatch(/mes entero/);
    expect(es.admin.finance.pnl.current_month_note).toMatch(
      /reservas de los días que faltan/
    );
  });

  it("la Proyección dice que no suma aparte las reservas ya agendadas", () => {
    expect(es.admin.finance.projection.hint).toMatch(/reservas ya agendadas/);
  });
});

describe("Platos sin IVA (D119, D72)", () => {
  // El caso de la revisión con IVA general: el plato de 10,00 vale 8,70 sin
  // IVA y su margen es 5,70 con 3,00 de costo, no 7,00.
  const dish: DishMargin = {
    id: "p",
    name: "Plato",
    category: "carnes",
    active: true,
    price: 10,
    price_ex_vat: 8.7,
    has_recipe: true,
    cost_incomplete: false,
    recipe_cost: 3,
    margin: 5.7,
    margin_pct: 65.5,
    units: 14,
    revenue: 140,
    revenue_ex_vat: 121.74,
    cogs: 42,
    contribution: 79.74,
  };

  it("la tabla y el CSV muestran el precio y el ingreso sin IVA, de los que salen el margen y la contribución", () => {
    expect(dishNetPrice(dish)).toBe(8.7);
    expect(dishNetRevenue(dish)).toBe(121.74);
    const header = ["N", "C", "P", "R", "M", "M%", "U", "I", "CV", "Co"];
    expect(dishesCsv([dish], header).split("\n")[1]).toBe(
      "Plato;carnes;8,70;3;5,70;65,5;14;121,74;42,00;79,74"
    );
    const table = source("components/admin/finance/advanced/DishMarginTable.tsx");
    expect(table).toMatch(/money\(dishNetPrice\(d\)\)/);
    expect(table).toMatch(/money\(dishNetRevenue\(d\)\)/);
    expect(table).toMatch(/report\.revenue_ex_vat/);
    expect(es.admin.finance.dishes.columns.price).toBe("Precio sin IVA");
    expect(es.admin.finance.dishes.columns.revenue).toBe("Ingreso sin IVA");
  });

  it("una respuesta sin las cifras sin IVA muestra las de la carta", () => {
    const { price_ex_vat: _p, revenue_ex_vat: _r, ...old } = dish;
    void _p;
    void _r;
    expect(dishNetPrice(old)).toBe(10);
    expect(dishNetRevenue(old)).toBe(140);
  });
});

describe("Los textos que no decían lo que hace la cifra (D119)", () => {
  it("el gráfico del Resumen dibuja lo vendido, no lo cobrado", () => {
    expect(es.admin.finance.summary.chart.hint).toMatch(/lo vendido \(cobrado o no/);
    expect(es.admin.finance.summary.chart.hint).not.toMatch(/lo cobrado \+/);
  });

  it("el equilibrio nombra la nómina y la depreciación, y el rubro de mermas, las cortesías", () => {
    expect(es.admin.finance.budget.break_even.hint).toMatch(/nómina y depreciación/);
    expect(es.admin.finance.budget.kinds.waste).toBe("Mermas y cortesías");
  });

  it("el hogar dice de qué sale cada cifra: hasta hoy en el Resumen, el mes entero en Hogar", () => {
    expect(es.admin.finance.summary.household.after).toMatch(/hasta hoy/);
    expect(es.admin.finance.summary.household.month).toMatch(/hasta hoy/);
    expect(es.admin.finance.household.hint).toMatch(/mes entero/);
  });

  // La verificación del frente: el Resumen (financeSummary) resta las
  // compras, los gastos y la nómina hasta hoy; Hogar, el resultado operativo
  // de finance_pnl. No son la misma cuenta, ni al cerrar el mes.
  it("Hogar no dice que el Resumen hace la misma cuenta: dice en qué se diferencian", () => {
    const hint = es.admin.finance.household.hint;
    expect(hint).not.toMatch(/misma cuenta/);
    expect(hint).toMatch(/No es la cuenta del Resumen/);
    expect(hint).toMatch(/hasta hoy y resta todo lo comprado/);
    expect(hint).toMatch(
      /en vez de las compras de inventario, resta el costo de lo vendido/
    );
    for (const line of [
      "mermas",
      "ajustes",
      "cortesías",
      "motorizados",
      "salidas y utilidades",
      "depreciación",
    ]) {
      expect(hint).toContain(line);
    }
    expect(en.admin.finance.household.hint).not.toMatch(/does the same sum/);
    expect(en.admin.finance.household.hint).toMatch(/not the Summary's calculation/);
    const manual = source("docs/dueno/manual/finanzas.md");
    expect(manual).not.toMatch(/hace la misma cuenta/);
    expect(manual).not.toMatch(/mientras el mes no termine/);
    expect(manual).toMatch(/\*\*es otra cuenta\*\*/);
  });

  it("Pérdidas dice que lo devuelto va sin el 10 %, como el Flujo de caja", () => {
    expect(es.admin.finance.losses.hint).toMatch(
      /lo devuelto al quitar platos \(sin el 10 % de servicio, como en el Flujo de caja\)/
    );
    expect(en.admin.finance.losses.hint).toMatch(
      /refunded when removing dishes \(without the 10% service charge, as in Cash flow\)/
    );
  });
});

describe("Las formas de pago del flujo, traducidas con IA, quedan por revisar (D119, docs/20)", () => {
  it("las cinco claves están como auto_ai en los cinco idiomas que no son español ni inglés", () => {
    for (const locale of ["de", "fr", "it", "pt", "zh"]) {
      const pending = JSON.parse(source(`messages/pendientes/${locale}.json`)) as Record<
        string,
        string
      >;
      for (const k of ["efectivo", "tarjeta", "transferencia", "pendiente", "otro"]) {
        expect(pending[`admin.finance.cashflow.methods.${k}`], `${locale} ${k}`).toBe(
          "auto_ai"
        );
      }
    }
  });
});
