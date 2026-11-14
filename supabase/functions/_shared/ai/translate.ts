/**
 * La traducción de la carta en el servidor (B7.2 del plan de cierre;
 * docs/20, «La cola de traducción en el servidor»): cómo se le pide a la IA
 * un lote de textos de la cola y cómo se lee lo que devuelve. La Edge
 * Function `translate` toma los trabajos (`translation_jobs_claim`), los
 * parte en llamadas que caben en `max_tokens` (`planBatches`), llama con
 * `runStep` (los topes, la reserva y el registro de siempre) y aplica lo que
 * sirve con `translation_apply`.
 *
 * Haiku 5.5, con esfuerzo bajo y sin respaldo ante una negativa: el trabajo
 * vuelve a la cola y, al tercer intento, queda «fallido» para el panel.
 * Antes de guardar, cada traducción pasa la misma revisión que los textos de
 * la web (B3.2): las {variables} y <etiquetas> del original, nada degenerado
 * y ninguna palabra de los errores graves que ya hubo (F-48); la que no la
 * pasa queda en español («no se pudo») en vez de mostrarse mal. El glosario
 * de alérgenos va en el prompt. Aquí no hay `node:` ni Supabase: va al
 * espejo de Deno con los módulos de `lib/translate` que usa.
 */
import { allergenGlossary, type GlossaryTerm } from "../translate/review-pure.ts";
import { STEP_SETTINGS, TRANSLATE_MODEL } from "./models.ts";
import type { AiTool } from "./provider.ts";
import type { StepCall } from "./step-reply.ts";
import type { JsonSchema } from "./tool-schema.ts";

/** Los idiomas a los que se traduce: los de la web menos el español (lo compara `translate-batch-pure.test.ts`). */
export const TRANSLATE_TARGETS = ["en", "fr", "it", "de", "pt", "zh"] as const;
export type TranslateTarget = (typeof TRANSLATE_TARGETS)[number];

/** Un trabajo de la cola, como lo devuelve `translation_jobs_claim`. */
export interface TranslateJob {
  id: string;
  entity: "menu_item" | "menu_item_component" | "menu_category";
  field: string;
  text: string;
  /** El nombre del plato, para que la IA sepa de qué se habla (null en una categoría). */
  dish: string | null;
}

/** Por idioma, cómo se dice cada alérgeno en la carta revisada (8.5). */
export type TranslateGlossary = Readonly<
  Record<TranslateTarget, readonly GlossaryTerm[]>
>;

/**
 * El glosario de alérgenos de cada idioma, de las claves `allergens.*` de
 * messages (una sola fuente, como `revisar-traducciones.mjs`).
 */
export function translationGlossary(
  allergensByLocale: Readonly<Record<string, Readonly<Record<string, string>>>>
): TranslateGlossary {
  const es = allergensByLocale.es ?? {};
  return Object.fromEntries(
    TRANSLATE_TARGETS.map((l) => [l, allergenGlossary(es, allergensByLocale[l] ?? {})])
  ) as unknown as TranslateGlossary;
}

/** El nombre de cada idioma para la IA (también en `translate-texts.ts`). */
export const LANGUAGE_NAMES: Readonly<Record<TranslateTarget, string>> = {
  en: "inglés",
  fr: "francés",
  it: "italiano",
  de: "alemán",
  pt: "portugués de Brasil",
  zh: "chino simplificado",
};

const TEXT_FIELD = (description: string): JsonSchema => ({ type: "string", description });

/** La herramienta del lote: un elemento por texto, con el mismo id. */
const TRANSLATE_TOOL: AiTool = {
  name: "entregar_traducciones",
  description:
    "Entrega la traducción de cada texto recibido: un elemento por texto, con su mismo id.",
  inputSchema: {
    type: "object",
    required: ["items"],
    properties: {
      items: {
        type: "array",
        description: "Un elemento por cada texto recibido.",
        items: {
          type: "object",
          required: ["id", "source_lang", "spanish", ...TRANSLATE_TARGETS],
          properties: {
            id: TEXT_FIELD("El id del texto, tal cual llegó."),
            source_lang: {
              type: "string",
              pattern: "^[a-z]{2,3}$",
              description:
                "Código ISO 639-1 del idioma en que viene escrito el texto: «es» si es español.",
            },
            spanish: TEXT_FIELD(
              "El texto en español: el mismo, sin cambios, si ya venía en español."
            ),
            ...Object.fromEntries(
              TRANSLATE_TARGETS.map((l) => [
                l,
                TEXT_FIELD(`En ${LANGUAGE_NAMES[l]}; vacío si no se puede.`),
              ])
            ),
          },
        },
      },
    },
  },
};

/** Qué es cada texto, en palabras para la IA. */
function kindOf(job: TranslateJob): string {
  if (job.entity === "menu_item_component") return "ingrediente de un plato";
  if (job.entity === "menu_category") return "categoría de la carta";
  if (job.field.startsWith("opt_"))
    return "nombre de una opción de un plato (tamaño o presentación)";
  const kinds: Readonly<Record<string, string>> = {
    description: "descripción de un plato",
    combo_description: "lo que trae el combo de un plato",
    availability_note: "aviso de disponibilidad de un plato",
    variant_title: "título de las opciones de un plato (por ejemplo «Tamaño»)",
    name: "nombre común de un plato (sí se traduce)",
  };
  return kinds[job.field] ?? "texto de la carta";
}

