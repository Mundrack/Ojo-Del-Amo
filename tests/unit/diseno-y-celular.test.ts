import { readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { createTranslator } from "next-intl";
import es from "@/messages/es.json";
import en from "@/messages/en.json";
import { formatDate, formatTime, formatTimeOrDate } from "@/lib/utils";
import { hasTaxHistoryUntil, type ComplianceEntity } from "@/lib/compliance-pure";
import {
  CHART_AXIS_STROKE,
  CHART_GRID_STROKE,
  CHART_LEGEND_STYLE,
  CHART_TOOLTIP_STYLE,
} from "@/components/admin/charts/chart-theme";

/**
 * Frente «Diseño y celular» de la revisión visual del 3-nov (lote 4): lo que
 * se cortaba, se salía de la pantalla del celular, no se leía en el tema
 * claro o se leía mal. Cada bloque nombra su hallazgo y falla con el código
 * de antes. Las guardias sobre las clases leen el componente (las pruebas
 * unitarias corren en Node, sin navegador), como las de celular-tableta.
 */
const read = (path: string) => readFileSync(path, "utf8");

describe("Panel → Últimas órdenes: un pedido de otro día lleva la fecha", () => {
  const NOW = new Date("2026-11-03T17:00:00Z"); // 12:00 del 3-nov en Quito

  it("el de hoy (en Ecuador) muestra solo la hora", () => {
    const iso = "2026-11-03T17:16:00Z"; // 12:16 del 3-nov
    expect(formatTimeOrDate(iso, "es", NOW)).toBe(formatTime(iso, "es"));
  });

  it("el de otro día muestra la fecha con la hora, aunque en UTC ya sea el mismo día", () => {
    // 02:49 UTC del 3-nov son las 21:49 del 2-nov en Quito: no es de hoy.
    const late = "2026-11-03T02:49:00Z";
    expect(formatTimeOrDate(late, "es", NOW)).toBe(formatDate(late, "es"));
    expect(formatTimeOrDate(late, "es", NOW)).toContain("21:49");
    expect(formatTimeOrDate(late, "es", NOW)).toContain("2026");
    const old = "2026-10-29T02:49:00Z"; // 21:49 del 28-oct
    expect(formatTimeOrDate(old, "en", NOW)).toBe(formatDate(old, "en"));
    expect(formatTimeOrDate("", "es", NOW)).toBe("");
  });

  it("el inicio del panel lo usa en la lista (no la hora sola)", () => {
    const page = read("app/admin/(panel)/page.tsx");
    expect(page).toContain("formatTimeOrDate(o.created_at, locale)");
    expect(page).not.toMatch(/formatTime\(o\.created_at/);
  });
});

describe("Menú en el celular: el nombre del plato no se corta", () => {
  const row = read("components/admin/MenuItemRow.tsx");

  it("el nombre (activo o archivado) no lleva truncate", () => {
    expect(row).not.toMatch(/className="[^"]*\btruncate\b[^"]*">\s*\{item\.name\}/);
    expect(row).toMatch(/className="[^"]*\bbreak-words\b[^"]*">\{item\.name\}/);
  });

  it("en el celular el precio y los botones bajan bajo el nombre; desde sm, al lado", () => {
    expect(row).toMatch(/className="flex flex-col gap-3 sm:flex-row sm:items-start/);
  });
});

describe("Activos: el código y las etiquetas", () => {
  it("la celda del código («AF-0003») no se parte en el guion", () => {
    const list = read("components/admin/assets/AssetsList.tsx");
    expect(list).toMatch(
      /<td className="[^"]*\bwhitespace-nowrap\b[^"]*">\s*<Link\s+href=\{`\/admin\/activos\/bienes\/\$\{a\.id\}`\}/
    );
    expect(list).toMatch(
      /<th className=\{`\$\{TH\} whitespace-nowrap`\}>\{t\("col_code"\)\}/
    );
  });

  it("la etiqueta impresa muestra el nombre en hasta dos líneas, sin puntos suspensivos", () => {
    const labels = read("components/admin/assets/AssetLabels.tsx");
    const name = labels.match(/<span className="([^"]*)">\s*\{a\.name\}\s*<\/span>/);
    expect(name?.[1]).toBeDefined();
    expect(name?.[1]).not.toMatch(/\btruncate\b/);
    expect(name?.[1]).toMatch(/\bline-clamp-2\b/);
    // En Tailwind v4 las utilidades de display van después de line-clamp-* y lo
    // anulan (con «block» gana display:block y el nombre sale en todas sus líneas).
    const displayUtilities = new Set([
      "block",
      "inline",
      "inline-block",
      "flex",
      "inline-flex",
      "grid",
      "inline-grid",
      "flow-root",
      "contents",
      "table",
      "list-item",
    ]);
    const classes = name?.[1]?.split(/\s+/) ?? [];
    expect(classes.filter((c) => displayUtilities.has(c))).toEqual([]);
    // El recuadro que espera al QR no es más ancho que la etiqueta en el celular.
    expect(labels).not.toMatch(/\bh-40 w-40\b/);
  });
});

describe("Marketing → Resumen: «Lo más vendido» dice qué es cada número", () => {
  const tEs = createTranslator({
    locale: "es",
    messages: es,
    namespace: "admin.marketing",
  });
  const tEn = createTranslator({
    locale: "en",
    messages: en,
    namespace: "admin.marketing",
  });

  it("unidades y pedidos, con su singular", () => {
    expect(tEs("summary.top_line", { units: 104, orders: 73 })).toBe(
      "104 unidades · 73 pedidos"
    );
    expect(tEs("summary.top_line", { units: 1, orders: 1 })).toBe("1 unidad · 1 pedido");
    expect(tEn("summary.top_line", { units: 104, orders: 73 })).toBe(
      "104 units · 73 orders"
    );
    expect(tEn("summary.top_line", { units: 1, orders: 1 })).toBe("1 unit · 1 order");
  });

  it("la página usa la clave y no los dos números sueltos", () => {
    const page = read("app/admin/(panel)/marketing/page.tsx");
    expect(page).toContain('t("summary.top_line", { units: r.units, orders: r.orders })');
    expect(page).not.toMatch(/\{r\.units\} · \{r\.orders\}/);
  });
});

/** Los componentes del panel que dibujan con Recharts. */
function chartFiles(dir: string): string[] {
  return readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) return chartFiles(path);
    return name.endsWith(".tsx") && read(path).includes('from "recharts"') ? [path] : [];
  });
}

