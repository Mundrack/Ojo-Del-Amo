// Lógica pura de `npm run sql:vigente` (docs/40 §2, mejora 1): encuentra en
// supabase/migrations la versión vigente de una función SQL, es decir, la
// última definición de cada firma que ningún `drop function` posterior
// borró, con los permisos y comentarios que siguen valiendo. Así se lee una
// función y no los 3,3 MB de migraciones. No lee archivos, para probarla en
// tests/unit/sql-vigente.test.ts; lo que lee el disco vive en
// scripts/sql-vigente.mjs.

const DOLLAR_TAG = /^\$(?:[A-Za-z_][A-Za-z0-9_]*)?\$/;
const IDENT_CHAR = /[A-Za-z0-9_$]/;
const NAME = String.raw`(?:"[^"]+"|[A-Za-z_][\w$]*)(?:\.(?:"[^"]+"|[A-Za-z_][\w$]*))?`;
const CREATE_RE = new RegExp(
  String.raw`^create\s+(?:or\s+replace\s+)?function\s+(${NAME})\s*\(`,
  "i"
);
const DROP_RE = /^drop\s+function\s+(?:if\s+exists\s+)?/i;
const PRIVILEGE_RE = /^(?:grant|revoke)\b[\s\S]*?\bon\s+function\s+/i;
const COMMENT_RE = /^comment\s+on\s+function\s+/i;
const ALTER_RE = /^alter\s+function\s+/i;
const NAME_AT_START = new RegExp(`^${NAME}`);
/** Tipos de varias palabras: sin nombre delante, el argumento empieza por ellos. */
const MULTIWORD_TYPE =
  /^(?:double\s+precision|character\s+varying|bit\s+varying|(?:timestamp|time)(?:\s*\(\s*\d+\s*\))?\s+with(?:out)?\s+time\s+zone)/i;
/** Alias que Postgres trata como el mismo tipo (la firma no cambia). */
const TYPE_ALIASES = new Map([
  ["int", "integer"],
  ["int4", "integer"],
  ["int8", "bigint"],
  ["int2", "smallint"],
  ["bool", "boolean"],
  ["float8", "double precision"],
  ["float4", "real"],
  ["decimal", "numeric"],
  ["varchar", "character varying"],
  ["char", "character"],
  ["timestamptz", "timestamp with time zone"],
  ["timestamp without time zone", "timestamp"],
  ["timetz", "time with time zone"],
  ["time without time zone", "time"],
]);

/** Índice justo después de la comilla que cierra la que abre en `start` ('' y "" son escapes). */
function endOfQuoted(text, start, backslashEscapes = false) {
  const quote = text[start];
  let i = start + 1;
  while (i < text.length) {
    if (backslashEscapes && text[i] === "\\") i += 2;
    else if (text[i] === quote && text[i + 1] === quote) i += 2;
    else if (text[i] === quote) return i + 1;
    else i++;
  }
  return text.length;
}

/** Índice justo después del comentario que empieza en `start` (de línea o de bloque, anidable), o -1. */
function endOfComment(text, start) {
  if (text.startsWith("--", start)) {
    const end = text.indexOf("\n", start);
    return end < 0 ? text.length : end;
  }
  if (!text.startsWith("/*", start)) return -1;
  let depth = 0;
  let i = start;
  while (i < text.length) {
    if (text.startsWith("/*", i)) {
      depth++;
      i += 2;
    } else if (text.startsWith("*/", i)) {
      depth--;
      i += 2;
      if (depth === 0) return i;
    } else i++;
  }
  return text.length;
}

