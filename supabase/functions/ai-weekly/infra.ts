// Lo que la Edge Function `ai-weekly` toma de su entorno (H23b, docs/16 §8):
// el cliente de service_role, las respuestas JSON y quién llama vienen de
// `_shared/edge-admin.ts` (desde B7.2 los comparte con `translate`); aquí
// queda el proveedor de la IA del lote. Va aparte de index.ts para que
// ningún archivo pase de 300 líneas.
import { anthropicProvider } from "../_shared/ai/anthropic.ts";
import type { AiProvider } from "../_shared/ai/provider.ts";
import type { WeeklyPayload } from "../_shared/ai/payload.ts";
import { simulatedProvider } from "../_shared/ai/simulated.ts";
import { anthropicKey, LOCAL } from "../_shared/edge-admin.ts";

export {
  admin,
  authorize,
  fail,
  LOCAL,
  NO_KEY_NOTE,
  reply,
  rpcJson,
} from "../_shared/edge-admin.ts";

/** El proveedor: la clave de Integraciones; sin clave, simulado solo en local. */
export async function providerFor(
  payload: WeeklyPayload
): Promise<{ provider: AiProvider; mode: "real" | "simulado" } | null> {
  const key = await anthropicKey();
  if (key) return { provider: anthropicProvider(key), mode: "real" };
  if (LOCAL) return { provider: simulatedProvider(payload), mode: "simulado" };
  return null;
}
