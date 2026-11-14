/**
 * Cómo se lee cada fuente oficial del vigilante (G08;
 * vigilancia-normativa.md §3): el RSS del Registro Oficial, la API de
 * archivos del ministerio, el número de la última resolución del IESS, los
 * enlaces de una página del SRI, el catastro de resoluciones (xlsx) y el
 * boletín mensual del INEC. Todo es texto que llega de afuera: se lee con
 * expresiones acotadas, nunca se ejecuta.
 */

/** Los hosts oficiales que se pueden descargar (y a los que se puede redirigir). */
const ALLOWED_HOSTS: readonly string[] = [
  "www.registroficial.gob.ec",
  "esacc.corteconstitucional.gob.ec",
  "www.sri.gob.ec",
  "www.trabajo.gob.ec",
  "app.iess.gob.ec",
  "www.iess.gob.ec",
  "iess.gob.ec",
  "www.ecuadorencifras.gob.ec",
];

/** ¿Se puede descargar esta dirección? (https y un host oficial). */
export function isAllowedUrl(raw: string): boolean {
  try {
    const u = new URL(raw);
    return u.protocol === "https:" && ALLOWED_HOSTS.includes(u.hostname);
  } catch {
    return false;
  }
}

/** Un elemento de un RSS. */
export interface FeedItem {
  guid: string;
  link: string;
  title: string;
  pubDate: string;
}

/** El texto de una etiqueta XML (sin CDATA ni entidades básicas). */
function tag(xml: string, name: string): string {
  const m = new RegExp(`<${name}[^>]*>([\\s\\S]*?)</${name}>`).exec(xml);
  return decodeEntities((m?.[1] ?? "").replace(/^<!\[CDATA\[|\]\]>$/g, "").trim());
}

/** Las entidades HTML más comunes. */
function decodeEntities(s: string): string {
  return s
    .replace(/&#(\d+);/g, (_, n) => String.fromCodePoint(Number(n)))
    .replace(/&quot;/g, '"')
    .replace(/&#039;|&apos;/g, "'")
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">")
    .replace(/&amp;/g, "&");
}

/** Los elementos de un RSS (guid, enlace, título y fecha). */
export function parseRss(xml: string): FeedItem[] {
  return [...xml.matchAll(/<item\b[\s\S]*?<\/item>/g)].map((m) => {
    const item = m[0];
    const link = tag(item, "link");
    return {
      guid: tag(item, "guid") || link,
      link,
      title: tag(item, "title"),
      pubDate: tag(item, "pubDate"),
    };
  });
}

/** Un archivo de la biblioteca del ministerio (WordPress). */
export interface MediaItem {
  id: number;
  title: string;
  date: string;
  source_url: string;
}

/** La respuesta de /wp-json/wp/v2/media (lo que no tiene la forma, se descarta). */
export function parseWpMedia(json: string): MediaItem[] {
  let data: unknown;
  try {
    data = JSON.parse(json);
  } catch {
    return [];
  }
  if (!Array.isArray(data)) return [];
  return data.flatMap((d) => {
    const o = d as {
      id?: unknown;
      title?: { rendered?: unknown };
      date?: unknown;
      source_url?: unknown;
    };
    if (typeof o.id !== "number" || typeof o.source_url !== "string") return [];
    return [
      {
        id: o.id,
        title: decodeEntities(String(o.title?.rendered ?? "")),
        date: String(o.date ?? ""),
        source_url: o.source_url,
      },
    ];
  });
}

/** El número de la resolución C.D. más alta de la página del IESS. */
export function parseIessMaxCd(html: string): number | null {
  const all = [...html.matchAll(/C\.\s?D\.\s*(?:N[O°º]?\.?\s*)?(\d{2,4})\b/gi)].map((m) =>
    Number(m[1])
  );
  return all.length ? Math.max(...all) : null;
}

/** Los enlaces de una página cuyo texto o dirección cumple un patrón. */
export function findLinks(
  html: string,
  pattern: RegExp
): { href: string; text: string }[] {
  return [...html.matchAll(/<a\b[^>]*href="([^"]+)"[^>]*>([\s\S]*?)<\/a>/gi)]
    .map((m) => ({
      href: decodeEntities(m[1]),
      text: decodeEntities(m[2].replace(/<[^>]+>/g, "")).trim(),
    }))
    .filter((l) => pattern.test(l.text) || pattern.test(l.href));
}

/**
 * El catastro de resoluciones del SRI (xl/sharedStrings.xml del xlsx): los
 * números NAC- que trae y la «Fecha de envío» de su cabecera.
 */
export function parseSharedStrings(xml: string): {
  norms: string[];
  sentOn: string | null;
} {
  const texts = [...xml.matchAll(/<t[^>]*>([\s\S]*?)<\/t>/g)].map((m) =>
    decodeEntities(m[1])
  );
  const norms = new Set<string>();
  for (const t of texts)
    for (const n of t.matchAll(/\bNAC-[A-Z]{4,10}\d{2}-\d{8}\b/g)) norms.add(n[0]);
  const sent = texts
    .map((t) => /Fecha de env[ií]o:\s*(\d{4}-\d{2}-\d{2})/i.exec(t)?.[1])
    .find(Boolean);
  return { norms: [...norms].sort(), sentOn: sent ?? null };
}

/** Los meses en español, como los usa el INEC en sus carpetas. */
const MONTHS_ES = [
  "enero",
  "febrero",
  "marzo",
  "abril",
  "mayo",
  "junio",
  "julio",
  "agosto",
  "septiembre",
  "octubre",
  "noviembre",
  "diciembre",
];

/** La dirección del boletín técnico del IPC de un mes (patrón confirmado). */
export function inecBulletinUrl(year: number, month: number): string {
  const mm = String(month).padStart(2, "0");
  return `https://www.ecuadorencifras.gob.ec/documentos/web-inec/Inflacion/${year}/${MONTHS_ES[month - 1]}/BOLETIN_TECNICO_IPC_${year}_${mm}.pdf`;
}
