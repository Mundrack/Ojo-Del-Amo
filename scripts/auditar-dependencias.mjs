#!/usr/bin/env node
/**
 * Auditoría de dependencias de producción (H01, docs/21).
 *
 *   node scripts/auditar-dependencias.mjs                 (la CI)
 *   node scripts/auditar-dependencias.mjs --sin-red-avisa  (npm run check)
 *
 * Corre `npm audit --omit=dev` y falla (exit 1) si hay un aviso de severidad
 * alta o crítica que no esté en la lista de excepciones. Cada excepción lleva
 * su motivo, la fase que la cierra y una fecha de vencimiento: pasada la
 * fecha, la CI vuelve a fallar para que nadie la olvide.
 *
 * Falla cerrado: si npm no puede consultar el registro (red caída, error del
 * servidor) sale con código 2 en vez de dar la auditoría por buena. F-361
 * (D107.8): `npm run check` la corre con `--sin-red-avisa`; si npm dice que la
 * petición no llegó por falta de red, avisa «sin red» y sale 0 (la CI la corre
 * sin la bandera y sigue fallando cerrado). Cualquier otro fallo, también con
 * la bandera, sale con código 2. Lo puro está en `auditar-dependencias-pure.mjs`.
 *
 * Las herramientas de desarrollo no se publican en la web: sus avisos solo
 * se informan. Desde H06 queda uno sin versión corregida (`braces`, que trae
 * eslint-config-next para el lint); ver docs/08.
 *
 * F-175: las Edge Functions importan librerías con `npm:nombre@versión`, que
 * no están en package.json. Se juntan en un package.json aparte (carpeta
 * temporal, sin instalar ni correr nada: solo el lockfile) y se auditan con
 * las mismas reglas. Una importación `npm:` sin versión exacta también falla.
 */
