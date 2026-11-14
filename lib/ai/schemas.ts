/**
 * Esquemas de salida del lote semanal (H22) y su validación en código (B7 de
 * `ai/rubric.md`): el formato `WeeklyBrief` de la skill del estratega, el
 * veredicto del crítico y el guion. La salida que no cumpla se descarta.
 * Cada esquema es el contrato de la respuesta: a la API viaja su versión
 * estricta, la respuesta se comprueba contra este (`tool-schema.ts`, docs/16
 * §8) y los lectores de aquí usan la misma comprobación (`schemaProblems`),
 * así que lo que pasa el juicio de la respuesta pasa también aquí.
 *
 * Los largos de texto no rechazan la respuesta (revisión del 2026-10-15): el
 * modo estricto no los hace cumplir, el ejemplo «Buena 1» de
 * `ai/examples.md` trae un `best_time` de 85 caracteres y un reintento cuesta
 * lo mismo que la respuesta entera (en la Edge Function casi nunca cabe).
 * Cada largo se anuncia en la descripción del campo y lo que lo pase se
 * recorta al largo de la base al guardar (`fitText`, `DB_TEXT_LENGTHS`). Una
 * propuesta sin título se descarta sola, con su motivo.
 */
import type { AiTool } from "./provider.ts";
import { DB_TEXT_LENGTHS } from "./text-limits.ts";
import { schemaProblems } from "./tool-schema.ts";

// Los largos de la base y el recorte viven en text-limits.ts desde D85; se
// siguen leyendo de aquí.
export { DB_TEXT_LENGTHS, fitText } from "./text-limits.ts";

/**
 * Los formatos y esfuerzos que propone la IA; el editor del panel ofrece los
 * mismos (B8.2, `ai_edit_proposal`). D85: «historia» (lo pidió el dueño: reel,
 * carrusel, historia, publicación; el reel es `video_corto` y la publicación,
 * `foto`); el nombre en cada red lo pone el panel.
 */
export const FORMATS = [
  "video_corto",
  "video_largo",
  "carrusel",
  "foto",
  "historia",
  "en_vivo",
] as const;
export const EFFORTS = ["bajo", "medio", "alto"] as const;
/**
 * D85: las redes donde se publica una propuesta: las que vigila el negocio
 * (`competitors.platform`) y Facebook, que pidió el dueño. La base acepta las
 * mismas (`marketing_proposals_platforms_check`, `ai_insert_proposal` v2).
 */
export const PLATFORMS = ["instagram", "tiktok", "facebook", "youtube"] as const;
export type Platform = (typeof PLATFORMS)[number];
const MIN_PROPOSALS = 3;
export const MAX_PROPOSALS = 5;
const SUMMARY_LINES = 3;
/** El largo de cada línea del resumen que pide la skill del estratega. */
const MAX_SUMMARY_LINE = 180;

export interface Evidence {
  post_ref: string;
  metric: "comments" | "likes" | "views" | "engagement";
  value: number;
}

export interface Proposal {
  title: string;
  format: (typeof FORMATS)[number];
  pillar: string;
  hook: string;
  script_outline: string[];
  cta: string;
  best_time: string;
  effort: (typeof EFFORTS)[number];
  menu_item: string | null;
  business_reason: string;
  why: string[];
  evidence: Evidence[];
  success_metric: string;
  /** D85: las redes donde conviene publicarla (al menos una). */
  platforms: Platform[];
  /** D85: el texto listo para pegar en la red, con sus hashtags al final. */
  post_text: string;
}

export interface WeeklyBrief {
  summary_3_lines: string[];
  patterns: { pattern: string; evidence: string[]; why_it_works: string }[];
  proposals: Proposal[];
  data_quality_note: string;
}

/** Una propuesta que no entró, con el motivo (va a `dropped` del lote). */
export interface DroppedProposal {
  title: string;
  reason: string;
  /**
   * Lo que mandó la IA, tal cual (B8.2): el historial la guarda como
   * «descartada» con su motivo, aunque no cumpla el formato.
   */
  proposal?: unknown;
}

const str = { type: "string" } as const;
const strings = { type: "array", items: str } as const;
/** Un texto con su largo anunciado al modelo, que no se valida: se recorta al guardar. */
const announced = (max: number, note?: string) =>
  ({
    type: "string",
    description: [note, `(hasta ${max} caracteres)`].filter(Boolean).join(" "),
  }) as const;
const EVIDENCE_SCHEMA = {
  type: "object",
  properties: {
    post_ref: { type: "string", description: "Referencia del tablero, por ejemplo p07" },
    metric: { type: "string", enum: ["comments", "likes", "views", "engagement"] },
    value: { type: "number" },
  },
  required: ["post_ref", "metric", "value"],
} as const;
/**
 * D85: los textos que antes se pedían sin largo ahora lo anuncian (se guardan
 * y se recortan al largo de la base, `proposalRow`); la red y el texto listo
 * para pegar son obligatorios. `minItems: 1` viaja tal cual al modo estricto.
 */
