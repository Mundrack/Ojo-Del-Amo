import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { formatPeriod } from "@/lib/payroll-pure";
import {
  groupBySection,
  statementSectionKey,
  statementsCsvRows,
  type StatementRow,
  type StatementsData,
} from "@/lib/accounting-reports-pure";
import { unclassifiedParts } from "@/lib/accounting-auto-pure";
import { defaultCloseYear } from "@/lib/accounting-pure";
import { createTranslator } from "next-intl";
import es from "@/messages/es.json";
import en from "@/messages/en.json";

/** El texto de un archivo del repositorio (guardias sobre el código). */
const source = (path: string) => readFileSync(join(process.cwd(), path), "utf8");

/**
 * Lote 4, frente p3 (revisión visual del 3-nov-2026): cómo se muestran los
 * libros. Ninguna de estas pruebas cambia una cifra: miran los textos, el
 * orden y la agrupación con que el panel presenta lo que devuelve la base.
 */
describe("el mes dentro de una frase (Conciliaciones, la salida de RRHH)", () => {
  // Integración del lote 4: D109 escribe el mes siempre en minúscula y el
  // título que es solo el mes lo pone en mayúscula con CSS, así que el
  // `capitalize` de este frente sobra y las frases ya no lo piden.
  it("en minúscula dentro de la frase", () => {
    expect(formatPeriod("2026-11-01", "es")).toBe("noviembre de 2026");
    // El inglés ya trae la mayúscula: no cambia.
    expect(formatPeriod("2026-11-01", "en")).toBe("November 2026");
  });

  it("«Conciliaciones de {month}» y «Nómina de {period}» piden el mes en minúscula", () => {
    expect(source("components/admin/accounting/ReconciliationPanel.tsx")).toMatch(
      /t\("title", \{ month: formatPeriod\(`\$\{data\.month\}-01`, locale\) \}\)/
    );
    expect(source("components/admin/rrhh/annual/TerminationDetail.tsx")).toMatch(
      /period: formatPeriod\(data\.last_payroll\.period, locale\)/
    );
  });
});

/**
 * NIIF para las PYMES, Sección 4 (párrafos 4.4 a 4.8): el estado de
 * situación financiera presenta los activos corrientes y no corrientes y los
 * pasivos corrientes y no corrientes como categorías separadas. La captura
 * del 3-nov mostraba «Corriente, No corriente, Corriente, Patrimonio»: el
 * segundo «Corriente» (2.1.02, pasivo) no se distinguía del primero.
 */
