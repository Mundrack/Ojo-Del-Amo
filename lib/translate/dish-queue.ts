import {
  applyMenuTranslations,
  foreignFields,
  hasOrphanTranslations,
  planMenuTranslations,
  type MenuJob,
  type MenuSource,
  type TranslationState,
} from "./menu-batch.ts";

/**
 * La cola del traductor del panel (fila 2.4): traduce plato por plato lo que
 * quedó pendiente, idioma por idioma, y guarda con la condición de que el
 * plato no haya cambiado mientras tanto. Sin React ni Supabase: quien la usa
 * pone cómo leer, guardar y traducir (en las pruebas, dobles).
 */
export interface QueueDish extends MenuSource {
  /** Para guardar solo si nadie lo cambió mientras se traducía. */
  updated_at: string;
  translation_pending: boolean;
}

export interface QueueProgress {
  dish: string;
  /** Idioma que se traduce ahora (null mientras se lee el plato). */
  locale: string | null;
  /** Posición del idioma (1…total) y cuántos idiomas tiene el plato. */
  index: number;
  total: number;
}

export interface QueueDeps {
  load(id: string): Promise<QueueDish | null>;
  /**
   * «conflict» si el plato cambió desde `updatedAt` (no se escribió nada).
   * Con `stillPending`, el plato queda pendiente (B7.3: algún texto no está
   * en español y no se tradujo).
   */
  save(
    id: string,
    state: TranslationState,
    updatedAt: string,
    stillPending: boolean
  ): Promise<"saved" | "conflict">;
  /** Un resultado por texto; `null` = quedó en español para revisar. */
  translate(texts: string[], locale: string): Promise<(string | null)[]>;
  onProgress?(progress: QueueProgress): void;
}

/** Un plato que no se pudo leer o guardar (la cola siguió con los demás). */
export interface QueueFailure {
  id: string;
  /** Nombre del plato (vacío si falló al leerlo). */
  dish: string;
  /** Código de Postgres o de PostgREST, si lo hubo (`23514`: un check). */
  code: string | null;
}

export interface QueueSummary {
  /** Platos guardados. */
  saved: number;
  /** Platos que no tenían nada que hacer. */
  skipped: number;
  /** Platos que cambiaron mientras se traducían y se dejaron pendientes. */
  conflicts: number;
  /** Platos que no se pudieron leer o guardar; quedan pendientes. */
  failed: QueueFailure[];
  /** B7.3: platos con algún texto que no parece español; quedan pendientes. */
  foreign: string[];
}

/**
 * Qué se reintenta de lo que el modelo no pudo: nada (`false`, la pasada
 * sola), todo (`true`) o solo esos platos (los que el dueño pidió a propósito).
 */
export type RetryFailed = boolean | ReadonlySet<string>;

/** Cuántas veces se vuelve a leer un plato que cambió mientras se traducía. */
export const MAX_CONFLICT_RETRIES = 2;
/** Código de Postgres de un check que no se cumple (p. ej. `is_translations`). */
export const CHECK_VIOLATION = "23514";

/** Error del motor: qué plato falló y qué ids quedan para reintentar. */
export class DishQueueError extends Error {
  /** Nombre del plato que se estaba traduciendo. */
  readonly dish: string;
  /** El plato que falló y los que no llegaron a traducirse. */
  readonly remaining: string[];
  constructor(message: string, dish: string, remaining: string[]) {
    super(message);
    this.name = "DishQueueError";
    this.dish = dish;
    this.remaining = remaining;
  }
}

/** Ids sin repetir, en el orden en que llegaron. */
export function mergeQueue(queue: readonly string[], ids: readonly string[]): string[] {
  return [...new Set([...queue, ...ids])];
}

/** Los idiomas de los trabajos, en el orden de `locales`. */
function localesOf(jobs: readonly MenuJob[], locales: readonly string[]): string[] {
  const wanted = new Set(jobs.map((j) => j.locale));
  return locales.filter((l) => wanted.has(l));
}

/**
 * Traduce un plato a todos sus idiomas pendientes. Devuelve `null` si no
 * hay nada que hacer (ni traducciones viejas que quitar).
 */
export async function translateDish(
  dish: MenuSource,
  locales: readonly string[],
  deps: Pick<QueueDeps, "translate" | "onProgress">,
  { retryFailed = false }: { retryFailed?: boolean } = {}
): Promise<TranslationState | null> {
  const jobs = planMenuTranslations([dish], locales, { retryFailed });
  if (jobs.length === 0 && !hasOrphanTranslations(dish)) return null;
  const order = localesOf(jobs, locales);
  let current: MenuSource = dish;
  let state: TranslationState = applyMenuTranslations(dish, [], []);
  for (const [i, locale] of order.entries()) {
    deps.onProgress?.({ dish: dish.name, locale, index: i + 1, total: order.length });
    const own = jobs.filter((j) => j.locale === locale);
    const results = await deps.translate(
      own.map((j) => j.text),
      locale
    );
    state = applyMenuTranslations(current, own, results);
    current = { ...current, ...state };
  }
  return state;
}

function errorCode(error: unknown): string | null {
  if (typeof error !== "object" || error === null || !("code" in error)) return null;
  return typeof error.code === "string" ? error.code : null;
}

function retries(option: RetryFailed | undefined, id: string): boolean {
  return typeof option === "boolean" ? option : (option?.has(id) ?? false);
}