export const PROPOSAL_SCHEMA = {
  type: "object",
  properties: {
    title: announced(DB_TEXT_LENGTHS.title, "No vacío."),
    format: { type: "string", enum: [...FORMATS] },
    pillar: announced(DB_TEXT_LENGTHS.pillar),
    hook: announced(DB_TEXT_LENGTHS.hook),
    script_outline: strings,
    cta: announced(DB_TEXT_LENGTHS.cta),
    best_time: announced(DB_TEXT_LENGTHS.best_time, "Día y franja, en pocas palabras."),
    effort: { type: "string", enum: [...EFFORTS] },
    menu_item: { type: ["string", "null"] },
    business_reason: announced(DB_TEXT_LENGTHS.business_reason),
    why: strings,
    evidence: { type: "array", items: EVIDENCE_SCHEMA, minItems: 1 },
    success_metric: announced(DB_TEXT_LENGTHS.success_metric),
    platforms: {
      type: "array",
      items: { type: "string", enum: [...PLATFORMS] },
      minItems: 1,
      description:
        "Las redes activas del perfil del negocio donde conviene publicarla; si el perfil no las dice, instagram (sin repetidos).",
    },
    post_text: announced(
      DB_TEXT_LENGTHS.post_text,
      "El texto listo para pegar en la red: la publicación en la voz del negocio y, al final, de 3 a 8 hashtags. Entre 300 y 900 caracteres."
    ),
  },
  required: [
    "title",
    "format",
    "pillar",
    "hook",
    "script_outline",
    "cta",
    "best_time",
    "effort",
    "menu_item",
    "business_reason",
    "why",
    "evidence",
    "success_metric",
    "platforms",
    "post_text",
  ],
} as const;
const SUMMARY_SCHEMA = {
  type: "array",
  items: announced(MAX_SUMMARY_LINE),
  minItems: SUMMARY_LINES,
  maxItems: SUMMARY_LINES,
} as const;
const PATTERN_SCHEMA = {
  type: "object",
  properties: { pattern: str, evidence: strings, why_it_works: str },
  required: ["pattern", "evidence", "why_it_works"],
} as const;

export const BRIEF_TOOL: AiTool = {
  name: "entregar_resumen_semanal",
  description:
    "Entrega el resumen de tres líneas, los patrones y de 3 a 5 propuestas con evidencia del tablero.",
  inputSchema: {
    type: "object",
    properties: {
      summary_3_lines: SUMMARY_SCHEMA,
      patterns: { type: "array", items: PATTERN_SCHEMA },
      proposals: {
        type: "array",
        items: PROPOSAL_SCHEMA,
        minItems: MIN_PROPOSALS,
        maxItems: MAX_PROPOSALS,
      },
      data_quality_note: announced(
        DB_TEXT_LENGTHS.data_quality_note,
        "Vacío, o un aviso si los datos son escasos."
      ),
    },
    required: ["summary_3_lines", "patterns", "proposals", "data_quality_note"],
  },
};

const titleOf = (v: unknown): string => {
  const title = (v as { title?: unknown } | null)?.title;
  return typeof title === "string" && title.trim() ? title : "(sin título)";
};

/**
 * Las propuestas que cumplen su esquema, con `menu_item` vacío como «sin
 * plato», y las que no, con el primer problema como motivo. Una sin título
 * se descarta sola (la base no la guarda), sin rechazar las demás.
 */
function splitProposals(list: unknown[]): {
  proposals: Proposal[];
  dropped: DroppedProposal[];
} {
  const proposals: Proposal[] = [];
  const dropped: DroppedProposal[] = [];
  for (const item of list) {
    const problems = schemaProblems(PROPOSAL_SCHEMA, item, "propuesta");
    const p = item as Proposal;
    if (!problems.length && !p.title.trim()) problems.push("el título está vacío");
    if (problems.length) {
      dropped.push({
        title: titleOf(item),
        reason: `formato: ${problems[0]}`,
        proposal: item,
      });
      continue;
    }
    proposals.push({ ...p, menu_item: p.menu_item?.trim() ? p.menu_item : null });
  }
  return { proposals, dropped };
}

/** Valida el resumen (B7) con su esquema: el resumen tipado y las propuestas que no entraron, o los motivos del rechazo. */
export function parseWeeklyBrief(
  v: unknown
):
  | { ok: true; brief: WeeklyBrief; dropped: DroppedProposal[] }
  | { ok: false; reasons: string[] } {
  const b = v as WeeklyBrief;
  if (!b || typeof b !== "object") return { ok: false, reasons: ["sin JSON"] };
  const reasons = [
    ...schemaProblems(SUMMARY_SCHEMA, b.summary_3_lines, "summary_3_lines"),
    ...(Array.isArray(b.patterns) ? [] : ["faltan los patrones"]),
    ...(Array.isArray(b.proposals) ? [] : ["faltan las propuestas"]),
  ];
  if (reasons.length) return { ok: false, reasons };
  const { proposals, dropped } = splitProposals(b.proposals);
  return {
    ok: true,
    brief: {
      summary_3_lines: b.summary_3_lines,
      patterns: b.patterns.filter((p) => !schemaProblems(PATTERN_SCHEMA, p).length),
      proposals,
      data_quality_note:
        typeof b.data_quality_note === "string" ? b.data_quality_note : "",
    },
    dropped,
  };
}

export const REWRITE_TOOL: AiTool = {
  name: "entregar_propuestas_reescritas",
  description:
    "Entrega cada propuesta reescrita según los arreglos del crítico, con evidencia real del tablero.",
  inputSchema: {
    type: "object",
    properties: { proposals: { type: "array", items: PROPOSAL_SCHEMA } },
    required: ["proposals"],
  },
};

/** Propuestas reescritas que cumplen el esquema, y las que no con su motivo. */
export function parseRewrites(v: unknown): {
  proposals: Proposal[];
  dropped: DroppedProposal[];
} {
  const list = (v as { proposals?: unknown })?.proposals;
  return splitProposals(Array.isArray(list) ? list : []);
}
