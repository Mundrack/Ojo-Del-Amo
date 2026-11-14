import { describe, expect, it } from "vitest";
import { createBudget } from "@/lib/ai/budget";
import { dbRunIo, type LedgerRpc } from "@/lib/ai/ledger";
import { STEP_SETTINGS } from "@/lib/ai/models";
import {
  fakeProvider,
  type AiRequest,
  type AiResponse,
  type AiTool,
} from "@/lib/ai/provider";
import { runIoRecord, scrubStrings, type RunIo } from "@/lib/ai/run-io";
import { runStepTracked, type RunRecord, type StepDeps } from "@/lib/ai/run-step";
import { dbRunIo as edgeRunIo } from "../../supabase/functions/_shared/ai/ledger";
import { scripted, NO_TOOL, refusal, tool as toolOutcome } from "./ia-proveedor-falso";

/**
 * Lo que se mandó a la IA y lo que volvió (D85; F-343; docs/16 §8): cada
 * llamada con reserva deja su copia para `ai_save_run_io` después de anotar
 * su gasto, también la que no sirvió y la del reintento; la copia es lo
 * mejor posible (si falla, el paso sigue) y lo que volvió del modelo sale
 * sin correos ni números largos, sin recortar. Sin red ni base: lo que hace
 * la base con la copia, en `scripts/sql/verificar-ia-io.sql`.
 */
const TOOL: AiTool = {
  name: "entregar_x",
  description: "x",
  inputSchema: {
    type: "object",
    properties: { x: { type: "string" } },
    required: ["x"],
  },
};
const CALL = {
  system: "skills del repo",
  prompt: "Tablero",
  tool: TOOL,
  ...STEP_SETTINGS.critic,
};

/** La reserva de la base, simulada: cada paso recibe su corrida con el nombre del paso. */
function ledger() {
  const order: string[] = [];
  const runs: RunRecord[] = [];
  const copies: RunIo[] = [];
  return {
    order,
    runs,
    copies,
    reserve: async (hold: { step: string }) => ({ id: `corrida-${hold.step}` }),
    onRun: (run: RunRecord) => {
      order.push(`gasto ${run.step}`);
      runs.push(run);
    },
    onIo: (io: RunIo) => {
      order.push(`copia ${io.runId}`);
      copies.push(io);
    },
  };
}

describe("la copia de una llamada (runIoRecord)", () => {
  const request: AiRequest = {
    model: "claude-opus-5-5",
    system: "x".repeat(1234),
    prompt: "El tablero tal cual",
    maxTokens: 10000,
    effort: "low",
    tool: TOOL,
  };

  it("lo enviado: el paso, el modelo, el esfuerzo, el tope, la herramienta, el largo del sistema y el prompt tal cual", () => {
    const res: AiResponse = {
      outcome: { kind: "tool", input: { x: "ok" } },
      model: "claude-opus-5-5",
      attempts: [
        { model: "claude-opus-5-5", usage: { inputTokens: 10, outputTokens: 5 } },
      ],
    };
    expect(runIoRecord("resumen", request, res)).toEqual({
      payload: {
        step: "resumen",
        model: "claude-opus-5-5",
        effort: "low",
        max_tokens: 10000,
        tool: "entregar_x",
        system_chars: 1234,
        prompt: "El tablero tal cual",
      },
      response: {
        model: "claude-opus-5-5",
        attempts: [
          { model: "claude-opus-5-5", usage: { inputTokens: 10, outputTokens: 5 } },
        ],
        outcome: "tool",
        input: { x: "ok" },
      },
    });
  });

  it("lo que volvió sin la herramienta: la negativa, el motivo del final o el corte", () => {
    const base = { model: "m", attempts: [] };
    expect(
      runIoRecord("resumen", request, {
        ...base,
        outcome: { kind: "refusal", category: "cyber" },
      }).response
    ).toEqual({ model: "m", attempts: [], outcome: "refusal", category: "cyber" });
    expect(
      runIoRecord("resumen", request, {
        ...base,
        outcome: { kind: "no_tool", stopReason: "end_turn" },
      }).response
    ).toEqual({ model: "m", attempts: [], outcome: "no_tool", stop_reason: "end_turn" });
    expect(
      runIoRecord("resumen", request, { ...base, outcome: { kind: "truncated" } })
        .response
    ).toEqual({ model: "m", attempts: [], outcome: "truncated" });
  });

  it("lo que volvió del modelo sale sin correos ni números largos, sin recortar; los números no se tocan", () => {
    const long = `${"a".repeat(900)} escribe a ana@correo.ec o al 099 123 4567`;
    expect(
      scrubStrings({
        proposals: [{ cta: long, rubric: 8, tags: ["#quito", "llama al 0991234567"] }],
        ok: true,
        nada: null,
      })
    ).toEqual({
      proposals: [
        {
          cta: `${"a".repeat(900)} escribe a [correo] o al [número]`,
          rubric: 8,
          tags: ["#quito", "llama al [número]"],
        },
      ],
      ok: true,
      nada: null,
    });
    // Un usuario de red al principio no es un correo; un número de 6 dígitos, tampoco largo.
    expect(scrubStrings("@lacasa.ec abrió 123456")).toBe("@lacasa.ec abrió 123456");
  });
});

