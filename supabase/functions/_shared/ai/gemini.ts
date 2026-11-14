/**
 * Las imágenes con Google (B8.6, docs/16 §8 «Gemini: imágenes y video»): la
 * petición a la API de interacciones con la foto real del plato y el prompt
 * del guion (con las reglas fijas al final), la lectura de la respuesta, lo
 * que cuesta y una respuesta simulada para la pila local. A Google solo
 * salen la foto del plato y el prompt. Precios de lista al 24-oct-2026:
 * revisarlos en la consola de Google antes de cambiar de modelo. Sin `node:`
 * ni Supabase (va al espejo de Deno, para la Edge Function `ai-media`).
 */
import { withMediaRules } from "./media-rules.ts";

/** El modelo de imagen que recomienda Google (1K, 2K y 4K). */
export const GEMINI_IMAGE_MODEL = "gemini-nano-banana-2.1";
export const GEMINI_INTERACTIONS_URL =
  "https://generativelanguage.googleapis.com/v1beta/interactions";
/** El paso en `ai_runs` (y en el tope semanal de las imágenes, B8.5). */
export const IMAGE_STEP = "imagen";
/** Lo que anota una corrida simulada, para que nadie la confunda con una real. */
export const SIMULATED_MODEL = "simulado";

/** Los tamaños que se eligen en Configuración → IA (B8.5). */
export type ImageSize = "1K" | "2K";
/** Vertical, como el feed de Instagram. */
export const IMAGE_ASPECT_RATIO = "4:5";

/** USD por millón de tokens de `gemini-nano-banana-2.1`. */
export const GEMINI_IMAGE_PRICE_PER_MTOK = {
  input: 1.5,
  /** El texto y el pensamiento de la respuesta. */
  outputText: 7.5,
  outputImage: 30,
} as const;

/** Los tokens de la imagen que devuelve, por tamaño (≈ 0,034 USD en 1K y 0,050 en 2K). */
export const IMAGE_OUTPUT_TOKENS: Readonly<Record<ImageSize, number>> = {
  "1K": 1120,
  "2K": 1680,
};

/**
 * La cota del peor caso, estimada como la de Claude (`worstCaseUsd`): la
 * entrada es la foto del plato (Google la cobra hasta 1120 tokens) y el
 * prompt con sus reglas (hasta 1000 caracteres más las reglas); el
 * pensamiento del modelo se cobra como texto de salida.
 */
const MAX_INPUT_TOKENS = 4_000;
const MAX_TEXT_OUTPUT_TOKENS = 3_000;
const MTOK = 1_000_000;
/** Cuatro decimales hacia arriba, como `ai_usd_ceil` en la base. */
const USD_SCALE = 10_000;
/** El peso máximo de un archivo de `marketing-media` (el límite del bucket). */
export const MAX_MEDIA_BYTES = 52_428_800;
/** Lo que se guarda del texto de Google en el motivo de un fallo (cabe en `NOTE_MAX`). */
const NOTE_TEXT_MAX = 160;

const ceilUsd = (usd: number) => Math.ceil(usd * USD_SCALE) / USD_SCALE;

/** Lo que se reserva antes de llamar a Google por una imagen de ese tamaño. */
export function imageWorstCaseUsd(size: ImageSize): number {
  const p = GEMINI_IMAGE_PRICE_PER_MTOK;
  return ceilUsd(
    (MAX_INPUT_TOKENS * p.input +
      MAX_TEXT_OUTPUT_TOKENS * p.outputText +
      IMAGE_OUTPUT_TOKENS[size] * p.outputImage) /
      MTOK
  );
}

/** Los tipos de foto que acepta Google, por la extensión del archivo de la carta. */
const PHOTO_MIME: Readonly<Record<string, string>> = {
  webp: "image/webp",
  jpg: "image/jpeg",
  png: "image/png",
};

/** El tipo de la foto del plato por su extensión, o null si Google no la acepta. */
export function dishPhotoMime(path: string): string | null {
  const ext = /\.([a-z]+)$/.exec(path)?.[1] ?? "";
  return Object.hasOwn(PHOTO_MIME, ext) ? PHOTO_MIME[ext] : null;
}

export interface DishPhoto {
  mime: string;
  base64: string;
}