/** Índice justo después de lo que empieza en `i` si es un literal o comentario; si no, -1. */
function skipLiteral(text, i) {
  const ch = text[i];
  const prev = text[i - 1] ?? " ";
  const comment = endOfComment(text, i);
  if (comment >= 0) return comment;
  if (ch === "'") {
    const escaped = /[Ee]/.test(prev) && !IDENT_CHAR.test(text[i - 2] ?? " ");
    return endOfQuoted(text, i, escaped);
  }
  if (ch === '"') return endOfQuoted(text, i);
  if (ch === "$" && !IDENT_CHAR.test(prev)) {
    const tag = DOLLAR_TAG.exec(text.slice(i, i + 64))?.[0];
    if (tag) {
      const end = text.indexOf(tag, i + tag.length);
      return end < 0 ? text.length : end + tag.length;
    }
  }
  return -1;
}

/**
 * Parte un archivo SQL en sentencias de primer nivel. Respeta comillas,
 * cuerpos `$tag$ … $tag$` y comentarios: un `;` dentro del cuerpo de una
 * función no corta la sentencia.
 * @param {string} sql
 * @returns {{ text: string, line: number }[]} cada sentencia, con su `;`, y la línea donde empieza
 */
export function splitStatements(sql) {
  const statements = [];
  let start = -1;
  let i = 0;
  while (i < sql.length) {
    const comment = endOfComment(sql, i);
    if (comment >= 0 && start < 0) {
      i = comment;
      continue;
    }
    if (start < 0 && /\s/.test(sql[i])) {
      i++;
      continue;
    }
    if (start < 0) start = i;
    if (sql[i] === ";") {
      statements.push({ start, end: i + 1 });
      start = -1;
      i++;
      continue;
    }
    const skipped = skipLiteral(sql, i);
    i = skipped >= 0 ? skipped : i + 1;
  }
  if (start >= 0) statements.push({ start, end: sql.length });
  let line = 1;
  let counted = 0;
  return statements.map(({ start: from, end }) => {
    for (; counted < from; counted++) if (sql[counted] === "\n") line++;
    return { text: sql.slice(from, end), line };
  });
}

/** Parte `text` por `separator` solo en el primer nivel (fuera de paréntesis y literales). */
function splitTopLevel(text, separator) {
  const parts = [];
  let depth = 0;
  let from = 0;
  let i = 0;
  while (i < text.length) {
    const skipped = skipLiteral(text, i);
    if (skipped >= 0) {
      i = skipped;
      continue;
    }
    if (text[i] === "(") depth++;
    else if (text[i] === ")") depth--;
    else if (depth === 0 && text[i] === separator) {
      parts.push(text.slice(from, i));
      from = i + 1;
    }
    i++;
  }
  parts.push(text.slice(from));
  return parts;
}

/** Contenido entre el `(` de `open` y su `)`, y el índice que sigue al `)`. */
function readParens(text, open) {
  let depth = 0;
  let i = open;
  while (i < text.length) {
    const skipped = skipLiteral(text, i);
    if (skipped >= 0) {
      i = skipped;
      continue;
    }
    if (text[i] === "(") depth++;
    else if (text[i] === ")" && --depth === 0)
      return { inner: text.slice(open + 1, i), end: i + 1 };
    i++;
  }
  return { inner: text.slice(open + 1), end: text.length };
}

/**
 * Nombre de una función con su esquema: `create_order` → `public.create_order`.
 * @param {string} raw
 */
export function normalizeName(raw) {
  const parts = raw.trim().match(/"[^"]+"|[^."]+/g) ?? [];
  const clean = parts.map((p) => (p.startsWith('"') ? p.slice(1, -1) : p.toLowerCase()));
  return clean.length === 1 ? `public.${clean[0]}` : clean.join(".");
}

/** Quita el valor por defecto (`default …` o `= …`) de un argumento. */
function stripDefault(raw) {
  const cut = splitTopLevel(raw, "=")[0];
  const match = /\sdefault\b/i.exec(cut);
  return match ? cut.slice(0, match.index) : cut;
}

