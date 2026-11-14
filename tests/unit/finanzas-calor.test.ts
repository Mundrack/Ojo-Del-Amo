import { readFileSync } from "node:fs";
import { beforeEach, describe, expect, it, vi } from "vitest";
import {
  bestCell,
  buildHeatGrid,
  heatAlpha,
  heatGridHours,
  hourText,
  legendAlphas,
  WEEKDAYS_MONDAY_FIRST,
} from "@/lib/heat-grid-pure";
import {
  defaultHeatmapRange,
  heatmapCsv,
  heatmapHref,
  HEATMAP_CHANNELS,
  HEATMAP_METRICS,
  metricValue,
  parseHeatmapFilters,
  parseSalesHeatmap,
  toRpcHeatmapFilters,
  type SalesHeatCell,
} from "@/lib/finance-heatmap-pure";
import { financeTabsFor } from "@/lib/finance-advanced-pure";

/**
 * Finanzas → Cuándo vendo (D49, pedido 5b): lo puro de la pantalla (la
 * cuadrícula compartida, los filtros de la dirección, la respuesta de la
 * base y el CSV) y la lectura con la base simulada. Las cifras (la hora de
 * Quito, la reserva, la invariante con daily_points, los filtros y quién lo
 * lee) las prueba scripts/sql/verificar-finanzas-calor.sql.
 */
const db = vi.hoisted(() => ({
  reply: null as unknown,
  error: null as Error | null,
  calls: [] as { fn: string; args: unknown }[],
}));

vi.mock("@/lib/log", () => ({ logError: () => undefined }));
vi.mock("@/lib/supabase/server", () => ({
  createClient: async () => ({
    rpc: async (fn: string, args: unknown) => {
      db.calls.push({ fn, args });
      return { data: db.error ? null : db.reply, error: db.error };
    },
  }),
}));

const cell = (over: Partial<SalesHeatCell> = {}): SalesHeatCell => ({
  weekday: 2,
  hour: 12,
  revenue: 40,
  orders: 2,
  avg_ticket: 20,
  weeks: 4,
  per_week: 10,
  ...over,
});

const grid = (items: SalesHeatCell[], hours: { from: number; to: number } | null) =>
  buildHeatGrid(items, {
    hours,
    weekdayLabel: (d) => `d${d}`,
    value: (c) => c.revenue,
    describe: (c) => `${c.revenue} en ${c.orders}`,
    text: (c) => String(c.revenue),
  });

