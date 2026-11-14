// Cómo se revisa cada fuente del vigilante (G08; vigilancia-normativa.md §3).
// Cada revisión devuelve lo que se guarda de la fuente (la foto, para
// source_result), las detecciones y los documentos que las respaldan (para
// la copia privada). Lo nuevo se compara con lo que se vio la última vez, y
// solo se da por visto lo que de verdad se leyó: una edición o un PDF que no
// bajó se reintenta en las corridas siguientes y, si sigue sin leerse, se
// avisa como documento ilegible (y se aparta, para no trabar la fuente).
import { createHash } from "node:crypto";
import { canonicalItems, ecuadorDate, newItems } from "../../lib/legal-watch-pure.ts";
import {
  detectInDocument,
  extractIpcAnnual,
  summaryIsRelevant,
} from "../../lib/legal-watch-rules.ts";
import {
  findLinks,
  inecBulletinUrl,
  parseIessMaxCd,
  parseRss,
  parseSharedStrings,
  parseWpMedia,
} from "../../lib/legal-watch-sources-pure.ts";
import { CAPS } from "./fetch.mjs";
import { isPdf, pdfPages, xlsxSharedStrings } from "./pdf.mjs";

/** Cuántos elementos nuevos se abren por fuente en una corrida (el resto, la próxima). */
const MAX_NEW_PER_SOURCE = 12;
/** Cuántos PDF se abren por edición del Registro Oficial. */
const MAX_PDF_PER_EDITION = 4;
/** Cuántas corridas se reintenta un documento antes de avisar que no se lee. */
const MAX_ATTEMPTS = 3;
/** Lo más que se manda de una lista (el tope de legal_watch_source_result). */
const MAX_ITEMS = 2000;
const MAX_ITEM_CHARS = 300;
/** Meses en que una resolución nueva del SRI puede traer la tabla del IR. */
const IR_MONTHS = new Set([11, 12, 1]);
/** Páginas del RSS del Registro Oficial que se leen para empalmar con lo ya visto. */
const MAX_FEED_PAGES = 4;
/** Cuántas resoluciones C.D. nuevas del IESS se nombran por corrida. */
const MAX_NEW_CD = 10;

/** SHA-256 en hexadecimal de bytes o de texto. */
export const sha256 = (data) => createHash("sha256").update(data).digest("hex");

/** Lo que se guarda de una revisión que salió bien. */
const okResult = (src, status, items, extra = {}) => {
  const kept = items.slice(0, MAX_ITEMS).map((i) => String(i).slice(0, MAX_ITEM_CHARS));
  return {
    source_id: src.id,
    ok: true,
    http_status: status,
    sha256: extra.sha ?? sha256(canonicalItems(kept)),
    item_ids: kept,
    item_count: extra.count ?? kept.length,
    extracted: extra.extracted ?? {},
    byte_size: extra.byteSize ?? 0,
    unreadable: extra.unreadable ?? [],
  };
};

/** Las detecciones de un documento, listas para record (con su evidencia). */
function documentItems(src, pages, bytes, url, publishedOn) {
  const sha = sha256(bytes);
  return detectInDocument(pages).map((c) => ({
    ...c,
    suspected_keys: c.keys,
    source_id: src.id,
    sources: [src.id],
    evidence_url: url,
    evidence_sha256: sha,
    published_on: publishedOn ?? null,
  }));
}

/**
 * Baja un PDF y saca sus detecciones (y el documento, si hubo alguna).
 * Devuelve `failed` con el motivo si no se pudo leer (no lanza: un PDF malo
 * no tumba la fuente entera).
 */
async function scanPdf(
  ctx,
  src,
  url,
  { publishedOn, summaryFilter = false, layout = true } = {}
) {
  try {
    const res = await ctx.get(url, { cap: CAPS.pdf });
    if (res.status !== 200) return { items: [], docs: [], failed: `HTTP ${res.status}` };
    if (!isPdf(res.bytes)) return { items: [], docs: [], failed: "no es un PDF" };
    // El sumario primero (sin OCR): si no nombra nada que se vigile, no se lee el resto.
    if (summaryFilter) {
      const first = await pdfPages(res.bytes, { firstPageOnly: true, ocr: false });
      if (first[0]?.trim() && !summaryIsRelevant(first[0]))
        return { items: [], docs: [] };
    }
    const pages = await pdfPages(res.bytes, { layout });
    if (summaryFilter && !summaryIsRelevant(pages[0] ?? ""))
      return { items: [], docs: [] };
    const items = documentItems(src, pages, res.bytes, url, publishedOn);
    return {
      items,
      docs: items.length ? [{ source_id: src.id, bytes: res.bytes, ext: "pdf" }] : [],
    };
  } catch (e) {
    return { items: [], docs: [], failed: String(e.message ?? e).slice(0, 200) };
  }
}

