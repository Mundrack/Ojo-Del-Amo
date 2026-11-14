/**
 * Lo común del recolector de fuentes oficiales (H24, docs/16 §5): la forma
 * de una publicación tal como la guarda `collector_upsert_posts`, la
 * ventana de fechas y el recorte del texto público. Puro: se prueba en
 * Node con respuestas grabadas.
 */
export type PostType =
  "video_corto" | "video_largo" | "carrusel" | "foto" | "en_vivo" | "texto";

export interface CollectedPost {
  url: string;
  post_type: PostType;
  published_at: string;
  views: number | null;
  likes: number;
  comments: number;
  shares: number | null;
  saves: number | null;
  caption_public: string | null;
}

export interface FetchResult {
  posts: CollectedPost[];
  /** Qué dijo la API cuando no se pudo traer la cuenta (sin la clave). */
  failure?: string;
}

export type FetchLike = (url: string, init?: RequestInit) => Promise<Response>;

/** El mismo tope que la columna `caption_public`. */
export const CAPTION_MAX = 2200;

/** Recorta el texto público al tope de la base; vacío → null. */
export function publicCaption(text: string | null | undefined): string | null {
  const trimmed = (text ?? "").trim();
  if (!trimmed) return null;
  return trimmed.length > CAPTION_MAX ? trimmed.slice(0, CAPTION_MAX) : trimmed;
}

/** Un número de la API (viene como texto o número); lo que no es número, null. */
export function count(value: unknown): number | null {
  if (value === null || value === undefined || value === "") return null;
  const n = Number(value);
  return Number.isFinite(n) && n >= 0 ? Math.floor(n) : null;
}

/** Solo lo publicado desde `since` (AAAA-MM-DD, calendario de Ecuador), como mucho `limit`. */
export function withinWindow(
  posts: CollectedPost[],
  since: string,
  limit: number
): CollectedPost[] {
  const from = Date.parse(`${since}T00:00:00-05:00`);
  return posts
    .filter((p) => Date.parse(p.published_at) >= from)
    .sort((a, b) => Date.parse(b.published_at) - Date.parse(a.published_at))
    .slice(0, limit);
}

/** La misma URL una sola vez (la primera gana). */
export function dedupeByUrl<T extends { url: string }>(posts: T[]): T[] {
  const seen = new Set<string>();
  return posts.filter((p) => (seen.has(p.url) ? false : (seen.add(p.url), true)));
}

/** Qué dijo una respuesta que no fue 2xx, sin la clave: el estado y el mensaje del cuerpo si lo hay. */
export async function describeFailure(res: Response): Promise<string> {
  const body = (await res.json().catch(() => null)) as {
    error?: { message?: string; code?: number | string };
  } | null;
  const message = body?.error?.message;
  return `HTTP ${res.status}${message ? `: ${message.slice(0, 120)}` : ""}`;
}