describe("la cuadrícula del mapa de calor (heat-grid-pure)", () => {
  it("sin horario, el día entero; con horario, se ensancha hasta las horas con ventas", () => {
    expect(grid([], null).hours).toEqual(Array.from({ length: 24 }, (_, h) => h));
    expect(grid([cell({ hour: 23 })], { from: 12, to: 22 }).hours).toEqual([
      12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23,
    ]);
    const early = grid([cell({ hour: 9 })], { from: 12, to: 22 }).hours;
    expect(early[0]).toBe(9);
    expect(early.at(-1)).toBe(22);
    // Una celda en 0 no ensancha el eje: no tiene ventas que esconder.
    expect(grid([cell({ hour: 3, revenue: 0 })], { from: 12, to: 22 }).hours[0]).toBe(12);
  });

  it("un eje raro del servidor no rompe la cuadrícula", () => {
    expect(heatGridHours({ from: 22, to: 12 }, [])).toHaveLength(24);
    expect(heatGridHours({ from: -5, to: 40 }, [])).toHaveLength(24);
    expect(heatGridHours({ from: Number.NaN, to: 2 }, [])).toEqual([0, 1, 2]);
  });

  it("las filas van de lunes a domingo, con su etiqueta y una celda por hora", () => {
    const g = grid([cell()], { from: 12, to: 14 });
    expect(g.rows.map((r) => r.weekday)).toEqual([...WEEKDAYS_MONDAY_FIRST]);
    expect(g.rows.map((r) => r.label)).toEqual([
      "d1",
      "d2",
      "d3",
      "d4",
      "d5",
      "d6",
      "d0",
    ]);
    expect(g.rows.every((r) => r.cells.map((c) => c.hour).join() === "12,13,14")).toBe(
      true
    );
  });

  it("la intensidad es el valor frente al mayor; sin ventas, 0 (nunca NaN)", () => {
    const g = grid([cell(), cell({ weekday: 5, hour: 13, revenue: 10, orders: 1 })], {
      from: 12,
      to: 13,
    });
    const at = (d: number, h: number) =>
      g.rows.find((r) => r.weekday === d)!.cells.find((c) => c.hour === h)!;
    expect(g.max).toBe(40);
    expect(at(2, 12)).toMatchObject({
      value: 40,
      intensity: 1,
      text: "40",
      description: "40 en 2",
    });
    expect(at(5, 13).intensity).toBeCloseTo(0.25);
    expect(at(1, 12)).toMatchObject({
      value: 0,
      intensity: 0,
      text: "",
      description: "",
    });
    const empty = grid([cell({ revenue: 0 })], null);
    expect(empty.max).toBe(0);
    expect(empty.rows.flatMap((r) => r.cells).every((c) => c.intensity === 0)).toBe(true);
    // Con valor 0 la celda no se pinta, pero dice lo que hay (2 pedidos de 0,00).
    const zero = empty.rows
      .find((r) => r.weekday === 2)!
      .cells.find((c) => c.hour === 12)!;
    expect(zero).toMatchObject({ value: 0, text: "", description: "0 en 2" });
  });

  it("la opacidad va de 15 a 100 % y la leyenda usa la misma regla", () => {
    expect(heatAlpha(0)).toBe(0);
    expect(heatAlpha(Number.NaN)).toBe(0);
    expect(heatAlpha(1)).toBe(100);
    expect(heatAlpha(2)).toBe(100);
    expect(heatAlpha(0.5)).toBe(58);
    expect(legendAlphas()).toEqual([15, 36, 58, 79, 100]);
    expect(hourText(9)).toBe("09:00");
    expect(hourText(23)).toBe("23:00");
  });

  it("el mejor momento es la celda más alta; en un empate, el primer día (lunes primero) y la hora más temprana", () => {
    const value = (c: SalesHeatCell) => c.revenue;
    expect(bestCell([], value)).toBeNull();
    expect(bestCell([cell({ revenue: 0 })], value)).toBeNull();
    const sunday = cell({ weekday: 0, hour: 12, revenue: 50 });
    const monday = cell({ weekday: 1, hour: 20, revenue: 50 });
    const mondayEarly = cell({ weekday: 1, hour: 13, revenue: 50 });
    expect(bestCell([sunday, monday], value)).toBe(monday);
    expect(bestCell([monday, mondayEarly, sunday], value)).toBe(mondayEarly);
    expect(bestCell([sunday, cell({ revenue: 60 })], value)?.revenue).toBe(60);
  });
});

describe("Cuándo vendo: rango, filtros y dirección (finance-heatmap-pure)", () => {
  it("por omisión, 56 días con hoy: cada día de la semana cae 8 veces", () => {
    expect(defaultHeatmapRange("2026-10-30")).toEqual({
      from: "2026-09-05",
      to: "2026-10-30",
    });
    expect(defaultHeatmapRange("2026-01-10")).toEqual({
      from: "2025-11-16",
      to: "2026-01-10",
    });
  });

  it("los filtros válidos pasan, lo raro se ignora y la métrica es «ventas» por omisión", () => {
    const from = (q: Record<string, string>) => parseHeatmapFilters((k) => q[k] ?? null);
    const branch = "8F2A6C1E-0000-4000-8000-000000000001";
    expect(
      from({ sucursal: branch, tipo: "domicilio", canal: "web", metrica: "orders" })
    ).toEqual({
      branchId: branch.toLowerCase(),
      orderType: "domicilio",
      channel: "web",
      metric: "orders",
    });
    expect(
      from({ sucursal: "raro", tipo: "raro", canal: "local", metrica: "raro" })
    ).toEqual({
      branchId: undefined,
      orderType: undefined,
      channel: undefined,
      metric: "revenue",
    });
    expect(HEATMAP_CHANNELS).toEqual(["dine_in", "takeaway", "delivery", "web"]);
    expect(HEATMAP_METRICS).toEqual(["revenue", "orders", "avg_ticket", "per_week"]);
  });

  it("a la base van solo los filtros que hay, con sus nombres", () => {
    expect(toRpcHeatmapFilters({ metric: "revenue" })).toEqual({});
    expect(
      toRpcHeatmapFilters({
        branchId: "b",
        orderType: "reserva",
        channel: "web",
        metric: "orders",
      })
    ).toEqual({ branch_id: "b", order_type: "reserva", channel: "web" });
  });

  it("los enlaces conservan el rango y los filtros; «ventas» no va en la dirección", () => {
    const range = { from: "2026-09-05", to: "2026-10-30" };
    expect(heatmapHref(range, { metric: "revenue" })).toBe(
      "/admin/finanzas/cuando-vendo?desde=2026-09-05&hasta=2026-10-30"
    );
    expect(
      heatmapHref(range, {
        branchId: "b",
        orderType: "domicilio",
        channel: "web",
        metric: "per_week",
      })
    ).toBe(
      "/admin/finanzas/cuando-vendo?desde=2026-09-05&hasta=2026-10-30&sucursal=b&tipo=domicilio&canal=web&metrica=per_week"
    );
  });

  it("la métrica de una celda; sin dato, 0", () => {
    expect(metricValue(cell(), "revenue")).toBe(40);
    expect(metricValue(cell(), "orders")).toBe(2);
    expect(metricValue(cell(), "per_week")).toBe(10);
    expect(metricValue(cell({ avg_ticket: null }), "avg_ticket")).toBe(0);
  });

  it("la pestaña va antes del hogar y la ven todos los que ven Finanzas", () => {
    const keys = (admin: boolean) => financeTabsFor(admin).map((tab) => tab.key);
    expect(keys(true).slice(-2)).toEqual(["heatmap", "household"]);
    expect(keys(false).at(-1)).toBe("heatmap");
    expect(financeTabsFor(false).find((tab) => tab.key === "heatmap")?.slug).toBe(
      "cuando-vendo"
    );
  });
});

