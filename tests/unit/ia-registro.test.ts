import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { BudgetExceeded } from "@/lib/ai/budget";
import { dbLedger, RUN_NOTE_MAX_CHARS, type LedgerRpc } from "@/lib/ai/ledger";
import { StopRun, type RunRecord } from "@/lib/ai/run-step";
import { BudgetExceeded as EdgeBudgetExceeded } from "../../supabase/functions/_shared/ai/budget";
import { dbLedger as edgeLedger } from "../../supabase/functions/_shared/ai/ledger";
import { StopRun as EdgeStopRun } from "../../supabase/functions/_shared/ai/run-step";

/**
 * El registro del gasto en la base (docs/16 §8, revisión del 2026-10-15,
 * PD-04): cómo `ai_reserve` y `ai_log_run` se traducen para el paso. Un
 * «tope» de la base es un tope (el panel lo muestra como tal, y desde la
 * fila 1.8 dice si fue el semanal o el mensual); cualquier otra respuesta,
 * un error de red o una forma rara detienen el paso sin gastar. La nota del
 * freno llega a `ai_runs.note` recortada a su largo. La Edge Function usa la
 * copia del espejo de Deno, con sus propias clases: por eso esa parte se
 * prueba importando del espejo. Sin red ni base.
 */
const WEEK = "2026-10-12";
const RUN: RunRecord = {
  step: "guion",
  model: "claude-opus-5-5",
  input_tokens: 10,
  output_tokens: 5,
  cost_usd: 0.000125,
  status: "ok",
  reservation_id: "r1",
};

/** Lo que resuelve o lanza `f` (para mirar el error sin `try`). */
async function settle(f: () => unknown): Promise<unknown> {
  try {
    return await f();
  } catch (err) {
    return err;
  }
}

/** Una RPC falsa que responde, en orden, lo que se le dé (un Error, lo lanza). */
function rpcOf(
  ...answers: ({ data: unknown; error: { message: string } | null } | Error)[]
) {
  const calls: { fn: string; p: Record<string, unknown> }[] = [];
  const rpc: LedgerRpc = async (fn, params) => {
    calls.push({ fn, p: params.p });
    const next = answers[Math.min(calls.length, answers.length) - 1];
    if (next instanceof Error) throw next;
    return next;
  };
  return { rpc, calls };
}

describe("la reserva (ai_reserve)", () => {
  it("devuelve el id y manda la semana con lo que pide el paso", async () => {
    const { rpc, calls } = rpcOf({
      data: { ok: true, id: "r1", week_spent: 0.3 },
      error: null,
    });
    await expect(
      dbLedger(rpc, WEEK).reserve({ step: "guion", model: "m", usd: 0.2 })
    ).resolves.toEqual({ id: "r1" });
    expect(calls).toEqual([
      { fn: "ai_reserve", p: { week_start: WEEK, step: "guion", model: "m", usd: 0.2 } },
    ]);
  });

  it("la parte del crítico va en su propio campo (followup_usd)", async () => {
    const { rpc, calls } = rpcOf({ data: { ok: true, id: "r2" }, error: null });
    await dbLedger(rpc, WEEK).reserve({
      step: "variante",
      model: "m",
      usd: 0.25,
      followup_usd: 0.230001,
    });
    expect(calls[0].p).toEqual({
      week_start: WEEK,
      step: "variante",
      model: "m",
      usd: 0.25,
      followup_usd: 0.230001,
    });
  });

  it("un «tope» de la base es un tope; lo demás, un error con el motivo", async () => {
    const hold = { step: "guion", model: "m", usd: 0.2 };
    const tope = rpcOf({
      data: { ok: false, error: "tope", message: "Se pasaría el tope semanal." },
      error: null,
    });
    const capped = await dbLedger(tope.rpc, WEEK)
      .reserve(hold)
      .catch((e: unknown) => e);
    expect(capped).toBeInstanceOf(BudgetExceeded);
    expect(capped).toMatchObject({
      message: "Se pasaría el tope semanal.",
      kind: "weekly",
    });
    // Fila 1.8: la base dice cuál de los dos topes frenó (`cap`).
    for (const [cap, kind] of [
      ["mensual", "monthly"],
      ["semanal", "weekly"],
    ] as const) {
      const which = rpcOf({
        data: { ok: false, error: "tope", cap, message: `Se pasaría el tope ${cap}.` },
        error: null,
      });
      const err = await dbLedger(which.rpc, WEEK)
        .reserve(hold)
        .catch((e: unknown) => e);
      expect(err).toBeInstanceOf(BudgetExceeded);
      expect(err).toMatchObject({ kind, message: `Se pasaría el tope ${cap}.` });
    }
    for (const [answer, message] of [
      [
        {
          data: {
            ok: false,
            error: "invalid_input",
            message: "Datos de la reserva no válidos.",
          },
          error: null,
        },
        "Datos de la reserva no válidos.",
      ],
      [
        { data: null, error: { message: "Could not find the function" } },
        "ai_reserve: Could not find the function",
      ],
      [{ data: { ok: true }, error: null }, "ai_reserve: no devolvió la reserva."],
      [{ data: "raro", error: null }, "ai_reserve: sin respuesta."],
      [new Error("fetch failed"), "ai_reserve: fetch failed"],
    ] as const) {
      const { rpc } = rpcOf(answer as never);
      const err = await dbLedger(rpc, WEEK)
        .reserve(hold)
        .catch((e: unknown) => e);
      expect(err).not.toBeInstanceOf(BudgetExceeded);
      expect(err).toMatchObject({ message });
    }
  });
});

