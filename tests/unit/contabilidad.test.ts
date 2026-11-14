import { describe, expect, it } from "vitest";
import {
  chartTree,
  draftTotals,
  postableAccounts,
  toCents,
  type DraftLine,
  type LedgerAccount,
} from "@/lib/accounting-pure";
import {
  csvAmount,
  groupBySection,
  monthEnd,
  monthStart,
  statementsCsvRows,
  type StatementsData,
} from "@/lib/accounting-reports-pure";
import {
  defaultGenerateRange,
  sourceLabel,
  mergeSyncResults,
} from "@/lib/accounting-auto-pure";
import { amountOnDay } from "@/lib/finance-pure";
import {
  ACCOUNTING_SECTIONS,
  accountingTabOpens,
  pendingAccountingSection,
} from "@/lib/contabilidad-sections";

const line = (over: Partial<DraftLine>): DraftLine => ({
  account_id: "a",
  debit: "",
  credit: "",
  branch_id: "",
  memo: "",
  ...over,
});

const account = (over: Partial<LedgerAccount>): LedgerAccount => ({
  id: "x",
  code: "1",
  name: "Activo",
  parent_id: null,
  type: "asset",
  section: "current",
  is_postable: false,
  active: true,
  is_suspense: false,
  seeded: true,
  has_lines: false,
  ...over,
});

describe("Contabilidad (G16a): el editor de asientos", () => {
  it("lee montos con coma o punto y en centavos, sin errores de coma flotante", () => {
    expect(toCents("12,50")).toBe(1250);
    expect(toCents("0.1")).toBe(10);
    expect(toCents("")).toBe(0);
    expect(toCents("1.234,56")).toBeNull();
    expect(toCents("-3")).toBeNull();
    expect(toCents("1.005")).toBeNull();
  });

  it("dice si cuadra y si cada línea va a un solo lado con su cuenta", () => {
    const ok = draftTotals([
      line({ debit: "0.1" }),
      line({ debit: "0.2" }),
      line({ credit: "0.3" }),
    ]);
    expect(ok).toMatchObject({
      debit: 0.3,
      credit: 0.3,
      diff: 0,
      linesOk: true,
      balanced: true,
    });
    const off = draftTotals([line({ debit: "10" }), line({ credit: "9,99" })]);
    expect(off.balanced).toBe(false);
    expect(off.diff).toBe(0.01);
    expect(
      draftTotals([line({ debit: "5", credit: "5" }), line({ credit: "5" })]).linesOk
    ).toBe(false);
    expect(
      draftTotals([line({ account_id: "", debit: "5" }), line({ credit: "5" })]).linesOk
    ).toBe(false);
    expect(draftTotals([line({ debit: "5" })]).linesOk).toBe(false);
  });
});

describe("Contabilidad (G16a): el plan de cuentas", () => {
  it("ordena por código como números y sabe la profundidad", () => {
    const tree = chartTree([
      account({ id: "c", code: "1.1.10", parent_id: "b", is_postable: true }),
      account({ id: "b", code: "1.1", parent_id: "a" }),
      account({ id: "d", code: "1.1.2", parent_id: "b", is_postable: true }),
      account({ id: "a", code: "1" }),
    ]);
    expect(tree.map((x) => [x.code, x.depth])).toEqual([
      ["1", 0],
      ["1.1", 1],
      ["1.1.2", 2],
      ["1.1.10", 2],
    ]);
  });

  it("en el editor solo se eligen hojas activas", () => {
    const list = postableAccounts([
      account({ id: "a", code: "1" }),
      account({ id: "b", code: "1.1", is_postable: true }),
      account({ id: "c", code: "1.2", is_postable: true, active: false }),
    ]);
    expect(list.map((x) => x.id)).toEqual(["b"]);
  });
});