describe("las secciones del estado de situación financiera", () => {
  const row = (
    type: StatementRow["type"],
    section: StatementRow["section"],
    code: string,
    amount: number
  ): StatementRow => ({ account_id: code, code, name: code, type, section, amount });
  // La forma de la captura: caja y bancos, propiedad y su depreciación, una
  // compra por conciliar y el capital.
  const rows = [
    row("asset", "current", "1.1.01", 76.08),
    row("asset", "current", "1.1.03", 17089.89),
    row("asset", "non_current", "1.2.01", 82650),
    row("asset", "non_current", "1.2.03", -12585.77),
    row("liability", "current", "2.1.02", 183.05),
    row("equity", "equity", "3.1", 83717.17),
  ];

  it("el pasivo corriente es un grupo aparte del activo corriente", () => {
    expect(groupBySection(rows).map((g) => [g.type, g.section, g.rows.length])).toEqual([
      ["asset", "current", 2],
      ["asset", "non_current", 2],
      ["liability", "current", 1],
      ["equity", "equity", 1],
    ]);
    // Dos clases seguidas con la misma sección no se juntan.
    expect(
      groupBySection([
        row("asset", "non_current", "1.2.01", 1),
        row("liability", "non_current", "2.2.01", 1),
      ]).map((g) => g.type)
    ).toEqual(["asset", "liability"]);
  });

  it("cada grupo tiene su nombre, en español y en inglés", () => {
    const label = (messages: typeof es, key: string) =>
      key
        .split(".")
        .reduce<unknown>(
          (node, k) => (node as Record<string, unknown>)?.[k],
          messages.admin.accounting.statements
        );
    const names = (messages: typeof es) =>
      groupBySection(rows).map((g) =>
        label(messages, statementSectionKey(g.type, g.section))
      );
    expect(names(es)).toEqual([
      "Activo corriente",
      "Activo no corriente",
      "Pasivo corriente",
      "Patrimonio",
    ]);
    expect(names(en)).toEqual([
      "Current assets",
      "Non-current assets",
      "Current liabilities",
      "Equity",
    ]);
    // Ingresos y gastos ya son unívocos: conservan su nombre.
    expect(statementSectionKey("income", "operating_income")).toBe(
      "sections.operating_income"
    );
  });

  it("la columna «Sección» del CSV dice la clase y la pantalla usa la misma clave", () => {
    const data: StatementsData = {
      legal_entity_id: "x",
      from: "2026-11-01",
      to: "2026-11-30",
      income_statement: { rows: [], income: 0, expenses: 0, result: 0, ytd_result: 0 },
      financial_position: {
        rows,
        assets: 87230.2,
        liabilities: 183.05,
        equity: 83717.17,
        open_result: 3329.98,
        balanced: true,
      },
    };
    const csv = statementsCsvRows(data, {
      section: (s, type) => statementSectionKey(type, s),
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
    expect(csv.slice(4, 8).map((r) => r[0])).toEqual([
      "sections_by_type.asset.current",
      "sections_by_type.asset.current",
      "sections_by_type.asset.non_current",
      "sections_by_type.asset.non_current",
    ]);
    expect(csv[8][0]).toBe("sections_by_type.liability.current");
    const view = source("components/admin/accounting/StatementsReport.tsx");
    expect(view).toMatch(/section: \(s, type\) => t\(statementSectionKey\(type, s\)\)/);
    expect(view).toMatch(/label=\{t\(statementSectionKey\(g\.type, g\.section\)\)\}/);
  });
});

/**
 * La revisión del 3-nov vio «1 pedidos cobrados en el mes.» y, en el
 * Resumen, «Hay 0 gastos fijos y 2 movimientos de caja sin clasificar»
 * arriba y «Nada por clasificar» abajo: los orígenes sin cuenta (sin
 * asiento) y el saldo de las cuentas «por clasificar» de los libros son dos
 * cosas distintas con el mismo nombre.
 */
describe("los conteos de Contabilidad y Activos van en singular o plural", () => {
  const tr = (messages: typeof es, locale: string, namespace: string) =>
    createTranslator({ locale, messages, namespace: namespace as never }) as unknown as (
      key: string,
      values?: Record<string, string | number>
    ) => string;

  it("el aviso de lo sin cuenta nombra solo lo que hay", () => {
    expect(unclassifiedParts({ expenses: 0, cash_movements: 2 })).toEqual([
      { key: "unclassified_cash", count: 2 },
    ]);
    expect(unclassifiedParts({ expenses: 1, cash_movements: 0 })).toEqual([
      { key: "unclassified_expenses", count: 1 },
    ]);
    expect(unclassifiedParts({ expenses: 0, cash_movements: 0 })).toEqual([]);
    const t = tr(es, "es", "admin.accounting.summary");
    expect(
      t("unclassified", { items: t("unclassified_cash", { count: 2 }), total: 2 })
    ).toBe(
      "Hay 2 movimientos de caja sin cuenta: hasta clasificarlos, el mes no cierra."
    );
    expect(
      t("unclassified", { items: t("unclassified_expenses", { count: 1 }), total: 1 })
    ).toBe("Hay 1 gasto fijo sin cuenta: hasta clasificarlo, el mes no cierra.");
    const te = tr(en, "en", "admin.accounting.summary");
    expect(
      te("unclassified", { items: te("unclassified_cash", { count: 1 }), total: 1 })
    ).toBe(
      "1 cash movement has no account: the month cannot close until it is classified."
    );
    // La tarjeta de los libros ya no dice «Nada por clasificar» a secas.
    expect(t("suspense_title")).toBe("Por clasificar en los libros");
    const view = source("components/admin/accounting/AccountingSummary.tsx");
    expect(view).toMatch(/unclassifiedParts\(data\.unclassified\)/);
    expect(view).toMatch(/t\("unclassified_sources", \{ items: unclassifiedItems \}\)/);
    expect(view).not.toMatch(/expenses: data\.unclassified\.expenses/);
  });

  it("uno es singular y dos es plural, en español y en inglés", () => {
    const cases: [string, string, Record<string, number>, string, string][] = [
      [
        "admin.accounting.reconciliation",
        "sales_orders",
        { count: 1 },
        "1 pedido cobrado en el mes.",
        "1 order paid in the month.",
      ],
      [
        "admin.accounting.reconciliation",
        "sales_orders",
        { count: 2 },
        "2 pedidos cobrados en el mes.",
        "2 orders paid in the month.",
      ],
      [
        "admin.accounting.reconciliation",
        "payroll_runs",
        { count: 1 },
        "1 nómina cerrada del mes.",
        "1 closed payroll run for the month.",
      ],
      [
        "admin.accounting.reconciliation",
        "drafts",
        { count: 1 },
        "1 asiento del mes sigue en borrador.",
        "1 entry of the month is still in draft.",
      ],
      [
        "admin.accounting.reconciliation",
        "sync_errors",
        { count: 1 },
        "1 origen no se pudo pasar a los libros (ver el Resumen).",
        "1 source could not be posted (see the Summary).",
      ],
      [
        "admin.accounting.reconciliation",
        "vat_docs",
        { invoices: 1, notes: 0 },
        "1 factura y 0 notas de crédito autorizadas en producción.",
        "1 invoice and 0 credit notes authorized in production.",
      ],
      [
        "admin.accounting.summary",
        "unmapped_roles",
        { count: 1 },
        "1 rol del sistema sin cuenta.",
        "1 system role without an account.",
      ],
      [
        "admin.accounting.entries",
        "approved",
        { count: 1 },
        "1 asiento aprobado.",
        "1 entry approved.",
      ],
      [
        "admin.assets.summary",
        "pending",
        { n: 1 },
        // Integración del lote 4 (D110): queda el texto de p2, que también
        // concuerda la segunda frase.
        "1 bien tiene meses por poner al día: entra en el próximo cierre.",
        "1 asset has months to catch up: it goes into the next close.",
      ],
      ["admin.assets.list", "title", { n: 1 }, "1 bien", "1 asset"],
      [
        "admin.assets.labels",
        "hint",
        { n: 1 },
        "1 etiqueta: el QR abre la toma física con el código del bien.",
        "1 label: the QR opens the physical count with the asset's code.",
      ],
    ];
    for (const [ns, key, values, esText, enText] of cases) {
      expect(tr(es, "es", ns)(key, values), `${ns}.${key}`).toBe(esText);
      expect(tr(en, "en", ns)(key, values), `${ns}.${key}`).toBe(enText);
    }
    // «4 asientos · $10,00» sigue igual con el monto.
    expect(
      tr(
        es,
        "es",
        "admin.accounting.summary"
      )("drafts_line", { count: 1, amount: "$10,00" })
    ).toBe("1 asiento · $10,00");
  });
});

describe("Periodos y Plan de cuentas", () => {
  it("el cierre del ejercicio propone un año dentro de su campo", () => {
    // La captura: libros desde julio de 2026, hoy 3-nov-2026; proponía 2025.
    expect(defaultCloseYear("2026-11-03", "2026-07-01")).toBe(2026);
    expect(defaultCloseYear("2027-01-10", "2026-07-01")).toBe(2026);
    expect(defaultCloseYear("2028-01-10", "2026-07-01")).toBe(2027);
    expect(defaultCloseYear("2026-11-03", null)).toBe(2026);
    expect(source("components/admin/accounting/CloseYearPanel.tsx")).toMatch(
      /defaultCloseYear\(data\.today, data\.settings\.start_date\)/
    );
  });

  it("en el árbol, «Editar» no baja de línea con un nombre largo", () => {
    const panel = source("components/admin/accounting/ChartOfAccountsPanel.tsx");
    const row = panel.slice(panel.indexOf("{tree.map((a) => ("));
    expect(row).toMatch(/className="flex items-center justify-between gap-2 py-1\.5"/);
    expect(row).not.toMatch(/flex flex-wrap items-center justify-between/);
    expect(row).toMatch(/min-w-0 flex-1/);
    expect(row).toMatch(/className="shrink-0 text-xs text-ojo-gold underline"/);
  });
});
