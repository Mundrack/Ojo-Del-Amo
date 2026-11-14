import { readFileSync } from "node:fs";
import { beforeEach, describe, expect, it, vi } from "vitest";
import {
  monthDays,
  parseDaySales,
  salesCalendar,
  type DaySales,
} from "@/lib/sales-calendar-pure";
import { CALENDAR_PATH, HEATMAP_PATH } from "@/lib/finance-heatmap-pure";
import { heatFill } from "@/lib/heat-grid-pure";

/**
 * Finanzas → Cuándo vendo → Calendario del mes (D49): lo puro (los días del
 * mes, las semanas que empiezan el lunes, la intensidad, el mejor día y las
 * filas de `daily_points`), la lectura con la base simulada y la pantalla. La
 * cifra de cada día es la de `daily_points` (la prueban
 * `verificar-finanzas.sql` y `verificar-finanzas-calor.sql`).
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

const sale = (date: string, revenue: number, orders = 1): DaySales => ({
  date,
  revenue,
  orders,
});

describe("los días del mes (monthDays)", () => {
  it("del 1 al último, con los bisiestos", () => {
    expect(monthDays("2023-04")).toHaveLength(30);
    expect(monthDays("2023-04")[0]).toBe("2023-04-01");
    expect(monthDays("2023-04").at(-1)).toBe("2023-04-30");
    expect(monthDays("2024-02")).toHaveLength(29);
    expect(monthDays("2025-02")).toHaveLength(28);
    expect(monthDays("2026-12").at(-1)).toBe("2026-12-31");
  });

  it("un mes raro no tiene días", () => {
    for (const m of ["2023-13", "2023-00", "2023-4", "x", ""])
      expect(monthDays(m)).toEqual([]);
  });
});

describe("el calendario del mes (salesCalendar)", () => {
  it("las semanas empiezan el lunes: abril de 2023 empieza en sábado y cabe en 5", () => {
    const c = salesCalendar([], "2023-04");
    expect(c.weeks).toHaveLength(5);
    expect(c.weeks.every((w) => w.length === 7)).toBe(true);
    expect(c.weeks[0].slice(0, 5)).toEqual([null, null, null, null, null]);
    expect(c.weeks[0][5]?.date).toBe("2023-04-01");
    expect(c.weeks[0][6]?.date).toBe("2023-04-02");
    expect(c.weeks[1][0]?.date).toBe("2023-04-03");
    expect(c.weeks[4][0]?.date).toBe("2023-04-24");
    expect(c.weeks[4][6]?.date).toBe("2023-04-30");
  });

  it("un mes que empieza en domingo ocupa seis semanas; uno de 28 días que empieza en lunes, cuatro", () => {
    const june = salesCalendar([], "2025-06");
    expect(june.weeks).toHaveLength(6);
    expect(june.weeks[0].slice(0, 6).every((d) => d === null)).toBe(true);
    expect(june.weeks[0][6]?.date).toBe("2025-06-01");
    expect(june.weeks[5][0]?.date).toBe("2025-06-30");
    expect(june.weeks[5].filter((d) => d !== null)).toHaveLength(1);
    const feb = salesCalendar([], "2027-02");
    expect(feb.weeks).toHaveLength(4);
    expect(feb.weeks[0][0]?.date).toBe("2027-02-01");
    expect(feb.weeks[3][6]?.date).toBe("2027-02-28");
  });

  it("la intensidad es el día frente al mejor; sin ventas, 0; los puntos de otro mes no entran", () => {
    const c = salesCalendar(
      [
        sale("2023-04-05", 25, 3),
        sale("2023-04-10", 5),
        sale("2023-05-01", 999),
        sale("2023-04-11", 0, 2),
      ],
      "2023-04"
    );
    const day = (d: string) => c.weeks.flat().find((x) => x?.date === d);
    expect(day("2023-04-05")).toMatchObject({
      day: 5,
      revenue: 25,
      orders: 3,
      intensity: 1,
    });
    expect(day("2023-04-10")?.intensity).toBeCloseTo(0.2);
    expect(day("2023-04-11")).toMatchObject({ revenue: 0, orders: 2, intensity: 0 });
    expect(day("2023-04-01")).toMatchObject({ revenue: 0, orders: 0, intensity: 0 });
    expect(day("2023-05-01")).toBeUndefined();
    expect(c.total).toBe(30);
    expect(c.orders).toBe(6);
    expect(c.best?.date).toBe("2023-04-05");
  });

  it("el mejor día: en un empate, el primero; sin ventas, ninguno", () => {
    expect(
      salesCalendar([sale("2023-04-20", 10), sale("2023-04-03", 10)], "2023-04").best
        ?.date
    ).toBe("2023-04-03");
    const none = salesCalendar([], "2023-04");
    expect(none.best).toBeNull();
    expect(none.total).toBe(0);
    expect(none.weeks.flat().every((d) => d === null || d.intensity === 0)).toBe(true);
  });

  it("el total se redondea al centavo y una cifra rara cuenta 0 (sin NaN)", () => {
    const c = salesCalendar(
      [
        sale("2023-04-01", 0.1),
        sale("2023-04-02", 0.2),
        { date: "2023-04-03", revenue: Number.NaN, orders: Number.NaN },
      ],
      "2023-04"
    );
    expect(c.total).toBe(0.3);
    expect(c.orders).toBe(2);
    expect(c.weeks.flat().every((d) => d === null || Number.isFinite(d.intensity))).toBe(
      true
    );
  });

  it("un mes raro da un calendario vacío", () => {
    expect(salesCalendar([sale("2023-04-01", 5)], "x")).toEqual({
      month: "x",
      weeks: [],
      total: 0,
      orders: 0,
      best: null,
    });
  });
});

describe("las filas de daily_points (parseDaySales)", () => {
  it("toma el día, los ingresos y los pedidos; lo raro cuenta 0 y una fila sin día se descarta", () => {
    expect(
      parseDaySales([
        { day: "2023-04-05", revenue: "25.00", orders_count: 3, vat: 0 },
        { day: "2023-04-06T00:00:00", revenue: null, orders_count: "x" },
        { revenue: 5 },
        null,
        "x",
        { day: "2023" },
      ])
    ).toEqual([
      { date: "2023-04-05", revenue: 25, orders: 3 },
      { date: "2023-04-06", revenue: 0, orders: 0 },
    ]);
  });
});

describe("fetchMonthSales (lib/finance-heatmap.ts)", () => {
  beforeEach(() => {
    db.reply = null;
    db.error = null;
    db.calls = [];
  });
  const rows = (n: number) =>
    Array.from({ length: n }, (_, i) => ({
      day: `2023-04-${String(i + 1).padStart(2, "0")}`,
      revenue: i === 4 ? 25 : 0,
      orders_count: i === 4 ? 3 : 0,
    }));

  it("pide daily_points del primero al último día del mes", async () => {
    const { fetchMonthSales } = await import("@/lib/finance-heatmap");
    db.reply = rows(30);
    const r = await fetchMonthSales("2023-04");
    expect(db.calls).toEqual([
      { fn: "daily_points", args: { p_from: "2023-04-01", p_to: "2023-04-30" } },
    ]);
    expect(r.degraded).toBe(false);
    expect(r.days).toHaveLength(30);
    expect(r.days[4]).toEqual({ date: "2023-04-05", revenue: 25, orders: 3 });
  });

  it("sin una fila por día (sin permiso viene vacía), sin base o con un mes raro es un fallo, nunca un mes sin ventas (C11)", async () => {
    const { fetchMonthSales } = await import("@/lib/finance-heatmap");
    db.reply = [];
    expect(await fetchMonthSales("2023-04")).toEqual({ days: [], degraded: true });
    db.reply = rows(29);
    expect(await fetchMonthSales("2023-04")).toEqual({ days: [], degraded: true });
    db.reply = null;
    expect(await fetchMonthSales("2023-04")).toEqual({ days: [], degraded: true });
    db.error = new Error("sin base");
    expect(await fetchMonthSales("2023-04")).toEqual({ days: [], degraded: true });
    db.calls = [];
    expect(await fetchMonthSales("2023-13")).toEqual({ days: [], degraded: true });
    expect(db.calls).toEqual([]);
  });
});

describe("el calendario en la pantalla (D49)", () => {
  const calendar = readFileSync(
    "components/admin/finance/heatmap/SalesCalendar.tsx",
    "utf8"
  );
  const page = readFileSync(
    "app/admin/(panel)/finanzas/cuando-vendo/calendario/page.tsx",
    "utf8"
  );

  it("una tabla con caption y encabezados, un botón por día con su nombre completo, el detalle del Diario y su caja", () => {
    for (const piece of [
      "<caption",
      'scope="col"',
      "<TableScroll",
      'type="button"',
      "aria-label={d.label}",
      "<DayDetailModal",
      // El número y el monto con su propio fondo (contraste de E7 sobre el dorado).
      "bg-ojo-charcoal",
    ])
      expect(calendar, piece).toContain(piece);
  });

  it("la página: el mes de la dirección validado, las dos vistas, el aviso si falla y la leyenda", () => {
    for (const piece of [
      "parseMonthKey(",
      "fetchMonthSales(",
      '<HeatmapViews active="calendar"',
      "<LoadErrorAlert",
      "<HeatLegend",
      "basePath={CALENDAR_PATH}",
    ])
      expect(page, piece).toContain(piece);
    expect(CALENDAR_PATH).toBe(`${HEATMAP_PATH}/calendario`);
  });

  it("el fondo del cuadro es el dorado del tema; sin opacidad, sin fondo", () => {
    expect(heatFill(0)).toBeUndefined();
    expect(heatFill(58)).toEqual({
      backgroundColor: "color-mix(in srgb, var(--ojo-gold) 58%, transparent)",
    });
  });
});
