/**
 * Instagram por la Graph API de Meta, Business Discovery (H24, docs/16 §5):
 * las publicaciones públicas recientes de una cuenta de negocio por su
 * usuario, con me gusta y cantidad de comentarios. Hace falta una app de
 * Meta, la cuenta de Instagram de negocio propia (su ID) y un token de
 * larga duración; nunca el texto de los comentarios ajenos.
 */
import {
  count,
  describeFailure,
  publicCaption,
  type CollectedPost,
  type FetchLike,
  type FetchResult,
  type PostType,
} from "./shared.ts";

const GRAPH = "https://graph.facebook.com/v21.0";

export interface InstagramMedia {
  id: string;
  permalink: string;
  media_type: "IMAGE" | "VIDEO" | "CAROUSEL_ALBUM";
  media_product_type?: "FEED" | "REELS" | "STORY";
  timestamp: string;
  like_count?: number;
  comments_count?: number;
  caption?: string;
}

function typeOf(m: InstagramMedia): PostType {
  if (m.media_product_type === "REELS" || m.media_type === "VIDEO") return "video_corto";
  if (m.media_type === "CAROUSEL_ALBUM") return "carrusel";
  return "foto";
}

/** De `business_discovery.media` a publicaciones de la base (sin vistas: la API no las da de terceros). */
export function mapInstagramMedia(items: InstagramMedia[]): CollectedPost[] {
  return items
    .filter((m) => m.media_product_type !== "STORY")
    .map((m) => ({
      url: m.permalink,
      post_type: typeOf(m),
      published_at: m.timestamp,
      views: null,
      likes: count(m.like_count) ?? 0,
      comments: count(m.comments_count) ?? 0,
      shares: null,
      saves: null,
      caption_public: publicCaption(m.caption),
    }));
}

/** Las publicaciones recientes de `handle` vistas desde la cuenta propia `igUserId`. */
export async function fetchInstagramPosts(
  fetchImpl: FetchLike,
  token: string,
  igUserId: string,
  handle: string,
  limit: number
): Promise<FetchResult> {
  const user = handle.replace(/^@/, "");
  const fields =
    `business_discovery.username(${user})` +
    `{media.limit(${limit}){id,permalink,media_type,media_product_type,timestamp,like_count,comments_count,caption}}`;
  try {
    const res = await fetchImpl(
      `${GRAPH}/${igUserId}?fields=${encodeURIComponent(fields)}&access_token=${token}`
    );
    if (!res.ok) return { posts: [], failure: await describeFailure(res) };
    const body = (await res.json()) as {
      business_discovery?: { media?: { data?: InstagramMedia[] } };
    };
    const media = body.business_discovery?.media?.data;
    if (!media)
      return { posts: [], failure: "la cuenta no es de negocio o no es pública" };
    return { posts: mapInstagramMedia(media) };
  } catch {
    return { posts: [], failure: "sin red" };
  }
}