/** Un resumen vacío, para empezar a sumar. */
export function emptySummary(): QueueSummary {
  return { saved: 0, skipped: 0, conflicts: 0, failed: [], foreign: [] };
}

/**
 * Procesa la cola: lee cada plato fresco, lo traduce y lo guarda. Un plato
 * sin nada que hacer pero marcado pendiente se desmarca. Si cambió mientras
 * se traducía, se vuelve a leer (hasta `MAX_CONFLICT_RETRIES`). Un fallo del
 * motor corta la cola con `DishQueueError` (los demás platos fallarían
 * igual) y lo que falta queda pendiente en la base para el reintento. Un
 * plato que no se puede leer o guardar no la corta (revisión TR-02): queda
 * en `failed`, pendiente, y la cola sigue con los demás.
 *
 * @public D107.4: la usa `DishTranslationProvider.tsx` con `import()` dentro
 * de `Promise.all`, un camino que knip no sigue.
 */
export async function runDishQueue(
  ids: readonly string[],
  locales: readonly string[],
  deps: QueueDeps,
  options: { retryFailed?: RetryFailed } = {}
): Promise<QueueSummary> {
  const summary = emptySummary();
  const queue = mergeQueue([], ids).map((id) => ({ id, tries: 0 }));
  for (let entry = queue.shift(); entry; entry = queue.shift()) {
    let dish: QueueDish | null;
    try {
      dish = await deps.load(entry.id);
    } catch (error) {
      summary.failed.push({ id: entry.id, dish: "", code: errorCode(error) });
      continue;
    }
    if (!dish) {
      summary.skipped++;
      continue;
    }
    deps.onProgress?.({ dish: dish.name, locale: null, index: 0, total: 0 });
    // B7.3: lo que no parece español no se traduce aquí y el plato queda pendiente.
    const foreign = foreignFields(dish).length > 0;
    if (foreign && !summary.foreign.includes(dish.name)) summary.foreign.push(dish.name);
    let state: TranslationState | null;
    try {
      state =
        (await translateDish(dish, locales, deps, {
          retryFailed: retries(options.retryFailed, entry.id),
        })) ??
        (dish.translation_pending && !foreign
          ? applyMenuTranslations(dish, [], [])
          : null);
    } catch (error) {
      throw new DishQueueError(
        error instanceof Error ? error.message : String(error),
        dish.name,
        [entry.id, ...queue.map((q) => q.id)]
      );
    }
    if (!state) {
      summary.skipped++;
      continue;
    }
    let result: "saved" | "conflict";
    try {
      result = await deps.save(entry.id, state, dish.updated_at, foreign);
    } catch (error) {
      summary.failed.push({ id: entry.id, dish: dish.name, code: errorCode(error) });
      continue;
    }
    if (result === "saved") summary.saved++;
    else if (entry.tries < MAX_CONFLICT_RETRIES)
      queue.push({ id: entry.id, tries: entry.tries + 1 });
    else summary.conflicts++;
  }
  return summary;
}

/**
 * Suma dos resúmenes (el proveedor corre la cola por tandas).
 *
 * @public D107.4: la usa `DishTranslationProvider.tsx` con `import()` dentro
 * de `Promise.all`, un camino que knip no sigue.
 */
export function addSummaries(a: QueueSummary, b: QueueSummary): QueueSummary {
  return {
    saved: a.saved + b.saved,
    skipped: a.skipped + b.skipped,
    conflicts: a.conflicts + b.conflicts,
    failed: [...a.failed, ...b.failed],
    foreign: [...new Set([...a.foreign, ...b.foreign])],
  };
}

/**
 * Lo que dice el aviso al terminar la cola (la fase final del traductor del
 * panel):
 *   · `failed`: algún plato no se pudo leer o guardar (los demás sí). Con
 *     `tooLong`, la base rechazó un texto (un check): reintentar no lo
 *     arregla, hay que corregirlo a mano.
 *   · `done`: se guardó algo (`count`), o hubo platos que cambiaron mientras
 *     se traducían y quedan pendientes (`conflicts`, revisión TR-12), o que
 *     no parecen escritos en español y quedan pendientes (`foreign`, B7.3).
 *   · `idle`: no había nada que hacer.
 */
export type QueueOutcome =
  | { phase: "idle" }
  | { phase: "done"; count: number; conflicts: number; foreign: number }
  | { phase: "failed"; dish: string; more: number; tooLong: boolean; retry: string[] };

/**
 * El final de la cola para el aviso del panel (ver `QueueOutcome`).
 *
 * @public D107.4: la usa `DishTranslationProvider.tsx` con `import()` dentro
 * de `Promise.all`, un camino que knip no sigue.
 */
export function queueOutcome(summary: QueueSummary): QueueOutcome {
  const [first] = summary.failed;
  if (first) {
    const retry = mergeQueue(
      [],
      summary.failed.map((f) => f.id)
    );
    return {
      phase: "failed",
      dish: first.dish,
      more: retry.length - 1,
      tooLong: summary.failed.some((f) => f.code === CHECK_VIOLATION),
      retry,
    };
  }
  if (summary.saved > 0 || summary.conflicts > 0 || summary.foreign.length > 0)
    return {
      phase: "done",
      count: summary.saved,
      conflicts: summary.conflicts,
      foreign: summary.foreign.length,
    };
  return { phase: "idle" };
}
