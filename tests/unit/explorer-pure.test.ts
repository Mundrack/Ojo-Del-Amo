import { readFileSync, readdirSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import {
  chartSeries,
  DEFAULT_DIMENSIONS,
  DEFAULT_METRICS,
  dimensionText,
  EXPLORER_DIMENSIONS,
  explorerDateLabels,
  EXPLORER_METRICS,
  MAX_CHART_ROWS,
  MAX_DIMENSIONS,
  MAX_METRICS,
  parseExplorerQuery,
  rowLabel,
  savedQueryParams,
  type ExplorerResult,
} from "@/lib/explorer-pure";

/**
 * Explorador (H12): la lista blanca del navegador es espejo de la de la base
 * (regla B12); lo desconocido nunca viaja a `mkt_explore`; los textos y el
 * gráfico se arman sin servidor.
 */
const MIGRATION = "supabase/migrations/20261011020000_h12_explorador_consultas.sql";
const weekday = (d: number) => ["dom", "lun", "mar", "mié", "jue", "vie", "sáb"][d];

describe("parseExplorerQuery", () => {
  it("sin parámetros usa los valores por defecto", () => {
    expect(parseExplorerQuery({})).toEqual({
      dimensions: DEFAULT_DIMENSIONS,
      metrics: DEFAULT_METRICS,
    });
  });
  it("acepta listas por coma o repetidas y conserva el orden", () => {
    expect(
      parseExplorerQuery({ dims: "weekday,hour", metrics: ["units", "revenue"] })
    ).toEqual({
      dimensions: ["weekday", "hour"],
      metrics: ["units", "revenue"],
    });
  });
  it("descarta persona, sector, facturación, inyección y repetidos; recorta al máximo", () => {
    const q = parseExplorerQuery({
      dims: "persona,sector,billing_id,day; drop table orders,item,item,channel,day,hour",
      metrics: "total,orders,orders,units,revenue,avg_ticket,units",
    });
    expect(q.dimensions).toEqual(["item", "channel", "day"]);
    expect(q.dimensions.length).toBe(MAX_DIMENSIONS);
    expect(q.metrics).toEqual(["orders", "units", "revenue", "avg_ticket"]);
    expect(q.metrics.length).toBe(MAX_METRICS);
  });
  it("si nada es válido vuelve a los valores por defecto", () => {
    expect(parseExplorerQuery({ dims: "persona", metrics: "total" })).toEqual({
      dimensions: DEFAULT_DIMENSIONS,
      metrics: DEFAULT_METRICS,
    });
  });
});

describe("direcciones", () => {
  it("una consulta guardada vuelve a la dirección", () => {
    const saved = savedQueryParams({
      id: "x",
      name: "n",
      date_from: "2026-09-01",
      date_to: "2026-09-30",
      dimensions: ["item", "channel"],
      metrics: ["units"],
      filters: { weekday: 5, order_type: "domicilio", menu_item_id: "abc" },
    });
    expect(saved.get("from")).toBe("2026-09-01");
    expect(saved.get("weekday")).toBe("5");
    expect(saved.get("type")).toBe("domicilio");
    expect(saved.get("item")).toBe("abc");
    expect(saved.get("dims")).toBe("item,channel");
    const noDates = savedQueryParams({
      id: "y",
      name: "n",
      date_from: null,
      date_to: null,
      dimensions: ["day"],
      metrics: ["orders"],
      filters: {},
    });
    expect(noDates.has("from")).toBe(false);
  });
});

describe("textos y gráfico", () => {
  const result: ExplorerResult = {
    dimensions: ["weekday", "hour"],
    metrics: ["revenue", "orders"],
    truncated: false,
    data: Array.from({ length: 70 }, (_, i) => ({
      weekday: i % 7,
      hour: 12 + (i % 10),
      revenue: i * 10.5,
      orders: i,
    })),
  };
  it("muestra el nombre del día y la hora con dos dígitos", () => {
    expect(dimensionText("weekday", 5, weekday)).toBe("vie");
    expect(dimensionText("hour", 9, weekday)).toBe("09:00");
    expect(dimensionText("item", null, weekday)).toBe("—");
    expect(rowLabel(result.data[5], result.dimensions, weekday)).toBe("vie · 17:00");
  });
  it("el gráfico usa la primera métrica y como mucho MAX_CHART_ROWS filas", () => {
    const series = chartSeries(result, weekday);
    expect(series.length).toBe(MAX_CHART_ROWS);
    expect(series[1]).toEqual({ label: "lun · 13:00", value: 10.5 });
  });
});

describe("espejo con la base", () => {
  const sql = readFileSync(MIGRATION, "utf8");
  // La lista blanca vive en la última migración que redefine mkt_explore_error
  // (H19 sumó «person»); H12 sigue siendo la base de lo demás.
  const dir = join(process.cwd(), "supabase/migrations");
  const latest = readdirSync(dir)
    .filter((f) => f.endsWith(".sql"))
    .sort()
    .map((f) => readFileSync(join(dir, f), "utf8"))
    .filter((t) => t.includes("create or replace function public.mkt_explore_error"))
    .at(-1) as string;
  it("las listas blancas del navegador y de mkt_explore_error son las mismas", () => {
    const body = latest.slice(
      latest.indexOf("create or replace function public.mkt_explore_error")
    );
    const dims = body.match(/d not in \(([^)]+)\)/)?.[1] ?? "";
    const metrics = body.match(/m not in \(([^)]+)\)/)?.[1] ?? "";
    const names = (s: string) => s.split(",").map((x) => x.trim().replace(/'/g, ""));
    expect(names(dims)).toEqual([...EXPLORER_DIMENSIONS]);
    expect(names(metrics)).toEqual([...EXPLORER_METRICS]);
    expect(body).toMatch(/> 3 then/);
    expect(body).toMatch(/> 4 then/);
  });
  it("ninguna función del explorador lee ni devuelve datos de facturación ni de contacto", () => {
    const body = sql.slice(
      sql.indexOf("create table if not exists public.mkt_saved_queries")
    );
    expect(body).not.toMatch(/billing_/);
    expect(body).not.toMatch(/customer_phone|customer_name|address/);
    expect(body).not.toMatch(/persona|sector/i);
  });
});

describe("Las fechas del explorador en la pantalla (D109)", () => {
  it("el día, la semana y el mes para leer; sin las etiquetas, en ISO (el CSV)", () => {
    const weekday = (d: number) => String(d);
    const dates = explorerDateLabels("es", (week) => `Semana del ${week}`);
    expect(dimensionText("day", "2026-08-06", weekday, dates)).toBe("06 ago 2026");
    expect(dimensionText("week", "2026-10-05", weekday, dates)).toBe(
      "Semana del 05 oct 2026"
    );
    expect(dimensionText("month", "2026-10", weekday, dates)).toBe("oct 2026");
    expect(dimensionText("hour", 9, weekday, dates)).toBe("09:00");
    expect(dimensionText("day", "2026-08-06", weekday)).toBe("2026-08-06");
  });
});
