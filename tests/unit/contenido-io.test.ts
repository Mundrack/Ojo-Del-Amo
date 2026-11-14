import { describe, expect, it } from "vitest";
import { ioCopy, ioEntries, parsePatterns } from "@/lib/content-io-pure";
import {
  AI_LABEL_LINE,
  MEDIA_KEEP_DAYS,
  mediaByProposal,
  mediaRemovalAt,
  mediaRetention,
  postTextWithLabel,
  type MediaRow,
  type ProposalMediaItem,
} from "@/lib/content-media-pure";
import {
  PROPOSAL_FIELDS,
  proposalForm,
  proposalPrompt,
  versionChanges,
  type PromptLabels,
} from "@/lib/content-history-pure";
import type { ContentProposal } from "@/lib/content-pure";
import { latestFunctionBody } from "./migraciones";

/**
 * Marketing → Contenido muestra lo que antes se perdía (D85; F-343, F-345;
 * docs/16 §4 y §8): los patrones que vio la IA, «Qué se envió y qué volvió»
 * por corrida, cómo se hizo cada imagen y hasta cuándo se conserva (la regla
 * gemela de `ai_media_to_remove` v2), el texto listo para pegar con la
 * etiqueta «Hecho con IA» y la red en «Copiar prompt». Puro: sin base ni red.
 */
describe("los patrones de la semana (weekly_briefs.evidence)", () => {
  it("los bien formados, sin los rotos ni las referencias que no son texto", () => {
    expect(
      parsePatterns([
        {
          pattern: "preguntas al final",
          evidence: ["p01", 7, "p03"],
          why_it_works: "invitan",
        },
        { pattern: "  ", evidence: [], why_it_works: "vacío" },
        { pattern: "sin porqué", evidence: [] },
        null,
        "texto",
      ])
    ).toEqual([
      {
        pattern: "preguntas al final",
        evidence: ["p01", "p03"],
        why_it_works: "invitan",
      },
    ]);
    expect(parsePatterns(null)).toEqual([]);
    expect(parsePatterns({ pattern: "no es lista" })).toEqual([]);
  });
});

describe("qué se envió y qué volvió (ai_run_io)", () => {
  const runs = [
    {
      id: "r2",
      step: "critico",
      model: "claude-opus-5-5",
      status: "ok",
      cost_usd: "0.0420",
      created_at: "2026-10-12T15:05:00Z",
    },
    {
      id: "r1",
      step: "resumen",
      model: "claude-opus-5-5",
      status: "fallido",
      cost_usd: 0.12,
      created_at: "2026-10-12T15:00:00Z",
    },
    {
      id: "r3",
      step: "guion",
      model: null,
      status: "ok",
      cost_usd: 0,
      created_at: "2026-10-12T16:00:00Z",
    },
  ];

  it("las corridas con copia, en el orden en que pasaron, con su costo y su vencimiento", () => {
    expect(
      ioEntries(runs, [
        { run_id: "r2", expires_at: "2027-04-10T15:05:00Z" },
        { run_id: "r1", expires_at: "2027-04-10T15:00:00Z" },
        // Una copia sin su corrida (de otra semana) no se muestra.
        { run_id: "otra", expires_at: "2027-04-10T15:00:00Z" },
      ])
    ).toEqual([
      {
        runId: "r1",
        step: "resumen",
        model: "claude-opus-5-5",
        status: "fallido",
        cost: 0.12,
        when: "2026-10-12T15:00:00Z",
        expiresAt: "2027-04-10T15:00:00Z",
      },
      {
        runId: "r2",
        step: "critico",
        model: "claude-opus-5-5",
        status: "ok",
        cost: 0.042,
        when: "2026-10-12T15:05:00Z",
        expiresAt: "2027-04-10T15:05:00Z",
      },
    ]);
  });

  it("el prompt tal cual, cómo se llamó y lo que volvió (los argumentos de la herramienta)", () => {
    expect(
      ioCopy(
        {
          step: "resumen",
          model: "m",
          effort: "low",
          max_tokens: 10000,
          prompt: "Tablero…",
        },
        { model: "m", outcome: "tool", input: { proposals: [] } }
      )
    ).toEqual({
      sent: "Tablero…",
      settings: { step: "resumen", model: "m", effort: "low", max_tokens: 10000 },
      received: { proposals: [] },
    });
    // Sin prompt, lo enviado entero; sin la herramienta, la respuesta entera; sin respuesta, nada.
    const odd = ioCopy({ step: "x" }, { outcome: "refusal", category: null });
    expect(odd.sent).toBe(JSON.stringify({ step: "x" }, null, 2));
    expect(odd.received).toEqual({ outcome: "refusal", category: null });
    expect(ioCopy(null, null)).toEqual({ sent: "null", settings: {}, received: null });
  });
});

