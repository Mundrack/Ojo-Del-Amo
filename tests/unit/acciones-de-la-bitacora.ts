import { migrationFiles, migrationText } from "./migraciones";

/**
 * D110: las acciones de la bitácora que escriben las migraciones, leídas del
 * SQL sin levantar la base. Cada fila de `audit_log` nace en `log_audit(…)` o
 * en un `insert into public.audit_log (…) values (…)`; la acción es un literal,
 * un `case` de literales, un prefijo más una variable que la función valida
 * con `not in (…)`, una variable que la función asigna con `:=` o, en las
 * fotos de lo borrado (P4c/F-49), `tg_table_name || '.deleted'` con las tablas
 * que llevan el disparador. Lo que no se sabe leer va en `unreadable`: la
 * prueba falla, para que una forma nueva no se escape sin texto.
 *
 * Se leen TODAS las migraciones, también las versiones viejas de cada
 * función: la bitácora es inmutable y sus filas viejas siguen en pantalla.
 */
export interface MigrationAuditActions {
  /** Acción → la primera migración que la escribe. */
  actions: Map<string, string>;
  /** «archivo: expresión» de cada acción que no se supo leer. */
  unreadable: string[];
}

/** La forma que exige `log_audit` (20261012120000_g01_bitacora.sql). */
const ACTION = /^[a-z][a-z_]*(\.[a-z_]+){1,3}$/;
const LITERAL = /'([^']*)'/g;

/** El SQL sin los comentarios `--` (los de dentro de una cadena se quedan). */
export function stripSqlComments(sql: string): string {
  let out = "";
  let inString = false;
  for (let i = 0; i < sql.length; i++) {
    const ch = sql[i];
    if (!inString && ch === "-" && sql[i + 1] === "-") {
      while (i < sql.length && sql[i] !== "\n") i++;
      out += "\n";
      continue;
    }
    if (ch === "'") inString = !inString;
    out += ch;
  }
  return out;
}

/** Los argumentos de primer nivel desde `start` (justo después del `(`). */
export function topLevelArgs(sql: string, start: number): string[] {
  const list: string[] = [];
  let depth = 0;
  let inString = false;
  let current = "";
  for (let i = start; i < sql.length; i++) {
    const ch = sql[i];
    if (ch === "'") inString = !inString;
    if (!inString) {
      if (ch === "(") depth++;
      if (ch === ")" && depth-- === 0) {
        list.push(current.trim());
        return list;
      }
      if (ch === "," && depth === 0) {
        list.push(current.trim());
        current = "";
        continue;
      }
    }
    current += ch;
  }
  return list;
}

const literals = (expr: string) => [...expr.matchAll(LITERAL)].map((m) => m[1]);
/** Un literal o un `case … end` hecho solo de literales (y de condiciones). */
const onlyLiterals = (expr: string) =>
  /^(''|case\b[\s\S]*\bend)$/i.test(expr.replace(LITERAL, "''").trim());

