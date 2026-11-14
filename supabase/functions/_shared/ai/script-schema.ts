/**
 * Guion de una propuesta aprobada (H22, docs/16 paso 6): escenas con tiempos,
 * texto de la publicación, hashtags y duración; desde B8.4, también tres
 * prompts de imagen (cada uno con la escena que ilustra) y uno de video, para
 * Gemini o para copiarlos (las reglas fijas las agrega `media-rules.ts` al
 * usarlos). El esquema es el contrato completo: lo que pasa el juicio de la
 * respuesta (`step-reply.ts`) pasa también `parseScript`, que usa la misma
 * comprobación. Como en las propuestas, los largos de texto se anuncian y no
 * rechazan el guion: se recortan al largo de la base (`fitText`).
 */
import type { AiTool } from "./provider.ts";
import { fitText } from "./schemas.ts";
import { schemaProblems } from "./tool-schema.ts";

const str = { type: "string" } as const;
const strings = { type: "array", items: str } as const;
/** La duración que acepta `proposal_scripts.duration_s` (s); el editor del panel usa la misma (B8.3). */
export const MIN_DURATION_S = 1;
export const MAX_DURATION_S = 600;
/** El largo de `proposal_scripts.caption` (el máximo de Instagram). */
export const MAX_CAPTION = 2200;
/** Los prompts (B8.4): tres de imagen y uno de video, con los largos de `ai_script_prompts_error`. */
export const IMAGE_PROMPTS = 3;
export const MAX_IMAGE_PROMPT = 1000;
export const MAX_VIDEO_PROMPT = 1500;

export interface ImagePrompt {
  /** La escena que ilustra (desde 0, en el orden de `scenes`). */
  scene_index: number;
  prompt: string;
}

export interface Script {
  scenes: {
    from_s: number;
    to_s: number;
    shot: string;
    on_screen: string;
    voice: string;
  }[];
  caption: string;
  hashtags: string[];
  duration_s: number;
  image_prompts: ImagePrompt[];
  /** Sin texto, `null` (la base no guarda un prompt vacío). */
  video_prompt: string | null;
}

export const SCRIPT_TOOL: AiTool = {
  name: "entregar_guion",
  description:
    "Entrega el guion completo por escena, el texto de la publicación, los hashtags y los prompts de imagen y de video.",
  inputSchema: {
    type: "object",
    properties: {
      scenes: {
        type: "array",
        minItems: 1,
        items: {
          type: "object",
          properties: {
            from_s: { type: "number" },
            to_s: { type: "number" },
            shot: str,
            on_screen: str,
            voice: str,
          },
          required: ["from_s", "to_s", "shot", "on_screen", "voice"],
        },
      },
      caption: { type: "string", description: `(hasta ${MAX_CAPTION} caracteres)` },
      hashtags: strings,
      duration_s: { type: "integer", minimum: MIN_DURATION_S, maximum: MAX_DURATION_S },
      image_prompts: {
        type: "array",
        description: `Exactamente ${IMAGE_PROMPTS}: una foto por escena clave, en español, describiendo el plato tal como es, el encuadre y la luz.`,
        minItems: IMAGE_PROMPTS,
        maxItems: IMAGE_PROMPTS,
        items: {
          type: "object",
          properties: {
            scene_index: {
              type: "integer",
              minimum: 0,
              description: "El índice de la escena que ilustra (desde 0).",
            },
            prompt: {
              type: "string",
              description: `(hasta ${MAX_IMAGE_PROMPT} caracteres)`,
            },
          },
          required: ["scene_index", "prompt"],
        },
      },
      video_prompt: {
        type: "string",
        description: `El video entero en un solo prompt, en español: las escenas en orden, la cámara y el ritmo (hasta ${MAX_VIDEO_PROMPT} caracteres).`,
      },
    },
    required: [
      "scenes",
      "caption",
      "hashtags",
      "duration_s",
      "image_prompts",
      "video_prompt",
    ],
  },
};

/**
 * Valida el guion que devuelve la IA con su esquema: el guion (con los textos
 * recortados al largo de la base y cada prompt de imagen apuntando a una
 * escena que existe) o los motivos del rechazo.
 */
export function parseScript(
  v: unknown
): { ok: true; script: Script } | { ok: false; reasons: string[] } {
  const reasons = schemaProblems(SCRIPT_TOOL.inputSchema, v);
  if (reasons.length) return { ok: false, reasons };
  const script = v as Script;
  const lastScene = script.scenes.length - 1;
  return {
    ok: true,
    script: {
      ...script,
      caption: fitText(script.caption, MAX_CAPTION),
      // Un índice fuera del guion se lleva a la escena más cercana y un
      // prompt vacío se quita: la base los rechazaría y se perdería el guion.
      image_prompts: script.image_prompts
        .filter((p) => p.prompt.trim())
        .map((p) => ({
          scene_index: Math.min(Math.max(0, p.scene_index), lastScene),
          prompt: fitText(p.prompt.trim(), MAX_IMAGE_PROMPT),
        })),
      video_prompt: script.video_prompt?.trim()
        ? fitText(script.video_prompt.trim(), MAX_VIDEO_PROMPT)
        : null,
    },
  };
}
