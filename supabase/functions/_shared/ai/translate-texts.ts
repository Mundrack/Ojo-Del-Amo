/**
 * Los textos de la interfaz traducidos con la IA (B7.6 del plan de cierre;
 * docs/20, «Completar los idiomas»): `npm run i18n:completar -- --engine ai`
 * manda los mensajes de messages/es.json que siguen sin traducir en los
 * otros idiomas a la acción `texts` de la Edge Function `translate`, con la
 * sesión del dueño. Aquí está lo puro: qué se acepta, cómo se le pide a la
 * IA (los cinco idiomas de una vez, con el inglés revisado como referencia y
 * el glosario de la 8.5); qué vale de lo que devuelve está en
 * `translate-texts-reply.ts`.
 *
 * Las {variables} y <etiquetas> viajan como fichas `[0]`, `[1]`… (`protect`)
 * y vuelven a su sitio solo si la IA las conservó; los plurales ICU no se
 * mandan (los traduce una persona). Haiku 5.5, esfuerzo bajo y sin respaldo,
 * como la carta. Sin `node:` ni Supabase: va al espejo de Deno.
 */
import { protect } from "../translate/protect.ts";
import type { GlossaryTerm } from "../translate/review-pure.ts";
import { STEP_SETTINGS, TRANSLATE_MODEL } from "./models.ts";
import type { AiTool } from "./provider.ts";
import type { StepCall } from "./step-reply.ts";
import { LANGUAGE_NAMES } from "./translate.ts";

/** Los idiomas que se completan con la IA: el español es la fuente y el inglés se escribe a mano. */
export const TEXT_TARGETS = ["fr", "it", "de", "pt", "zh"] as const;
export type TextTarget = (typeof TEXT_TARGETS)[number];

/** Un mensaje como lo manda el script: su clave, el español (la fuente) y el inglés revisado. */
export interface TextItem {
  key: string;
  es: string;
  en: string;
}

/** Un mensaje listo para la IA: con fichas en vez de marcadores, en el español y en el inglés. */
export interface PreparedText {
  source: TextItem;
  es: string;
  en: string;
  tokens: Map<string, string>;
}

/** Por idioma, los términos fijos (8.5) y los alérgenos de la carta revisada. */
export type TextsGlossary = Readonly<Record<TextTarget, readonly GlossaryTerm[]>>;

/** Mensajes por petición: unas pocas llamadas, dentro de los 150 s del worker. */
export const TEXTS_MAX_ITEMS = 40;
/** Mensajes por llamada: con más, un error de la IA tira demasiado de una vez. */
const MAX_ITEMS_PER_CALL = 20;
/** El mensaje más largo de messages tiene ~450 caracteres. */
const MAX_TEXT_CHARS = 600;
const KEY_RE = /^[A-Za-z0-9_.-]{1,160}$/;

type Invalid = { ok: false; error: "invalid_input"; message: string };
const invalid = (message: string): Invalid => ({
  ok: false,
  error: "invalid_input",
  message,
});

const isText = (v: unknown): v is string =>
  typeof v === "string" && v.trim() !== "" && v.length <= MAX_TEXT_CHARS;

/** La petición de `texts` (entrada externa, regla S11): de 1 a 40 mensajes, con clave única. */
export function parseTextsRequest(
  body: unknown
): { ok: true; items: TextItem[] } | Invalid {
  const raw = (body as { items?: unknown } | null)?.items;
  if (!Array.isArray(raw) || raw.length === 0 || raw.length > TEXTS_MAX_ITEMS)
    return invalid(`Manda de 1 a ${TEXTS_MAX_ITEMS} mensajes.`);
  const seen = new Set<string>();
  const items: TextItem[] = [];
  for (const entry of raw) {
    const { key, es, en } = (entry ?? {}) as Record<string, unknown>;
    if (typeof key !== "string" || !KEY_RE.test(key) || seen.has(key))
      return invalid("Cada mensaje necesita una clave válida y distinta.");
    if (!isText(es) || !isText(en))
      return invalid(
        `«${key}»: el español y el inglés van con 1 a ${MAX_TEXT_CHARS} caracteres.`
      );
    seen.add(key);
    items.push({ key, es, en });
  }
  return { ok: true, items };
}

/**
 * Prepara un mensaje: el español con fichas (`protect`) y el inglés con las
 * mismas fichas en el lugar de sus marcadores; null si es un plural ICU.
 */
export function prepareText(item: TextItem): PreparedText | null {
  const es = protect(item.es);
  if (es.hasIcu) return null;
  let en = item.en;
  for (const [token, marker] of es.tokens) {
    const at = en.indexOf(marker);
    if (at >= 0) en = en.slice(0, at) + token + en.slice(at + marker.length);
  }
  return { source: item, es: es.text, en, tokens: es.tokens };
}

const CHARS_PER_TOKEN = 2.5;
const OUTPUT_GROWTH = 1.5;
const ITEM_JSON_TOKENS = 60;
/** Lo que se deja para el pensamiento, que con esfuerzo bajo es corto y cuenta en `max_tokens`. */
const THINKING_TOKENS = 2_000;

