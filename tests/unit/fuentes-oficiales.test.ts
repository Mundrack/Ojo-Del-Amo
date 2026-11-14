import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import {
  fetchInstagramPosts,
  mapInstagramMedia,
} from "../../supabase/functions/sources-collect/instagram";
import {
  CAPTION_MAX,
  dedupeByUrl,
  publicCaption,
  withinWindow,
} from "../../supabase/functions/sources-collect/shared";
import { simulatedPosts } from "../../supabase/functions/sources-collect/simulated";
import {
  fetchYoutubePosts,
  isoDurationSeconds,
  mapYoutubeVideos,
} from "../../supabase/functions/sources-collect/youtube";

/**
 * H24: los recolectores de fuentes oficiales con respuestas grabadas (sin
 * red): el mapeo de YouTube y de Instagram a `competitor_posts`, la
 * ventana, el recorte del texto y el recolector simulado.
 */
const youtube = JSON.parse(readFileSync("tests/fixtures/sources/youtube.json", "utf8"));
const instagram = JSON.parse(
  readFileSync("tests/fixtures/sources/instagram.json", "utf8")
);

/** Un `fetch` que responde según la ruta pedida. */
function fakeFetch(routes: Record<string, { status?: number; body: unknown }>) {
  const calls: string[] = [];
  const fetchImpl = async (url: string) => {
    calls.push(url);
    const hit = Object.entries(routes).find(([path]) => url.includes(path));
    const { status = 200, body } = hit?.[1] ?? {
      status: 404,
      body: { error: { message: "no" } },
    };
    return new Response(JSON.stringify(body), { status });
  };
  return { fetchImpl, calls };
}

describe("YouTube", () => {
  it("entiende duraciones ISO 8601", () => {
    expect(isoDurationSeconds("PT45S")).toBe(45);
    expect(isoDurationSeconds("PT12M8S")).toBe(728);
    expect(isoDurationSeconds("PT1H2M3S")).toBe(3723);
    expect(isoDurationSeconds(undefined)).toBe(0);
  });

  it("mapea videos: corto hasta 60 s, números y texto público", () => {
    const posts = mapYoutubeVideos(youtube.videos.items);
    expect(posts.map((p) => p.post_type)).toEqual([
      "video_corto",
      "video_largo",
      "video_largo",
    ]);
    expect(posts[0]).toMatchObject({
      url: "https://www.youtube.com/watch?v=short0001AAA",
      views: 15230,
      likes: 812,
      comments: 57,
      shares: null,
      saves: null,
    });
    expect(posts[0].caption_public).toBe(
      "¿Con o sin ají? #shorts\nAsí servimos el yaguarlocro en la parrilla."
    );
    // Sin comentarios en la respuesta → 0, no null.
    expect(posts[1].comments).toBe(0);
    expect(posts[1].caption_public).toBe("Un día en la cocina");
  });

  it("trae un canal en tres llamadas y filtra por la ventana", async () => {
    const { fetchImpl, calls } = fakeFetch({
      "/channels?": { body: youtube.channels },
      "/playlistItems?": { body: youtube.playlistItems },
      "/videos?": { body: youtube.videos },
    });
    const r = await fetchYoutubePosts(fetchImpl, "AIza-prueba", "@ojodelamo", 25);
    expect(r.failure).toBeUndefined();
    expect(r.posts).toHaveLength(3);
    expect(calls).toHaveLength(3);
    expect(calls[0]).toContain("forHandle=%40ojodelamo");
    expect(withinWindow(r.posts, "2026-10-05", 25).map((p) => p.url)).toEqual([
      "https://www.youtube.com/watch?v=short0001AAA",
      "https://www.youtube.com/watch?v=long00001BBB",
    ]);
  });

  it("un canal que no existe o una clave rechazada se informa sin la clave", async () => {
    const empty = fakeFetch({ "/channels?": { body: { items: [] } } });
    expect((await fetchYoutubePosts(empty.fetchImpl, "k", "nadie", 5)).failure).toContain(
      "no existe"
    );
    const denied = fakeFetch({
      "/channels?": { status: 400, body: { error: { message: "API key not valid" } } },
    });
    const r = await fetchYoutubePosts(denied.fetchImpl, "k-secreta", "x", 5);
    expect(r.failure).toBe("HTTP 400: API key not valid");
    expect(r.failure).not.toContain("secreta");
  });
});

describe("Instagram (Business Discovery)", () => {
  it("mapea reels, carruseles y fotos; salta historias; sin vistas de terceros", () => {
    const posts = mapInstagramMedia(instagram.business_discovery.media.data);
    expect(posts.map((p) => p.post_type)).toEqual(["video_corto", "carrusel", "foto"]);
    expect(posts[0]).toMatchObject({
      url: "https://www.instagram.com/reel/SIMREEL0001/",
      views: null,
      likes: 430,
      comments: 38,
      caption_public: "¿Con o sin cebolla? Cuéntanos 👇",
    });
    expect(posts[1].caption_public).toBeNull();
  });

  it("pide la cuenta por su usuario desde la cuenta propia", async () => {
    const { fetchImpl, calls } = fakeFetch({ "graph.facebook.com": { body: instagram } });
    const r = await fetchInstagramPosts(
      fetchImpl,
      "EAA-token",
      "17841400000000000",
      "@rival",
      25
    );
    expect(r.failure).toBeUndefined();
    expect(r.posts).toHaveLength(3);
    expect(calls[0]).toContain("/17841400000000000?fields=");
    expect(calls[0]).toContain("business_discovery.username(rival)");
    const bad = fakeFetch({
      "graph.facebook.com": {
        status: 400,
        body: { error: { message: "Invalid OAuth access token.", code: 190 } },
      },
    });
    expect((await fetchInstagramPosts(bad.fetchImpl, "t", "1", "x", 5)).failure).toBe(
      "HTTP 400: Invalid OAuth access token."
    );
  });
});

describe("lo común", () => {
  it("recorta el texto público al tope de la base y quita duplicados", () => {
    expect(publicCaption("  ")).toBeNull();
    expect(publicCaption("x".repeat(CAPTION_MAX + 50))).toHaveLength(CAPTION_MAX);
    const a = { url: "https://a" };
    expect(dedupeByUrl([a, { url: "https://a" }, { url: "https://b" }])).toHaveLength(2);
  });

  it("el recolector simulado da dos publicaciones por cuenta dentro de la ventana", () => {
    const posts = simulatedPosts("youtube", "@Ojo Del Amo", "2026-10-05");
    expect(posts).toHaveLength(2);
    expect(posts[0].url).toBe("https://www.youtube.com/watch?v=sim-ojodelamo-1");
    expect(posts[0].caption_public).toMatch(/^\(simulado\)/);
    expect(withinWindow(posts, "2026-10-05", 25)).toHaveLength(2);
    expect(simulatedPosts("instagram", "x", "2026-10-05")[1]).toMatchObject({
      post_type: "foto",
      views: null,
    });
  });
});