describe("Contabilidad (G16a): reportes y pestañas", () => {
  it("el CSV lleva coma decimal (Excel en español) y los meses sus bordes", () => {
    expect(csvAmount(1234.5)).toBe("1234,50");
    expect(monthStart("2026-02-17")).toBe("2026-02-01");
    expect(monthEnd("2028-02-03")).toBe("2028-02-29");
    expect(monthEnd("2026-12-31")).toBe("2026-12-31");
  });

  it("F-287: el CSV de los estados trae los totales y el balance descargado cuadra", () => {
    // El caso de §7 y §10 de verificar-contabilidad.sql (abril de 2025): una
    // venta de 11,50, una salida de caja de 5,00 y un faltante de 1,50.
    const data: StatementsData = {
      legal_entity_id: "e",
      from: "2025-04-01",
      to: "2025-04-30",
      income_statement: {
        rows: [
          {
            account_id: "v",
            code: "4.1.01",
            name: "Ventas",
            type: "income",
            section: "operating_income",
            amount: 10,
          },
          {
            account_id: "g",
            code: "5.3.02",
            name: "Gastos",
            type: "expense",
            section: "operating_expense",
            amount: 5,
          },
          {
            account_id: "f",
            code: "5.3.03",
            name: "Faltantes",
            type: "expense",
            section: "operating_expense",
            amount: 1.5,
          },
        ],
        income: 10,
        expenses: 6.5,
        result: 3.5,
        ytd_result: 3.5,
      },
      financial_position: {
        rows: [
          {
            account_id: "c",
            code: "1.1.01",
            name: "Caja",
            type: "asset",
            section: "current",
            amount: 55,
          },
          {
            account_id: "i",
            code: "2.1.01",
            name: "IVA",
            type: "liability",
            section: "current",
            amount: 1.5,
          },
          {
            account_id: "k",
            code: "3.1",
            name: "Capital",
            type: "equity",
            section: "equity",
            amount: 50,
          },
        ],
        assets: 55,
        liabilities: 1.5,
        equity: 50,
        open_result: 3.5,
        balanced: true,
      },
    };
    const rows = statementsCsvRows(data, {
      section: (s) => `S:${s}`,
      total: "Total",
      income: "Ingresos",
      expenses: "Costos y gastos",
      result: "Resultado del rango",
      ytdResult: "Resultado del ejercicio",
      assets: "Activo",
      liabilities: "Pasivo",
      equity: "Patrimonio",
      openResult: "Resultado sin cerrar",
      check: "Pasivo + Patrimonio + resultado sin cerrar",
    });
    // 3 cuentas + 4 totales + 3 cuentas + 5 totales.
    expect(rows).toHaveLength(15);
    expect(rows[0]).toEqual(["S:operating_income", "4.1.01", "Ventas", "10,00"]);
    expect(rows.slice(3, 7)).toEqual([
      ["Total", "", "Ingresos", "10,00"],
      ["Total", "", "Costos y gastos", "6,50"],
      ["Total", "", "Resultado del rango", "3,50"],
      ["Total", "", "Resultado del ejercicio", "3,50"],
    ]);
    expect(rows.slice(10)).toEqual([
      ["Total", "", "Activo", "55,00"],
      ["Total", "", "Pasivo", "1,50"],
      ["Total", "", "Patrimonio", "50,00"],
      ["Total", "", "Resultado sin cerrar", "3,50"],
      ["Total", "", "Pasivo + Patrimonio + resultado sin cerrar", "55,00"],
    ]);
    // Cuadra: la comprobación es igual al activo.
    expect(rows.at(-1)?.[3]).toBe(rows[10][3]);
  });

  it("las pestañas piden ver los libros; ninguna queda para una fase futura", () => {
    expect(accountingTabOpens({ admin: false, permissions: ["accounting.view"] })).toBe(
      true
    );
    expect(accountingTabOpens({ admin: false, permissions: ["payroll.approve"] })).toBe(
      false
    );
    expect(accountingTabOpens({ admin: true, permissions: [] })).toBe(true);
    expect(pendingAccountingSection("estados")).toBeNull();
    expect(pendingAccountingSection("conciliaciones")).toBeNull();
    expect(pendingAccountingSection("asientos")).toBeNull();
    expect(new Set(ACCOUNTING_SECTIONS.map((s) => s.slug)).size).toBe(
      ACCOUNTING_SECTIONS.length
    );
  });
});

/**
 * G16b: el gemelo de expense_amount_between. Los mismos seis casos de
 * octubre de 2026 de verificar-contabilidad.sql §8, sumados con amountOnDay
 * día por día: si uno de los dos cambia, uno de los dos falla.
 */