const itemTokens = (t: PreparedText) =>
  Math.ceil((t.es.length * TEXT_TARGETS.length * OUTPUT_GROWTH) / CHARS_PER_TOKEN) +
  ITEM_JSON_TOKENS;

/** Los tokens de salida que pide una llamada (con el pensamiento). */
const callMaxTokens = (batch: readonly PreparedText[]) =>
  THINKING_TOKENS + batch.reduce((sum, t) => sum + itemTokens(t), 0);

/** Parte los mensajes en llamadas de hasta 20, sin pasar el techo de tokens del paso. */
export function planTextBatches(texts: readonly PreparedText[]): PreparedText[][] {
  const batches: PreparedText[][] = [];
  let current: PreparedText[] = [];
  for (const t of texts) {
    const next = [...current, t];
    if (
      current.length > 0 &&
      (next.length > MAX_ITEMS_PER_CALL ||
        callMaxTokens(next) > STEP_SETTINGS.translate_texts.maxTokens)
    ) {
      batches.push(current);
      current = [t];
    } else current = next;
  }
  if (current.length) batches.push(current);
  return batches;
}

/** La herramienta: un elemento por mensaje, con su mismo id y los cinco idiomas. */
const TEXTS_TOOL: AiTool = {
  name: "entregar_textos",
  description:
    "Entrega la traducción de cada mensaje recibido: un elemento por mensaje, con su mismo id.",
  inputSchema: {
    type: "object",
    required: ["items"],
    properties: {
      items: {
        type: "array",
        description: "Un elemento por cada mensaje recibido.",
        items: {
          type: "object",
          required: ["id", "clave", ...TEXT_TARGETS],
          properties: {
            id: { type: "string", description: "El id del mensaje, tal cual llegó." },
            clave: {
              type: "string",
              description:
                "La clave del mensaje, tal cual llegó (comprueba que no se crucen).",
            },
            ...Object.fromEntries(
              TEXT_TARGETS.map((l) => [
                l,
                {
                  type: "string",
                  description: `En ${LANGUAGE_NAMES[l]}; vacío si no se puede.`,
                },
              ])
            ),
          },
        },
      },
    },
  },
};

/** Las instrucciones fijas (van primero, para la caché del prompt), con el glosario. */
export function textsSystem(glossary: TextsGlossary): string {
  const terms = TEXT_TARGETS.map(
    (l) =>
      `- ${LANGUAGE_NAMES[l]} (${l}): ${glossary[l].map((t) => `${t.es} = ${t.target}`).join("; ")}`
  );
  return [
    "Eres el traductor de la interfaz de la app de un restaurante de comida típica ecuatoriana en Quito: el panel que usan el dueño y su personal (pedidos, cocina, caja, inventario, finanzas, contabilidad, nómina) y la web de los clientes. Traduces cada mensaje del español al francés, italiano, alemán, portugués de Brasil y chino simplificado.",
    "",
    "Reglas:",
    "1. Traduce desde el español. El inglés, revisado a mano, solo sirve para entender el sentido cuando el español es ambiguo; no lo copies.",
    "2. Son textos de una app (botones, títulos, avisos, ayudas): breves, claros y naturales. No agregues ni quites información; respeta la puntuación final y la mayúscula del comienzo.",
    "3. Las fichas [0], [1]… son variables o etiquetas del programa: cada una va una sola vez, igual, sin traducirla. Puedes moverla si la gramática lo pide.",
    "4. No traduzcas el nombre del restaurante, Quito, los nombres de platos ecuatorianos, las marcas (WhatsApp, Instagram, PayPhone, Google…), las siglas de Ecuador (SRI, IVA, RUC, RIMPE, IESS, LOPDP) ni los códigos.",
    "5. Trato: «vous» en francés, «tu» en italiano, «du» en alemán, «você» en portugués y «您» en chino.",
    "6. Usa siempre estos términos, los de la carta revisada:",
    ...terms,
    "7. La clave del mensaje dice en qué pantalla aparece (admin.* es el panel).",
    "8. Si no puedes traducir un mensaje a un idioma, deja ese idioma vacío: es mejor vacío que inventado.",
  ].join("\n");
}

/** El lote para la IA: ids cortos (1, 2…), la clave de cada mensaje, su español y su inglés. */
export function textsPrompt(batch: readonly PreparedText[]): string {
  const mensajes = batch.map((t, i) => ({
    id: String(i + 1),
    clave: t.source.key,
    es: t.es,
    en: t.en,
  }));
  return `Traduce estos mensajes de la interfaz:\n\n${JSON.stringify({ mensajes }, null, 1)}`;
}

/** La llamada de un lote, lista para `runStep`: Haiku 5.5, esfuerzo bajo y sin respaldo. */
export function textsCall(
  batch: readonly PreparedText[],
  glossary: TextsGlossary
): StepCall {
  return {
    system: textsSystem(glossary),
    prompt: textsPrompt(batch),
    tool: TEXTS_TOOL,
    maxTokens: callMaxTokens(batch),
    effort: STEP_SETTINGS.translate_texts.effort,
    minStartMs: STEP_SETTINGS.translate_texts.minStartMs,
    model: TRANSLATE_MODEL,
    fallback: false,
  };
}
