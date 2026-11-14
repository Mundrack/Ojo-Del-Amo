/**
 * Veredicto del crítico (H22, formato de `ai/rubric.md`): bloqueantes B2 a B6
 * que evalúa el modelo, puntaje de 0 a 10, arreglos y decisión. El esquema
 * es el contrato completo: `parseVerdicts` usa la misma comprobación que el
 * juicio de la respuesta (`step-reply.ts`) y solo agrega que el índice sea de
 * una propuesta que existe.
 */
import type { AiTool } from "./provider.ts";
import { schemaProblems } from "./tool-schema.ts";

const str = { type: "string" } as const;
const strings = { type: "array", items: str } as const;
const MAX_SCORE = 10;

/** Veredicto del crítico por propuesta (formato de `ai/rubric.md`). */
export interface Verdict {
  index: number;
  blockers: Record<string, boolean>;
  total: number;
  fixes: string[];
  verdict: "mostrar" | "reescribir" | "descartar";
}

const VERDICT_SCHEMA = {
  type: "object",
  properties: {
    index: { type: "integer" },
    blockers: {
      type: "object",
      properties: {
        B2: { type: "boolean" },
        B3: { type: "boolean" },
        B4: { type: "boolean" },
        B5: { type: "boolean" },
        B6: { type: "boolean" },
      },
      required: ["B2", "B3", "B4", "B5", "B6"],
    },
    total: { type: "integer", minimum: 0, maximum: MAX_SCORE },
    fixes: strings,
    verdict: { type: "string", enum: ["mostrar", "reescribir", "descartar"] },
  },
  required: ["index", "blockers", "total", "fixes", "verdict"],
} as const;

export const CRITIC_TOOL: AiTool = {
  name: "entregar_veredictos",
  description:
    "Aplica la rúbrica a cada propuesta: bloqueantes B2 a B6, puntaje de 0 a 10, arreglos y veredicto.",
  inputSchema: {
    type: "object",
    properties: { verdicts: { type: "array", items: VERDICT_SCHEMA } },
    required: ["verdicts"],
  },
};

/** Veredictos que cumplen el esquema, uno por índice de propuesta que existe (los demás se ignoran). */
export function parseVerdicts(v: unknown, count: number): Map<number, Verdict> {
  const list = (v as { verdicts?: unknown })?.verdicts;
  const out = new Map<number, Verdict>();
  if (!Array.isArray(list)) return out;
  for (const item of list) {
    if (schemaProblems(VERDICT_SCHEMA, item).length) continue;
    const verdict = item as Verdict;
    if (verdict.index >= 0 && verdict.index < count) out.set(verdict.index, verdict);
  }
  return out;
}
