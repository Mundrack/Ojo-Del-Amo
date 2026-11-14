/**
 * Las reglas fijas de las imágenes y los videos con IA (B8.4, docs/16 §8 y
 * §14). No las escribe la IA ni el equipo: el código las pone al final de
 * cada prompt cuando se usa (al mandarlo a Gemini en B8.6 y B8.7, y en
 * «Copiar prompt»), así ninguna edición del guion las quita. Van en español,
 * como el resto del prompt. Sin `node:` ni Supabase (va al espejo de Deno y al
 * panel).
 */

/** El título del bloque de reglas: marca dónde empiezan para no repetirlas. */
const MEDIA_RULES_TITLE = "Reglas que no se cambian:";

/** Lo que nunca puede salir en una imagen o un video del restaurante. */
export const MEDIA_RULES = [
  "Las personas que aparezcan son inventadas y adultas: nadie real ni reconocible, ningún menor de edad.",
  "Sin testimonios ni opiniones de clientes.",
  "El plato es el de la foto: no cambies sus ingredientes, su forma, su tamaño ni su color, y no le agregues nada.",
  "Sin marcas, logos ni productos de otras empresas.",
  "Sin texto escrito dentro de la imagen.",
] as const;

/**
 * El prompt con las reglas al final. Si ya las traía (un prompt copiado de
 * otro que ya las tenía), se quitan y se ponen una sola vez.
 */
export function withMediaRules(prompt: string): string {
  const base = prompt.split(`\n\n${MEDIA_RULES_TITLE}`)[0].trim();
  return `${base}\n\n${MEDIA_RULES_TITLE}\n${MEDIA_RULES.map((rule) => `- ${rule}`).join("\n")}`;
}
