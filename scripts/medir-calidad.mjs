#!/usr/bin/env node
/**
 * La medición de calidad (B4.4 del plan de cierre; docs/44): las cifras que
 * la tesis cita del modelo ISO/IEC 25010, cada una con cómo se midió, para
 * repetirlas el día que se usan en vez de copiarlas de un informe.
 *
 *   node scripts/medir-calidad.mjs                  lo que se lee del repositorio
 *   node scripts/medir-calidad.mjs --db             más lo que vive en la base LOCAL
 *   node scripts/medir-calidad.mjs --salida <archivo>   además lo guarda
 *
 * Solo lee. Con --db se niega si `supabase status` no apunta a esta máquina:
 * RLS, policies, funciones y disparadores se cuentan en la base local, que
 * nace de las mismas migraciones; en producción solo se verifican los
 * privilegios (verificar-privilegios-prod). La lógica pura está en
 * medir-calidad-pure.mjs.
 */
import { spawnSync } from "node:child_process";
import { readdirSync, readFileSync, statSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import {
  checkStatus,
  dbContainer,
  parseStatusEnv,
  projectIdFromConfig,
  quitoTime,
  SUPABASE_CLI,
} from "./ci-local-pure.mjs";
import {
  countAdrs,
  failureStats,
  parsePlaywrightList,
  qualityTable,
  whitelistStats,
} from "./medir-calidad-pure.mjs";

const ROOT = fileURLToPath(new URL("..", import.meta.url));
const IS_WINDOWS = process.platform === "win32";
const MAX_LINES = 300;
/** Lo generado no cuenta (ESLint tampoco lo revisa): los tipos de la base. */
const GENERATED = new Set(["lib/database.types.ts"]);
const MAX_OUTPUT_BYTES = 64 * 1024 * 1024;
const args = process.argv.slice(2);
const withDb = args.includes("--db");
const outIndex = args.indexOf("--salida");
const outFile = outIndex >= 0 ? args[outIndex + 1] : null;

const read = (path) => readFileSync(join(ROOT, path), "utf8");
function run(command, commandArgs, input) {
  const r = spawnSync(command, commandArgs, {
    cwd: ROOT,
    input,
    encoding: "utf8",
    maxBuffer: MAX_OUTPUT_BYTES,
    shell: IS_WINDOWS && command === "npx",
    windowsHide: true,
  });
  return { ok: r.status === 0, out: `${r.stdout ?? ""}${r.stderr ?? ""}` };
}

/** Los archivos de app/, components/ y lib/ que pasan del límite de líneas (H04). */
function longFiles() {
  const out = [];
  const walk = (dir) => {
    for (const name of readdirSync(join(ROOT, dir))) {
      const rel = `${dir}/${name}`;
      if (statSync(join(ROOT, rel)).isDirectory()) walk(rel);
      else if (
        /\.(ts|tsx)$/.test(name) &&
        !GENERATED.has(rel) &&
        read(rel).split("\n").length > MAX_LINES + 1
      )
        out.push(rel);
    }
  };
  for (const dir of ["app", "components", "lib"]) walk(dir);
  return out;
}

const rows = [];
const add = (label, value, how) => rows.push({ label, value, how });

const unit = run("npx", ["vitest", "list"])
  .out.split(/\r?\n/)
  .filter((l) => l.includes(" > ")).length;
add(
  "Pruebas unitarias declaradas",
  unit,
  "`npx vitest list` (cada caso de `it.each` cuenta como uno de los que lista)"
);
const e2e = parsePlaywrightList(run("npx", ["playwright", "test", "--list"]).out);
add(
  "Pruebas e2e declaradas",
  e2e ? `${e2e.tests} en ${e2e.files} archivos` : "no se pudo listar",
  "`npx playwright test --list`"
);
const suite = JSON.parse(read("scripts/sql/suite.json"));
add(
  "Pruebas SQL en la suite",
  suite.archivos.length,
  "`scripts/sql/suite.json` (las corre `ci:local` y la CI)"
);
add(
  "Migraciones",
  readdirSync(join(ROOT, "supabase/migrations")).filter((f) => f.endsWith(".sql")).length,
  "archivos en `supabase/migrations/`"
);
add(
  "Edge Functions",
  readdirSync(join(ROOT, "supabase/functions")).filter(
    (f) =>
      !f.startsWith("_") && statSync(join(ROOT, "supabase/functions", f)).isDirectory()
  ).length,
  "carpetas en `supabase/functions/` (sin `_shared`)"
);
const wl = whitelistStats(JSON.parse(read("scripts/funciones-publicas.json")));
add(
  "Funciones en la lista blanca",
  `${wl.total} (${wl.anon} abiertas a anon, ${wl.authenticated} a authenticated, ${wl.internal} internas)`,
  "`scripts/funciones-publicas.json` (la compara `npm run verify:privileges`)"
);
const long = longFiles();
add(
  `Archivos de más de ${MAX_LINES} líneas`,
  long.length ? `${long.length}: ${long.join(", ")}` : 0,
  "`app/`, `components/` y `lib/` (regla de docs/00; ESLint `max-lines`)"
);
add(
  "Decisiones de arquitectura (ADR)",
  countAdrs(read("docs/09-decisiones.md")),
  "secciones «D…» de `docs/09`"
);
const f = failureStats(read("docs/41-registro-de-fallas.md"));
const fmt = (o) =>
  Object.entries(o)
    .sort(([a], [b]) => a.localeCompare(b))
    .map(([k, v]) => `${v} ${k}`)
    .join(", ");
add(
  "Fallas registradas",
  `${f.total} (${fmt(f.bySeverity)}; ${fmt(f.byState)})`,
  "filas de `docs/41`"
);
const es = JSON.parse(read("messages/es.json"));
const keys = (t) =>
  Object.values(t).reduce((n, v) => n + (v && typeof v === "object" ? keys(v) : 1), 0);
add(
  "Idiomas y textos",
  `${readdirSync(join(ROOT, "messages")).filter((n) => n.endsWith(".json")).length} idiomas, ${keys(es)} textos en español`,
  "`messages/*.json` (`npm run i18n:check`)"
);
const git = (a) => run("git", a).out.trim();
const allCommits = Number(git(["rev-list", "--count", "HEAD"]));
const aiCommits = git(["log", "--format=%H%x00%B%x01"])
  .split("\u0001")
  .filter((c) => /Co-Authored-By: Claude/i.test(c)).length;
add(
  "Commits en la rama",
  `${allCommits} (${aiCommits} con IA declarada en el trailer)`,
  "`git rev-list --count HEAD` y los trailers `Co-Authored-By` (AI-USAGE.md)"
);
add(
  "Commits sin publicar",
  git(["rev-list", "--count", "origin/main..HEAD"]) || "0",
  "`git rev-list --count origin/main..HEAD`"
);

if (withDb) {
  const status = run("npx", ["--yes", SUPABASE_CLI, "status", "-o", "env"]);
  const check = checkStatus(parseStatusEnv(status.out));
  if (!check.ok) {
    console.error(check.error);
    process.exit(1);
  }
  const db = dbContainer(projectIdFromConfig(read("supabase/config.toml")));
  const q = (sql) =>
    run(
      "docker",
      ["exec", "-i", db, "psql", "-X", "-At", "-U", "postgres", "-d", "postgres"],
      sql
    ).out.trim();
  const [rls, tables] = q(
    "select count(*) filter (where c.relrowsecurity), count(*) from pg_class c join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and c.relkind = 'r';"
  ).split("|");
  add(
    "Tablas de `public` con RLS",
    `${rls}/${tables}`,
    "`pg_class.relrowsecurity` en la base local (`--db`)"
  );
  add(
    "Policies en `public`",
    q("select count(*) from pg_policies where schemaname = 'public';"),
    "`pg_policies` en la base local"
  );
  const [definer, noPath] = q(
    "select count(*), count(*) filter (where not exists (select 1 from unnest(coalesce(p.proconfig, '{}')) c where c like 'search_path=%')) from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.prosecdef;"
  ).split("|");
  add(
    "Funciones `SECURITY DEFINER`",
    `${definer} (${noPath} sin \`search_path\` fijo)`,
    "`pg_proc.prosecdef` y `proconfig` en la base local"
  );
  add(
    "Disparadores en `public`",
    q(
      "select count(*) from pg_trigger t join pg_class c on c.oid = t.tgrelid join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and not t.tgisinternal;"
    ),
    "`pg_trigger` en la base local"
  );
}

const table = qualityTable(rows, quitoTime(new Date()));
console.log(table);
if (outFile) writeFileSync(outFile, table);