/** Primer espacio fuera de paréntesis: separa el nombre del argumento de su tipo. */
function nameEnd(text) {
  let depth = 0;
  for (let i = 0; i < text.length; i++) {
    if (text[i] === "(") depth++;
    else if (text[i] === ")") depth--;
    else if (depth === 0 && /\s/.test(text[i])) return i;
  }
  return -1;
}

/** Tipo normalizado: sin largo ni precisión, en minúsculas, sin `public.` y con los alias resueltos. */
function normalizeType(text) {
  const plain = text
    .replace(/\s*\([^)]*\)/g, "")
    .replace(/\s+/g, " ")
    .trim()
    .toLowerCase()
    .replace(/^public\./, "");
  const arrays = /(\s*\[\s*\d*\s*\])+$/.exec(plain)?.[0] ?? "";
  const base = plain.slice(0, plain.length - arrays.length).trim();
  return (
    (TYPE_ALIASES.get(base) ?? base) + "[]".repeat((arrays.match(/\[/g) ?? []).length)
  );
}

/**
 * Tipo de un argumento tal como cuenta para la firma, o `null` si es OUT
 * (Postgres no lo usa para distinguir funciones).
 * @param {string} raw p. ej. `p_from timestamptz default now()`
 */
export function argType(raw) {
  let text = stripDefault(raw).trim();
  const mode = /^(in|out|inout|variadic)\s+/i.exec(text);
  if (mode) {
    if (mode[1].toLowerCase() === "out") return null;
    text = text.slice(mode[0].length);
  }
  const end = MULTIWORD_TYPE.test(text) ? -1 : nameEnd(text);
  return normalizeType(end > 0 ? text.slice(end) : text);
}

/** Firma de una función: `public.f(integer, text)`. */
function signatureKey(name, args) {
  const types = splitTopLevel(args, ",")
    .filter((a) => a.trim())
    .map(argType)
    .filter((t) => t !== null);
  return `${name}(${types.join(", ")})`;
}

