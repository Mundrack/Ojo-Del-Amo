// Lógica pura de `scripts/medir-calidad.mjs` (B4.4 del plan de cierre): lee
// los registros del repositorio (docs/41, docs/09, la lista blanca) y arma la
// tabla de métricas con su fecha. No corre comandos: se prueba en
// tests/unit/medir-calidad.test.ts.

/** El primer término de una celda: «cerrada (sin publicar)» → «cerrada». */
const firstWord = (cell) => cell.trim().split(/[\s(]/)[0].toLowerCase();

/**
 * Las fallas de docs/41 por gravedad y por estado (sin los matices entre
 * paréntesis: «Alta (proceso)» cuenta como alta, «cerrada (sin publicar)»
 * como cerrada, «abierta hasta publicarla» como abierta). Solo la sección
 * «Registro»: la tabla de pendientes (B9.5) repite ids con otras columnas.
 * Las fallas con partes (`F-16a`) cuentan cada una.
 * @param {string} markdown
 */
export function failureStats(markdown) {
  const bySeverity = {};
  const byState = {};
  let total = 0;
  const registry = markdown.split(/\r?\n## Registro\r?\n/)[1]?.split(/\r?\n## /)[0];
  for (const line of (registry ?? markdown).split(/\r?\n/)) {
    if (!/^\| F-\d+[a-z]? \|/.test(line)) continue;
    const cells = line.split("|").slice(1, -1);
    const severity = firstWord(cells[2] ?? "");
    const state = firstWord(cells.at(-1) ?? "");
    bySeverity[severity] = (bySeverity[severity] ?? 0) + 1;
    byState[state] = (byState[state] ?? 0) + 1;
    total += 1;
  }
  return { total, bySeverity, byState };
}

/** Las decisiones de arquitectura de docs/09 («## D1 · …»). */
export function countAdrs(markdown) {
  return (markdown.match(/^## D\d+\b/gm) ?? []).length;
}

/**
 * La lista blanca de funciones (scripts/funciones-publicas.json): cuántas hay,
 * cuántas abre la API a `anon` y a `authenticated`, y cuántas son internas.
 * @param {{funciones?: Record<string, {roles: string[]}>}} json
 */
export function whitelistStats(json) {
  const entries = Object.values(json.funciones ?? json);
  const has = (role) => entries.filter((e) => e.roles?.includes(role)).length;
  return {
    total: entries.length,
    anon: has("anon"),
    authenticated: has("authenticated"),
    internal: entries.filter((e) => (e.roles ?? []).length === 0).length,
  };
}

/** El total de Playwright en `--list`: «Total: 234 tests in 66 files». */
export function parsePlaywrightList(text) {
  const m = /Total: (\d+) tests? in (\d+) files?/.exec(text);
  return m ? { tests: Number(m[1]), files: Number(m[2]) } : null;
}

/**
 * La tabla de métricas en Markdown, con la fecha de Quito y cómo se midió
 * cada una (para citarlas en la tesis con su comando y su fecha).
 * @param {{label: string, value: string|number, how: string}[]} rows
 * @param {string} when «2026-10-23 14:05»
 */
export function qualityTable(rows, when) {
  return [
    `# Medición de calidad · ${when} (Quito)`,
    "",
    "Medido con `node scripts/medir-calidad.mjs` (B4.4 del plan de cierre). Cada cifra se vuelve a medir el día que se cita.",
    "",
    "| Métrica | Valor | Cómo se mide |",
    "| --- | --- | --- |",
    ...rows.map((r) => `| ${r.label} | ${r.value} | ${r.how} |`),
    "",
  ].join("\n");
}
