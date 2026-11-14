/**
 * El recolector simulado (H24): sin clave, en la pila local y la CI, cada
 * cuenta vigilada recibe dos publicaciones deterministas dentro de la
 * ventana. Así el flujo entero (recolectar → tablero → lote de la IA) se
 * prueba sin red; nunca se confunde con datos reales: el texto empieza con
 * «(simulado)» y las URL con `sim-`.
 */
import type { CollectedPost } from "./shared.ts";

const DAY_MS = 86_400_000;
const POSTS_PER_ACCOUNT = 2;
const BASE_LIKES = 40;
const BASE_COMMENTS = 5;
const BASE_VIEWS = 900;

/** Dos publicaciones por cuenta, los dos primeros días de la ventana. */
export function simulatedPosts(
  platform: "instagram" | "youtube",
  handle: string,
  since: string
): CollectedPost[] {
  const slug =
    handle
      .replace(/^@/, "")
      .replace(/[^a-z0-9]/gi, "")
      .toLowerCase() || "cuenta";
  const start = Date.parse(`${since}T18:00:00-05:00`);
  return Array.from({ length: POSTS_PER_ACCOUNT }, (_, i) => ({
    url:
      platform === "youtube"
        ? `https://www.youtube.com/watch?v=sim-${slug}-${i + 1}`
        : `https://www.instagram.com/p/sim-${slug}-${i + 1}/`,
    post_type: i === 0 ? "video_corto" : "foto",
    published_at: new Date(start + (i + 1) * DAY_MS).toISOString(),
    views: platform === "youtube" ? BASE_VIEWS * (i + 1) : null,
    likes: BASE_LIKES * (i + 1),
    comments: BASE_COMMENTS * (i + 1),
    shares: null,
    saves: null,
    caption_public: `(simulado) Publicación ${i + 1} de ${handle}`,
  }));
}