describe("cómo se hizo una imagen y hasta cuándo se conserva (D85; F-345)", () => {
  const row = (over: Partial<MediaRow> = {}): MediaRow => ({
    id: "m1",
    proposal_id: "p1",
    kind: "imagen",
    scene_index: 0,
    status: "listo",
    storage_path: "t/p1/m1.png",
    error_note: null,
    looks_real: false,
    // D88 (al integrar el lote 2a): la fila trae made_with_ai; una imagen
    // generada es siempre IA (la columna nace con default true).
    made_with_ai: true,
    discarded_at: null,
    discard_reason: null,
    file_removed_at: null,
    prompt: "El rack servido, luz de ventana",
    model: "gemini-imagen",
    cost_usd: "0.039",
    source_photo_url: "https://example.test/menu-images/rack.webp",
    created_at: "2026-10-01T12:00:00Z",
    ...over,
  });

  it("el panel recibe el prompt, el modelo, el costo, la foto de entrada y la fecha", () => {
    const [item] = mediaByProposal(
      [row()],
      new Map([["t/p1/m1.png", "https://firmada"]])
    ).p1;
    expect(item).toMatchObject({
      kind: "imagen",
      prompt: "El rack servido, luz de ventana",
      model: "gemini-imagen",
      cost_usd: 0.039,
      source_photo_url: "https://example.test/menu-images/rack.webp",
      created_at: "2026-10-01T12:00:00Z",
      url: "https://firmada",
    });
  });

  const item = (over: Partial<ProposalMediaItem> = {}) =>
    ({ ...mediaByProposal([row()], new Map()).p1[0], ...over }) as ProposalMediaItem;

  it("lo descartado, 7 días desde el descarte; lo publicado y el video, 365; lo demás, 90", () => {
    const discarded = item({ discarded_at: "2026-10-05T12:00:00Z" });
    expect(mediaRetention(discarded, "publicada")).toBe("discarded");
    expect(mediaRemovalAt(discarded, "publicada")).toBe("2026-10-12T12:00:00.000Z");
    expect(mediaRetention(item(), "publicada")).toBe("published_or_video");
    expect(mediaRemovalAt(item(), "publicada")).toBe("2027-10-01T12:00:00.000Z");
    expect(mediaRetention(item({ kind: "video" }), "aprobada")).toBe(
      "published_or_video"
    );
    expect(mediaRetention(item(), "aprobada")).toBe("default");
    expect(mediaRemovalAt(item(), "aprobada")).toBe("2026-12-30T12:00:00.000Z");
  });

  it("la regla es la misma que borra la base (ai_media_to_remove v2)", () => {
    const sql = latestFunctionBody("ai_media_to_remove");
    expect(sql).toContain(
      `pm.discarded_at < now() - interval '${MEDIA_KEEP_DAYS.discarded} days'`
    );
    expect(sql).toContain(
      `pm.discarded_at is null and pm.created_at < now() - interval '${MEDIA_KEEP_DAYS.published_or_video} days'`
    );
    expect(sql).toContain(
      `pm.created_at < now() - interval '${MEDIA_KEEP_DAYS.default} days'`
    );
    expect(sql).toContain("pm.kind <> 'video'");
    expect(sql).toContain("mp.status = 'publicada'");
  });

  it("lo que se copia lleva la etiqueta «Hecho con IA» una vez, solo si hay imágenes listas", () => {
    const ready = [item()];
    expect(postTextWithLabel("  Así sale el rack #quito ", ready)).toBe(
      `Así sale el rack #quito\n\n${AI_LABEL_LINE}`
    );
    expect(postTextWithLabel(`Texto\n\n${AI_LABEL_LINE}`, ready)).toBe(
      `Texto\n\n${AI_LABEL_LINE}`
    );
    expect(
      postTextWithLabel("Texto", [item({ discarded_at: "2026-10-02T00:00:00Z" })])
    ).toBe("Texto");
    expect(postTextWithLabel("Texto", [item({ status: "fallido" })])).toBe("Texto");
    expect(postTextWithLabel("Texto", [])).toBe("Texto");
  });
});

describe("el texto listo en el editor y en «Copiar prompt» (D85)", () => {
  const proposal: ContentProposal = {
    id: "p1",
    title: "El rack",
    format: "historia",
    hook: null,
    script_outline: null,
    best_time: null,
    effort: "bajo",
    why: null,
    evidence: [],
    rubric_score: 80,
    status: "propuesta",
    decline_reason: null,
    dish: null,
    variant_of: null,
    origin: "resumen",
    menu_item_id: null,
    edited: false,
    version: 1,
    ai_rejected_reason: null,
    superseded_at: null,
    ai_label_confirmed: false,
    pillar: "proceso",
    cta: "Cuéntanos",
    business_reason: "Margen",
    success_metric: "25 comentarios",
    platforms: ["instagram", "tiktok"],
    post_text: "Así sale el rack.\n#quito #cordero",
  };

  it("el editor lo trae y una versión que lo cambia lo dice", () => {
    expect(PROPOSAL_FIELDS).toContain("post_text");
    expect(proposalForm(proposal).post_text).toBe("Así sale el rack.\n#quito #cordero");
    expect(
      versionChanges({ post_text: "a" }, { post_text: "b" }, PROPOSAL_FIELDS)
    ).toEqual(["post_text"]);
  });

  it("«Copiar prompt» lleva las redes con su nombre y el texto listo", () => {
    const labels: PromptLabels = {
      intro: "Produce esta publicación:",
      title: "Título",
      format: "Formato",
      hook: "Gancho",
      outline: "Pasos",
      best_time: "Horario",
      dish: "Plato",
      platforms: "Redes",
      platform: (key) => ({ instagram: "Instagram", tiktok: "TikTok" })[key] ?? key,
      post_text: "Texto listo para pegar",
      script: "Guion",
      scene: () => "",
      caption: "Texto",
      hashtags: "Hashtags",
      duration: (s) => `${s} s`,
      video_prompt: "Video",
      image_prompt: (n) => `Imagen ${n}`,
    };
    expect(proposalPrompt(proposal, null, labels)).toBe(
      [
        "Produce esta publicación:",
        "",
        "Título: El rack",
        "Formato: historia",
        "Redes: Instagram, TikTok",
        "",
        "Texto listo para pegar:",
        "Así sale el rack.\n#quito #cordero",
      ].join("\n")
    );
    expect(
      proposalPrompt({ ...proposal, platforms: [], post_text: null }, null, labels)
    ).not.toContain("Redes");
  });
});