/**
 * Lo que quedó de una revisión con reintentos: los ids ya leídos (o
 * apartados), los pendientes con sus intentos y los ilegibles que se avisan.
 */
function settle(src, feedIds, outcome) {
  const before = new Set(src.last_item_ids ?? []);
  const pending = { ...(src.last_extracted?.pending ?? {}) };
  const unreadable = [];
  for (const [id, info] of Object.entries(outcome.failed)) {
    const n = (Number(pending[id]) || 0) + 1;
    if (n >= MAX_ATTEMPTS) {
      unreadable.push({ url: info.url, error: `${info.error} (${n} intentos)` });
      outcome.read.add(id);
      delete pending[id];
    } else pending[id] = n;
  }
  for (const id of outcome.read) delete pending[id];
  const seen = feedIds.filter((id) => before.has(id) || outcome.read.has(id));
  for (const id of Object.keys(pending)) if (!feedIds.includes(id)) delete pending[id];
  return { seen, pending, unreadable };
}

/**
 * El RSS del Registro Oficial y, si ya no empalma con lo visto (salieron más
 * ediciones de las que trae), sus páginas siguientes. Si aun así no empalma,
 * se avisa: puede faltar alguna edición.
 */
async function registroFeed(ctx, src) {
  const res = await ctx.get(src.url);
  if (res.status !== 200) throw new Error(`HTTP ${res.status}`);
  const feed = parseRss(res.text());
  const before = new Set(src.last_item_ids ?? []);
  const joins = () => before.size === 0 || feed.some((i) => before.has(i.guid));
  for (let page = 2; page <= MAX_FEED_PAGES && !joins(); page++) {
    const more = await ctx.get(`${src.url}?paged=${page}`);
    if (more.status !== 200) break;
    const items = parseRss(more.text()).filter(
      (i) => !feed.some((f) => f.guid === i.guid)
    );
    if (items.length === 0) break;
    feed.push(...items);
  }
  const gap = joins()
    ? []
    : [
        {
          url: src.url,
          error:
            "El RSS no empalma con lo ya visto: puede faltar alguna edición; revisa el listado de suplementos.",
        },
      ];
  return { status: res.status, feed, gap };
}

/** El RSS del Registro Oficial: cada edición nueva, su sumario y sus PDF. */
async function registroOficial(ctx, src) {
  const { status, feed, gap } = await registroFeed(ctx, src);
  const ids = feed.map((i) => i.guid);
  const fresh = ctx.forzar ? ids : newItems(ids, src.last_item_ids ?? []);
  const out = { items: [], docs: [] };
  const outcome = { read: new Set(), failed: {} };
  for (const item of feed
    .filter((i) => fresh.includes(i.guid))
    .slice(0, MAX_NEW_PER_SOURCE)) {
    const edition = await ctx.get(item.link);
    if (edition.status !== 200) {
      outcome.failed[item.guid] = { url: item.link, error: `HTTP ${edition.status}` };
      continue;
    }
    const pdfs = findLinks(edition.text(), /10_DWL_FL/).slice(0, MAX_PDF_PER_EDITION);
    if (pdfs.length === 0) {
      outcome.failed[item.guid] = {
        url: item.link,
        error: "la edición no enlaza ningún PDF",
      };
      continue;
    }
    const published = item.pubDate ? ecuadorDate(item.pubDate) : null;
    let bad = null;
    for (const link of pdfs) {
      const r = await scanPdf(ctx, src, link.href, {
        publishedOn: published,
        summaryFilter: true,
      });
      out.items.push(...r.items);
      out.docs.push(...r.docs);
      if (r.failed) bad = { url: link.href, error: r.failed };
    }
    if (bad) outcome.failed[item.guid] = bad;
    else outcome.read.add(item.guid);
  }
  const { seen, pending, unreadable } = settle(src, ids, outcome);
  return {
    result: okResult(src, status, seen, {
      count: ids.length,
      extracted: { pending },
      unreadable: [...gap, ...unreadable],
    }),
    ...out,
  };
}