/** El cuerpo de la llamada: el prompt con sus reglas, la foto del plato y el formato de la imagen. */
export function imageRequest(prompt: string, photo: DishPhoto, size: ImageSize) {
  return {
    model: GEMINI_IMAGE_MODEL,
    input: [
      { type: "text", text: withMediaRules(prompt) },
      { type: "image", mime_type: photo.mime, data: photo.base64 },
    ],
    response_format: {
      type: "image",
      mime_type: "image/png",
      aspect_ratio: IMAGE_ASPECT_RATIO,
      image_size: size,
    },
  };
}

/** Lo que Google cuenta de una llamada (`usage` de la interacción). */
export interface ImageUsage {
  inputTokens: number;
  outputTokens: number;
  thoughtTokens: number;
  imageTokens: number;
}

const count = (v: unknown): number | null =>
  typeof v === "number" && Number.isFinite(v) && v >= 0 ? Math.round(v) : null;

/**
 * El uso de la respuesta, o null si no viene completo. Sin el detalle por
 * modalidad, toda la salida se cuenta como imagen (lo más caro): ante la
 * duda, se cobra.
 */
function parseUsage(raw: unknown): ImageUsage | null {
  if (!raw || typeof raw !== "object") return null;
  const u = raw as Record<string, unknown>;
  const input = count(u.total_input_tokens);
  const output = count(u.total_output_tokens);
  if (input === null || output === null) return null;
  const modalities = Array.isArray(u.output_tokens_by_modality)
    ? (u.output_tokens_by_modality as unknown[])
    : null;
  const image = modalities
    ? modalities.reduce<number>((n, m) => {
        const row = (m ?? {}) as Record<string, unknown>;
        return String(row.modality).toLowerCase() === "image"
          ? n + (count(row.tokens) ?? 0)
          : n;
      }, 0)
    : output;
  return {
    inputTokens: input,
    outputTokens: output,
    thoughtTokens: count(u.total_thought_tokens) ?? 0,
    imageTokens: image,
  };
}

/**
 * Lo que costó una llamada: la entrada, el texto y el pensamiento al precio
 * del texto, y la imagen al suyo. Si la salida total ya incluyera el
 * pensamiento, se cobraría dos veces: hacia arriba, nunca hacia abajo.
 */
export function imageCostUsd(usage: ImageUsage): number {
  const p = GEMINI_IMAGE_PRICE_PER_MTOK;
  const text = Math.max(0, usage.outputTokens - usage.imageTokens) + usage.thoughtTokens;
  return ceilUsd(
    (usage.inputTokens * p.input +
      text * p.outputText +
      usage.imageTokens * p.outputImage) /
      MTOK
  );
}

/** Los tipos de imagen que se guardan en `marketing-media`, con su extensión. */
const IMAGE_EXTENSIONS: Readonly<Record<string, string>> = {
  "image/png": "png",
  "image/jpeg": "jpg",
  "image/webp": "webp",
};

/** La extensión del archivo para ese tipo de imagen, o null si no se guarda. */
export function imageExtension(mime: string): string | null {
  return Object.hasOwn(IMAGE_EXTENSIONS, mime) ? IMAGE_EXTENSIONS[mime] : null;
}

export type ImageReply =
  | { ok: true; mime: string; data: string; usage: ImageUsage | null }
  | { ok: false; note: string; usage: ImageUsage | null };

/** El largo del motivo en la base (`proposal_media.error_note` y `ai_runs.note`). */
const NOTE_MAX = 300;
const fit = (text: string, max: number) =>
  text.length > max ? `${text.slice(0, max - 1).trimEnd()}…` : text;

/**
 * Lee la respuesta de la interacción: la última imagen de la salida del
 * modelo (como `output_image` del SDK) con su uso. Sin imagen, el motivo
 * lleva lo que dijo Google (un filtro de contenido suele explicarse en
 * texto), recortado.
 */
