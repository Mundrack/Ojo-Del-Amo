import { describe, expect, it } from "vitest";
import { readFileSync } from "node:fs";
import {
  allowedDecisions,
  lastRunNote,
  OPTIONAL_SCORE,
  parseBudgetStatus,
  parseEvidence,
  parseWeekParam,
  RECOMMENDED_SCORE,
  RESERVATION_ALIVE_MS,
  scoreLabel,
  summarizeWeeks,
} from "@/lib/content-pure";

/**
 * Panel de contenido (H23a): etiquetas de la rúbrica, decisiones permitidas
 * (las mismas que `ai_decide_proposal`), evidencia, semana de la URL,
 * historial, el gasto de la semana y del mes y la nota del freno (fila 1.8).
 */
// Las decisiones vigentes son las de ai_decide_proposal v2 (B8.2).
const MIGRATION = readFileSync(
  "supabase/migrations/20261026010000_ia_historial_propuestas.sql",
  "utf8"
);

describe("panel de contenido", () => {
  it("las etiquetas siguen los umbrales de ai/rubric.md (7 y 5 sobre 10)", () => {
    expect([RECOMMENDED_SCORE, OPTIONAL_SCORE]).toEqual([70, 50]);
    expect(scoreLabel(80)).toBe("recommended");
    expect(scoreLabel(55)).toBe("optional");
    expect(scoreLabel(40)).toBeNull();
    expect(scoreLabel(null)).toBeNull();
  });

  it("las decisiones permitidas son las de la RPC (con «enviada», B8.2)", () => {
    expect(allowedDecisions("propuesta")).toEqual(["aprobada", "descartada"]);
    expect(allowedDecisions("aprobada")).toEqual(["enviada", "publicada", "descartada"]);
    expect(allowedDecisions("enviada")).toEqual(["publicada", "descartada"]);
    expect(allowedDecisions("descartada")).toEqual([]);
    expect(allowedDecisions("publicada")).toEqual([]);
    expect(MIGRATION).toContain(
      "(v_status = 'propuesta' and p_decision in ('aprobada', 'descartada'))"
    );
    expect(MIGRATION).toContain(
      "(v_status = 'aprobada' and p_decision in ('enviada', 'publicada', 'descartada'))"
    );
    expect(MIGRATION).toContain(
      "(v_status = 'enviada' and p_decision in ('publicada', 'descartada'))"
    );
  });

  it("la evidencia mal formada se descarta y la semana debe ser un lunes", () => {
    expect(
      parseEvidence([
        { post_ref: "p01", post_id: "x", metric: "comments", value: 3 },
        { post_ref: "p02" },
        "basura",
      ])
    ).toEqual([{ post_ref: "p01", post_id: "x", metric: "comments", value: 3 }]);
    expect(parseEvidence(null)).toEqual([]);
    expect(parseWeekParam("2026-10-12")).toBe("2026-10-12");
    expect(parseWeekParam("2026-10-13")).toBeNull();
    expect(parseWeekParam("2026-02-30")).toBeNull();
    expect(parseWeekParam(undefined)).toBeNull();
  });

  it("el historial cuenta decisiones y suma el costo por semana", () => {
    expect(
      summarizeWeeks(
        [{ id: "b1", week_start: "2026-10-12", status: "listo" }],
        [
          { brief_id: "b1", status: "aprobada" },
          { brief_id: "b1", status: "enviada" },
          { brief_id: "b1", status: "descartada" },
          { brief_id: "b1", status: "propuesta" },
          { brief_id: "otro", status: "aprobada" },
        ],
        [
          { week_start: "2026-10-12", cost_usd: 0.25 },
          { week_start: "2026-10-12", cost_usd: 0.1 },
        ]
      )
    ).toEqual([
      {
        week_start: "2026-10-12",
        status: "listo",
        approved: 1,
        sent: 1,
        discarded: 1,
        published: 0,
        pending: 1,
        cost: 0.35,
      },
    ]);
  });

  it("el gasto de la semana y del mes sale de ai_budget_status, el mismo con que frena la base (M2, fila 1.8)", () => {
    expect(
      parseBudgetStatus({
        ok: true,
        cap: 1.5,
        spent: "0.7500",
        month_cap: 6,
        month_spent: "2.4100",
      })
    ).toEqual({ spent: 0.75, cap: 1.5, monthSpent: 2.41, monthCap: 6 });
    // Alguien del equipo que no es el dueño, o una respuesta rara: no se muestra.
    expect(parseBudgetStatus({ ok: false, error: "forbidden", message: "…" })).toBeNull();
    expect(
      parseBudgetStatus({ ok: true, cap: null, spent: 0, month_cap: 6, month_spent: 0 })
    ).toBeNull();
    expect(parseBudgetStatus(null)).toBeNull();
    // Una base sin la migración del tope mensual (o un mes sin leer): tampoco.
    expect(parseBudgetStatus({ ok: true, cap: 1, spent: 0.2 })).toBeNull();
    expect(
      parseBudgetStatus({ ok: true, cap: 1, spent: 0.2, month_cap: "", month_spent: 1 })
    ).toBeNull();
  });

  it("la nota del freno es la de la última corrida de la semana (fila 1.8)", () => {
    const now = Date.parse("2026-10-19T12:00:00+00:00");
    const braked = {
      note: "Se pasaría el tope mensual: llevado 5.900 + hasta 0.290 > 6.00 USD.",
      status: "tope",
      created_at: "2026-10-19T11:00:05.123456+00:00",
    };
    const ok = { note: null, status: "ok" };
    expect(
      lastRunNote([{ ...ok, created_at: "2026-10-19T11:00:01+00:00" }, braked], now)
    ).toEqual({ kind: "note", note: braked.note, at: braked.created_at });
    // Si después salió bien, el freno ya no se muestra.
    expect(
      lastRunNote([braked, { ...ok, created_at: "2026-10-19T11:02:00+00:00" }], now)
    ).toBeNull();
    // F-03: el paso omitido de una semana sin publicaciones no es un freno.
    expect(
      lastRunNote(
        [
          {
            note: "No hay publicaciones registradas en la semana: se omitió la IA.",
            status: "omitido",
            created_at: braked.created_at,
          },
        ],
        now
      )
    ).toBeNull();
    // Una nota vacía o solo de espacios no es nota; sin corridas, nada.
    expect(lastRunNote([{ ...braked, note: "  ", status: "fallido" }], now)).toBeNull();
    expect(lastRunNote([], now)).toBeNull();
  });

  it("una reserva en curso no dice nada; una huérfana dice que la corrida se cortó (fila 1.8)", () => {
    const now = Date.parse("2026-10-19T12:00:00+00:00");
    const braked = {
      note: "Se pasaría el tope mensual: llevado 5.900 + hasta 0.290 > 6.00 USD.",
      status: "tope",
      created_at: "2026-10-19T11:00:00+00:00",
    };
    const reservedAt = (msAgo: number) => ({
      note: null,
      status: "reserva",
      created_at: new Date(now - msAgo).toISOString(),
    });
    // En curso (hasta los 10 minutos, como ai_spent_since): todavía puede cerrarse.
    expect(lastRunNote([braked, reservedAt(2 * 60_000)], now)).toBeNull();
    expect(lastRunNote([braked, reservedAt(RESERVATION_ALIVE_MS)], now)).toBeNull();
    // Más vieja: la función murió y nadie la cierra; no se tapa el motivo con
    // un silencio ni se muestra el freno anterior, que ya no es el último.
    const orphan = reservedAt(RESERVATION_ALIVE_MS + 1);
    expect(lastRunNote([braked, orphan], now)).toEqual({
      kind: "cut",
      at: orphan.created_at,
    });
  });

  it("los 10 minutos de una reserva viva son los de ai_spent_since", () => {
    const sql = readFileSync(
      "supabase/migrations/20261015060000_ia_topes_mensual.sql",
      "utf8"
    );
    const minutes = sql.match(
      /c_followup_hold constant interval := interval '(\d+) minutes'/
    )?.[1];
    expect(Number(minutes) * 60_000).toBe(RESERVATION_ALIVE_MS);
  });
});