/** Los archivos nuevos del ministerio (WordPress) o sus acuerdos: los PDF se leen. */
async function ministerioPdfs(ctx, src, list) {
  const ids = list.map((m) => m.id);
  // La primera vez solo se toma la línea base; con --forzar, todo de nuevo.
  const fresh = ctx.forzar
    ? ids
    : src.last_hash
      ? newItems(ids, src.last_item_ids ?? [])
      : [];
  const out = { items: [], docs: [] };
  const outcome = { read: new Set(src.last_hash ? [] : ids), failed: {} };
  for (const m of list.filter((x) => fresh.includes(x.id)).slice(0, MAX_NEW_PER_SOURCE)) {
    if (
      !/\.pdf(\?|$)/i.test(m.url) ||
      !/acuerdo|salario|sectorial|MTDH|MDT/i.test(m.title)
    ) {
      outcome.read.add(m.id);
      continue;
    }
    const r = await scanPdf(ctx, src, m.url, { publishedOn: m.date || null });
    out.items.push(...r.items);
    out.docs.push(...r.docs);
    if (r.failed) outcome.failed[m.id] = { url: m.url, error: r.failed };
    else outcome.read.add(m.id);
  }
  const { seen, pending, unreadable } = settle(src, ids, outcome);
  return { seen, pending, unreadable, ...out, count: ids.length };
}

/** Los archivos nuevos del ministerio (WordPress JSON). */
async function ministerioMedia(ctx, src) {
  const res = await ctx.get(src.url);
  if (res.status !== 200) throw new Error(`HTTP ${res.status}`);
  const media = parseWpMedia(res.text()).map((m) => ({
    id: String(m.id),
    url: m.source_url,
    title: m.title,
    date: m.date.slice(0, 10),
  }));
  const r = await ministerioPdfs(ctx, src, media);
  return {
    result: okResult(src, res.status, r.seen, {
      count: r.count,
      extracted: { pending: r.pending },
      unreadable: r.unreadable,
    }),
    items: r.items,
    docs: r.docs,
  };
}

/** Las resoluciones NAC nuevas del catastro del SRI (de noviembre a enero, una detección media). */
function catastroItems(src, fresh, today) {
  const month = Number(today.slice(5, 7));
  if (!IR_MONTHS.has(month)) return [];
  return fresh
    .filter((n) => /^NAC-DGERCGC\d{2}-\d{8}$/.test(n))
    .map((n) => ({
      kind: "new_norm",
      severity: "medium",
      topic: "ir",
      title: `Resolución nueva del SRI en el catastro: ${n} (¿la tabla del IR?)`,
      norm_number: n,
      rule_id: "sri_catastro",
      source_id: src.id,
      evidence_url: src.url,
    }));
}

