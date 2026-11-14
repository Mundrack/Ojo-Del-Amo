/**
 * YouTube Data API v3 (H24, docs/16 §5): los últimos videos de un canal por
 * su @usuario, con vistas, me gusta y comentarios. Tres llamadas por
 * cuenta (canal → lista de subidas → videos), 1 unidad de cuota cada una.
 * Sin IA: el tipo sale de la duración (hasta 60 s = video corto).
 */
import {
  count,
  describeFailure,
  publicCaption,
  type CollectedPost,
  type FetchLike,
  type FetchResult,
} from "./shared.ts";

const API = "https://www.googleapis.com/youtube/v3";
/** Un Short dura hasta un minuto. */
const SHORT_MAX_SECONDS = 60;
const SECONDS_PER_MINUTE = 60;
const SECONDS_PER_HOUR = 3600;

export interface YoutubeVideo {
  id: string;
  snippet: { publishedAt: string; title: string; description?: string };
  statistics?: { viewCount?: string; likeCount?: string; commentCount?: string };
  contentDetails?: { duration?: string };
}

/** Segundos de una duración ISO 8601 (`PT1H2M3S`); 0 si no se entiende. */
export function isoDurationSeconds(iso: string | undefined): number {
  const m = /^PT(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?$/.exec(iso ?? "");
  if (!m) return 0;
  return (
    Number(m[1] ?? 0) * SECONDS_PER_HOUR +
    Number(m[2] ?? 0) * SECONDS_PER_MINUTE +
    Number(m[3] ?? 0)
  );
}

/** De la respuesta de `videos.list` a publicaciones de la base. */
export function mapYoutubeVideos(items: YoutubeVideo[]): CollectedPost[] {
  return items.map((v) => ({
    url: `https://www.youtube.com/watch?v=${v.id}`,
    post_type:
      isoDurationSeconds(v.contentDetails?.duration) <= SHORT_MAX_SECONDS
        ? "video_corto"
        : "video_largo",
    published_at: v.snippet.publishedAt,
    views: count(v.statistics?.viewCount),
    likes: count(v.statistics?.likeCount) ?? 0,
    comments: count(v.statistics?.commentCount) ?? 0,
    shares: null,
    saves: null,
    caption_public: publicCaption(
      [v.snippet.title, v.snippet.description ?? ""].filter(Boolean).join("\n")
    ),
  }));
}

async function getJson<T>(
  fetchImpl: FetchLike,
  url: string
): Promise<{ data?: T; failure?: string }> {
  try {
    const res = await fetchImpl(url);
    if (!res.ok) return { failure: await describeFailure(res) };
    return { data: (await res.json()) as T };
  } catch {
    return { failure: "sin red" };
  }
}

/** Los últimos videos de un canal (`@usuario`), hasta `limit`. */
export async function fetchYoutubePosts(
  fetchImpl: FetchLike,
  key: string,
  handle: string,
  limit: number
): Promise<FetchResult> {
  const user = `@${handle.replace(/^@/, "")}`;
  const channel = await getJson<{
    items?: { contentDetails?: { relatedPlaylists?: { uploads?: string } } }[];
  }>(
    fetchImpl,
    `${API}/channels?part=contentDetails&forHandle=${encodeURIComponent(user)}&key=${key}`
  );
  if (channel.failure) return { posts: [], failure: channel.failure };
  const uploads = channel.data?.items?.[0]?.contentDetails?.relatedPlaylists?.uploads;
  if (!uploads)
    return { posts: [], failure: "el canal no existe o no tiene videos públicos" };
  const playlist = await getJson<{ items?: { contentDetails?: { videoId?: string } }[] }>(
    fetchImpl,
    `${API}/playlistItems?part=contentDetails&playlistId=${uploads}&maxResults=${limit}&key=${key}`
  );
  if (playlist.failure) return { posts: [], failure: playlist.failure };
  const ids = (playlist.data?.items ?? [])
    .map((i) => i.contentDetails?.videoId)
    .filter((id): id is string => Boolean(id));
  if (ids.length === 0) return { posts: [] };
  const videos = await getJson<{ items?: YoutubeVideo[] }>(
    fetchImpl,
    `${API}/videos?part=snippet,statistics,contentDetails&id=${ids.join(",")}&key=${key}`
  );
  if (videos.failure) return { posts: [], failure: videos.failure };
  return { posts: mapYoutubeVideos(videos.data?.items ?? []) };
}