describe("el registro (ai_log_run)", () => {
  it("devuelve lo gastado en la semana como número", async () => {
    const { rpc, calls } = rpcOf({
      data: { ok: true, id: "x", week_spent: "0.4210" },
      error: null,
    });
    expect(await settle(() => dbLedger(rpc, WEEK).onRun(RUN))).toEqual({ spent: 0.421 });
    expect(calls[0]).toEqual({ fn: "ai_log_run", p: { week_start: WEEK, ...RUN } });
  });

  it("devuelve también lo gastado en el mes (fila 1.8), si la base lo manda", async () => {
    const { rpc } = rpcOf({
      data: { ok: true, id: "x", week_spent: 0.4, month_spent: "2.5000" },
      error: null,
    });
    expect(await dbLedger(rpc, WEEK).onRun(RUN)).toEqual({ spent: 0.4, monthSpent: 2.5 });
  });

  it("la nota del freno va a la base (ai_runs.note), recortada a su largo", async () => {
    const { rpc, calls } = rpcOf({ data: { ok: true, week_spent: 0.1 }, error: null });
    const ledger = dbLedger(rpc, WEEK);
    await ledger.onRun({ ...RUN, status: "tope", note: "Se pasaría el tope mensual." });
    expect(calls[0].p).toEqual({
      week_start: WEEK,
      ...RUN,
      status: "tope",
      note: "Se pasaría el tope mensual.",
    });
    // Una nota larga (también con caracteres de dos unidades UTF-16) se
    // recorta por caracteres, como char_length: nunca impide anotar el gasto.
    await ledger.onRun({
      ...RUN,
      status: "fallido",
      note: `${"x".repeat(250)}${"🙂".repeat(200)}`,
    });
    const long = String(calls[1].p.note);
    expect([...long].length).toBeLessThanOrEqual(RUN_NOTE_MAX_CHARS);
    expect(long.endsWith("…")).toBe(true);
    expect(() => encodeURIComponent(long)).not.toThrow(); // sin medio emoji suelto
    // Sin nota, no se manda el campo.
    await ledger.onRun(RUN);
    expect(calls[2].p).not.toHaveProperty("note");
  });

  it("el largo de la nota es el de la base", () => {
    const sql = readFileSync(
      "supabase/migrations/20261015060000_ia_topes_mensual.sql",
      "utf8"
    );
    expect(sql).toContain(`char_length(note) between 1 and ${RUN_NOTE_MAX_CHARS}`);
    expect(sql).toContain(`c_note_max constant integer := ${RUN_NOTE_MAX_CHARS};`);
  });

  it("si la base no lo anota, el paso se detiene como «registro»", async () => {
    for (const answer of [
      {
        data: {
          ok: false,
          error: "not_found",
          message: "Esa reserva de la IA no existe o ya se cerró.",
        },
        error: null,
      },
      { data: null, error: { message: "timeout" } },
      new Error("fetch failed"),
    ]) {
      const { rpc } = rpcOf(answer);
      const err = await settle(() => dbLedger(rpc, WEEK).onRun(RUN));
      expect(err).toBeInstanceOf(StopRun);
      expect(err).toMatchObject({ kind: "registro" });
      expect((err as Error).message).toMatch(/^No se pudo anotar el gasto de la IA: /);
    }
  });
});

describe("la copia del espejo de Deno (la de la Edge Function)", () => {
  /** Una RPC como la del cliente de service_role, que responde siempre `answer`. */
  const rpcAlways =
    (answer: { data: unknown; error: { message: string } | null }) => async () =>
      answer;

  it("usa las clases del espejo: el tope y el registro se reconocen en la función", async () => {
    const capped = await settle(() =>
      edgeLedger(
        rpcAlways({ data: { ok: false, error: "tope", message: "tope" }, error: null }),
        WEEK
      ).reserve({ step: "guion", model: "m", usd: 0.2 })
    );
    expect(capped).toBeInstanceOf(EdgeBudgetExceeded);
    const unlogged = await settle(() =>
      edgeLedger(rpcAlways({ data: null, error: { message: "x" } }), WEEK).onRun(RUN)
    );
    expect(unlogged).toBeInstanceOf(EdgeStopRun);
    expect(unlogged).toMatchObject({ kind: "registro" });
    expect(
      await settle(() =>
        edgeLedger(
          rpcAlways({ data: { ok: true, week_spent: 0.5 }, error: null }),
          WEEK
        ).onRun(RUN)
      )
    ).toEqual({ spent: 0.5 });
  });
});