/** Un índice HTML: sus enlaces a documentos (por su texto: el SRI cambia las direcciones). */
async function htmlIndex(ctx, src) {
  const res = await ctx.get(src.url);
  if (res.status !== 200) throw new Error(`HTTP ${res.status}`);
  const html = res.text();
  const links = findLinks(html, /\.(pdf|xlsx|xls|xsd|zip)\b/i);
  if (src.id === "mtdh_acuerdos") {
    const list = links.map((l) => {
      const url = new URL(l.href, src.url).toString();
      return { id: url, url, title: `${l.text} ${url}`, date: null };
    });
    const r = await ministerioPdfs(ctx, src, list);
    return {
      result: okResult(src, res.status, r.seen, {
        count: r.count,
        extracted: { pending: r.pending },
        unreadable: r.unreadable,
      }),
      items: r.items,
      docs: r.docs,
    };
  }
  const ids = links.map((l) => (src.id.startsWith("sri_") ? l.text || l.href : l.href));
  // La primera vez solo se toma la línea base: lo que ya estaba no es nuevo.
  const baseline = ctx.forzar || !src.last_hash;
  const fresh = baseline ? [] : newItems(ids, src.last_item_ids ?? []);
  const items = [];
  if (src.id === "sri_formularios" || src.id === "sri_calendario") {
    for (const id of fresh.filter(
      (t) => src.id === "sri_calendario" || /RDEP|XSD|FICHA|ANEXO/i.test(t)
    )) {
      items.push({
        kind: "new_norm",
        severity: "medium",
        topic: src.id === "sri_calendario" ? "calendario_sri" : "rdep_formato",
        title: `Archivo nuevo en el SRI: ${id}`.slice(0, 200),
        rule_id: src.id,
        source_id: src.id,
        evidence_url: src.url,
      });
    }
  }
  let extracted = {};
  if (src.id === "sri_resoluciones") {
    const catastro = links.find((l) => /catastro regulatorio/i.test(l.text));
    if (catastro) {
      const x = await ctx.get(new URL(catastro.href, src.url).toString(), {
        cap: CAPS.xlsx,
      });
      if (x.status !== 200) throw new Error(`el catastro respondió HTTP ${x.status}`);
      const parsed = parseSharedStrings(
        ctx.fixture ? x.text() : await xlsxSharedStrings(x.bytes)
      );
      extracted = { sent_on: parsed.sentOn, norms: parsed.norms.length };
      if (!baseline)
        items.push(
          ...catastroItems(
            src,
            newItems(parsed.norms, src.last_item_ids ?? []),
            ctx.today
          )
        );
      ids.push(...parsed.norms);
    }
  }
  return { result: okResult(src, res.status, ids, { extracted }), items, docs: [] };
}

/** El número de la última resolución C.D. del IESS: si sube, hay una nueva. */
async function iessConsejo(ctx, src) {
  const res = await ctx.get(src.url);
  if (res.status !== 200) throw new Error(`HTTP ${res.status}`);
  const max = parseIessMaxCd(res.text());
  const ids = max ? [String(max)] : [];
  const before = Number(src.last_item_ids?.[0] ?? 0);
  const items = [];
  if (max && before && max > before) {
    for (let n = Math.max(before + 1, max - MAX_NEW_CD + 1); n <= max; n++) {
      items.push({
        kind: "new_norm",
        severity: "info",
        topic: "iess",
        title: `Resolución C.D. ${n} del Consejo Directivo del IESS`,
        norm_number: `CD-${n}`,
        rule_id: "iess_cd",
        source_id: src.id,
        evidence_url: src.url,
      });
    }
  }
  return { result: okResult(src, res.status, ids), items, docs: [] };
}

/** Un PDF que se vigila entero (la tabla de tasas del IESS): si cambia, se avisa. */
async function wholePdf(ctx, src) {
  const res = await ctx.get(src.url, { cap: CAPS.pdf });
  if (res.status !== 200) throw new Error(`HTTP ${res.status}`);
  if (!isPdf(res.bytes))
    throw new Error("no es un PDF (¿una página de error del sitio?)");
  const sha = sha256(res.bytes);
  const changed = src.last_hash && src.last_hash !== sha;
  const items = changed
    ? [
        {
          kind: "new_norm",
          severity: "high",
          topic: "iess",
          title: "La tabla de tasas de aportación del IESS cambió",
          suspected_keys: ["iess_personal_pct", "iess_employer_pct"],
          rule_id: "iess_tasas_pdf",
          source_id: src.id,
          evidence_url: src.url,
          evidence_sha256: sha,
          evidence_page: 1,
        },
      ]
    : [];
  return {
    result: okResult(src, res.status, [sha], { sha, byteSize: res.bytes.length }),
    items,
    docs: changed ? [{ source_id: src.id, bytes: res.bytes, ext: "pdf" }] : [],
  };
}

/**
 * El boletín del IPC del INEC de los dos meses anteriores (sale el 10.º día
 * hábil). Si no baja ninguno, la fuente falla (el del mes de antes ya tenía
 * que estar); si baja y no dice la inflación, se avisa que cambió de redacción.
 */
