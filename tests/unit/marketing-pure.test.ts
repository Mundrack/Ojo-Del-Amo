import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import {
  daysBetween,
  DEFAULT_RANGE_DAYS,
  notablePatterns,
  parseMarketingFilters,
  toCsv,
  toRpcFilters,
  toSearchParams,
  type WeekdayPattern,
} from "@/lib/marketing-pure";
import { MAX_RANGE_DAYS } from "@/lib/validation";

/** Marketing I (H11): filtros de la URL, forma de los datos y CSV, sin base. */
const NOW = new Date("2026-10-10T20:00:00Z"); // 15:00 del 10 de octubre en Ecuador

describe("parseMarketingFilters", () => {
  it("sin parámetros: los últimos 90 días hasta hoy en Ecuador", () => {
    const f = parseMarketingFilters({}, NOW);
    expect(f.to).toBe("2026-10-10");
    expect(daysBetween(f.from, f.to)).toBe(DEFAULT_RANGE_DAYS);
    expect(f.weekday).toBeUndefined();
  });
  it("lee cada filtro y descarta lo inválido sin castear", () => {
    const f = parseMarketingFilters(
      {
        from: "2026-09-01",
        to: "2026-09-30",
        weekday: "5",
        hour_from: "18",
        hour_to: "22",
        type: "domicilio",
        channel: "local",
        category: "hamburguesas",
        item: "17eed5f8-4e78-4de0-b72c-07c6f6bc0011",
      },
      NOW
    );
    expect(f).toEqual({
      from: "2026-09-01",
      to: "2026-09-30",
      weekday: 5,
      hourFrom: 18,
      hourTo: 22,
      orderType: "domicilio",
      channel: "local",
      category: "hamburguesas",
      menuItemId: "17eed5f8-4e78-4de0-b72c-07c6f6bc0011",
    });
    const bad = parseMarketingFilters(
      {
        weekday: "9",
        hour_from: "20",
        hour_to: "10",
        channel: "tienda",
        item: "no-uuid",
        to: "ayer",
      },
      NOW
    );
    expect(bad.weekday).toBeUndefined();
    expect(bad.hourFrom).toBeUndefined();
    expect(bad.channel).toBeUndefined();
    expect(bad.menuItemId).toBeUndefined();
    expect(bad.to).toBe("2026-10-10");
  });
  it("ordena fechas invertidas y recorta un rango mayor a 400 días", () => {
    const swapped = parseMarketingFilters({ from: "2026-09-30", to: "2026-09-01" }, NOW);
    expect([swapped.from, swapped.to]).toEqual(["2026-09-01", "2026-09-30"]);
    const long = parseMarketingFilters({ from: "2020-01-01", to: "2026-09-30" }, NOW);
    expect(daysBetween(long.from, long.to)).toBe(MAX_RANGE_DAYS);
  });
  it("va y vuelve de la URL y de los parámetros de la RPC", () => {
    const f = parseMarketingFilters(
      { from: "2026-09-01", to: "2026-09-30", weekday: "5" },
      NOW
    );
    expect(toRpcFilters(f)).toEqual({ weekday: 5 });
    expect(toSearchParams(f).toString()).toBe("from=2026-09-01&to=2026-09-30&weekday=5");
  });
});

describe("notablePatterns", () => {
  const row = (over: Partial<WeekdayPattern>): WeekdayPattern => ({
    menu_item_id: "x",
    name: "Hamburguesa",
    weekday: 5,
    weekday_avg: 3,
    overall_avg: 1,
    pct_above: 200,
    weeks: 4,
    ...over,
  });
  it("exige al menos 3 semanas y una diferencia clara, y ordena de mayor a menor", () => {
    const out = notablePatterns([
      row({ pct_above: 50 }),
      row({ pct_above: 462.5 }),
      row({ pct_above: 300, weeks: 2 }),
      row({ pct_above: 10 }),
    ]);
    expect(out.map((r) => r.pct_above)).toEqual([462.5, 50]);
  });
});

describe("toCsv", () => {
  it("usa punto y coma y escapa comillas y saltos", () => {
    expect(
      toCsv(
        ["a", "b"],
        [
          ["x;y", 1],
          ['di"jo', null],
        ]
      )
    ).toBe('a;b\n"x;y";1\n"di""jo";');
  });

  it("toCsv neutraliza los textos que empiezan como fórmula y no los números (F-288)", () => {
    expect(
      toCsv(
        ["Nombre", "Total"],
        [
          ["=1+1", -1.5],
          ["-1,50", "+593 99"],
          ["=a;b", 2],
          ["Ana\r=1+1", 0],
        ]
      )
    ).toBe('Nombre;Total\n\'=1+1;-1.5\n-1,50;\'+593 99\n"\'=a;b";2\n"Ana\r=1+1";0');
  });
});

describe("migración de marketing", () => {
  it("ninguna función mkt_* lee ni devuelve datos de facturación (regla 8)", () => {
    const sql = readFileSync(
      "supabase/migrations/20261011000000_h11b_marketing_rpc.sql",
      "utf8"
    );
    const body = sql.slice(sql.indexOf("create or replace function public.mkt_orders"));
    expect(body).not.toMatch(/billing_/);
    expect(body).not.toMatch(/customer_phone|customer_name|billing|address/);
    // El explorador (H12) hereda la regla: lo cubre explorer-pure.test.ts.
  });
});
