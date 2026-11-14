/**
 * Modelo, precios y cómo se llama en cada paso del lote semanal (H22,
 * docs/16 §2, §8 y §11). Opus 5.5 para la síntesis, el crítico y los
 * guiones (la clasificación la hace el formulario con reglas, DR24). Ante
 * una negativa de los clasificadores, la llamada se repite una vez en un
 * modelo de respaldo (`fallbackModelFor`). Desde B7.2, la traducción de la
 * carta usa Haiku 5.5 (`TRANSLATE_MODEL`): textos cortos, sin razonamiento
 * largo y a una fracción del costo.
 */
export const AI_MODEL = "claude-opus-5-5";
/** B7.2 (Q-B7.1): el modelo de la cola de traducción. */
export const TRANSLATE_MODEL = "claude-haiku-5-5";

/** USD por millón de tokens de cada parte de una llamada. */
export interface ModelPrice {
  /** Entrada sin caché. */
  input: number;
  /** Salida: incluye el pensamiento, que siempre está activo. */
  output: number;
  /** Entrada escrita en la caché de 5 minutos (1,25 × entrada). */
  cacheWrite: number;
  /** Entrada leída de la caché. */
  cacheRead: number;
}

/**
 * Precios de lista al 2026-10 (docs/16 §11). Además de Opus 5.5 están los
 * modelos de respaldo ante negativas (docs/16 §8) y Haiku 5.5, el de la
 * traducción: cada llamada se cobra al precio de su modelo. El de Haiku 5.5
 * es el de un prompt de hasta 100 000 tokens (los lotes de traducción no
 * llegan ni a 10 000; arriba de eso cuesta 5 veces más). Revisarlos en la
 * consola del proveedor antes de cambiar de modelo.
 */
export const PRICES_PER_MTOK: Readonly<Record<string, ModelPrice>> = {
  [AI_MODEL]: { input: 4, output: 20, cacheWrite: 5, cacheRead: 0.2 },
  [TRANSLATE_MODEL]: { input: 0.1, output: 0.5, cacheWrite: 0.125, cacheRead: 0.01 },
  "claude-opus-5": { input: 5, output: 25, cacheWrite: 6.25, cacheRead: 0.5 },
  "claude-opus-4-8": { input: 5, output: 25, cacheWrite: 6.25, cacheRead: 0.5 },
};

/** Lo más caro conocido de cada parte: el precio de un modelo desconocido. */
export const MAX_PRICE_PER_MTOK: ModelPrice = Object.values(PRICES_PER_MTOK).reduce(
  (max, p) => ({
    input: Math.max(max.input, p.input),
    output: Math.max(max.output, p.output),
    cacheWrite: Math.max(max.cacheWrite, p.cacheWrite),
    cacheRead: Math.max(max.cacheRead, p.cacheRead),
  })
);

/**
 * Respaldo ante una negativa de los clasificadores (docs/16 §8), con el
 * mismo reparto que el `fallbacks: "default"` del proveedor: «cyber» va a
 * Opus 4.8 y lo demás a Opus 5. No se pide al proveedor (que haría los dos
 * intentos en una sola llamada, sin pasar por los topes): la llamada de
 * respaldo es otra, con su propio peor caso, y solo se hace si cabe. Así lo
 * pide la guía para un reintento propio («Writing the retry yourself»:
 * detectar `stop_reason: "refusal"` y mandar lo mismo a un modelo de
 * respaldo); una negativa sin categoría también se repite (es un valor
 * normal, no un motivo para rendirse).
 */
export const FALLBACK_MODEL = "claude-opus-5";
const FALLBACK_BY_CATEGORY: Readonly<Record<string, string>> = {
  cyber: "claude-opus-4-8",
};
/**
 * Lo único que no se repite en otro modelo: la guía dice que
 * «reasoning_extraction» no tiene modelo de respaldo recomendado (hay que
 * cambiar el prompt, no reintentar).
 */
const NO_FALLBACK_CATEGORIES: ReadonlySet<string> = new Set(["reasoning_extraction"]);

/** El modelo en que se repite una llamada negada, o `null` si no se repite. */
export function fallbackModelFor(category: string | null): string | null {
  if (category !== null && NO_FALLBACK_CATEGORIES.has(category)) return null;
  return category !== null && Object.hasOwn(FALLBACK_BY_CATEGORY, category)
    ? FALLBACK_BY_CATEGORY[category]
    : FALLBACK_MODEL;
}

/**
 * Negativas que el proveedor no cobra cuando llegan antes de cualquier
 * salida: todas menos «bio», «frontier_llm» y «reasoning_extraction», y
 * también la que no trae categoría (`null`). Lista oficial a septiembre de
 * 2026, «How refusals are billed» en
 * https://platform.claude.com/docs/en/build-with-claude/refusals-and-fallback
 * (revisada el 2026-10-15). Puede cambiar: por eso se nombran las que NO se
 * cobran y una categoría nueva o desconocida se anota a su costo.
 */
