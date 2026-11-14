/**
 * El historial de las propuestas en Marketing → Contenido (B8.3, docs/16 §4):
 * qué va al panel y qué a las secciones plegadas, la última versión de cada
 * propuesta y de su guion, qué cambió entre versiones, lo que se manda al
 * editar y el texto de «Copiar prompt» (0 USD: se pega en la herramienta que
 * use el equipo). Lo que decide la base (estados, largos, quién edita) lo
 * vuelven a mirar `ai_edit_proposal` y `ai_edit_script`; aquí solo se arma.
 */
import { withMediaRules } from "@/lib/ai/media-rules";
import { DB_TEXT_LENGTHS, EFFORTS, FORMATS, PLATFORMS } from "@/lib/ai/schemas";
import {
  MAX_CAPTION,
  MAX_DURATION_S,
  MAX_IMAGE_PROMPT,
  MAX_VIDEO_PROMPT,
  MIN_DURATION_S,
} from "@/lib/ai/script-schema";
import type { ContentProposal, ContentScript } from "@/lib/content-pure";

export {
  EFFORTS as PROPOSAL_EFFORTS,
  FORMATS as PROPOSAL_FORMATS,
  PLATFORMS as PROPOSAL_PLATFORMS,
};

/** Los campos que el equipo edita, en el orden del editor (los de `ai_proposal_snapshot`; el texto listo para pegar desde D85). */
export const PROPOSAL_FIELDS = [
  "title",
  "format",
  "hook",
  "script_outline",
  "best_time",
  "effort",
  "menu_item_id",
  "why",
  "post_text",
] as const;
export type ProposalField = (typeof PROPOSAL_FIELDS)[number];
/** Los del guion (los de `ai_script_snapshot`; los prompts desde B8.4). */
export const SCRIPT_FIELDS = [
  "scenes",
  "caption",
  "hashtags",
  "duration_s",
  "image_prompts",
  "video_prompt",
] as const;
export type ScriptField = (typeof SCRIPT_FIELDS)[number];

/** Los largos de la base, para el `maxLength` de cada campo del editor. */
export const FIELD_MAX = {
  title: DB_TEXT_LENGTHS.title,
  hook: DB_TEXT_LENGTHS.hook,
  script_outline: DB_TEXT_LENGTHS.script_outline,
  best_time: DB_TEXT_LENGTHS.best_time,
  why: DB_TEXT_LENGTHS.why,
  post_text: DB_TEXT_LENGTHS.post_text,
  caption: MAX_CAPTION,
  image_prompt: MAX_IMAGE_PROMPT,
  video_prompt: MAX_VIDEO_PROMPT,
} as const;
export const DURATION_RANGE = { min: MIN_DURATION_S, max: MAX_DURATION_S } as const;

/** Las tres listas del panel: lo vigente, lo que rechazó la rúbrica y lo reemplazado al rehacer. */
export interface ProposalGroups {
  current: ContentProposal[];
  rejected: ContentProposal[];
  superseded: ContentProposal[];
}

/** Reparte la semana: lo reemplazado manda sobre lo rechazado (una rechazada que reemplazó otra corrida va con las reemplazadas). */
export function groupProposals(list: readonly ContentProposal[]): ProposalGroups {
  const groups: ProposalGroups = { current: [], rejected: [], superseded: [] };
  for (const p of list) {
    if (p.superseded_at) groups.superseded.push(p);
    else if (p.ai_rejected_reason) groups.rejected.push(p);
    else groups.current.push(p);
  }
  return groups;
}

/** La última versión de la propuesta y la de su guion (`proposal_versions`); sin versiones, la 1. */
export function latestVersions(
  rows: readonly { kind: string; version: number }[] | null | undefined
): { proposal: number; script: number } {
  const last = (kind: string) =>
    Math.max(
      1,
      ...(rows ?? []).filter((r) => r.kind === kind).map((r) => Number(r.version) || 0)
    );
  return { proposal: last("proposal"), script: last("script") };
}

/** Una versión como la lee el panel. */
export interface ProposalVersion {
  kind: "proposal" | "script";
  version: number;
  author: "ia" | "equipo";
  created_at: string;
  content: Record<string, unknown>;
}

/** Qué campos cambiaron de una versión a la siguiente, en el orden del editor (la 1 no cambia nada). */
export function versionChanges(
  prev: Record<string, unknown> | null,
  next: Record<string, unknown>,
  fields: readonly string[]
): string[] {
  if (!prev) return [];
  return fields.filter(
    (f) => JSON.stringify(prev[f] ?? null) !== JSON.stringify(next[f] ?? null)
  );
}

/** El formulario del editor de la propuesta: cada campo como texto (vacío = sin dato). */
export type ProposalForm = Record<ProposalField, string>;

/** El formulario con lo que tiene hoy la propuesta. */
export function proposalForm(p: ContentProposal): ProposalForm {
  return {
    title: p.title,
    format: p.format ?? "",
    hook: p.hook ?? "",
    script_outline: p.script_outline ?? "",
    best_time: p.best_time ?? "",
    effort: p.effort ?? "",
    menu_item_id: p.menu_item_id ?? "",
    why: p.why ?? "",
    post_text: p.post_text ?? "",
  };
}

/** Lo que va a la base: solo lo que cambió (vacío = null) y la versión a la vista. */
export interface EditPayload<F extends string> {
  fields: F[];
  p: Record<string, unknown>;
}

/** Lo que cambió del formulario de la propuesta, listo para `ai_edit_proposal`. */
export function proposalEditPayload(
  before: ProposalForm,
  after: ProposalForm,
  version: number
): EditPayload<ProposalField> {
  const fields = PROPOSAL_FIELDS.filter((f) => after[f].trim() !== before[f].trim());
  const p: Record<string, unknown> = { version };
  for (const f of fields) p[f] = after[f].trim() || null;
  return { fields, p };
}

