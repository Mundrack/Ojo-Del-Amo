/**
 * Las skills de `ai/` como prompt (H22, docs/16 §9), a partir de sus textos:
 * en Node los lee `skills.ts` del disco; en la Edge Function `ai-weekly`
 * (Deno) vienen empaquetados por `scripts/espejar-ai.mjs`. La parte fija va
 * al inicio para la caché de prompt.
 */
export interface SkillTexts {
  rubric: string;
  strategist: string;
  competitor: string;
  examples: string;
  scripts: string;
  /** `ai/business-profile.md`: el perfil de respaldo si el de la base está vacío. */
  businessProfile: string;
}

export interface Skills {
  strategist: string;
  critic: string;
  scripts: string;
}

const SEPARATOR = "\n\n---\n\n";

/**
 * Cierra cada prompt del sistema (docs/16 §8, arreglo del 2026-10-15). Las
 * skills describen su salida como JSON con un ejemplo («responde solo con
 * JSON…»), escritas cuando la herramienta se forzaba; con Opus 5.5 la
 * respuesta tiene que llegar como la llamada a la herramienta, y un JSON
 * escrito como texto cuesta un reintento entero. Los textos de `ai/` no se
 * tocan sin correr la evaluación (§9); esta regla va aparte, al final, y es
 * la misma en cada llamada, así que no rompe la caché. También dice que los
 * largos del esquema mandan sobre los ejemplos (el `best_time` de «Buena 1»
 * tiene 85 caracteres y la base guarda 60: lo que pase se recorta).
 */
export const TOOL_DELIVERY_RULE = [
  "## Cómo entregar la respuesta",
  "Los formatos de salida de estas instrucciones (el JSON y sus ejemplos) dicen qué debe traer tu respuesta, no cómo entregarla. " +
    "Entrégala siempre llamando una sola vez a la herramienta que indica el mensaje: sus argumentos siguen el esquema de esa herramienta y, " +
    "si un nombre de campo de los ejemplos no coincide con el esquema, manda el del esquema. No escribas el JSON como texto. " +
    "Lo mismo con los largos: si la descripción de un campo dice «hasta N caracteres», respétalo aunque un ejemplo sea más largo.",
].join("\n\n");

/** Arma los tres prompts del sistema; `profile` es el perfil del negocio en texto o JSON. */
export function buildSkills(texts: SkillTexts, profile: string): Skills {
  const profileBlock = `## Perfil del negocio\n\n${profile}`;
  return {
    strategist: [
      texts.strategist,
      texts.competitor,
      texts.examples,
      texts.rubric,
      profileBlock,
      TOOL_DELIVERY_RULE,
    ].join(SEPARATOR),
    critic: [
      texts.rubric,
      "Aplica la rúbrica a cada propuesta. B1 y B7 ya los comprobó el sistema: evalúa B2 a B6 y el puntaje.",
      texts.strategist,
      profileBlock,
      TOOL_DELIVERY_RULE,
    ].join(SEPARATOR),
    scripts: [texts.scripts, texts.rubric, profileBlock, TOOL_DELIVERY_RULE].join(
      SEPARATOR
    ),
  };
}
