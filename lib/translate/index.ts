import { looksGarbled } from "./garbled.ts";
import { protect, restore, sameMarkers } from "./protect.ts";
import { routeFor, sentenceJoiner, type TranslationStep } from "./pairs.ts";

// El detector vive aparte para que también lo use la cola del servidor (B7.2).
export { looksGarbled } from "./garbled.ts";

/**
 * Adaptador de traducción (H10): recibe textos en español y devuelve el
 * idioma pedido, protegiendo marcadores, partiendo en oraciones y pivotando
 * cuando hace falta. No sabe de modelos: `runStep` lo pone quien llama (el
 * Web Worker con transformers.js en el navegador, o el script de Node). Así
 * se prueba sin descargar nada.
 */
export type StepRunner = (texts: string[], step: TranslationStep) => Promise<string[]>;

/**
 * Motivos por los que un texto no se guarda traducido: `icu` (plural o
 * select), `markers` (perdió un marcador o dejó una etiqueta vacía), `empty`
 * y `garbled` (el modelo degeneró: repeticiones o un texto mucho más largo).
 */
export type TranslationIssue = "icu" | "markers" | "empty" | "garbled";

export interface TranslationResult {
  /** Traducción lista para guardar, o `null` si hay que revisarla a mano. */
  text: string | null;
  /** Por qué queda para revisar (si `text` es null). */
  reason?: TranslationIssue;
}

export interface TranslateOptions {
  runStep: StepRunner;
  /** Avisa al terminar cada lote: (hechos, total). */
  onProgress?: (done: number, total: number) => void;
  /** Mensajes por lote. */
  batchSize?: number;
}

const DEFAULT_BATCH = 8;
/**
 * Los modelos Opus se entrenaron con oraciones: un párrafo entero (los
 * textos legales) se traduce peor y puede truncarse. Se parte en el punto,
 * signo de cierre o puntos suspensivos seguidos de mayúscula o apertura.
 */
const SENTENCE_BREAK = /(?<=[.!?…])\s+(?=[\p{Lu}¿¡«"(\[])/u;

/** El original termina en puntos suspensivos: la traducción puede terminar igual. */
const ELLIPSIS_END = /(\.{3}|…)\s*$/;
const DOTS_END = /\.{2,}$/;

/**
 * Los modelos Opus cuantizados suelen rematar una oración corta con una
 * ristra de puntos («compatible.........»). Se deja un solo punto salvo que
 * el original acabe en puntos suspensivos.
 */
export function tidyPiece(sourcePiece: string, piece: string): string {
  const text = piece.trim();
  if (DOTS_END.test(text) && !ELLIPSIS_END.test(sourcePiece))
    return text.replace(/\.+$/, ".");
  return text;
}

/** Parte un texto en oraciones para traducirlas una por una. */
export function splitSentences(text: string): string[] {
  const parts = text.split(SENTENCE_BREAK).filter((s) => s.trim() !== "");
  return parts.length > 0 ? parts : [text];
}

/** Una etiqueta que quedó vacía (`<privacy> </privacy>`): el modelo sacó el texto fuera. */
const EMPTY_TAG = /<([a-zA-Z][a-zA-Z0-9_-]*)>\s*<\/\1>/;

/**
 * Textos cortos sin puntuación final («Bebidas», «Cantidad»): los modelos
 * degeneran con una sola palabra y mejoran si se les da como oración
 * («Bebidas.»); después se quita el punto que ellos devuelven.
 */
const SHORT_TEXT_MAX = 60;
const TERMINAL_PUNCT = /[.!?…:;]\s*$/;
const TRAILING_STOP = /[.。]\s*$/;

function canRetryAsSentence(source: string): boolean {
  return source.length <= SHORT_TEXT_MAX && !TERMINAL_PUNCT.test(source.trim());
}

interface Work {
  index: number;
  prepared: ReturnType<typeof protect>;
}

function finish(
  source: string,
  joined: string,
  tokens: Map<string, string>
): TranslationResult {
  try {
    const restored = restore(joined, tokens).trim();
    if (restored === "") return { text: null, reason: "empty" };
    if (!sameMarkers(source, restored) || EMPTY_TAG.test(restored)) {
      return { text: null, reason: "markers" };
    }
    if (looksGarbled(source, restored)) return { text: null, reason: "garbled" };
    return { text: restored };
  } catch {
    return { text: null, reason: "markers" };
  }
}

/** Traduce un lote entero por los pasos de la ruta y devuelve un resultado por mensaje. */
async function translateBatch(
  batch: Work[],
  sources: string[],
  steps: TranslationStep[],
  joiner: string,
  runStep: StepRunner,
  suffix: string
): Promise<TranslationResult[]> {
  const pieces: string[] = [];
  const spans = batch.map((w) => {
    const sentences = splitSentences(w.prepared.text + suffix);
    pieces.push(...sentences);
    return { start: pieces.length - sentences.length, length: sentences.length };
  });
  let current = pieces;
  for (const step of steps) {
    current = (await runStep(current, step)).map((piece, k) =>
      tidyPiece(pieces[k], piece)
    );
  }
  return batch.map((w, j) => {
    const { start, length } = spans[j];
    let joined = current
      .slice(start, start + length)
      .map((s) => s.trim())
      .join(joiner);
    if (suffix) joined = joined.replace(TRAILING_STOP, "");
    return finish(sources[w.index], joined, w.prepared.tokens);
  });
}

/** Traduce una lista de textos al idioma pedido, por tandas, siguiendo su ruta de modelos. */
export async function translateTexts(
  texts: string[],
  locale: string,
  { runStep, onProgress, batchSize = DEFAULT_BATCH }: TranslateOptions
): Promise<TranslationResult[]> {
  const route = routeFor(locale);
  if (!route) throw new Error(`No hay ruta de traducción para «${locale}».`);
  const joiner = sentenceJoiner(locale);
  const results: TranslationResult[] = texts.map(() => ({ text: null, reason: "empty" }));
  // Solo van al modelo los textos sin ICU; los demás quedan para revisar.
  const work: Work[] = [];
  texts.forEach((text, index) => {
    if (!text.trim()) return;
    const prepared = protect(text);
    if (prepared.hasIcu) results[index] = { text: null, reason: "icu" };
    else work.push({ index, prepared });
  });

  let done = 0;
  for (let i = 0; i < work.length; i += batchSize) {
    const batch = work.slice(i, i + batchSize);
    const first = await translateBatch(batch, texts, route.steps, joiner, runStep, "");
    // Segundo intento, como oración, para los cortos que salieron mal.
    const retry = batch.filter(
      (w, j) => first[j].text === null && canRetryAsSentence(texts[w.index])
    );
    const second = retry.length
      ? await translateBatch(retry, texts, route.steps, joiner, runStep, ".")
      : [];
    batch.forEach((w, j) => {
      const k = retry.indexOf(w);
      results[w.index] = k >= 0 && second[k].text !== null ? second[k] : first[j];
    });
    done += batch.length;
    onProgress?.(done, work.length);
  }
  return results;
}

export { routeFor, translatableLocales } from "./pairs.ts";
export type { TranslationStep } from "./pairs.ts";