/** Lee `nombre(args), nombre(args)…` desde `from`; sin paréntesis, la referencia vale para todas las firmas. */
function readFunctionRefs(text, from) {
  const refs = [];
  let rest = text.slice(from);
  for (;;) {
    const name = NAME_AT_START.exec(rest)?.[0];
    if (!name) break;
    const normalized = normalizeName(name);
    rest = rest.slice(name.length);
    const open = /^\s*\(/.exec(rest);
    if (open) {
      const { inner, end } = readParens(rest, open[0].length - 1);
      refs.push({ name: normalized, key: signatureKey(normalized, inner) });
      rest = rest.slice(end);
    } else refs.push({ name: normalized, key: null });
    const comma = /^\s*,\s*/.exec(rest);
    if (!comma) break;
    rest = rest.slice(comma[0].length);
  }
  return refs;
}

/** Qué hace una sentencia con las funciones: definir, borrar o tocar permisos, comentario o ajustes. */
function classify(text) {
  const create = CREATE_RE.exec(text);
  if (create) {
    const name = normalizeName(create[1]);
    const { inner } = readParens(text, create[0].length - 1);
    return [{ kind: "create", name, key: signatureKey(name, inner) }];
  }
  for (const [kind, re] of [
    ["drop", DROP_RE],
    ["privilege", PRIVILEGE_RE],
    ["comment", COMMENT_RE],
    ["alter", ALTER_RE],
  ]) {
    const match = re.exec(text);
    if (match)
      return readFunctionRefs(text, match[0].length).map((ref) => ({ kind, ...ref }));
  }
  return [];
}

/**
 * Una sentencia que toca una función. `key` es la firma; `null` si la
 * sentencia nombra la función sin argumentos (vale para todas sus firmas).
 * @typedef {{ kind: string, name: string, key: string | null, file: string, line: number, text: string }} FunctionEvent
 */

/**
 * Una firma con su historia (ver `functionHistory`).
 * @typedef {{ key: string, versions: FunctionEvent[], timeline: FunctionEvent[], extras: FunctionEvent[], definition: FunctionEvent | null, dropped: FunctionEvent | null }} FunctionSignature
 */

/**
 * Todo lo que las migraciones hacen con funciones, en el orden en que se aplica.
 * @param {{ file: string, sql: string }[]} migrations ordenadas por nombre de archivo
 * @returns {FunctionEvent[]}
 */
export function collectFunctionEvents(migrations) {
  /** @type {FunctionEvent[]} */
  const events = [];
  for (const { file, sql } of migrations) {
    for (const { text, line } of splitStatements(sql)) {
      for (const event of classify(text)) events.push({ ...event, file, line, text });
    }
  }
  return events;
}

/**
 * Historia de cada firma de una función: su definición vigente (o el
 * `drop` que la borró), sus versiones, la línea de tiempo de definiciones y
 * borrados, y los permisos, comentarios y ajustes que la siguen alcanzando
 * (un `create or replace` los conserva; un `drop` los borra).
 * @param {FunctionEvent[]} events
 * @param {string} name nombre de la función, con o sin esquema
 * @returns {FunctionSignature[]}
 */
export function functionHistory(events, name) {
  const wanted = normalizeName(name);
  /** @type {Map<string, FunctionSignature>} */
  const signatures = new Map();
  for (const event of events) {
    if (event.name !== wanted) continue;
    if (event.kind === "create") {
      const key = /** @type {string} */ (event.key);
      const sig = signatures.get(key) ?? {
        key,
        versions: [],
        timeline: [],
        extras: [],
        definition: null,
        dropped: null,
      };
      if (sig.dropped) {
        sig.extras = [];
        sig.dropped = null;
      }
      sig.definition = event;
      sig.versions.push(event);
      sig.timeline.push(event);
      signatures.set(key, sig);
      continue;
    }
    for (const sig of signatures.values()) {
      if (event.key !== null && event.key !== sig.key) continue;
      if (event.kind === "drop") {
        sig.dropped = event;
        sig.definition = null;
        sig.timeline.push(event);
      } else if (!sig.dropped) sig.extras.push(event);
    }
  }
  return [...signatures.values()].map((sig) => ({
    ...sig,
    extras: latestOnly(sig.extras),
  }));
}

/**
 * Las migraciones repiten el mismo `revoke`/`grant` en cada versión: queda la
 * última aparición de cada sentencia (en su orden) y solo el último comentario,
 * que reemplaza a los anteriores.
 */
function latestOnly(extras) {
  const lastComment = extras.findLast((e) => e.kind === "comment");
  const seen = new Set();
  const kept = [];
  for (const event of [...extras].reverse()) {
    if (event.kind === "comment" && event !== lastComment) continue;
    const normalized = event.text.replace(/\s+/g, " ").toLowerCase();
    if (seen.has(normalized)) continue;
    seen.add(normalized);
    kept.push(event);
  }
  return kept.reverse();
}

/**
 * Funciones definidas en las migraciones cuyo nombre contiene `fragment` (para sugerir).
 * @param {FunctionEvent[]} events
 * @param {string} fragment
 * @returns {string[]}
 */
export function similarNames(events, fragment) {
  const needle = fragment.toLowerCase().replace(/^public\./, "");
  const names = events.filter((e) => e.kind === "create").map((e) => e.name);
  return [...new Set(names)].filter((n) => n.includes(needle)).sort();
}

/**
 * Todas las firmas vigentes, con la migración que las define.
 * @param {FunctionEvent[]} events
 * @returns {FunctionSignature[]}
 */
export function currentFunctions(events) {
  const names = [
    ...new Set(events.filter((e) => e.kind === "create").map((e) => e.name)),
  ];
  return names
    .flatMap((n) => functionHistory(events, n))
    .filter((sig) => sig.definition)
    .sort((a, b) => a.key.localeCompare(b.key));
}
