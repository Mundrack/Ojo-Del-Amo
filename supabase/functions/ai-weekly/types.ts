// Tipos de la Edge Function `ai-weekly` (H23b, docs/16 §8): lo que devuelven
// las RPC `ai_week_input` y `ai_proposal_context`. Van aparte de index.ts
// para que ningún archivo pase de 300 líneas.
import type { WeekInput } from "../_shared/ai/weekly.ts";
import type { Json } from "../_shared/edge-admin.ts";

// Desde B7.2 viven en `_shared/edge-admin.ts` (los comparte con `translate`).
export type { Failure, Json } from "../_shared/edge-admin.ts";

/** La forma de `ai_week_input`. */
export interface WeekContext extends WeekInput {
  ok: true;
  existing: { brief_id: string; status: string } | null;
  scripts_used: number;
  variants_used: number;
  quotas: { scripts_per_week: number; variants_per_week: number };
  notify_email: string | null;
  business: string;
}

/** Lo que manda quien llama: la acción y sus datos (se validan en index.ts). */
export interface RequestBody {
  action?: unknown;
  week_start?: unknown;
  force?: unknown;
  proposal_id?: unknown;
}

/** La forma de `ai_proposal_context`. */
export interface ProposalContext {
  ok: true;
  week_start: string;
  brief_id: string;
  has_script: boolean;
  proposal: { id: string; status: string } & Json;
}
