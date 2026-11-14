import { beforeEach, describe, expect, it, vi } from "vitest";

/**
 * La lectura de Marketing → Contenido (`lib/content.ts`) con el gasto de la
 * semana y del mes (segunda revisión de la IA y fila 1.8, 2026-10-15): si
 * `ai_budget_status` falla (la web publicada antes que su migración, o un
 * error pasajero), solo falta la línea del gasto; la semana, las propuestas
 * y el historial cargan igual y la página no queda «degradada». Lo mismo la
 * nota del freno (`ai_runs.note`): si no se puede leer, solo falta esa línea;
 * y una reserva huérfana como última corrida dice que la corrida se cortó, en
 * vez de tapar el motivo. Base simulada.
 */
const db = vi.hoisted(() => ({
  budget: { data: null as unknown, error: null as unknown },
  noteError: null as unknown,
  logged: [] as string[],
}));

vi.mock("@/lib/log", () => ({
  logError: (scope: string) => {
    db.logged.push(scope);
  },
}));

const RUN = {
  week_start: "2026-10-12",
  cost_usd: 0.25,
  note: null,
  status: "ok",
  created_at: "",
};
const TABLES: Record<string, unknown[]> = {
  weekly_briefs: [
    { id: "b1", week_start: "2026-10-12", summary_3_lines: "a\nb\nc", status: "listo" },
  ],
  marketing_proposals: [],
  ai_runs: [{ ...RUN, created_at: "2026-10-12T11:00:00+00:00" }],
  purchase_recommendations: [],
  proposal_scripts: [],
  competitor_posts: [],
};

/** Una consulta encadenable de supabase-js que al final responde las filas de la tabla. */
function query(table: string) {
  let columns = "";
  // Como PostgREST: solo las columnas pedidas (el estado, si se pidió).
  const rows = () =>
    (TABLES[table] ?? []).map((row) =>
      table === "ai_runs" && !columns.includes("status")
        ? { ...(row as object), status: undefined }
        : row
    );
  const result = () =>
    table === "ai_runs" && columns.includes("note") && db.noteError
      ? { data: null, error: db.noteError }
      : { data: rows(), error: null };
  const chain: Record<string, unknown> = {
    then: (resolve: (v: ReturnType<typeof result>) => unknown) => resolve(result()),
  };
  // `is` (B8.2): el panel deja fuera lo reemplazado y lo rechazado por la rúbrica.
  for (const method of ["order", "limit", "eq", "in", "is"]) chain[method] = () => chain;
  chain.select = (cols: string) => {
    columns = cols;
    return chain;
  };
  chain.maybeSingle = () => ({
    then: (resolve: (v: unknown) => unknown) =>
      resolve({ data: (TABLES[table] ?? [])[0] ?? null, error: null }),
  });
  return chain;
}

vi.mock("@/lib/supabase/server", () => ({
  createClient: async () => ({
    from: (table: string) => query(table),
    rpc: async () => db.budget,
  }),
}));

const { loadContentWeek } = await import("@/lib/content");
const { RESERVATION_ALIVE_MS } = await import("@/lib/content-pure");

const FULL_BUDGET = {
  ok: true,
  spent: "0.4000",
  cap: 1,
  month_spent: "2.1000",
  month_cap: 6,
};

beforeEach(() => {
  db.logged = [];
  db.noteError = null;
  TABLES.ai_runs = [{ ...RUN, created_at: "2026-10-12T11:00:00+00:00" }];
});

describe("el gasto de la semana en Marketing → Contenido", () => {
  it("si ai_budget_status falla, falta solo esa línea: la semana carga y no queda degradada", async () => {
    db.budget = {
      data: null,
      error: { code: "PGRST202", message: "Could not find the function" },
    };
    const week = await loadContentWeek(null);
    expect(week.degraded).toBe(false);
    expect(week.budget).toBeNull();
    expect(week.week).toMatchObject({ id: "b1", summary: ["a", "b", "c"] });
    expect(week.cost).toBe(0.25);
    expect(week.history).toHaveLength(1);
    // El error queda anotado (sin datos personales), no se pierde en silencio.
    expect(db.logged).toEqual(["marketing.contenido.gasto"]);
  });

  it("con la función en la base, la línea muestra lo gastado y los topes de la semana y del mes", async () => {
    db.budget = { data: FULL_BUDGET, error: null };
    const week = await loadContentWeek(null);
    expect(week.degraded).toBe(false);
    expect(week.budget).toEqual({ spent: 0.4, cap: 1, monthSpent: 2.1, monthCap: 6 });
    expect(db.logged).toEqual([]);
  });

  it("una base sin el tope mensual no muestra una línea a medias", async () => {
    db.budget = { data: { ok: true, spent: 0.4, cap: 1 }, error: null };
    const week = await loadContentWeek(null);
    expect(week.budget).toBeNull();
    expect(week.degraded).toBe(false);
  });
});

describe("la nota del freno en Marketing → Contenido (fila 1.8)", () => {
  it("si la última corrida de la semana se frenó, trae su motivo y cuándo", async () => {
    db.budget = { data: FULL_BUDGET, error: null };
    const note = "Se pasaría el tope mensual: llevado 5.900 + hasta 0.290 > 6.00 USD.";
    TABLES.ai_runs = [
      { ...RUN, note, status: "tope", created_at: "2026-10-12T11:00:05+00:00" },
    ];
    const week = await loadContentWeek(null);
    expect(week.runNote).toEqual({ kind: "note", note, at: "2026-10-12T11:00:05+00:00" });
    expect(week.cost).toBe(0.25);
  });

  it("una reserva huérfana como última corrida dice que se cortó, no deja la semana sin motivo", async () => {
    db.budget = { data: FULL_BUDGET, error: null };
    const at = new Date(Date.now() - RESERVATION_ALIVE_MS - 60_000).toISOString();
    TABLES.ai_runs = [{ ...RUN, cost_usd: 0.3, status: "reserva", created_at: at }];
    expect((await loadContentWeek(null)).runNote).toEqual({ kind: "cut", at });
    // Mientras sigue viva (menos de 10 minutos), está en curso: nada.
    TABLES.ai_runs = [
      {
        ...RUN,
        status: "reserva",
        created_at: new Date(Date.now() - 60_000).toISOString(),
      },
    ];
    expect((await loadContentWeek(null)).runNote).toBeNull();
  });

  it("sin freno no hay nota", async () => {
    db.budget = { data: FULL_BUDGET, error: null };
    expect((await loadContentWeek(null)).runNote).toBeNull();
  });

  it("si la nota no se puede leer (la web antes que la migración), falta solo esa línea", async () => {
    db.budget = { data: FULL_BUDGET, error: null };
    db.noteError = { code: "42703", message: "column ai_runs.note does not exist" };
    const week = await loadContentWeek(null);
    expect(week.runNote).toBeNull();
    expect(week.degraded).toBe(false);
    expect(week.cost).toBe(0.25);
    expect(week.budget).not.toBeNull();
    expect(db.logged).toEqual(["marketing.contenido.nota"]);
  });
});