describe("cada llamada con reserva deja su copia (runStepTracked)", () => {
  it("después de anotar el gasto, con la corrida de la reserva", async () => {
    const book = ledger();
    const provider = fakeProvider(() => ({ x: "listo" }));
    const deps: StepDeps = { provider, budget: createBudget(1, 0), ...book };
    await expect(runStepTracked(deps, "resumen", CALL)).resolves.toEqual({
      output: { x: "listo" },
      runId: "corrida-resumen",
    });
    expect(book.order).toEqual(["gasto resumen", "copia corrida-resumen"]);
    expect(book.copies[0]).toMatchObject({
      runId: "corrida-resumen",
      payload: { step: "resumen", tool: "entregar_x", system_chars: CALL.system.length },
      response: { outcome: "tool", input: { x: "listo" } },
    });
    // El prompt, tal como viajó (con lo que le agrega el paso al final).
    expect(book.copies[0].payload.prompt).toBe(provider.calls[0].prompt);
    expect(String(book.copies[0].payload.prompt).startsWith(CALL.prompt)).toBe(true);
  });

  it("también la que no sirvió y la del reintento: dos copias, cada una con su corrida", async () => {
    const book = ledger();
    let calls = 0;
    const provider = fakeProvider(() => (++calls === 1 ? {} : { x: "listo" }));
    const deps: StepDeps = { provider, budget: createBudget(1, 0), ...book };
    await runStepTracked(deps, "resumen", CALL);
    expect(book.order).toEqual([
      "gasto resumen",
      "copia corrida-resumen",
      "gasto resumen_reintento",
      "copia corrida-resumen_reintento",
    ]);
    expect(book.copies.map((c) => c.payload.step)).toEqual([
      "resumen",
      "resumen_reintento",
    ]);
    // El reintento manda el prompt con lo que faltaba: la copia lo guarda tal como viajó.
    expect(String(book.copies[1].payload.prompt)).not.toBe(CALL.prompt);
    expect(book.copies[1].payload.prompt).toBe(provider.calls[1].prompt);
  });

  it("la negativa y la respuesta sin herramienta también dejan copia", async () => {
    for (const outcome of [refusal("cyber"), NO_TOOL]) {
      const book = ledger();
      const provider = scripted(() => outcome);
      const deps: StepDeps = { provider, budget: createBudget(1, 0), ...book };
      await expect(
        runStepTracked(deps, "guion", { ...CALL, fallback: false })
      ).rejects.toThrow();
      expect(book.copies.length).toBeGreaterThan(0);
      expect(book.copies[0].response.outcome).toBe(outcome.kind);
    }
  });

  it("una copia que falla no detiene el paso: el gasto ya quedó anotado", async () => {
    const book = ledger();
    const provider = scripted(() => toolOutcome({ x: "listo" }));
    const deps: StepDeps = {
      provider,
      budget: createBudget(1, 0),
      ...book,
      onIo: () => {
        throw new Error("la base no la guardó");
      },
    };
    await expect(runStepTracked(deps, "resumen", CALL)).resolves.toMatchObject({
      output: { x: "listo" },
    });
    expect(book.runs).toHaveLength(1);
  });

  it("sin reserva (la evaluación, npm run ai:week sin base) no hay copia", async () => {
    const book = ledger();
    const provider = fakeProvider(() => ({ x: "listo" }));
    const deps: StepDeps = {
      provider,
      budget: createBudget(1, 0),
      onRun: book.onRun,
      onIo: book.onIo,
    };
    await runStepTracked(deps, "resumen", CALL);
    expect(book.copies).toEqual([]);
  });
});

describe("la copia va a la base (ai_save_run_io)", () => {
  /** Una RPC falsa que responde lo que se le dé y guarda lo que recibió. */
  function rpcOf(answer: { data: unknown; error: { message: string } | null } | Error) {
    const calls: { fn: string; p: Record<string, unknown> }[] = [];
    const rpc: LedgerRpc = async (fn, params) => {
      calls.push({ fn, p: params.p });
      if (answer instanceof Error) throw answer;
      return answer;
    };
    return { rpc, calls };
  }
  const io: RunIo = {
    runId: "r1",
    payload: { prompt: "p" },
    response: { outcome: "tool" },
  };

  it("manda la corrida, lo enviado y lo recibido", async () => {
    for (const make of [dbRunIo, edgeRunIo]) {
      const { rpc, calls } = rpcOf({ data: { ok: true, run_id: "r1" }, error: null });
      await expect(make(rpc).onIo(io)).resolves.toBeUndefined();
      expect(calls).toEqual([
        {
          fn: "ai_save_run_io",
          p: { run_id: "r1", payload: { prompt: "p" }, response: { outcome: "tool" } },
        },
      ]);
    }
  });

  it("si la base no la guarda, lanza con su mensaje (lo atrapa el paso)", async () => {
    const refused = rpcOf({
      data: {
        ok: false,
        error: "not_found",
        message: "Esa corrida no existe o sigue reservada.",
      },
      error: null,
    });
    await expect(dbRunIo(refused.rpc).onIo(io)).rejects.toThrow(
      "Esa corrida no existe o sigue reservada."
    );
    const broken = rpcOf({ data: null, error: { message: "permission denied" } });
    await expect(dbRunIo(broken.rpc).onIo(io)).rejects.toThrow();
  });
});