/** El formulario del guion: las escenas y los prompts de imagen tal cual y lo demás como texto. */
export interface ScriptForm {
  scenes: ContentScript["scenes"];
  caption: string;
  hashtags: string;
  duration_s: string;
  image_prompts: ContentScript["image_prompts"];
  video_prompt: string;
}

/** El formulario con lo que tiene hoy el guion. */
export function scriptForm(s: ContentScript): ScriptForm {
  return {
    scenes: s.scenes.map((scene) => ({ ...scene })),
    caption: s.caption ?? "",
    hashtags: s.hashtags.join(" "),
    duration_s: s.duration_s == null ? "" : String(s.duration_s),
    image_prompts: s.image_prompts.map((p) => ({ ...p })),
    video_prompt: s.video_prompt ?? "",
  };
}

/** Los prompts de imagen como los guarda la base: cada texto sin espacios de más y sin los vacíos. */
const cleanImagePrompts = (list: ScriptForm["image_prompts"]) =>
  list
    .map((p) => ({ scene_index: p.scene_index, prompt: p.prompt.trim() }))
    .filter((p) => p.prompt);

/** Los hashtags escritos con espacios o comas, cada uno con su «#». */
export function parseHashtags(text: string): string[] {
  return text
    .split(/[\s,]+/)
    .map((tag) => tag.trim())
    .filter((tag) => tag && tag !== "#")
    .map((tag) => (tag.startsWith("#") ? tag : `#${tag}`));
}

/** Lo que cambió del formulario del guion, listo para `ai_edit_script`. */
export function scriptEditPayload(
  before: ScriptForm,
  after: ScriptForm,
  version: number
): EditPayload<ScriptField> {
  const value: Record<ScriptField, unknown> = {
    scenes: after.scenes.map((s) => ({
      ...s,
      shot: s.shot.trim(),
      on_screen: s.on_screen.trim(),
      voice: s.voice.trim(),
    })),
    caption: after.caption.trim() || null,
    hashtags: parseHashtags(after.hashtags),
    duration_s: after.duration_s.trim() === "" ? null : Number(after.duration_s),
    image_prompts: cleanImagePrompts(after.image_prompts),
    video_prompt: after.video_prompt.trim() || null,
  };
  const was: Record<ScriptField, unknown> = {
    scenes: before.scenes,
    caption: before.caption.trim() || null,
    hashtags: parseHashtags(before.hashtags),
    duration_s: before.duration_s.trim() === "" ? null : Number(before.duration_s),
    image_prompts: cleanImagePrompts(before.image_prompts),
    video_prompt: before.video_prompt.trim() || null,
  };
  const fields = SCRIPT_FIELDS.filter(
    (f) => JSON.stringify(value[f]) !== JSON.stringify(was[f])
  );
  const p: Record<string, unknown> = { version };
  for (const f of fields) p[f] = value[f];
  return { fields, p };
}

/** Los textos de «Copiar prompt», en el idioma del panel. */
export interface PromptLabels {
  intro: string;
  title: string;
  format: string;
  hook: string;
  outline: string;
  best_time: string;
  dish: string;
  /** D85: las redes (con el nombre de cada una) y el texto listo para pegar. */
  platforms: string;
  platform: (key: string) => string;
  post_text: string;
  script: string;
  scene: (scene: ContentScript["scenes"][number]) => string;
  caption: string;
  hashtags: string;
  duration: (seconds: number) => string;
  /** B8.4: los prompts del guion. */
  video_prompt: string;
  image_prompt: (scene: number) => string;
}

/**
 * El prompt para producir la propuesta con la herramienta que use el equipo
 * (0 USD): lo que hay que grabar y, si ya hay guion, sus escenas, el texto,
 * los hashtags y sus prompts de video e imagen, con las reglas fijas una vez
 * al final (`withMediaRules`, B8.4). Sin el porqué ni la evidencia: son para
 * decidir, no para producir.
 */
export function proposalPrompt(
  p: ContentProposal,
  script: ContentScript | null,
  labels: PromptLabels
): string {
  const lines: string[] = [labels.intro, ""];
  const add = (label: string, value: string | null | undefined) => {
    if (value?.trim()) lines.push(`${label}: ${value.trim()}`);
  };
  add(labels.title, p.title);
  add(labels.format, p.format);
  add(labels.hook, p.hook);
  const outline = (p.script_outline ?? "").split("\n").filter((line) => line.trim());
  if (outline.length)
    lines.push(
      `${labels.outline}:`,
      ...outline.map((line, i) => `${i + 1}. ${line.trim()}`)
    );
  add(labels.best_time, p.best_time);
  add(labels.dish, p.dish);
  if (p.platforms.length)
    add(labels.platforms, p.platforms.map(labels.platform).join(", "));
  if (p.post_text?.trim()) lines.push("", `${labels.post_text}:`, p.post_text.trim());
  if (script) {
    lines.push("", `${labels.script}:`, ...script.scenes.map(labels.scene));
    add(labels.caption, script.caption);
    if (script.hashtags.length) add(labels.hashtags, script.hashtags.join(" "));
    if (script.duration_s) lines.push(labels.duration(script.duration_s));
    const media = [
      script.video_prompt?.trim() &&
        `${labels.video_prompt}: ${script.video_prompt.trim()}`,
      ...script.image_prompts.map(
        (img) => `${labels.image_prompt(img.scene_index + 1)}: ${img.prompt.trim()}`
      ),
    ].filter(Boolean);
    if (media.length) lines.push("", withMediaRules(media.join("\n")));
  }
  return lines.join("\n");
}