import { execSync } from "node:child_process";
import { mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import {
  OFFLINE_FETCH_ARGS,
  OFFLINE_MESSAGE,
  offlineAllowed,
  offlineFailure,
} from "./auditar-dependencias-pure.mjs";

const BLOCKING = new Set(["high", "critical"]);
const AUDIT_FAILED_EXIT_CODE = 2;
const OFFLINE_OK = offlineAllowed(process.argv.slice(2));
/** Con la bandera, npm no reintenta ni espera de más (sin red, falla rápido). */
const FETCH_ARGS = OFFLINE_OK ? ` ${OFFLINE_FETCH_ARGS}` : "";

/**
 * Avisos aceptados temporalmente: id GHSA → { until: "AAAA-MM-DD", reason }.
 * Vacía desde H06: Next 16 trae un postcss sin las cuatro alertas que se
 * aceptaban hasta entonces. Para agregar una, poner motivo y vencimiento.
 */
// F-175: la excepción de node-forge (GHSA-86w9-cpqp-85rv, verificar firmas
// RSA PKCS#1 v1.5) se quitó el 27-oct: node-forge 1.4.1 la corrigió y el
// proyecto usa 1.4.2 (también en las funciones, `npm:node-forge@1.4.2`).
const EXCEPTIONS = {};

/**
 * Corre `npm audit` y devuelve `{ report, raw }`: `report` es el reporte, o
 * `null` si npm no pudo auditar; `raw`, lo que escribió npm (para saber si
 * fue la red). npm sale con código 1 cuando encuentra avisos: igual se lee
 * su JSON.
 */
function audit(args, cwd = process.cwd()) {
  let out;
  try {
    out = execSync(`npm audit ${args}${FETCH_ARGS} --json`, {
      cwd,
      encoding: "utf8",
      stdio: ["ignore", "pipe", "inherit"],
    });
  } catch (err) {
    out = err.stdout;
  }
  if (!out || !out.trim()) return { report: null, raw: null };
  let report;
  try {
    report = JSON.parse(out);
  } catch {
    return { report: null, raw: null };
  }
  // Un reporte válido trae su versión y el resumen; uno de error trae `error`.
  if (report.error || !report.auditReportVersion || !report.metadata?.vulnerabilities) {
    console.error(`npm audit no pudo auditar: ${report.message ?? "reporte inválido"}`);
    return { report: null, raw: report };
  }
  return { report, raw: report };
}

/** Lista de avisos {id, severity, title, paquete} de un reporte de npm audit. */
function advisories(report) {
  const found = new Map();
  for (const [pkg, vuln] of Object.entries(report.vulnerabilities ?? {})) {
    for (const via of vuln.via ?? []) {
      if (typeof via === "string") continue;
      const id =
        String(via.url ?? "")
          .split("/")
          .pop() || String(via.source);
      found.set(id, { id, severity: via.severity, title: via.title, pkg });
    }
  }
  return [...found.values()];
}

const FUNCTIONS_DIR = join("supabase", "functions");
const NPM_SPECIFIER = /["']npm:((?:@[\w.-]+\/)?[\w.-]+)@([^"'/]+)/g;
const EXACT_VERSION = /^\d+\.\d+\.\d+$/;

/** Los `npm:` de las Edge Functions: {nombre: versión} y los que no fijan versión. */
function edgeDependencies() {
  const deps = {};
  const loose = [];
  const walk = (dir) => {
    for (const entry of readdirSync(dir, { withFileTypes: true })) {
      const path = join(dir, entry.name);
      if (entry.isDirectory()) walk(path);
      else if (entry.name.endsWith(".ts")) {
        for (const [, name, version] of readFileSync(path, "utf8").matchAll(
          NPM_SPECIFIER
        )) {
          if (!EXACT_VERSION.test(version)) loose.push(`${path}: npm:${name}@${version}`);
          deps[name] = version;
        }
      }
    }
  };
  walk(FUNCTIONS_DIR);
  return { deps, loose };
}

/** Audita las librerías de las Edge Functions en una carpeta temporal (solo el lockfile). */
function auditEdge(deps) {
  const dir = mkdtempSync(join(tmpdir(), "auditoria-edge-"));
  try {
    writeFileSync(
      join(dir, "package.json"),
      JSON.stringify({ name: "auditoria-edge", private: true, dependencies: deps })
    );
    execSync(
      `npm install --package-lock-only --ignore-scripts --no-audit --no-fund${FETCH_ARGS}`,
      { cwd: dir, stdio: ["ignore", "ignore", "inherit"] }
    );
    return audit("", dir).report;
  } catch {
    return null;
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}

const prodAudit = audit("--omit=dev");
const prodReport = prodAudit.report;
if (!prodReport) {
  if (OFFLINE_OK && offlineFailure(prodAudit.raw)) {
    console.log(OFFLINE_MESSAGE);
    process.exit(0);
  }
  console.error("Auditoría de dependencias: no se pudo consultar el registro de npm.");
  process.exit(AUDIT_FAILED_EXIT_CODE);
}
const edge = edgeDependencies();
if (edge.loose.length > 0) {
  console.error("Edge Functions con una librería npm: sin versión exacta (F-175):");
  for (const l of edge.loose) console.error(`  - ${l}`);
  process.exit(1);
}
const edgeReport = auditEdge(edge.deps);
if (!edgeReport) {
  console.error("Auditoría de dependencias: no se pudo auditar las Edge Functions.");
  process.exit(AUDIT_FAILED_EXIT_CODE);
}

const today = new Date().toISOString().slice(0, 10);
const prod = [
  ...advisories(prodReport),
  ...advisories(edgeReport).map((a) => ({ ...a, pkg: `${a.pkg} (Edge Functions)` })),
];
const failures = [];
const accepted = [];
for (const a of prod) {
  if (!BLOCKING.has(a.severity)) continue;
  const exception = EXCEPTIONS[a.id];
  if (exception && today <= exception.until) accepted.push({ ...a, ...exception });
  else failures.push({ ...a, expired: exception ? exception.until : null });
}

// La auditoría completa solo informa: un fallo aquí no bloquea la CI.
const fullReport = audit("").report;
if (fullReport) {
  const dev = advisories(fullReport).filter((a) => !prod.some((p) => p.id === a.id));
  if (dev.length > 0) {
    console.log(
      `Solo en herramientas de desarrollo: ${dev.length} avisos (no llegan a la web; ver docs/08).`
    );
  }
} else {
  console.log("Aviso: no se pudo auditar las herramientas de desarrollo.");
}

for (const a of accepted) {
  console.log(`Excepción vigente hasta ${a.until}: ${a.id} (${a.pkg}) — ${a.reason}`);
}
if (failures.length > 0) {
  console.error("Auditoría de dependencias: avisos altos o críticos en producción:");
  for (const f of failures) {
    const note = f.expired ? ` (la excepción venció el ${f.expired})` : "";
    console.error(`  - ${f.id} · ${f.severity} · ${f.pkg}: ${f.title}${note}`);
  }
  process.exit(1);
}
console.log(
  "Auditoría de dependencias: sin avisos altos o críticos pendientes en producción."
);
