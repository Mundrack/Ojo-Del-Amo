import { afterEach, describe, expect, it, vi } from "vitest";
import { anthropicProvider } from "@/lib/ai/anthropic";
import { AI_MODEL, attemptsCostUsd, STEP_SETTINGS } from "@/lib/ai/models";
import { AiUnknownCost, type AiRequest } from "@/lib/ai/provider";
import { CRITIC_TOOL } from "@/lib/ai/verdict-schema";

/**
 * El proveedor real sin red (docs/16 §8, arreglo del 2026-10-15): la forma
 * de la petición a Claude Opus 5.5 (sin herramienta forzada, modo estricto,
 * esfuerzo, sin respaldo en el servidor), cómo se lee la respuesta (por
 * `stop_reason` y por tipo de bloque), lo que se cobra y qué se vuelve a
 * mandar: solo lo que seguro no se cobró. `fetch` simulado.
 */
const REQUEST: AiRequest = {
  model: AI_MODEL,
  system: "sistema",
  prompt: "prompt",
  tool: CRITIC_TOOL,
  ...STEP_SETTINGS.critic,
};
const INPUT = { verdicts: [] };
const toolUse = { type: "tool_use", id: "toolu_1", name: CRITIC_TOOL.name, input: INPUT };
const USAGE = {
  input_tokens: 1000,
  output_tokens: 500,
  cache_creation_input_tokens: 2000,
  cache_read_input_tokens: 0,
};

afterEach(() => {
  vi.useRealTimers();
});

/** Un `fetch` que guarda cada llamada y responde, en orden, lo que se le dé (un error, lo lanza). */
function fakeFetch(...replies: ({ status?: number; body: unknown } | Error)[]) {
  const calls: RequestInit[] = [];
  const impl = (async (_url: string | URL | Request, init?: RequestInit) => {
    calls.push(init ?? {});
    const reply = replies[Math.min(calls.length, replies.length) - 1];
    if (reply instanceof Error) throw reply;
    return new Response(JSON.stringify(reply.body), {
      status: reply.status ?? 200,
      headers: { "Content-Type": "application/json" },
    });
  }) as typeof fetch;
  return { calls, impl };
}

const message = (extra: Record<string, unknown>) => ({
  id: "msg_1",
  type: "message",
  role: "assistant",
  model: AI_MODEL,
  stop_reason: "tool_use",
  stop_details: null,
  content: [toolUse],
  usage: USAGE,
  ...extra,
});

async function complete(body: unknown, request: AiRequest = REQUEST) {
  const fetchMock = fakeFetch({ body });
  const res = await anthropicProvider("clave-de-prueba", fetchMock.impl).complete(
    request
  );
  return { res, calls: fetchMock.calls };
}

/** Un error de red como el de `fetch` en Node: `TypeError` con la causa y su código. */
const netError = (code: string) =>
  Object.assign(new TypeError("fetch failed"), {
    cause: Object.assign(new Error(code), { code }),
  });

describe("la petición a Claude Opus 5.5", () => {
  it("sin herramienta forzada, en modo estricto, con esfuerzo y sin respaldo en el servidor", async () => {
    const { calls } = await complete(message({}));
    const body = JSON.parse(String(calls[0].body));
    const headers = new Headers(calls[0].headers);
    expect(body.model).toBe(AI_MODEL);
    expect(body.tool_choice).toEqual({ type: "auto", disable_parallel_tool_use: true });
    expect(body.tools).toHaveLength(1);
    expect(body.tools[0]).toMatchObject({ name: CRITIC_TOOL.name, strict: true });
    expect(body.tools[0].input_schema.additionalProperties).toBe(false);
    expect(body.output_config).toEqual({ effort: "low" });
    expect(body.max_tokens).toBe(STEP_SETTINGS.critic.maxTokens);
    expect(body.thinking).toBeUndefined();
    // El respaldo ante negativas es otra llamada, con su propio tope (run-step.ts).
    expect(body.fallbacks).toBeUndefined();
    expect(headers.get("anthropic-beta")).toBeNull();
    expect(headers.get("anthropic-version")).toBe("2023-06-01");
    expect(headers.get("x-api-key")).toBe("clave-de-prueba");
    expect(body.system[0].cache_control).toEqual({ type: "ephemeral" });
    expect(body.messages).toEqual([{ role: "user", content: "prompt" }]);
  });

  it("la llamada de respaldo va al modelo que se pida", async () => {
    const { calls } = await complete(message({ model: "claude-opus-5" }), {
      ...REQUEST,
      model: "claude-opus-5",
    });
    expect(JSON.parse(String(calls[0].body)).model).toBe("claude-opus-5");
  });
});

