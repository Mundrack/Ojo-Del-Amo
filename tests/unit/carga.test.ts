import { describe, expect, it } from "vitest";
import {
  DEFAULT_ORDERS_PER_USER,
  DEFAULT_USERS,
  GLOBAL_ORDER_CAP,
  SEQUENTIAL_ORDERS,
  SEQUENTIAL_P95_LIMIT_MS,
  fakeIp,
  fakePhone,
  loadProblems,
  parseLoadArgs,
  percentile,
  summarize,
  summaryLine,
} from "../../scripts/carga/carga-pure.mjs";

describe("La prueba de carga de create_order (T4, B9.4)", () => {
  it("por defecto son 100 pedidos (50 × 2), por debajo del tope global", () => {
    const options = parseLoadArgs([]);
    expect(options).toEqual({
      users: DEFAULT_USERS,
      ordersPerUser: DEFAULT_ORDERS_PER_USER,
      sequential: SEQUENTIAL_ORDERS,
      save: false,
    });
    expect(options.users * options.ordersPerUser).toBe(100);
    expect(options.users * options.ordersPerUser).toBeLessThanOrEqual(GLOBAL_ORDER_CAP);
    expect(
      parseLoadArgs(["--usuarios", "3", "--pedidos", "1", "--de-a-uno", "2", "--guardar"])
    ).toEqual({ users: 3, ordersPerUser: 1, sequential: 2, save: true });
  });

  it("rechaza opciones raras y una corrida que el tope global frenaría", () => {
    expect(() => parseLoadArgs(["--usuarios", "0"])).toThrow();
    expect(() => parseLoadArgs(["--pedidos", "dos"])).toThrow();
    expect(() => parseLoadArgs(["--otra"])).toThrow();
    expect(() => parseLoadArgs(["--usuarios", "61", "--pedidos", "2"])).toThrow(
      /tope global/
    );
    expect(() => parseLoadArgs(["--usuarios", "255", "--pedidos", "1"])).toThrow(/254/);
  });

  it("cada usuario tiene su dirección de documentación y su teléfono", () => {
    expect(fakeIp(0)).toBe("203.0.113.1");
    expect(fakeIp(49)).toBe("203.0.113.50");
    expect(fakePhone(0)).toBe("0999000000");
    expect(fakePhone(7)).toBe("0999000007");
    expect(new Set(Array.from({ length: 50 }, (_, i) => fakePhone(i))).size).toBe(50);
  });

  it("los percentiles van por el rango más cercano", () => {
    const sorted = Array.from({ length: 100 }, (_, i) => i + 1);
    expect(percentile(sorted, 50)).toBe(50);
    expect(percentile(sorted, 95)).toBe(95);
    expect(percentile(sorted, 99)).toBe(99);
    expect(percentile([7], 95)).toBe(7);
    expect(percentile([], 95)).toBe(0);
  });

  it("el resumen cuenta los errores por código y el ritmo de los que salieron", () => {
    const samples = [
      { ms: 100, error: null },
      { ms: 300, error: null },
      { ms: 200, error: "rate_limited" },
      { ms: 400, error: null },
    ];
    const summary = summarize(samples, 2000);
    expect(summary.pedidos).toBe(4);
    expect(summary.bien).toBe(3);
    expect(summary.errores).toEqual({ rate_limited: 1 });
    expect(summary.latencia_ms).toEqual({ p50: 200, p95: 400, p99: 400, max: 400 });
    expect(summary.pedidos_por_hora).toBe(5400);
    expect(summaryLine(summary)).toContain("1 con error");
    expect(summaryLine(summarize([{ ms: 50, error: null }], 50))).toContain(
      "sin errores"
    );
  });
});

describe("T5 dentro de la prueba de carga: de a uno, p95 de 1 s como mucho", () => {
  const ok = (p95: number, errors = 0) => ({
    pedidos: SEQUENTIAL_ORDERS,
    bien: SEQUENTIAL_ORDERS - errors,
    errores: (errors ? { rate_limited: errors } : {}) as Record<string, number>,
    latencia_ms: { p50: p95 / 2, p95, p99: p95, max: p95 },
    duracion_ms: 1000,
    pedidos_por_hora: 0,
  });

  it("pasa sin errores y con el p95 de a uno dentro del límite", () => {
    expect(loadProblems(ok(SEQUENTIAL_P95_LIMIT_MS), ok(5000))).toEqual([]);
  });

  it("falla por un pedido con error en cualquier fase o por un p95 de a uno lento", () => {
    expect(loadProblems(ok(100, 1), ok(100))).toHaveLength(1);
    expect(loadProblems(ok(100), ok(100, 2))[0]).toMatch(/a la vez: 2/);
    expect(loadProblems(ok(SEQUENTIAL_P95_LIMIT_MS + 1), ok(100))[0]).toMatch(/p95/);
  });

  it("las dos fases caben juntas en el tope global solo porque se reinicia entre ellas", () => {
    expect(
      SEQUENTIAL_ORDERS + DEFAULT_USERS * DEFAULT_ORDERS_PER_USER
    ).toBeGreaterThanOrEqual(GLOBAL_ORDER_CAP);
  });
});