const REPLY = {
  ok: true,
  from: "2025-06-01",
  to: "2025-06-30",
  days: 30,
  hours: { from: 12, to: 22, source: "business_hours" },
  weekdays: [{ weekday: 2, weeks: 4 }],
  cells: [
    {
      weekday: 2,
      hour: 12,
      revenue: "40.00",
      orders: 2,
      avg_ticket: "20.00",
      weeks: 4,
      per_week: "10.00",
    },
    {
      weekday: 5,
      hour: 23,
      revenue: 11.5,
      orders: 1,
      avg_ticket: 11.5,
      weeks: 4,
      per_week: 2.88,
    },
  ],
  total_revenue: "51.50",
  total_orders: 3,
  branches: [{ id: "b1", name: "Matriz" }, { id: 7 }],
  filters: {},
};

describe("la respuesta de finance_sales_heatmap", () => {
  it("convierte los números que llegan como texto y deja fuera lo que no tiene forma", () => {
    const r = parseSalesHeatmap(REPLY)!;
    expect(r.total_revenue).toBe(51.5);
    expect(r.cells[0]).toEqual(cell());
    expect(r.hours).toEqual({ from: 12, to: 22, source: "business_hours" });
    expect(r.branches).toEqual([{ id: "b1", name: "Matriz" }]);
    expect(r.weekdays).toEqual([{ weekday: 2, weeks: 4 }]);
    const noLists = parseSalesHeatmap({ ...REPLY, branches: undefined, weekdays: "x" })!;
    expect(noLists.branches).toEqual([]);
    expect(noLists.weekdays).toEqual([]);
    expect(
      parseSalesHeatmap({ ...REPLY, hours: { from: 0, to: 23, source: "x" } })!.hours
        .source
    ).toBe("default");
  });

  it("sin la forma esperada es null (un fallo, nunca «sin ventas»)", () => {
    expect(parseSalesHeatmap(null)).toBeNull();
    expect(parseSalesHeatmap({ ...REPLY, cells: undefined })).toBeNull();
    expect(parseSalesHeatmap({ ...REPLY, hours: undefined })).toBeNull();
    expect(parseSalesHeatmap({ ...REPLY, total_revenue: "x" })).toBeNull();
    expect(parseSalesHeatmap({ ...REPLY, from: 20250601 })).toBeNull();
    expect(
      parseSalesHeatmap({ ...REPLY, cells: [...REPLY.cells, { weekday: 1, hour: 2 }] })
    ).toBeNull();
  });

  it("el CSV: una fila por celda, lunes primero, y el texto a salvo de fórmulas (S17)", () => {
    const cells = parseSalesHeatmap(REPLY)!.cells;
    const csv = heatmapCsv(
      [
        cell({ weekday: 0, hour: 20, revenue: 5, orders: 1, avg_ticket: 5, per_week: 1 }),
        ...cells,
      ],
      ["Día", "Hora", "Ventas", "Pedidos", "Ticket", "Veces", "Por semana"],
      (d) => (d === 0 ? "=domingo" : `d${d}`)
    );
    // D99, extendida a este CSV por D119 (docs/09): los montos con dos
    // decimales y la coma («11,50»), como los otros CSV de Finanzas; antes
    // salían con punto («11.5»).
    expect(csv.split("\n")).toEqual([
      "Día;Hora;Ventas;Pedidos;Ticket;Veces;Por semana",
      "d2;12;40,00;2;20,00;4;10,00",
      "d5;23;11,50;1;11,50;4;2,88",
      "'=domingo;20;5,00;1;5,00;4;1,00",
    ]);
  });

  it("D119: una celda sin ticket ni ventas por semana deja la celda vacía, no «null»", () => {
    const csv = heatmapCsv(
      [
        cell({
          weekday: 1,
          hour: 9,
          revenue: 0,
          orders: 0,
          avg_ticket: null,
          per_week: null,
        }),
      ],
      ["Día", "Hora", "Ventas", "Pedidos", "Ticket", "Veces", "Por semana"],
      () => "lunes"
    );
    expect(csv.split("\n")[1]).toBe("lunes;9;0,00;0;;4;");
  });
});