const UNBILLED_REFUSAL_CATEGORIES: ReadonlySet<string> = new Set([
  "cyber",
  "general_harms",
]);

/**
 * ¿El proveedor deja sin cobrar esta negativa? Solo si llegó antes de
 * cualquier salida (0 tokens de salida y sin contenido) y su categoría no se
 * cobra; ante la duda, se cobra.
 */
export function refusalIsFree(
  category: string | null,
  outputTokens: number,
  hasContent: boolean
): boolean {
  if (outputTokens !== 0 || hasContent) return false;
  return category === null || UNBILLED_REFUSAL_CATEGORIES.has(category);
}

/**
 * Tope por llamada (USD): ninguna llamada sola puede gastar más que esto.
 * Cada llamada al proveedor es un solo intento (el respaldo es otra llamada,
 * que pasa por este tope antes de hacerse), así que su peor caso acota lo
 * que puede cobrar, mientras la estimación de tokens de entrada se cumpla
 * (`worstCaseUsd`: cota estimada, sin medir con `count_tokens`).
 */
export const PER_CALL_CAP_USD = 0.5;

/** Cuánto piensa el modelo (`output_config.effort`); en Opus 5.5 no se puede apagar. */
export type AiEffort = "low" | "medium" | "high" | "xhigh" | "max";

/** Cómo se llama a la IA en un paso. */
export interface StepSettings {
  /** Tope de tokens de la respuesta: el pensamiento cuenta aquí y se cobra como salida. */
  maxTokens: number;
  effort: AiEffort;
  /**
   * Lo mínimo que tiene que quedar hasta la hora límite (ms) para empezar
   * una llamada del paso: con menos, no termina, se corta y se anota su peor
   * caso. Vale también para la primera llamada y para el respaldo.
   */
  minStartMs: number;
}

/** Segundos, para leer los mínimos de tiempo. */
const SECOND_MS = 1_000;

/**
 * Los pasos del lote (docs/16 §8). El esfuerzo decide cuánto piensa el
 * modelo y, con eso, cuánto cuesta y tarda: «low» en lo que corre dentro de
 * la invocación de los lunes (resumen, crítico y reescritura), porque la
 * Edge Function tiene 150 s y el tope semanal es de 1 USD; «medium» (el
 * valor por defecto del modelo) en el guion y la variante, que el dueño pide
 * de a uno. Los tokens máximos dejan lugar al pensamiento sin pasar de
 * 16 000 (sin streaming) y mantienen cada peor caso bajo `PER_CALL_CAP_USD`
 * con una semana cargada, también en el modelo de respaldo (prueba en
 * `ia-costos.test.ts`). Los mínimos de tiempo salen de las estimaciones de
 * docs/16 §8 (resumen 40–90 s, crítico 15–45 s) y se ajustan con
 * `ai_runs.duration_ms` después de la primera corrida real.
 */
export const STEP_SETTINGS = {
  brief: { maxTokens: 10_000, effort: "low", minStartMs: 60 * SECOND_MS },
  critic: { maxTokens: 8_000, effort: "low", minStartMs: 30 * SECOND_MS },
  rewrite: { maxTokens: 10_000, effort: "low", minStartMs: 45 * SECOND_MS },
  script: { maxTokens: 8_000, effort: "medium", minStartMs: 45 * SECOND_MS },
  variant: { maxTokens: 8_000, effort: "medium", minStartMs: 45 * SECOND_MS },
  // B7.2: un lote de textos cortos de la carta con Haiku 5.5. `maxTokens` es
  // el techo: cada llamada pide lo que necesita su lote (`translate.ts`).
  translate: { maxTokens: 8_000, effort: "low", minStartMs: 40 * SECOND_MS },
  // B7.6: un lote de mensajes de la interfaz a cinco idiomas, igual de corto
  // (`translate-texts.ts`); su gasto cuenta en el tope de la traducción.
  translate_texts: { maxTokens: 8_000, effort: "low", minStartMs: 40 * SECOND_MS },
} as const satisfies Record<string, StepSettings>;

/** Tokens de un intento, por partes: cada una tiene su precio. */
export interface AiUsage {
  /** Entrada sin caché (`input_tokens`). */
  inputTokens: number;
  /** Salida con el pensamiento (`output_tokens`). */
  outputTokens: number;
  /** Entrada escrita en la caché (`cache_creation_input_tokens`). */
  cacheWriteTokens?: number;
  /** Entrada leída de la caché (`cache_read_input_tokens`). */
  cacheReadTokens?: number;
}

