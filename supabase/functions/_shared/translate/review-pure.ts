import { looksGarbled } from "./garbled.ts";
import { sameMarkers } from "./protect.ts";

/**
 * La revisión automática de una traducción (B3.2 del plan de cierre, F-48 de
 * docs/41): lo que una persona no debería tener que buscar a ojo antes de
 * mostrar un texto traducido por la máquina. No traduce ni corrige: avisa.
 * La usa `scripts/revisar-traducciones.mjs`; la revisión de sentido sigue
 * siendo humana (docs/20).
 */
export type ReviewIssue =
  "markers" | "copy" | "garbled" | "blacklist" | "glossary" | "inconsistent";

export interface ReviewFinding {
  key: string;
  issue: ReviewIssue;
  detail: string;
}

/** Un término fijo: cómo se dice en español y cómo en el idioma revisado. */
export interface GlossaryTerm {
  es: string;
  target: string;
}

/**
 * Palabras que delatan los errores graves que ya tuvo la traducción
 * automática (F-48, docs/20 §8.5): «mostaza» como «guisantes», «apio» como
 * «cítricos», «Cervezas» como «bayas», Carcelén como «cárcel», «Mesa» como
 * «escritorio» o «funcionarios», «Cancelado» como «murió», «Factura» como
 * «gráfico» y «Pedido» como «orden». En un restaurante, si aparecen, casi
 * seguro son un error: se avisan para que alguien las mire.
 */
const BLACKLIST: Readonly<Record<string, readonly string[]>> = {
  fr: [
    "petits pois",
    "agrumes",
    "baies",
    "prison",
    "fonctionnaires",
    "décédé",
    "graphique",
  ],
  it: [
    "piselli",
    "agrumi",
    "bacche",
    "carcere",
    "prigione",
    "scrivania",
    "funzionari",
    "morto",
    "grafico",
  ],
  de: [
    "erbsen",
    "zitrus",
    "beeren",
    "gefängnis",
    "schreibtisch",
    "beamte",
    "gestorben",
    "diagramm",
    "befehl",
  ],
  pt: [
    "ervilha",
    "cítric",
    "bagas",
    "prisão",
    "cárcere",
    "escrivaninha",
    "funcionários",
    "morreu",
    "gráfico",
    "ordem",
  ],
  zh: [
    "豌豆",
    "青豆",
    "四季豆",
    "柑橘",
    "浆果",
    "监狱",
    "书桌",
    "办公桌",
    "官员",
    "死了",
    "图表",
    "命令",
  ],
};

/**
 * Textos revisados que se escriben igual que en español a propósito: cognados
 * del italiano y del portugués, y los términos ecuatorianos «Cédula» y «RUC».
 * No se avisan como copias.
 */
export const SAME_ON_PURPOSE: Readonly<Record<string, readonly string[]>> = {
  it: ["guided.types.domicilio.title", "guided.billing.id", "guided.where.domicilio"],
  pt: [
    "guided.steps.tipo",
    "guided.types.para_llevar.title",
    "guided.dish.separate",
    "guided.billing.final_consumer",
    "guided.next.confirm_order",
    "guided.next.confirm_reservation",
  ],
};

/** Sin tildes y en minúsculas, para comparar palabras. */
export function fold(text: string): string {
  return text.normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase();
}

/** ¿El texto contiene la palabra? En chino basta con que aparezca; en los demás, como palabra. */
function containsTerm(text: string, term: string, locale: string): boolean {
  const t = fold(text);
  const w = fold(term);
  if (locale === "zh") return t.includes(w);
  const escaped = w.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  return new RegExp(`(^|[^\\p{L}])${escaped}`, "u").test(t);
}

/**
 * El glosario de alérgenos sale de las claves `allergens.*` ya revisadas en
 * 8.5 (una sola fuente): si el español nombra un alérgeno, la traducción
 * tiene que nombrarlo igual que la carta.
 */
export function allergenGlossary(
  esAllergens: Readonly<Record<string, string>>,
  targetAllergens: Readonly<Record<string, string>>
): GlossaryTerm[] {
  return Object.entries(esAllergens)
    .filter(([key]) => typeof targetAllergens[key] === "string")
    .map(([key, es]) => ({ es, target: targetAllergens[key] }));
}

/**
 * ¿El español nombra el término? Como palabra entera, con o sin plural
 * («huevo», «huevos»): «facturación» no nombra «Factura» ni «cerrarlo»,
 * «Cerrar» (B7.5).
 */
function namesTerm(source: string, term: string): boolean {
  const escaped = fold(term).replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  return new RegExp(`(^|[^\\p{L}])${escaped}(e?s)?(?![\\p{L}])`, "u").test(fold(source));
}

/** Lo que se le quita a una palabra para su raíz: la última letra, si tiene al menos 5. */
const STEM_MIN_LETTERS = 5;

