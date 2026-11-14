/**
 * Señales de que una traducción automática degeneró (H10; aparte desde B7.2
 * para que la use también la cola del servidor sin cargar el traductor del
 * navegador). Módulo puro y sin dependencias: va al espejo de Deno.
 */
/** Una traducción más larga que esto respecto del original es basura. */
const MAX_GROWTH = 3;
const GROWTH_SLACK = 20;
/** Cuatro signos iguales seguidos («,,,,», «::::», «.....») o separados por espacios («• • • •»). */
const PUNCT_RUN = /([^\p{L}\p{N}\s])\1{3,}/u;
const SPACED_RUN = /(?:([^\p{L}\p{N}\s])\s+){3,}\1/u;
/** La misma palabra tres veces seguidas, o el mismo par de palabras dos veces. */
const WORD_REPEAT = /\b(\p{L}+)(?:[\s,.'’-]+\1\b){2,}/iu;
const BIGRAM_REPEAT = /\b(\p{L}+\s+\p{L}+)(?:[\s,.]+\1\b)+/iu;
/** Chino: dos o más caracteres repetidos seguidos («菜单菜单»); un solo carácter repetido es normal. */
const HAN_REPEAT = /(\p{Script=Han}{2,8})\s*\1/u;

function hasRepeats(text: string): boolean {
  return (
    PUNCT_RUN.test(text) ||
    SPACED_RUN.test(text) ||
    WORD_REPEAT.test(text) ||
    BIGRAM_REPEAT.test(text) ||
    HAN_REPEAT.test(text)
  );
}

/**
 * Señales de que el modelo degeneró (visto con los modelos reales: «der
 * Kommission der Kommission…», «Spain Spain, 'Slaven, 'Slaven», «,,,,,»).
 * Lo que ya estaba así en el original no cuenta.
 */
export function looksGarbled(source: string, translated: string): boolean {
  if (translated.length > source.length * MAX_GROWTH + GROWTH_SLACK) return true;
  return hasRepeats(translated) && !hasRepeats(source);
}
