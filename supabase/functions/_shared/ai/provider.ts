/**
 * Adaptador de proveedor (H22, docs/16 §8): el módulo solo conoce esta
 * interfaz. La implementación real está en `anthropic.ts`; las pruebas y
 * `npm run ai:week -- --simulado` usan `fakeProvider`, sin red ni costo.
 *
 * Cada paso pide su respuesta como la llamada a una herramienta (JSON con
 * esquema); `run-step.ts` la acepta solo si cumple el esquema original y
 * después `schemas.ts` la convierte en datos del lote.
 */
import type { AiAttempt, AiEffort, AiUsage } from "./models.ts";
import type { JsonSchema } from "./tool-schema.ts";

export interface AiTool {
  name: string;
  description: string;
  inputSchema: JsonSchema;
}

export interface AiRequest {
  /** El modelo que se llama: Opus 5.5 o, tras una negativa, el de respaldo. */
  model: string;
  /** Parte fija (skills, rúbrica, perfil): va primero para la caché de prompt. */
  system: string;
  prompt: string;
  /** Tope de tokens de la respuesta: el pensamiento cuenta aquí. */
  maxTokens: number;
  /** Cuánto piensa el modelo (`output_config.effort`). */
  effort: AiEffort;
  tool: AiTool;
  /** Cuánto puede durar la llamada (ms) antes de cortarla; sin esto, lo que tarde. */
  timeoutMs?: number;
}

/**
 * Qué devolvió el modelo: la herramienta con sus argumentos, una negativa de
 * los clasificadores, una respuesta cortada por el tope de tokens o un final
 * sin la herramienta (por ejemplo, con texto).
 */
export type AiOutcome =
  | { kind: "tool"; input: unknown }
  | { kind: "refusal"; category: string | null }
  | { kind: "truncated" }
  | { kind: "no_tool"; stopReason: string | null };

export interface AiResponse {
  outcome: AiOutcome;
  /** El modelo que produjo el mensaje, como lo nombra el proveedor. */
  model: string;
  /** Lo que se cobra: cada intento que informó el proveedor, con su modelo y sus tokens. */
  attempts: AiAttempt[];
}

export interface AiProvider {
  complete(request: AiRequest): Promise<AiResponse>;
}

/**
 * La llamada pudo cobrarse pero no se sabe cuánto: se cortó por el límite de
 * tiempo, la conexión se cayó sin respuesta o la respuesta llegó ilegible.
 * `run-step.ts` anota el peor caso y no la repite.
 */
export class AiUnknownCost extends Error {}

/** Proveedor simulado: responde lo que diga `answer` según la herramienta pedida. */
export function fakeProvider(
  answer: (request: AiRequest) => unknown,
  usage: AiUsage = { inputTokens: 1000, outputTokens: 500 },
  modelName?: string
): AiProvider & { calls: AiRequest[] } {
  const calls: AiRequest[] = [];
  return {
    calls,
    async complete(request) {
      calls.push(request);
      const model = modelName ?? request.model;
      return {
        outcome: { kind: "tool", input: answer(request) },
        model,
        attempts: [{ model, usage }],
      };
    },
  };
}