export function parseImageReply(raw: unknown): ImageReply {
  const reply = (raw ?? {}) as Record<string, unknown>;
  const usage = parseUsage(reply.usage);
  const failure = (note: string): ImageReply => ({
    ok: false,
    note: fit(note, NOTE_MAX),
    usage,
  });
  if (reply.status !== "completed") {
    const errors = Array.isArray(reply.errors) ? (reply.errors as unknown[]) : [];
    const first = (errors[0] ?? {}) as Record<string, unknown>;
    const detail = typeof first.message === "string" ? `: ${first.message}` : "";
    return failure(`Google respondió «${String(reply.status ?? "sin estado")}»${detail}`);
  }
  const blocks = (Array.isArray(reply.steps) ? (reply.steps as unknown[]) : []).flatMap(
    (step) => {
      const s = (step ?? {}) as Record<string, unknown>;
      return s.type === "model_output" && Array.isArray(s.content)
        ? (s.content as Record<string, unknown>[])
        : [];
    }
  );
  const image = blocks
    .filter((b) => b?.type === "image" && typeof b.data === "string")
    .at(-1);
  if (!image) {
    const said = blocks
      .flatMap((b) => (b?.type === "text" && typeof b.text === "string" ? [b.text] : []))
      .join(" ")
      .trim();
    return failure(
      said
        ? `Google no devolvió una imagen: «${fit(said, NOTE_TEXT_MAX)}»`
        : "Google no devolvió una imagen."
    );
  }
  const mime = typeof image.mime_type === "string" ? image.mime_type : "";
  if (!imageExtension(mime))
    return failure(`Google devolvió un tipo de imagen que no se guarda (${mime}).`);
  return { ok: true, mime, data: image.data as string, usage };
}

/** El motivo de un HTTP que no es 200 (Google no cobra esas llamadas). */
export function httpFailureNote(status: number): string {
  if (status === 401 || status === 403)
    return "Google rechazó la clave: revísala en Configuración → IA.";
  if (status === 402)
    return "Google rechazó la llamada: el saldo prepago está en 0 (recárgalo en Google AI Studio).";
  if (status === 429)
    return "Google pidió esperar (demasiadas llamadas seguidas): pídela otra vez en un rato.";
  return `Google respondió HTTP ${status}: no se generó la imagen.`;
}

/** Un archivo en base64 (la foto del plato), por trozos para no reventar la pila. */
export function bytesToBase64(bytes: Uint8Array): string {
  const CHUNK = 0x8000;
  let binary = "";
  for (let i = 0; i < bytes.length; i += CHUNK)
    binary += String.fromCharCode(...bytes.subarray(i, i + CHUNK));
  return btoa(binary);
}

/** Los bytes de una imagen en base64, o null si no es base64. */
export function base64ToBytes(base64: string): Uint8Array | null {
  try {
    const binary = atob(base64);
    const out = new Uint8Array(binary.length);
    for (let i = 0; i < binary.length; i++) out[i] = binary.charCodeAt(i);
    return out;
  } catch {
    return null;
  }
}

/** Una imagen fija de 40 × 50 (un plato dorado sobre crema) para la pila local. */
const SIMULATED_PNG =
  "iVBORw0KGgoAAAANSUhEUgAAACgAAAAyCAIAAACh0Q7HAAAAm0lEQVR42u3Xuw2AMBADUE8CLUMwGRuxEyPQpklFjUSSu5DgSFhy/3RSPj6sy0QJBAsW3AwO50GJYMH3xBgy6QLnyQoeDUkXjx6qxUYntWijn5q34VX3bX6M13bAKbLIW+Fq1WWPDdvVlF2GX45rHxrNxzUOLVjwZ6eado9/+WTSfifmf0xrIMzOxWyZzF7N3CTIu5P2Y8GCx4UvSph2su3ZxpkAAAAASUVORK5CYII=";
/** Lo que cuenta Google de la foto y el prompt en una llamada típica (para el simulado). */
const SIMULATED_INPUT_TOKENS = 1_400;

/**
 * La respuesta simulada (sin red ni costo real): la forma de una interacción
 * completa con la imagen fija y el uso de una imagen de ese tamaño, así el
 * camino entero (reserva, bucket, gasto, panel) se ejercita igual.
 */
export function simulatedImageReply(size: ImageSize) {
  return {
    id: "simulado",
    status: "completed",
    steps: [
      {
        type: "model_output",
        content: [
          { type: "text", text: "(simulado) Imagen de prueba." },
          { type: "image", mime_type: "image/png", data: SIMULATED_PNG },
        ],
      },
    ],
    usage: {
      total_input_tokens: SIMULATED_INPUT_TOKENS,
      total_output_tokens: IMAGE_OUTPUT_TOKENS[size],
      total_thought_tokens: 0,
      output_tokens_by_modality: [
        { modality: "image", tokens: IMAGE_OUTPUT_TOKENS[size] },
      ],
    },
  };
}
