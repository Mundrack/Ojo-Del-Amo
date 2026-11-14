/**
 * El motor de las reglas del vigilante normativo (G08): aplica la tabla de
 * `legal-watch-rules-table.ts` a un documento entero (las páginas unidas, así
 * el valor y el año se encuentran aunque el artículo siga en otra página).
 *   · Un documento del Registro Oficial trae varias normas: se parte por sus
 *     encabezados (un número de norma seguido de «CONSIDERANDO»), y cada
 *     norma toma su número del encabezado, no de una norma que cita.
 *   · Dentro de una norma manda la parte resolutiva (ACUERDA, RESUELVE,
 *     DECRETA): el primer hallazgo de los considerandos suele citar el valor
 *     viejo.
 *   · «Pasa de US$ 482,00 a US$ 495,00»: el valor sugerido es el nuevo.
 * El valor sugerido nunca es vinculante: el desarrollador lo teclea igual.
 */
import {
  excerptAround,
  findNorms,
  normalizeText,
  parseMoneyEc,
  type Severity,
} from "./legal-watch-pure.ts";
import { MONEY, RULES, SUMMARY_WORDS, type Rule } from "./legal-watch-rules-table.ts";

/** Qué tan juntas deben estar las palabras de una regla (caracteres). */
const NEAR = 1500;
/** Qué tan cerca del ancla se busca el valor sugerido (caracteres). */
const VALUE_NEAR = 700;
/** Hasta dónde se busca «CONSIDERANDO» después del número de un encabezado. */
const HEADING_WINDOW = 400;
/** Cuánto texto antes de un número de norma dice si es una cita. */
const CITATION_WINDOW = 60;

const CITATION =
  /\b(?:MEDIANTE|SEGUN|CONFORME|PUBLICAD[OA]|EXPEDID[OA]|REFORMAD[OA]|DEROGAD[OA]|CITAD[OA]|DISPUESTO|ESTABLECIDO|EL ACUERDO|LA RESOLUCION|EL DECRETO|DEL ACUERDO|DE LA RESOLUCION|DEL DECRETO)\b/;
const RESOLUTIVE = /\b(?:ACUERDA|RESUELVE|DECRETA|EXPIDE)\b/;
/** «De US$ 482,00 a US$ 495,00»: el segundo es el nuevo. */
const FROM_TO =
  /(?:DE|DESDE)\s+(?:US\$|USD)\s*\d[\d.,]*\s+(?:A|HASTA)\s+(?:US\$|USD)\s*(\d{1,3}(?:\.\d{3})*,\d{2})/;
const STRONG_YEAR =
  /(?:PARA EL ANO|A PARTIR DEL 1 DE ENERO DE|EJERCICIO FISCAL|PERIODO FISCAL) (20\d{2})\b/;
const ANY_YEAR =
  /(?:(?:PARA EL ANO|A PARTIR DEL 1 DE ENERO DE|EJERCICIO FISCAL|PERIODO FISCAL|ENERO DE) |\bEN (?:ENERO|FEBRERO|MARZO|ABRIL|MAYO|JUNIO|JULIO|AGOSTO|SEPTIEMBRE|SETIEMBRE|OCTUBRE|NOVIEMBRE|DICIEMBRE),? (?:DE )?)(20\d{2})\b/;
const MONTHS = [
  "ENERO",
  "FEBRERO",
  "MARZO",
  "ABRIL",
  "MAYO",
  "JUNIO",
  "JULIO",
  "AGOSTO",
  "SEPTIEMBRE",
  "OCTUBRE",
  "NOVIEMBRE",
  "DICIEMBRE",
];
/** Una fecha escrita en una norma: «2 de noviembre de 2026» (setiembre también). */
const DATE_WORDS =
  /\b(\d{1,2}) DE (ENERO|FEBRERO|MARZO|ABRIL|MAYO|JUNIO|JULIO|AGOSTO|SEPTIEMBRE|SETIEMBRE|OCTUBRE|NOVIEMBRE|DICIEMBRE) (?:DE|DEL) (20\d{2})\b/g;
/** Cuánto texto antes del ancla se mira para descartarla (anchorNot). */
const ANCHOR_LOOKBACK = 50;

