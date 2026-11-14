/**
 * ¿En qué idioma está escrito un texto de la carta? (B7.3, H-2 del plan de
 * cierre). Una detección barata por palabras frecuentes de una carta, no un
 * detector general: la usa el traductor del navegador para no traducir
 * basura (si un plato no parece escrito en español, queda «pendiente»; el
 * motor «ai» del servidor lo pasa a español) y el traductor simulado de la
 * pila local. Ante la duda dice «es»: un falso «no es español» dejaría un
 * plato sin traducir. Módulo puro y sin dependencias: va al espejo de Deno.
 */
export type DetectedLanguage = "es" | "en" | "fr" | "it" | "de" | "pt" | "zh";
type WordLanguage = Exclude<DetectedLanguage, "zh">;

/**
 * Palabras que delatan cada idioma en una carta, separadas por espacios. Las
 * de los otros idiomas no están en la lista del español (ni «de», «la»,
 * «con» o «carne», que se escriben igual): solo cuentan las que distinguen.
 */
const WORDS: Readonly<Record<WordLanguage, string>> = {
  es:
    "el la los las del al con y de en por para sin su sus muy más nuestro nuestra " +
    "pollo cerdo res papas papa queso frito frita fritas asado asada servido servida " +
    "acompañado acompañada maduro aguacate huevo huevos tostado mote ají limón " +
    "cebolla sopa jugo postre dulce picante casero casera típico típica tradicional",
  en:
    "the and with of our your served homemade fried grilled roasted chicken beef pork " +
    "rice beans potatoes potato fries cheese egg eggs onion onions juice drink dessert " +
    "sweet spicy topped choice stew lamb goat pineapple plantain avocado corn soup " +
    "lemon lime side from",
  fr:
    "le les et avec du des au aux poulet bœuf boeuf porc riz haricots pommes frites " +
    "fromage servi servie frais fraîche maison grillé rôti oignon jus",
  it:
    "il gli di della dello delle alla alle manzo maiale riso fagioli patate patatine " +
    "formaggio servito servita griglia arrosto cipolla succo",
  de:
    "der die das und mit von im auf für ein eine dem den zu hähnchen huhn rind " +
    "rindfleisch schwein reis bohnen kartoffeln käse gegrillt gebraten frisch " +
    "hausgemacht zwiebel saft",
  pt:
    "os com do da dos das em na um uma frango porco feijão batatas batata queijo " +
    "molho caseiro caseira grelhado cebola suco",
};
const LANGUAGES = Object.keys(WORDS) as WordLanguage[];
const SETS = new Map<WordLanguage, ReadonlySet<string>>(
  LANGUAGES.map((lang) => [lang, new Set(WORDS[lang].split(" "))])
);

/** Lo mínimo de palabras de otro idioma para decir que no es español. */
const MIN_FOREIGN_HITS = 2;
/** Dos o más caracteres chinos, y al menos tantos como palabras latinas: chino. */
const MIN_HAN = 2;
const HAN = /\p{Script=Han}/gu;
const LATIN_WORD = /\p{Script=Latin}+/gu;
/** Letras y signos que solo usa el español entre estos idiomas. */
const SPANISH_ONLY = /[ñ¿¡]/i;

/** El idioma en que parece escrito `text`; con pocas pistas, «es». */
export function detectLanguage(text: string): DetectedLanguage {
  const han = text.match(HAN)?.length ?? 0;
  const words = text.toLowerCase().match(LATIN_WORD) ?? [];
  if (han >= MIN_HAN && han >= words.length) return "zh";
  if (SPANISH_ONLY.test(text)) return "es";
  const score = (lang: WordLanguage) => {
    const set = SETS.get(lang);
    return set ? words.filter((w) => set.has(w)).length : 0;
  };
  const spanish = score("es");
  let best: DetectedLanguage = "es";
  let bestScore = 0;
  for (const lang of LANGUAGES) {
    if (lang === "es") continue;
    const s = score(lang);
    if (s > bestScore) {
      best = lang;
      bestScore = s;
    }
  }
  return bestScore >= MIN_FOREIGN_HITS && bestScore > spanish ? best : "es";
}
