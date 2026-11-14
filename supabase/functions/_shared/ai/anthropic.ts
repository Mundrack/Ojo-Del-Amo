/**
 * El proveedor real (H22, H23b): la API de mensajes de Anthropic con `fetch`
 * y sin SDK, para que el mismo archivo corra en Node (`npm run ai:week`) y
 * en la Edge Function `ai-weekly` (Deno). La clave la pone el dueño en
 * Integraciones (Vault) y nunca llega al navegador ni al repo.
 *
 * Cómo se llama a Claude Opus 5.5 (docs/16 §8, arreglo del 2026-10-15):
 * - la herramienta no se fuerza (`tool_choice` «tool» o «any» da 400 en este
 *   modelo): `auto`, la herramienta en modo estricto (`tool-schema.ts`) y su
 *   nombre en el prompt (`run-step.ts`, que reintenta una vez si no llega);
 * - el pensamiento siempre está activo: el esfuerzo va en
 *   `output_config.effort` y el pensamiento cuenta dentro de `max_tokens`;
 * - la respuesta se lee primero por `stop_reason` (negativa o respuesta
 *   cortada) y después por tipo de bloque: antes del `tool_use` pueden venir
 *   bloques `thinking` o `text`; una negativa antes de cualquier salida en
 *   una categoría que el proveedor no cobra se anota con costo 0
 *   (`refusalIsFree` en `models.ts`);
 * - sin respaldo en el servidor (`fallbacks`): cada llamada es un solo
 *   intento, con un peor caso que pasa por los topes antes de gastar; ante
 *   una negativa, `run-step.ts` repite la llamada en el modelo de respaldo
 *   si cabe;
 * - se vuelve a mandar solo lo que seguro no se cobró: una respuesta 429,
 *   529 o 5xx, o un `fetch` que no llegó a conectar. Si la conexión se corta
 *   después de mandar la petición, o la respuesta llega ilegible, el costo
 *   no se conoce (`AiUnknownCost`) y no se repite.
 */
import { refusalIsFree, type AiAttempt, type AiUsage } from "./models.ts";
import {
  AiUnknownCost,
  type AiOutcome,
  type AiProvider,
  type AiRequest,
  type AiResponse,
} from "./provider.ts";
import { toolDefinition } from "./tool-schema.ts";

const API_URL = "https://api.anthropic.com/v1/messages";
const API_VERSION = "2023-06-01";
/** Hasta tres envíos ante límites o caídas pasajeras, con espera creciente. */
const MAX_ATTEMPTS = 3;
const RETRY_DELAY_MS = 1500;
const RETRYABLE_STATUS = new Set([408, 409, 429, 500, 502, 503, 504, 529]);
const TIMEOUT_NOTE = "La llamada a la IA se cortó por el límite de tiempo";
const LOST_NOTE = "La conexión con la IA se cortó sin respuesta (pudo cobrarse)";
const UNREADABLE_NOTE = "La respuesta de la IA llegó ilegible";
/**
 * `fetch` rechazado sin haber conectado: en Node, el código del error de
 * red; en Deno, el aviso de que falló la conexión. Es lo único que se vuelve
 * a mandar sin anotar costo.
 */
const NO_CONNECTION_CODES = new Set([
  "ECONNREFUSED",
  "ENOTFOUND",
  "EAI_AGAIN",
  "UND_ERR_CONNECT_TIMEOUT",
]);
const DENO_CONNECT_ERROR = "client error (Connect)";

interface ApiUsage {
  input_tokens?: unknown;
  output_tokens?: unknown;
  cache_creation_input_tokens?: unknown;
  cache_read_input_tokens?: unknown;
}

/** La respuesta de la API de mensajes, en lo que se usa aquí (sin confiar en su forma). */
interface MessageResponse {
  model?: unknown;
  stop_reason?: string | null;
  stop_details?: { category?: string | null } | null;
  content?: { type: string; name?: string; input?: unknown }[] | null;
  usage?: (ApiUsage & { iterations?: (ApiUsage & { model?: unknown })[] | null }) | null;
}

function requestBody(request: AiRequest) {
  return {
    model: request.model,
    max_tokens: request.maxTokens,
    output_config: { effort: request.effort },
    // La parte fija va marcada para la caché de prompt (docs/16 §8).
    system: [
      { type: "text", text: request.system, cache_control: { type: "ephemeral" } },
    ],
    messages: [{ role: "user", content: request.prompt }],
    tools: [toolDefinition(request.tool)],
    tool_choice: { type: "auto", disable_parallel_tool_use: true },
  };
}

/** Un conteo de tokens: entero y no negativo; si falta y no es obligatorio, 0. */
function tokens(value: unknown, required: boolean): number {
  if (value === undefined || value === null) {
    if (required) throw new Error("faltan los tokens");
    return 0;
  }
  if (typeof value !== "number" || !Number.isInteger(value) || value < 0)
    throw new Error("tokens no válidos");
  return value;
}

const usageOf = (u: ApiUsage): AiUsage => ({
  inputTokens: tokens(u.input_tokens, true),
  outputTokens: tokens(u.output_tokens, true),
  cacheWriteTokens: tokens(u.cache_creation_input_tokens, false),
  cacheReadTokens: tokens(u.cache_read_input_tokens, false),
});