describe("la lectura de la respuesta", () => {
  it("lee los bloques por tipo: pensamiento y texto antes de la herramienta", async () => {
    const { res } = await complete(
      message({
        content: [
          { type: "thinking", thinking: "", signature: "firma" },
          { type: "text", text: "Entrego los veredictos." },
          toolUse,
        ],
      })
    );
    expect(res.outcome).toEqual({ kind: "tool", input: INPUT });
    expect(res.model).toBe(AI_MODEL);
    expect(res.attempts).toEqual([
      {
        model: AI_MODEL,
        usage: {
          inputTokens: 1000,
          outputTokens: 500,
          cacheWriteTokens: 2000,
          cacheReadTokens: 0,
        },
      },
    ]);
    // 1000 de entrada a 4, 2000 escritos en caché a 5 y 500 de salida a 20.
    expect(attemptsCostUsd(res.attempts)).toBeCloseTo((4000 + 10_000 + 10_000) / 1e6, 12);
  });

  it("si el proveedor informa varios intentos (usage.iterations), cada uno se cobra a su modelo", async () => {
    const declined = { ...USAGE, output_tokens: 0, type: "message", model: AI_MODEL };
    const served = { ...USAGE, type: "fallback_message", model: "claude-opus-4-8" };
    const { res } = await complete(
      message({
        model: "claude-opus-4-8",
        usage: { ...USAGE, iterations: [declined, served] },
      })
    );
    expect(res.attempts.map((a) => a.model)).toEqual([AI_MODEL, "claude-opus-4-8"]);
    const opus55 = (1000 * 4 + 2000 * 5) / 1e6;
    const opus48 = (1000 * 5 + 2000 * 6.25 + 500 * 25) / 1e6;
    expect(attemptsCostUsd(res.attempts)).toBeCloseTo(opus55 + opus48, 12);
  });

  it("una negativa se reconoce por stop_reason, con su categoría", async () => {
    const { res } = await complete(
      message({
        stop_reason: "refusal",
        stop_details: { type: "refusal", category: "bio", explanation: "…" },
        content: [],
      })
    );
    expect(res.outcome).toEqual({ kind: "refusal", category: "bio" });
    expect(res.attempts).toHaveLength(1);
  });

  it("una negativa antes de cualquier salida en cyber, general_harms o sin categoría no se cobra (sus tokens sí quedan)", async () => {
    const before = {
      input_tokens: 20_000,
      output_tokens: 0,
      cache_creation_input_tokens: 3_000,
    };
    for (const category of ["cyber", "general_harms", null]) {
      const { res } = await complete(
        message({
          stop_reason: "refusal",
          stop_details: { type: "refusal", category, explanation: null },
          content: [],
          usage: before,
        })
      );
      expect(res.attempts, String(category)).toEqual([
        {
          model: AI_MODEL,
          usage: expect.objectContaining({ inputTokens: 20_000, outputTokens: 0 }),
          free: true,
        },
      ]);
      expect(attemptsCostUsd(res.attempts)).toBe(0);
    }
  });

  it("ante la duda se cobra: bio, frontier_llm, reasoning_extraction, una categoría nueva, una salida a medias o sin stop_details", async () => {
    const refused = (extra: Record<string, unknown>) =>
      message({
        stop_reason: "refusal",
        stop_details: { type: "refusal", category: "cyber", explanation: null },
        content: [],
        usage: { input_tokens: 20_000, output_tokens: 0 },
        ...extra,
      });
    const details = (category: string) => ({
      stop_details: { type: "refusal", category, explanation: null },
    });
    for (const body of [
      refused(details("bio")),
      refused(details("frontier_llm")),
      refused(details("reasoning_extraction")),
      refused(details("categoria_nueva")),
      refused({ usage: { input_tokens: 20_000, output_tokens: 7 } }),
      refused({ content: [{ type: "thinking", thinking: "", signature: "firma" }] }),
      refused({ stop_details: null }),
    ]) {
      const { res } = await complete(body);
      expect(res.attempts[0].free, JSON.stringify(body)).toBeUndefined();
      expect(attemptsCostUsd(res.attempts)).toBeGreaterThan(0);
    }
  });

  it("al tope de tokens la respuesta está cortada aunque traiga la herramienta", async () => {
    const { res } = await complete(message({ stop_reason: "max_tokens" }));
    expect(res.outcome).toEqual({ kind: "truncated" });
  });

  it("si termina con texto, falta la herramienta", async () => {
    const { res } = await complete(
      message({ stop_reason: "end_turn", content: [{ type: "text", text: "{}" }] })
    );
    expect(res.outcome).toEqual({ kind: "no_tool", stopReason: "end_turn" });
  });

  it("una respuesta 200 sin uso legible, sin modelo o con otra forma: el costo no se conoce", async () => {
    for (const body of [
      message({ usage: undefined }),
      message({ usage: { input_tokens: -3, output_tokens: 5 } }),
      message({ usage: { input_tokens: "mil", output_tokens: 5 } }),
      message({ model: undefined }),
      message({ content: { type: "tool_use" } }),
      "no es un mensaje",
    ]) {
      await expect(complete(body), JSON.stringify(body)).rejects.toBeInstanceOf(
        AiUnknownCost
      );
    }
  });
});