describe("Gráficos del panel: ejes, cuadrícula y cuadro con los colores del tema", () => {
  const charts = chartFiles("components");

  it("el tema de los gráficos son variables de globals.css (claro y oscuro)", () => {
    for (const value of [
      CHART_AXIS_STROKE,
      CHART_GRID_STROKE,
      CHART_TOOLTIP_STYLE.background,
      CHART_TOOLTIP_STYLE.color,
      CHART_LEGEND_STYLE.color,
    ])
      expect(value).toMatch(/^var\(--ojo-[a-z-]+\)$/);
    expect(CHART_AXIS_STROKE).toBe("var(--ojo-muted)");
  });

  it("ningún gráfico fija un color de crema o blanco pensado para el tema oscuro", () => {
    expect(charts).toContain(
      join("components", "admin", "marketing", "ExplorerPlot.tsx")
    );
    for (const file of charts) expect(read(file), file).not.toMatch(/rgba?\(/);
  });

  it("todo eje, cuadrícula y cuadro flotante sale de chart-theme (un solo lugar)", () => {
    for (const file of charts) {
      const src = read(file);
      const axes = src.match(/<[XY]Axis\b/g)?.length ?? 0;
      expect(src.match(/stroke=\{CHART_AXIS_STROKE\}/g)?.length ?? 0, file).toBe(axes);
      const grids = src.match(/<CartesianGrid\b/g)?.length ?? 0;
      expect(src.match(/stroke=\{CHART_GRID_STROKE\}/g)?.length ?? 0, file).toBe(grids);
      const tooltips = src.match(/<Tooltip\b/g)?.length ?? 0;
      expect(src.match(/contentStyle=\{CHART_TOOLTIP_STYLE\}/g)?.length ?? 0, file).toBe(
        tooltips
      );
    }
  });
});

describe("RRHH → Utilidades: el RUC elegido se lee entero", () => {
  const list = read("components/admin/rrhh/annual/ProfitSharingRunsList.tsx");

  it("«sin contabilidad» no va dentro de la opción, que el selector recorta", () => {
    const option = list.match(/<option[^>]*>([\s\S]*?)<\/option>/);
    expect(option?.[1]).toBeDefined();
    expect(option?.[1]).not.toContain("ps_no_books");
    expect(list).toContain('` · ${t("ps_no_books")}`');
  });

  it("las columnas no son cinco iguales: el RUC y «De dónde sale» llevan el doble", () => {
    expect(list).not.toMatch(/\bsm:grid-cols-5\b/);
    expect(list).toContain("xl:grid-cols-[2fr_1fr_1fr_2fr_auto]");
  });
});

describe("RRHH → Declaraciones → Ajustes: «Quitar el tramo» solo si hay tramo", () => {
  const entity = (until: number[]): ComplianceEntity => ({
    id: "le-1",
    legal_name: "RUC de prueba",
    ruc: null,
    ninth_digit: null,
    regime: "rimpe_popular",
    keeps_books: false,
    special_taxpayer: false,
    domicile_region: "sierra",
    domicile_canton: null,
    regions: [],
    tax_history: until.map((y) => ({
      until_year: y,
      regime: "general",
      keeps_books: true,
    })),
    tax_years: {},
  });

  it("sin tramos guardados no hay nada que quitar", () => {
    expect(hasTaxHistoryUntil(entity([]), 2025)).toBe(false);
  });

  it("solo el ejercicio exacto de un tramo se puede quitar (el campo vacío, tampoco)", () => {
    expect(hasTaxHistoryUntil(entity([2023, 2024]), 2024)).toBe(true);
    expect(hasTaxHistoryUntil(entity([2023, 2024]), 2025)).toBe(false);
    expect(hasTaxHistoryUntil(entity([2023]), Number.NaN)).toBe(false);
  });

  it("el formulario muestra el botón de borrar solo con canRemove", () => {
    const form = read("components/admin/rrhh/filings/EntityTaxHistory.tsx");
    expect(form).toContain("const canRemove = hasTaxHistoryUntil(entity, untilYear);");
    expect(form).toMatch(/\{canRemove && \(\s*<button\s+type="submit"\s+value="delete"/);
    expect(form.match(/value="delete"/g)?.length).toBe(1);
  });
});

describe("Datos personales en el celular: la página no se sale a lo ancho", () => {
  const panel = read("components/admin/DataRetentionPanel.tsx");

  it("cada tarjeta del grid lleva min-w-0", () => {
    const sections = panel.match(/<section className="[^"]*"/g) ?? [];
    expect(sections.length).toBe(2);
    for (const s of sections) expect(s).toMatch(/\bmin-w-0\b/);
  });

  it("la ruta del comprobante se parte en vez de ir en una sola línea", () => {
    const li = panel.match(/<li key=\{q\.id\} className="([^"]*)">/);
    expect(li?.[1]).toBeDefined();
    expect(li?.[1]).not.toMatch(/\btruncate\b/);
    expect(li?.[1]).toMatch(/\bbreak-all\b/);
  });
});

describe("Configuración → Automatizaciones: el aviso de la tarea se lee entero", () => {
  it("sin line-clamp: la parte que dice dónde actuar no queda en un tooltip", () => {
    const card = read("components/admin/config/automations/AutomationCard.tsx");
    const li = card.match(/<li key=\{n\.at\} className="([^"]*)"[^>]*>\s*\{n\.message\}/);
    expect(li?.[1]).toBeDefined();
    expect(li?.[1]).not.toMatch(/line-clamp/);
  });
});
