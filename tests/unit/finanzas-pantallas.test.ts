import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";

/**
 * Lote 4, frente p3 (revisión visual del 3-nov-2026): cómo se ven las
 * pantallas de Finanzas. Guardias sobre el código de lo que no tiene cálculo
 * (el ancho del celular, las leyendas y las notas de los gráficos); lo que sí
 * lo tiene se prueba en su módulo puro.
 */
const source = (path: string) => readFileSync(join(process.cwd(), path), "utf8");
/** El cuerpo de una función exportada de un archivo (hasta la siguiente). */
function body(path: string, name: string): string {
  const text = source(path);
  const start = text.indexOf(`export async function ${name}`);
  expect(start, `${name} en ${path}`).toBeGreaterThanOrEqual(0);
  const next = text.indexOf("export ", start + 1);
  return text.slice(start, next < 0 ? undefined : next);
}

describe("Finanzas → Resumen en el celular (390 px)", () => {
  it("«De dónde sale la meta» va en una columna y el monto no se monta en la etiqueta", () => {
    const goal = body(
      "components/admin/finance/summary/MonthSections.tsx",
      "MonthGoalSection"
    );
    expect(goal).toMatch(/grid grid-cols-1 sm:grid-cols-2 gap-3 text-sm/);
    expect(goal).not.toMatch(/"grid grid-cols-2 gap-3 text-sm"/);
    expect(goal).toMatch(/<span className="min-w-0 text-ojo-cream\/70">/);
    expect(goal).toMatch(/shrink-0 whitespace-nowrap tabular-nums/);
  });

  it("el balance de 60 días se apila en el celular", () => {
    const balance = body(
      "components/admin/finance/summary/OverviewSections.tsx",
      "BalanceSection"
    );
    expect(balance).toMatch(/grid grid-cols-1 sm:grid-cols-3 gap-4 text-center/);
  });

  it("el gráfico de 60 días tiene una sola leyenda, la del gráfico", () => {
    const chart = body(
      "components/admin/finance/summary/OverviewSections.tsx",
      "RevExpSection"
    );
    expect(chart).not.toMatch(/<Legend/);
    expect(chart).toMatch(/<AreaRevExp data=\{points\} \/>/);
    expect(source("components/admin/charts/AreaRevExp.tsx")).toMatch(/<Legend/);
    expect(source("components/admin/finance/summary/FinanceAtoms.tsx")).not.toMatch(
      /export function Legend/
    );
  });
});

describe("los textos de los gráficos de Finanzas", () => {
  it("Contraste: «Cada barra = 1 …» va con el gráfico de barras, no con el de áreas", () => {
    const page = source("app/admin/(panel)/finanzas/comparativo/page.tsx");
    const area = page.indexOf("<AreaRevExp data={points} />");
    const note = page.indexOf("{t(`bar_${chartMode}`)}");
    const bars = page.indexOf("<BarsPeriod data={chartData} mode={chartMode} />");
    expect(area).toBeGreaterThan(0);
    // La nota está entre el gráfico de áreas y el de barras: en la cabecera de «Neto por …».
    expect(note).toBeGreaterThan(area);
    expect(note).toBeLessThan(bars);
    expect(page.slice(note, bars)).toMatch(/net_by_|<\/div>/);
  });

  it("Diario: «Toca un día», no «Haz click»", () => {
    const es = JSON.parse(source("messages/es.json"));
    expect(es.admin.finance.diary.hint).toMatch(/^Toca un día/);
    expect(JSON.stringify(es)).not.toMatch(/\bclick\b/i);
  });

  it("Flujo de caja: la leyenda dice Entradas, Salidas y Neto, como la tabla", () => {
    const view = source("components/admin/finance/advanced/CashflowView.tsx");
    expect(view).toMatch(/revenue: t\("columns\.inflow"\)/);
    expect(view).toMatch(/expenses: t\("columns\.outflow"\)/);
    expect(view).toMatch(/net: t\("columns\.net"\)/);
    const bars = source("components/admin/charts/BarsPeriod.tsx");
    expect(bars).toMatch(/name=\{labels\?\.revenue \?\? t\("revenue"\)\}/);
    expect(bars).toMatch(/name=\{labels\?\.expenses \?\? t\("expenses"\)\}/);
    expect(bars).toMatch(/name=\{labels\?\.net \?\? t\("net"\)\}/);
  });
});