/** El tramo de la función en la que cae `at` (desde su `create … function`). */
function enclosingFunction(sql: string, at: number): { name: string; body: string } {
  const heads = [
    ...sql.slice(0, at).matchAll(/create (?:or replace )?function public\.(\w+)\(/gi),
  ];
  const head = heads.at(-1);
  return head?.index === undefined
    ? { name: "", body: sql.slice(0, at) }
    : { name: head[1], body: sql.slice(head.index, at) };
}

/** `'pre.' || v_x`: los valores que la función admite en `v_x not in (…)`. */
function prefixed(body: string, prefix: string, variable: string): string[] {
  const lists = [
    ...body.matchAll(new RegExp(`${variable}\\s+not\\s+in\\s*\\(([^)]*)\\)`, "gi")),
  ];
  const last = lists.at(-1);
  return last ? literals(last[1]).map((v) => `${prefix}${v}`) : [];
}

/** Las tablas que ejecutan la función de disparador `fn` (en un `create trigger` o en un bloque `do`). */
function triggerTables(fn: string): string[] {
  const tables = new Set<string>();
  const call = new RegExp(`execute function public\\.${fn}\\(\\)`, "i");
  for (const file of migrationFiles) {
    const sql = stripSqlComments(migrationText(file));
    for (const m of sql.matchAll(/create trigger \w+\s+[\s\S]*?;/gi)) {
      const on = /\bon (?:public\.)?(\w+)/i.exec(m[0]);
      if (on && call.test(m[0])) tables.add(on[1]);
    }
    for (const m of sql.matchAll(/\bdo \$\$[\s\S]*?\$\$;/gi)) {
      if (!call.test(m[0])) continue;
      for (const arr of m[0].matchAll(/array\[([^\]]*)\]/gi)) {
        for (const t of literals(arr[1])) tables.add(t);
      }
      for (const tuple of m[0].matchAll(/\(\s*'(\w+)'\s*,/g)) tables.add(tuple[1]);
    }
  }
  return [...tables];
}

/** Las acciones de una expresión (el primer argumento o la columna `action`). */
function resolve(sql: string, at: number, expr: string): string[] | null {
  if (onlyLiterals(expr)) {
    const found = literals(expr).filter((l) => ACTION.test(l));
    return found.length > 0 ? found : null;
  }
  const fn = enclosingFunction(sql, at);
  const concat = /^'([a-z_.]+)'\s*\|\|\s*(v_\w+)$/i.exec(expr);
  if (concat) {
    const values = prefixed(fn.body, concat[1], concat[2]);
    return values.length > 0 ? values : null;
  }
  const variable = /^(v_\w+)$/i.exec(expr);
  if (variable) {
    const assigned = [
      ...fn.body.matchAll(new RegExp(`${variable[1]}\\s*:=\\s*'([^']+)'`, "gi")),
    ].map((m) => m[1]);
    return assigned.length > 0 && assigned.every((a) => ACTION.test(a)) ? assigned : null;
  }
  const deleted = /^tg_table_name\s*\|\|\s*'(\.[a-z_]+)'$/i.exec(expr);
  if (deleted && fn.name) {
    const tables = triggerTables(fn.name);
    return tables.length > 0 ? tables.map((t) => `${t}${deleted[1]}`) : null;
  }
  return null;
}

/** Lo que no es una llamada: la definición y las firmas de `log_audit`, y su propio `insert`. */
const NOT_A_CALL = /^(p_action(\s+text)?|text)$/i;

export function auditActionsInMigrations(): MigrationAuditActions {
  const actions = new Map<string, string>();
  const unreadable: string[] = [];
  const add = (file: string, sql: string, at: number, expr: string) => {
    if (NOT_A_CALL.test(expr)) return;
    const found = resolve(sql, at, expr);
    if (!found) {
      unreadable.push(`${file}: ${expr.replace(/\s+/g, " ").slice(0, 120)}`);
      return;
    }
    for (const a of found) if (!actions.has(a)) actions.set(a, file);
  };
  for (const file of migrationFiles) {
    const sql = stripSqlComments(migrationText(file));
    for (const m of sql.matchAll(/\blog_audit\s*\(/gi)) {
      const at = m.index + m[0].length;
      add(file, sql, at, topLevelArgs(sql, at)[0] ?? "");
    }
    for (const m of sql.matchAll(
      /insert\s+into\s+(?:public\.)?audit_log\s*\(([^)]*)\)\s*values\s*\(/gi
    )) {
      const column = m[1]
        .split(",")
        .map((c) => c.trim())
        .indexOf("action");
      const at = m.index + m[0].length;
      add(file, sql, at, topLevelArgs(sql, at)[column] ?? "");
    }
    // Un insert a la bitácora con `select` en vez de `values` no se sabe leer.
    for (const m of sql.matchAll(
      /insert\s+into\s+(?:public\.)?audit_log\s*\([^)]*\)\s*(?!values)(\w+)/gi
    )) {
      unreadable.push(`${file}: insert … ${m[1]}`);
    }
  }
  return { actions, unreadable };
}
