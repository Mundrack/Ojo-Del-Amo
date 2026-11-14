/**
 * Guion completo de una propuesta aprobada (H22, docs/16 paso 6), con la
 * skill de guiones de video corto. Si el modelo no cumple el esquema, se
 * llega a un tope, se acaba el tiempo o falla el registro del gasto, no hay
 * guion y el resultado dice por qué (el panel muestra ese mensaje; `npm run
 * ai:week` se detiene ante un tope o un fallo del registro).
 */
import { STEP_SETTINGS } from "./models.ts";
import { runStep, StopRun, type StepDeps } from "./run-step.ts";
import type { Proposal } from "./schemas.ts";
import { parseScript, SCRIPT_TOOL, type Script } from "./script-schema.ts";
import type { Skills } from "./skills-pure.ts";

/** Qué salió de pedir un guion: el guion o el motivo de que no lo haya. */
export type ScriptResult =
  | { ok: true; script: Script }
  | { ok: false; reason: "tope" | "formato" | "registro" | "fallo"; message: string };

/** Pide a la IA el guion de una propuesta aprobada; si no lo hay, dice por qué. */
export async function writeScript(
  deps: StepDeps & { skills: Skills; proposal: Proposal }
): Promise<ScriptResult> {
  try {
    const output = await runStep(deps, "guion", {
      system: deps.skills.scripts,
      prompt: `Escribe el guion de esta propuesta aprobada:\n${JSON.stringify(deps.proposal)}`,
      tool: SCRIPT_TOOL,
      ...STEP_SETTINGS.script,
    });
    const parsed = parseScript(output);
    return parsed.ok
      ? { ok: true, script: parsed.script }
      : {
          ok: false,
          reason: "formato",
          message: `El guion no cumplió el formato: ${parsed.reasons.slice(0, 1).join("")}.`,
        };
  } catch (err) {
    if (err instanceof StopRun)
      return { ok: false, reason: err.kind, message: err.message };
    throw err;
  }
}