/** Lo que una regla encontró en un documento. */
export interface RuleCandidate {
  rule_id: string;
  kind: Rule["kind"];
  topic: string;
  severity: Severity;
  /** Las claves de G07 que podrían cambiar. */
  keys: string[];
  /** La clave a la que se refiere el valor sugerido. */
  suggested_key: string | null;
  /** El ámbito de las claves (EC, o EC-insular para el IPCEG). */
  scope: string;
  norm_number: string | null;
  title: string;
  target_year: number | null;
  suggested_value: number | null;
  suggested_applies_from: string | null;
  /** El valor es provisional (por ejemplo, la canasta CFB frente a la CFBC). */
  provisional: boolean;
  evidence_page: number;
  evidence_excerpt: string;
}

/** Una norma dentro del documento: dónde empieza y termina, su número y su parte resolutiva. */
interface Segment {
  start: number;
  end: number;
  norm: string | null;
  resolutive: number | null;
}

/** ¿El sumario (página 1 de un Registro Oficial) nombra algo que se vigila? */
export function summaryIsRelevant(firstPage: string): boolean {
  return SUMMARY_WORDS.test(normalizeText(firstPage));
}

/** Las posiciones de un patrón en el texto. */
function positions(text: string, re: RegExp): number[] {
  const g = new RegExp(re.source, "g");
  return [...text.matchAll(g)].map((m) => m.index ?? 0);
}

/** La primera posición de un patrón entre dos posiciones, o null. */
function firstBetween(text: string, re: RegExp, from: number, to: number): number | null {
  const m = re.exec(text.slice(from, to));
  return m ? from + m.index : null;
}

/** ¿El texto antes de esa posición dice que el número es una cita? */
function isCitation(text: string, at: number): boolean {
  return CITATION.test(text.slice(Math.max(0, at - CITATION_WINDOW), at));
}

/** Las normas del documento por sus encabezados (o una sola, si no hay). */
function segments(text: string): Segment[] {
  const heads = findNorms(text).filter(
    (n) =>
      /\bCONSIDERANDO\b/.test(text.slice(n.index, n.index + HEADING_WINDOW)) &&
      !isCitation(text, n.index)
  );
  if (heads.length === 0)
    return [
      {
        start: 0,
        end: text.length,
        norm: null,
        resolutive: firstBetween(text, RESOLUTIVE, 0, text.length),
      },
    ];
  return heads.map((h, i) => {
    const end = heads[i + 1]?.index ?? text.length;
    return {
      start: h.index,
      end,
      norm: h.norm,
      resolutive: firstBetween(text, RESOLUTIVE, h.index, end),
    };
  });
}

/** El valor sugerido después del ancla (el nuevo, si dice «de X a Y»). */
function valueAfter(text: string, at: number, rule: Rule): number | null {
  if (!rule.value) return null;
  const window = text.slice(at, at + VALUE_NEAR + 300);
  if (rule.value === MONEY) {
    const change = FROM_TO.exec(window);
    if (change) return parseMoneyEc(change[1]);
  }
  const m = rule.value.exec(window);
  if (!m) return null;
  if (rule.valueNot?.test(window.slice(0, m.index))) return null;
  return parseMoneyEc(m[1]);
}

/**
 * El año al que se refiere la norma: el más cercano al ancla dentro de su
 * norma (el del artículo, no el de un considerando que cita el año anterior).
 */
function yearNear(text: string, at: number, seg: Segment): number | null {
  const from = Math.max(seg.start, at - NEAR);
  const slice = text.slice(from, Math.min(seg.end, at + NEAR));
  let best: { year: number; distance: number } | null = null;
  for (const re of [STRONG_YEAR, ANY_YEAR]) {
    for (const m of slice.matchAll(new RegExp(re.source, "g"))) {
      const distance = Math.abs(from + (m.index ?? 0) - at);
      if (!best || distance < best.distance) best = { year: Number(m[1]), distance };
    }
    if (best) return best.year;
  }
  return null;
}

/**
 * La fecha concreta más temprana que nombra la norma cerca del hallazgo (un
 * feriado que se traslada rige ese día, no el 1 de enero), como AAAA-MM-DD.
 */
function earliestDate(text: string, at: number, seg: Segment): string | null {
  const slice = text.slice(Math.max(seg.start, at - NEAR), Math.min(seg.end, at + NEAR));
  const dates = [...slice.matchAll(DATE_WORDS)].map((m) => {
    const month = m[2] === "SETIEMBRE" ? 9 : MONTHS.indexOf(m[2]) + 1;
    return `${m[3]}-${String(month).padStart(2, "0")}-${m[1].padStart(2, "0")}`;
  });
  return dates.sort()[0] ?? null;
}