describe("fetchSalesHeatmap (lib/finance-heatmap.ts)", () => {
  beforeEach(() => {
    db.reply = null;
    db.error = null;
    db.calls = [];
  });

  it("pide la RPC con el rango y los filtros con sus nombres", async () => {
    const { fetchSalesHeatmap } = await import("@/lib/finance-heatmap");
    db.reply = REPLY;
    const r = await fetchSalesHeatmap("2025-06-01", "2025-06-30", {
      orderType: "domicilio",
      metric: "orders",
    });
    expect(db.calls).toEqual([
      {
        fn: "finance_sales_heatmap",
        args: {
          p_from: "2025-06-01",
          p_to: "2025-06-30",
          p_filters: { order_type: "domicilio" },
        },
      },
    ]);
    expect(r.degraded).toBe(false);
    expect(r.data?.total_orders).toBe(3);
  });

  it("el mensaje de la base va tal cual; sin mensaje, sin forma o sin base, es un fallo (C7, C11)", async () => {
    const { fetchSalesHeatmap } = await import("@/lib/finance-heatmap");
    const read = () =>
      fetchSalesHeatmap("2025-06-01", "2025-06-30", { metric: "revenue" });
    db.reply = { ok: false, error: "invalid_input", message: "El canal no es válido." };
    expect(await read()).toEqual({
      data: null,
      degraded: false,
      message: "El canal no es válido.",
    });
    db.reply = { ok: false, error: "forbidden" };
    expect(await read()).toMatchObject({ data: null, degraded: true });
    db.reply = { ok: true, cells: "x" };
    expect(await read()).toEqual({ data: null, degraded: true });
    db.reply = null;
    expect(await read()).toEqual({ data: null, degraded: true });
    db.error = new Error("sin base");
    expect(await read()).toEqual({ data: null, degraded: true });
  });
});

describe("la cuadrícula es una tabla accesible y Marketing la usa (D49)", () => {
  const heatGrid = readFileSync("components/admin/charts/HeatGrid.tsx", "utf8");
  const legend = readFileSync("components/admin/charts/HeatLegend.tsx", "utf8");
  const pure = readFileSync("lib/heat-grid-pure.ts", "utf8");
  const marketing = readFileSync("components/admin/marketing/Heatmap.tsx", "utf8");

  it("HeatGrid: caption, encabezados con scope, leyenda, valor al enfocar y deslizamiento de lado", () => {
    for (const piece of [
      "<caption",
      'scope="col"',
      'scope="row"',
      "<HeatLegend",
      "tabIndex={0}",
      "group-focus:block",
      "<TableScroll",
      "heatFill(",
    ])
      expect(heatGrid, piece).toContain(piece);
    // D49 (calendario del mes): la leyenda y el dorado se mudaron a HeatLegend y
    // a heatFill para compartirlos con el calendario; se exigen donde viven.
    expect(legend).toContain('data-testid="heat-legend"');
    expect(pure).toContain("var(--ojo-gold)");
  });

  it("Marketing conserva su sección (data-testid de la e2e) y pinta con HeatGrid", () => {
    expect(marketing).toContain('data-testid="heatmap"');
    expect(marketing).toContain("<HeatGrid");
    expect(marketing).not.toMatch(/gridTemplateColumns/);
  });
});