/** Un intento que se cobra: el modelo que lo corrió y lo que gastó. */
export interface AiAttempt {
  model: string;
  usage: AiUsage;
  /**
   * El proveedor no lo cobra (una negativa antes de cualquier salida en una
   * categoría que no se cobra, `refusalIsFree`): sus tokens quedan en
   * `ai_runs` con costo 0.
   */
  free?: boolean;
}

const TOKENS_PER_MILLION = 1_000_000;
/**
 * Lo que se manda a la base va redondeado hacia arriba a 6 decimales: así
 * nunca queda por debajo de lo real y el JSON no lleva floats de 17 cifras
 * (la base, además, redondea hacia arriba a 4: `ai_usd_ceil`).
 */
const LEDGER_SCALE = 1_000_000;

/** Un monto en USD para `ai_reserve` o `ai_log_run`: hacia arriba, con 6 decimales como mucho. */
export function ledgerUsd(usd: number): number {
  const units = Math.ceil(usd * LEDGER_SCALE);
  // El producto en coma flotante puede quedar apenas por debajo del real.
  return units / LEDGER_SCALE >= usd ? units / LEDGER_SCALE : (units + 1) / LEDGER_SCALE;
}

/**
 * La entrada del peor caso se estima por caracteres, de forma conservadora:
 * 2,5 caracteres por token (el tokenizador de Opus 5.5 cuenta de 1 a 1,35
 * veces más tokens que el anterior, y el español o el JSON con números y
 * fechas pueden quedar bajo 3) más un margen fijo por el texto de sistema
 * que agrega la API cuando hay herramientas. Sin medir todavía: se confirma
 * con `count_tokens` (no se cobra) cuando haya clave (docs/16 §8).
 */
const CHARS_PER_TOKEN = 2.5;
const TOOL_PROMPT_TOKENS = 1_000;

/** Tokens de entrada que se suponen para `chars` caracteres (sistema, prompt y herramienta). */
export const estimateInputTokens = (chars: number): number =>
  Math.ceil(chars / CHARS_PER_TOKEN) + TOOL_PROMPT_TOKENS;

const priceOf = (model: string): ModelPrice =>
  Object.hasOwn(PRICES_PER_MTOK, model) ? PRICES_PER_MTOK[model] : MAX_PRICE_PER_MTOK;

const isCount = (n: number | undefined) =>
  n === undefined || (Number.isFinite(n) && n >= 0);

/**
 * Costo real de un intento, por partes y al precio de su modelo (uno
 * desconocido, al más caro). `NaN` si algún conteo no es un número válido:
 * ese costo no se conoce y quien lo anota usa el peor caso (`budget.ts`).
 */
export function costUsd(model: string, usage: AiUsage): number {
  const counts = [
    usage.inputTokens,
    usage.outputTokens,
    usage.cacheWriteTokens,
    usage.cacheReadTokens,
  ];
  if (!counts.every(isCount)) return Number.NaN;
  const price = priceOf(model);
  return (
    (usage.inputTokens * price.input +
      (usage.cacheWriteTokens ?? 0) * price.cacheWrite +
      (usage.cacheReadTokens ?? 0) * price.cacheRead +
      usage.outputTokens * price.output) /
    TOKENS_PER_MILLION
  );
}

/** Costo de todos los intentos que informó el proveedor, sin los que no cobra (`NaN` si alguno no se puede calcular). */
export function attemptsCostUsd(attempts: AiAttempt[]): number {
  return attempts.reduce((sum, a) => sum + (a.free ? 0 : costUsd(a.model, a.usage)), 0);
}

/** Tokens para `ai_runs`: toda la entrada (con la caché) y toda la salida de los intentos. */
export function runTokens(attempts: AiAttempt[]): {
  input_tokens: number;
  output_tokens: number;
} {
  return attempts.reduce(
    (sum, { usage: u }) => ({
      input_tokens:
        sum.input_tokens +
        u.inputTokens +
        (u.cacheWriteTokens ?? 0) +
        (u.cacheReadTokens ?? 0),
      output_tokens: sum.output_tokens + u.outputTokens,
    }),
    { input_tokens: 0, output_tokens: 0 }
  );
}

/**
 * Peor caso de una llamada antes de hacerla: toda la entrada estimada al
 * precio de escritura de caché (el más caro de la entrada) y todos los
 * tokens de salida, al precio del modelo que se llama (uno desconocido, al
 * más caro). La llamada es un solo intento: es una cota **estimada**, que
 * vale mientras los tokens de entrada reales no pasen de la estimación por
 * caracteres (sin medir todavía con `count_tokens`; docs/16 §8).
 */
export function worstCaseUsd(
  model: string,
  promptChars: number,
  maxOutputTokens: number
): number {
  const price = priceOf(model);
  return (
    (estimateInputTokens(promptChars) * price.cacheWrite +
      maxOutputTokens * price.output) /
    TOKENS_PER_MILLION
  );
}