/** Sin encabezado: el último número de norma antes del hallazgo que no sea una cita. */
function fallbackNorm(text: string, at: number): string | null {
  return (
    findNorms(text.slice(0, at + VALUE_NEAR))
      .filter((n) => !isCitation(text, n.index))
      .at(-1)?.norm ?? null
  );
}

/** El ancla de una regla en una norma (la parte resolutiva primero) y su valor. */
function hitIn(
  text: string,
  seg: Segment,
  rule: Rule,
  restPositions: number[][]
): { at: number; value: number | null } | null {
  const anchors = positions(text, rule.all[0]).filter(
    (p) =>
      p >= seg.start &&
      p < seg.end &&
      !rule.anchorNot?.test(text.slice(Math.max(0, p - ANCHOR_LOOKBACK), p)) &&
      restPositions.every((list) => list.some((q) => Math.abs(q - p) <= NEAR))
  );
  if (anchors.length === 0) return null;
  const r = seg.resolutive;
  const ordered =
    r === null
      ? anchors
      : [...anchors.filter((p) => p >= r), ...anchors.filter((p) => p < r)];
  for (const at of ordered) {
    const value = valueAfter(text, at, rule);
    if (value !== null) return { at, value };
  }
  return rule.requireValue ? null : { at: ordered[0], value: null };
}

/** Lo que encuentran las reglas en un texto ya normalizado. */
function detectInText(text: string, pageOf: (at: number) => number): RuleCandidate[] {
  // Con encabezados, lo de antes de la primera norma (el sumario) queda fuera.
  const norms = segments(text);
  const out: RuleCandidate[] = [];
  const seen = new Set<string>();
  for (const rule of RULES) {
    const rest = rule.all.slice(1).map((re) => positions(text, re));
    for (const seg of norms) {
      const hit = hitIn(text, seg, rule, rest);
      if (!hit) continue;
      const norm = seg.norm ?? fallbackNorm(text, hit.at);
      const dated = rule.dated ? earliestDate(text, hit.at, seg) : null;
      const year = dated ? Number(dated.slice(0, 4)) : yearNear(text, hit.at, seg);
      const key = `${rule.id}:${norm ?? ""}:${year ?? ""}`;
      if (seen.has(key)) continue;
      seen.add(key);
      out.push({
        rule_id: rule.id,
        kind: rule.kind,
        topic: rule.topic,
        severity: rule.severity,
        keys: [...rule.keys],
        suggested_key: rule.valueKey ?? rule.keys[0] ?? null,
        scope: rule.scope ?? "EC",
        norm_number: norm,
        title: rule.title,
        target_year: year,
        suggested_value: hit.value,
        suggested_applies_from:
          dated ?? (year && rule.kind === "new_norm" ? `${year}-01-01` : null),
        provisional: rule.provisional === true,
        evidence_page: pageOf(hit.at),
        evidence_excerpt: excerptAround(text, hit.at),
      });
    }
  }
  return out;
}

/**
 * Lo que encuentra cada regla en una página suelta (texto crudo). El
 * vigilante usa `detectInDocument`; esta es la puerta de las pruebas a
 * `detectInText`, que es privada.
 *
 * @internal D107.4: la usan las pruebas; `knip --production` no la cuenta.
 */
export function detectOnPage(raw: string, page: number): RuleCandidate[] {
  return detectInText(normalizeText(raw), () => page);
}

/**
 * Lo que encuentran las reglas en un documento (una página por elemento),
 * leído entero. Una regla cuenta una vez por norma y año.
 */
export function detectInDocument(pages: readonly string[]): RuleCandidate[] {
  const starts: number[] = [];
  let text = "";
  for (const p of pages) {
    starts.push(text.length);
    text += `${normalizeText(p)} `;
  }
  const pageOf = (at: number) => {
    let i = 0;
    while (i + 1 < starts.length && starts[i + 1] <= at) i++;
    return i + 1;
  };
  return detectInText(text, pageOf);
}

/** La inflación anual de un boletín del IPC del INEC (en %), si la dice. */
export function extractIpcAnnual(raw: string): number | null {
  const m =
    /(?:INFLACION ANUAL|VARIACION ANUAL(?: DE PRECIOS| DEL IPC)?)[\s\S]{0,200}?(-?\d{1,2},\d{1,4})\s?%/.exec(
      normalizeText(raw)
    );
  return m ? Number(m[1].replace(",", ".")) : null;
}