async function inecBoletin(ctx, src) {
  const [y, m] = ctx.today.split("-").map(Number);
  const out = { results: [], items: [], docs: [] };
  const statuses = [];
  for (const back of [1, 2]) {
    const d = new Date(Date.UTC(y, m - 1 - back, 1));
    const year = d.getUTCFullYear();
    const month = d.getUTCMonth() + 1;
    const url = inecBulletinUrl(year, month);
    const res = await ctx.get(url, { cap: CAPS.pdf });
    statuses.push(res.status);
    if (res.status !== 200) continue;
    const pages = await pdfPages(res.bytes, { layout: false });
    const period = `${year}-${String(month).padStart(2, "0")}`;
    const ipc = extractIpcAnnual(pages.join("\n"));
    out.results.push(
      okResult(src, 200, [period], {
        sha: sha256(res.bytes),
        byteSize: res.bytes.length,
        extracted: ipc === null ? { period } : { period, ipc_annual_pct: ipc },
        unreadable:
          ipc === null
            ? [
                {
                  url,
                  error: "el boletín no dice la inflación anual (¿cambió de redacción?)",
                },
              ]
            : [],
      })
    );
    // La canasta que usa el SRI es la de enero (vigilancia-normativa.md §2).
    if (month === 1) {
      const items = documentItems(src, pages, res.bytes, url, null);
      out.items.push(...items);
      if (items.length)
        out.docs.push({ source_id: src.id, bytes: res.bytes, ext: "pdf" });
    }
  }
  if (out.results.length === 0)
    throw new Error(`no se encontró el boletín del IPC (HTTP ${statuses.join(", ")})`);
  return out;
}

/**
 * Las noticias del SRI no tienen RSS: se prueba el número siguiente al último
 * visto (un 404 es lo normal sin noticias nuevas). Si el último visto tampoco
 * responde, el sitio está caído.
 */
const SRI_NEWS_SEED = 1330;
const SRI_NEWS_PROBES = 3;
async function sriNoticias(ctx, src) {
  let last = Number(src.last_item_ids?.[0] ?? SRI_NEWS_SEED);
  const known = await ctx.get(`${src.url}${last}`);
  if (known.status >= 500 || known.status === 429)
    throw new Error(`HTTP ${known.status}`);
  for (let k = 1; k <= SRI_NEWS_PROBES; k++) {
    const res = await ctx.get(`${src.url}${last + 1}`);
    if (res.status >= 500 || res.status === 429) throw new Error(`HTTP ${res.status}`);
    if (res.status !== 200 || !/<title>/i.test(res.text())) break;
    last += 1;
  }
  return { result: okResult(src, 200, [String(last)]), items: [], docs: [] };
}

/**
 * Un RSS de noticias (señal débil): la foto y, en las del INEC, una
 * detección si una noticia nueva habla del índice de Galápagos (IPCEG).
 */
async function weakFeed(ctx, src) {
  const res = await ctx.get(src.url);
  if (res.status !== 200) throw new Error(`HTTP ${res.status}`);
  const feed = parseRss(res.text());
  const ids = feed.map((i) => i.guid);
  const fresh = src.last_hash
    ? new Set(newItems(ids, src.last_item_ids ?? []))
    : new Set();
  const items =
    src.id === "inec_feed"
      ? feed
          .filter((i) => fresh.has(i.guid) && /IPCEG|GAL[AÁ]PAGOS/i.test(i.title))
          .map((i) => ({
            kind: "new_norm",
            severity: "medium",
            topic: "ipceg",
            title: `Noticia del INEC sobre el índice de Galápagos: ${i.title}`.slice(
              0,
              200
            ),
            suspected_keys: ["ipceg_index"],
            scope: "EC-insular",
            rule_id: "inec_ipceg",
            source_id: src.id,
            evidence_url: src.url,
          }))
      : [];
  return { result: okResult(src, res.status, ids), items, docs: [] };
}

/** Revisa una fuente según su tipo. */
export async function checkSource(ctx, src) {
  if (src.id === "ro_rss") return registroOficial(ctx, src);
  if (src.kind === "rss") return weakFeed(ctx, src);
  if (src.kind === "wp_media_json") return ministerioMedia(ctx, src);
  if (src.kind === "html_index") return htmlIndex(ctx, src);
  if (src.id === "iess_cd") return iessConsejo(ctx, src);
  if (src.id === "sri_noticias") return sriNoticias(ctx, src);
  if (src.kind === "pdf") return wholePdf(ctx, src);
  if (src.kind === "pdf_pattern") return inecBoletin(ctx, src);
  return { result: null, items: [], docs: [] };
}