/** Las instrucciones fijas (van primero, para la caché del prompt) con el glosario de alérgenos. */
export function translateSystem(glossary: TranslateGlossary): string {
  const terms = TRANSLATE_TARGETS.map(
    (l) =>
      `- ${LANGUAGE_NAMES[l]} (${l}): ${glossary[l].map((t) => `${t.es} = ${t.target}`).join("; ")}`
  );
  return [
    "Eres el traductor de la carta de un restaurante de comida típica ecuatoriana en Quito. Traduces textos cortos de la carta (descripciones de platos, avisos, opciones, ingredientes y categorías) para los comensales que la leen en su idioma.",
    "",
    "Reglas:",
    "1. Di en qué idioma está escrito cada texto (source_lang). Si está en español, o casi todo en español con algún nombre propio, es «es».",
    "2. spanish: el texto en español. Si ya venía en español, cópialo igual, sin corregirlo. Si venía en otro idioma, tradúcelo al español de Ecuador.",
    "3. Traduce el sentido, no palabra por palabra, con el tono breve de una carta. No agregues ni quites información.",
    "4. No traduzcas los nombres propios de platos ecuatorianos (Seco de chivo, Encebollado, Llapingacho, Hornado, Fritada, Locro, Bolón, Tigrillo, Mote, Chochos, Canelazo…), ni el nombre del restaurante, Quito o una marca: déjalos como están.",
    "5. Conserva exactamente las {variables}, las <etiquetas>, los números, los precios y los emojis.",
    "6. Trato: «vous» en francés, «tu» en italiano, «du» en alemán, «você» en portugués y «您» en chino.",
    "7. Los alérgenos se dicen siempre como en la carta revisada:",
    ...terms,
    "8. Si no puedes traducir un texto a un idioma, deja ese idioma vacío: es mejor vacío que inventado.",
  ].join("\n");
}

/** El lote para la IA: ids cortos (1, 2…) en vez de los uuid, con qué es cada texto y de qué plato. */
export function translatePrompt(batch: readonly TranslateJob[]): string {
  const textos = batch.map((job, i) => ({
    id: String(i + 1),
    tipo: kindOf(job),
    ...(job.dish ? { plato: job.dish } : {}),
    texto: job.text,
  }));
  return `Traduce estos textos de la carta:\n\n${JSON.stringify({ textos }, null, 1)}`;
}

/**
 * Cuánto ocupa la respuesta de un texto: sus siete versiones (los seis
 * idiomas y el español) un poco más largas que el original, a 2,5
 * caracteres por token (la misma cuenta conservadora del peor caso de
 * entrada, `models.ts`), más las claves del JSON.
 */
const OUTPUT_VERSIONS = TRANSLATE_TARGETS.length + 1;
const OUTPUT_GROWTH = 1.5;
const CHARS_PER_TOKEN = 2.5;
const ITEM_JSON_TOKENS = 60;
/** Lo que se deja para el pensamiento, que con esfuerzo bajo es corto y cuenta en `max_tokens`. */
const THINKING_TOKENS = 2_000;
/** Textos por llamada: con más, un error de la IA tira demasiado trabajo de una vez. */
const MAX_ITEMS_PER_CALL = 20;

const itemTokens = (job: TranslateJob) =>
  Math.ceil((job.text.length * OUTPUT_VERSIONS * OUTPUT_GROWTH) / CHARS_PER_TOKEN) +
  ITEM_JSON_TOKENS;

/** Los tokens de salida que pide una llamada para su lote (con el pensamiento). */
export const callMaxTokens = (batch: readonly TranslateJob[]): number =>
  THINKING_TOKENS + batch.reduce((sum, job) => sum + itemTokens(job), 0);

/**
 * Parte los trabajos en llamadas: cada una con hasta 20 textos y sin pasar
 * el techo de tokens del paso (`STEP_SETTINGS.translate`). Un texto solo
 * siempre cabe (600 caracteres piden ~2 600 tokens).
 */
export function planBatches(jobs: readonly TranslateJob[]): TranslateJob[][] {
  const batches: TranslateJob[][] = [];
  let current: TranslateJob[] = [];
  for (const job of jobs) {
    const next = [...current, job];
    if (
      current.length > 0 &&
      (next.length > MAX_ITEMS_PER_CALL ||
        callMaxTokens(next) > STEP_SETTINGS.translate.maxTokens)
    ) {
      batches.push(current);
      current = [job];
    } else current = next;
  }
  if (current.length) batches.push(current);
  return batches;
}

/** La llamada de un lote, lista para `runStep`: Haiku 5.5, esfuerzo bajo y sin respaldo. */
export function translateCall(
  batch: readonly TranslateJob[],
  glossary: TranslateGlossary
): StepCall {
  return {
    system: translateSystem(glossary),
    prompt: translatePrompt(batch),
    tool: TRANSLATE_TOOL,
    maxTokens: callMaxTokens(batch),
    effort: STEP_SETTINGS.translate.effort,
    minStartMs: STEP_SETTINGS.translate.minStartMs,
    model: TRANSLATE_MODEL,
    fallback: false,
  };
}