const modelName = (value: unknown, fallback?: string): string => {
  if (typeof value === "string" && value) return value;
  if (fallback) return fallback;
  throw new Error("sin modelo");
};

/**
 * Lo que se cobra: cada entrada de `usage.iterations` (si el proveedor
 * informa más de un intento) al precio de su modelo; si no, el uso de primer
 * nivel con el modelo que respondió. Sin uso legible, el costo no se conoce.
 */
function attemptsOf(message: MessageResponse, model: string): AiAttempt[] {
  const usage = message.usage;
  if (!usage || typeof usage !== "object") throw new Error("sin uso");
  const iterations = usage.iterations ?? [];
  if (iterations.length === 0) return [{ model, usage: usageOf(usage) }];
  return iterations.map((it) => ({
    model: modelName(it.model, model),
    usage: usageOf(it),
  }));
}

/**
 * Una negativa antes de cualquier salida, en una categoría que el
 * proveedor no cobra (`refusalIsFree`): un solo intento, sin contenido, 0
 * tokens de salida y `stop_details` con su categoría (o `null`). Cualquier
 * otra forma se cobra.
 */
function isFreeRefusal(message: MessageResponse, attempts: AiAttempt[]): boolean {
  const details = message.stop_details;
  if (message.stop_reason !== "refusal" || attempts.length !== 1) return false;
  if (!details || typeof details !== "object" || !("category" in details)) return false;
  const category = details.category;
  if (category !== null && typeof category !== "string") return false;
  const content = message.content;
  if (!Array.isArray(content)) return false;
  return refusalIsFree(category, attempts[0].usage.outputTokens, content.length > 0);
}

/** Qué devolvió el modelo: primero `stop_reason`, después los bloques por tipo, nunca por posición. */
function outcomeOf(message: MessageResponse, toolName: string): AiOutcome {
  if (message.stop_reason === "refusal")
    return { kind: "refusal", category: message.stop_details?.category ?? null };
  if (message.stop_reason === "max_tokens") return { kind: "truncated" };
  const call = (message.content ?? []).find(
    (block) => block.type === "tool_use" && block.name === toolName
  );
  return call
    ? { kind: "tool", input: call.input }
    : { kind: "no_tool", stopReason: message.stop_reason ?? null };
}

async function readResponse(
  res: Response,
  request: AiRequest,
  signal: AbortSignal | undefined
): Promise<AiResponse> {
  try {
    const message = (await res.json()) as MessageResponse;
    const model = modelName(message.model);
    const attempts = attemptsOf(message, model);
    return {
      outcome: outcomeOf(message, request.tool.name),
      model,
      // Sus tokens quedan en ai_runs, pero no se anotan como gasto.
      attempts: isFreeRefusal(message, attempts)
        ? [{ ...attempts[0], free: true }]
        : attempts,
    };
  } catch {
    // El proveedor ya la cobró: sin un cuerpo legible no se sabe cuánto.
    throw new AiUnknownCost(signal?.aborted ? TIMEOUT_NOTE : UNREADABLE_NOTE);
  }
}

/** Qué dice el proveedor cuando rechaza, sin la clave ni el cuerpo entero. */
async function failureOf(res: Response): Promise<string> {
  const body = (await res.json().catch(() => null)) as {
    error?: { message?: string };
  } | null;
  return `HTTP ${res.status}${body?.error?.message ? `: ${body.error.message}` : ""}`;
}

/** ¿El `fetch` falló sin llegar a conectar? Solo entonces es seguro que no se mandó nada. */
function neverConnected(err: unknown): boolean {
  const code = (err as { cause?: { code?: unknown } } | null)?.cause?.code;
  if (typeof code === "string" && NO_CONNECTION_CODES.has(code)) return true;
  return err instanceof Error && err.message.includes(DENO_CONNECT_ERROR);
}

const wait = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms));

/** Proveedor de IA real: la API de Anthropic con la clave dada y reintentos de lo que no se cobra. */
export function anthropicProvider(
  apiKey: string,
  fetchImpl: typeof fetch = fetch
): AiProvider {
  return {
    async complete(request: AiRequest): Promise<AiResponse> {
      const body = JSON.stringify(requestBody(request));
      const signal =
        request.timeoutMs === undefined
          ? undefined
          : AbortSignal.timeout(Math.max(0, Math.floor(request.timeoutMs)));
      let failure = "sin respuesta";
      for (let attempt = 1; attempt <= MAX_ATTEMPTS; attempt++) {
        // Un reenvío que ya no cabe en el tiempo no se manda (nada quedó a medias).
        if (signal?.aborted) break;
        const res = await fetchImpl(API_URL, {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            "x-api-key": apiKey,
            "anthropic-version": API_VERSION,
          },
          body,
          signal,
        }).catch((err: unknown) => {
          if (signal?.aborted) throw new AiUnknownCost(TIMEOUT_NOTE);
          // Si no hubo conexión, no se mandó nada: se puede volver a mandar.
          if (neverConnected(err)) return null;
          throw new AiUnknownCost(LOST_NOTE);
        });
        if (res?.ok) return readResponse(res, request, signal);
        failure = res ? await failureOf(res) : "sin red";
        if (res && !RETRYABLE_STATUS.has(res.status)) break;
        if (attempt < MAX_ATTEMPTS) await wait(RETRY_DELAY_MS * attempt);
      }
      throw new Error(`Anthropic: ${failure}`);
    },
  };
}