describe("Contabilidad (G16b): los gastos fijos del mes y los ayudantes de los automáticos", () => {
  const days = (month: string) => {
    const [y, m] = month.split("-").map(Number);
    const last = new Date(Date.UTC(y, m, 0)).getUTCDate();
    return Array.from(
      { length: last },
      (_, i) => `${month}-${String(i + 1).padStart(2, "0")}`
    );
  };
  const monthTotal = (e: Parameters<typeof amountOnDay>[0], month: string): number =>
    Number(
      days(month)
        .reduce((s, d) => s + amountOnDay(e, d), 0)
        .toFixed(2)
    );
  const expense = (
    amount: number,
    frequency: "unico" | "semanal" | "mensual" | "anual",
    start_date: string,
    bill_day: number | null = null
  ) => ({ amount, frequency, start_date, end_date: null, bill_day });

  it("da los valores de libro de octubre de 2026 (los mismos que el SQL)", () => {
    expect(monthTotal(expense(500, "mensual", "2026-01-01", 5), "2026-10")).toBe(500);
    expect(monthTotal(expense(70, "semanal", "2026-01-01"), "2026-10")).toBe(310);
    expect(monthTotal(expense(1200, "anual", "2026-01-01"), "2026-10")).toBe(101.92);
    expect(monthTotal(expense(120, "anual", "2026-03-01", 10), "2026-10")).toBe(0);
    expect(monthTotal(expense(120, "anual", "2026-03-01", 10), "2026-03")).toBe(120);
    expect(monthTotal(expense(80, "unico", "2026-10-20"), "2026-10")).toBe(80);
    expect(monthTotal(expense(300, "mensual", "2026-10-16"), "2026-10")).toBe(154.84);
  });

  it("nombra un origen sin datos personales y agrupa los estados por sección", () => {
    expect(
      sourceLabel(
        {
          source_type: "order",
          source_id: "x",
          revision: 1,
          effective_date: "2026-10-01",
          debit: 17,
          credit: 0,
          state: { code: "ABCD1234", total: 17, method: "efectivo", customer: "no va" },
        },
        "es"
      )
      // D109: el monto en el idioma del panel; antes «17.00».
    ).toBe("ABCD1234 · $17,00 · efectivo");
    expect(defaultGenerateRange("2026-10-13")).toEqual({
      from: "2026-10-01",
      to: "2026-10-13",
    });
    const row = (section: "current" | "non_current", code: string) => ({
      account_id: code,
      code,
      name: code,
      type: "asset" as const,
      section,
      amount: 1,
    });
    expect(
      groupBySection([
        row("current", "1.1"),
        row("current", "1.2"),
        row("non_current", "1.3"),
      ]).map((g) => [g.section, g.rows.length])
    ).toEqual([
      ["current", 2],
      ["non_current", 1],
    ]);
  });
});

describe("Contabilidad (G16b): generar por tandas", () => {
  it("suma las tandas de una generación y se queda con el último cursor y conteo de borradores", () => {
    const first = mergeSyncResults(null, {
      ok: true,
      synced: 150,
      unchanged: 0,
      error_count: 1,
      drafts: 3,
      next: "order:x",
    });
    expect(first.next).toBe("order:x");
    const all = mergeSyncResults(first, {
      ok: true,
      synced: 20,
      unchanged: 5,
      error_count: 0,
      drafts: 7,
      next: null,
    });
    expect(all).toEqual({
      ok: true,
      synced: 170,
      unchanged: 5,
      skipped: 0,
      error_count: 1,
      drafts: 7,
      next: null,
    });
  });
});

describe("El monto de un origen en el idioma del panel (D109)", () => {
  const base = {
    source_id: "x",
    revision: 1,
    effective_date: "2026-10-01",
    debit: 0,
    credit: 0,
  };
  it("con el formato de formatMoney, también un negativo", () => {
    expect(
      sourceLabel(
        { ...base, source_type: "cash_close", state: { difference: -13.92 } },
        "es"
      )
    ).toBe("Δ -$13,92");
    expect(
      sourceLabel(
        { ...base, source_type: "purchase", state: { item: "Pan", total: 4.5 } },
        "en"
      )
    ).toBe("Pan · $4.50");
  });
});