/**
 * ¿La traducción dice el término? Cada palabra por su raíz, al comienzo de
 * una palabra: así valen el singular y el plural («piatto», «piatti»;
 * «prenotazione», «prenotazioni») y una palabra que empieza con el término.
 */
function glossaryMatch(text: string, target: string, locale: string): boolean {
  if (locale === "zh") return containsTerm(text, target, locale);
  const words = fold(target).match(/\p{L}+/gu) ?? [];
  // La raíz de una palabra larga, o el singular de una corta en plural («œufs» → «œuf»).
  const stem = (w: string) =>
    w.length >= STEM_MIN_LETTERS ? w.slice(0, -1) : w.replace(/(?<=\p{L}{2})s$/u, "");
  return words.length > 0 && words.every((w) => containsTerm(text, stem(w), locale));
}

export interface ReviewInput {
  key: string;
  locale: string;
  /** El español (la fuente). */
  source: string;
  /** El inglés, revisado a mano: una traducción igual a él suele ser una copia sin traducir. */
  english: string;
  translated: string;
  glossary: readonly GlossaryTerm[];
  /** Claves que se dejan igual a propósito (la marca, los nombres propios). */
  keep?: ReadonlySet<string>;
  /**
   * Con true (lo que acaba de traducir la máquina), cualquier copia se avisa.
   * Con false (textos ya revisados), solo las de dos palabras o más: «Total»
   * o «Normal» pueden escribirse igual en dos idiomas.
   */
  strictCopy?: boolean;
}

/** Revisa una traducción; devuelve lo que hay que mirar (vacío si nada). */
export function reviewTranslation(input: ReviewInput): ReviewFinding[] {
  const { key, locale, source, english, translated, glossary } = input;
  const findings: ReviewFinding[] = [];
  const add = (issue: ReviewIssue, detail: string) =>
    findings.push({ key, issue, detail });
  if (!sameMarkers(source, translated))
    add("markers", "las {variables} o las <etiquetas> no son las del español");
  else if (/'(?=[{<])/.test(translated) && !/'(?=[{<])/.test(source))
    add(
      "markers",
      "un apóstrofo recto antes de una {variable} o <etiqueta> la rompe: va ’"
    );
  const kept =
    (input.keep?.has(key) ?? false) || (SAME_ON_PURPOSE[locale]?.includes(key) ?? false);
  const words = source.replace(/\{[^}]*\}/g, " ").match(/\p{L}+/gu) ?? [];
  const hasLetters =
    words.length > 0 && ((input.strictCopy ?? true) || words.length >= 2);
  if (
    !kept &&
    hasLetters &&
    translated.trim() === source.trim() &&
    fold(source) !== fold(english)
  )
    add("copy", "quedó en español");
  else if (
    !kept &&
    hasLetters &&
    translated.trim() === english.trim() &&
    fold(english) !== fold(source)
  )
    add("copy", "quedó en inglés");
  if (looksGarbled(source, translated))
    add("garbled", "repite trozos o creció demasiado");
  for (const word of BLACKLIST[locale] ?? []) {
    if (containsTerm(translated, word, locale)) add("blacklist", `dice «${word}»`);
  }
  for (const term of glossary) {
    if (namesTerm(source, term.es) && !glossaryMatch(translated, term.target, locale))
      add("glossary", `el español nombra «${term.es}» y no aparece «${term.target}»`);
  }
  return findings;
}

/** Un texto de un idioma para comparar con los demás: su clave, su español, su traducción y si ya se revisó. */
export interface ConsistencyEntry {
  key: string;
  source: string;
  translated: string;
  reviewed: boolean;
}

/**
 * B7.5: lo nuevo que se tradujo distinto de lo ya revisado con el mismo
 * español («Cerrar» revisado como «Fermer» y traducido de nuevo como
 * «Clôturer»). Si lo revisado ya se traduce de dos formas, el contexto
 * manda y no se avisa.
 */
export function inconsistencies(entries: readonly ConsistencyEntry[]): ReviewFinding[] {
  const reviewed = new Map<string, { key: string; translated: string }[]>();
  for (const e of entries) {
    const source = e.source.trim();
    if (!e.reviewed || !source || !e.translated.trim()) continue;
    reviewed.set(source, [
      ...(reviewed.get(source) ?? []),
      { key: e.key, translated: e.translated.trim() },
    ]);
  }
  return entries.flatMap((e) => {
    const known = e.reviewed ? undefined : reviewed.get(e.source.trim());
    if (!known || !e.translated.trim()) return [];
    const forms = new Set(known.map((k) => k.translated));
    if (forms.size !== 1 || forms.has(e.translated.trim())) return [];
    return [
      {
        key: e.key,
        issue: "inconsistent" as const,
        detail: `«${e.source.trim()}» ya se revisó como «${known[0].translated}» (${known[0].key})`,
      },
    ];
  });
}