describe("los errores del proveedor", () => {
  it("un 400 no se reintenta y dice el motivo", async () => {
    const fetchMock = fakeFetch({
      status: 400,
      body: { type: "error", error: { message: "tool_choice no admitido" } },
    });
    const provider = anthropicProvider("clave-de-prueba", fetchMock.impl);
    await expect(provider.complete(REQUEST)).rejects.toThrow(
      "Anthropic: HTTP 400: tool_choice no admitido"
    );
    expect(fetchMock.calls).toHaveLength(1);
  });

  it("un 529 (que no se cobra) se vuelve a mandar con espera", async () => {
    vi.useFakeTimers();
    const fetchMock = fakeFetch(
      { status: 529, body: { error: { message: "Overloaded" } } },
      { body: message({}) }
    );
    const pending = anthropicProvider("clave-de-prueba", fetchMock.impl).complete(
      REQUEST
    );
    await vi.runAllTimersAsync();
    await expect(pending).resolves.toMatchObject({ outcome: { kind: "tool" } });
    expect(fetchMock.calls).toHaveLength(2);
  });

  it("si la conexión se cae sin respuesta, no se vuelve a mandar: pudo cobrarse", async () => {
    for (const err of [
      netError("ECONNRESET"),
      netError("UND_ERR_HEADERS_TIMEOUT"),
      new TypeError("x"),
    ]) {
      const fetchMock = fakeFetch(err);
      await expect(
        anthropicProvider("clave-de-prueba", fetchMock.impl).complete(REQUEST)
      ).rejects.toBeInstanceOf(AiUnknownCost);
      expect(fetchMock.calls).toHaveLength(1);
    }
  });

  it("si no llegó a conectar, no se mandó nada: se vuelve a intentar sin costo", async () => {
    vi.useFakeTimers();
    const denoConnect = new TypeError(
      "error sending request for url (https://api.anthropic.com/v1/messages): client error (Connect): dns error"
    );
    for (const err of [netError("ECONNREFUSED"), netError("ENOTFOUND"), denoConnect]) {
      const fetchMock = fakeFetch(err);
      const pending = anthropicProvider("clave-de-prueba", fetchMock.impl).complete(
        REQUEST
      );
      const outcome = expect(pending).rejects.toThrow("Anthropic: sin red");
      await vi.runAllTimersAsync();
      await outcome;
      expect(fetchMock.calls).toHaveLength(3);
    }
  });

  it("si se acaba el tiempo, corta la llamada y avisa que el costo no se conoce", async () => {
    const hang = ((_url: string | URL | Request, init?: RequestInit) =>
      new Promise((_resolve, reject) => {
        init?.signal?.addEventListener("abort", () => reject(new Error("abortado")));
      })) as typeof fetch;
    const provider = anthropicProvider("clave-de-prueba", hang);
    await expect(provider.complete({ ...REQUEST, timeoutMs: 5 })).rejects.toBeInstanceOf(
      AiUnknownCost
    );
  });
});
