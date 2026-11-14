#!/usr/bin/env node
/**
 * Sembrador de operación (B5 del plan de cierre; docs/08 «Datos de prueba por
 * módulo», docs/43 §6): semanas o meses de pedidos, caja, facturas, libros,
 * finanzas y activos con fechas reales en la base LOCAL, para aprender cada
 * módulo con datos (la guía es docs/dueno/guias/recorrido-con-datos-de-prueba.md).
 * Nunca contra producción (R6): se niega si `supabase status` no es de esta
 * máquina y corre con el psql del contenedor de la base local, como postgres.
 *
 *   npm run demo:operacion -- --estado     lo que hay y lo que impide sembrar
 *   npm run demo:operacion -- --plan       siembra y deshace: el resumen sin escribir nada
 *   npm run demo:operacion                 siembra los últimos 91 días (hasta ayer)
 *   npm run demo:operacion -- --borrar     deja la base como estaba
 *   npm run demo:operacion -- --rehacer    borra lo sembrado y siembra otra vez
 *
 * Antes de sembrar en la base del dueño: `node scripts/respaldar-local.mjs`.
 * El generador es scripts/sql/sembrar-operacion.sql; la lógica pura, en
 * sembrar-operacion-pure.mjs.
 */
import { spawnSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { DEMO_RECIPES, INGREDIENT_PRICES } from "../lib/demo/recipes.ts";
import {
  checkStatus,
  dbContainer,
  OWNER_LOCAL_ADMIN_EMAIL,
  parseStatusEnv,
  projectIdFromConfig,
  SUPABASE_CLI,
} from "./ci-local-pure.mjs";
import {
  blockingReason,
  parseArgs,
  recipesPayload,
  runSql,
  seedParams,
  sqlText,
  stateSql,
  summaryLines,
  taggedJson,
} from "./sembrar-operacion-pure.mjs";

const ROOT = fileURLToPath(new URL("..", import.meta.url));
const GENERATOR = "scripts/sql/sembrar-operacion.sql";
const IS_WINDOWS = process.platform === "win32";
const MAX_OUTPUT_BYTES = 64 * 1024 * 1024;
/** Los módulos que la siembra usa, con su nombre en Configuración → Módulos. */
const USED_MODULES = {
  module_caja: "Caja",
  module_envios: "Envíos",
  module_contabilidad: "Contabilidad",
  module_activos: "Activos fijos",
};

const fail = (message) => {
  console.error(message);
  process.exit(1);
};

function run(command, args, { input } = {}) {
  const result = spawnSync(command, args, {
    cwd: ROOT,
    input,
    encoding: "utf8",
    maxBuffer: MAX_OUTPUT_BYTES,
    shell: IS_WINDOWS && command === "npx",
    windowsHide: true,
  });
  if (result.error) return { ok: false, stdout: "", stderr: result.error.message };
  return {
    ok: result.status === 0,
    stdout: result.stdout ?? "",
    stderr: result.stderr ?? "",
  };
}

/** El contenedor de la base, solo si `supabase status` es de esta máquina. */
function localDb() {
  const status = run("npx", ["--yes", SUPABASE_CLI, "status", "-o", "env"]);
  if (!status.ok)
    fail("No pude leer `supabase status`: ¿está levantado el Supabase local?");
  const check = checkStatus(parseStatusEnv(status.stdout));
  if (!check.ok) fail(check.error);
  const projectId = projectIdFromConfig(
    readFileSync(join(ROOT, "supabase/config.toml"), "utf8")
  );
  if (!projectId) fail("supabase/config.toml no tiene project_id.");
  return dbContainer(projectId);
}

/** SQL como postgres por el psql del contenedor; devuelve la salida o se detiene con el error. */
function psql(db, sql) {
  const r = run(
    "docker",
    [
      "exec",
      "-i",
      db,
      "psql",
      "-X",
      "-q",
      "-At",
      "-U",
      "postgres",
      "-d",
      "postgres",
      "-v",
      "ON_ERROR_STOP=1",
    ],
    { input: sql }
  );
  if (!r.ok) fail(`psql: ${(r.stderr || r.stdout).trim()}`);
  return r.stdout;
}

const todayInQuito = () =>
  new Intl.DateTimeFormat("en-CA", { timeZone: "America/Guayaquil" }).format(new Date());

const parsed = parseArgs(process.argv.slice(2), todayInQuito());
if (!parsed.ok) fail(parsed.error);
const { options } = parsed;
const db = localDb();
const generator = readFileSync(join(ROOT, GENERATOR), "utf8");

const state = taggedJson(psql(db, `${generator}\n${stateSql(options.desde)}`), "ESTADO");
if (options.mode === "estado") {
  console.log(JSON.stringify(state, null, 2));
  process.exit(0);
}
const blocked = blockingReason(state, options);
if (blocked) fail(blocked);
if (state.restos_de_caja > 0 && options.mode !== "borrar") {
  console.warn(
    `Aviso: hay ${state.restos_de_caja} turnos de caja que dejaron las pruebas automáticas (F-80): con Contabilidad encendida descuadran la Caja de los libros de su mes.`
  );
}

// El dueño de la base local hace todo (o el primer admin, en otra base local).
const actor = psql(
  db,
  `select id from public.profiles where role = 'admin'
    order by (email = ${sqlText(OWNER_LOCAL_ADMIN_EMAIL)}) desc, created_at limit 1;`
).trim();
if (!actor)
  fail("La base local no tiene una cuenta de dueño (admin) que haga la siembra.");

const params = seedParams(
  options,
  actor,
  recipesPayload(DEMO_RECIPES),
  INGREDIENT_PRICES
);
const started = Date.now();
console.log(
  options.mode === "borrar"
    ? "Borrando lo sembrado…"
    : `Sembrando del ${options.desde} al ${options.hasta}${options.mode === "plan" ? " (plan: se deshace al final)" : ""}…`
);
const out = psql(db, `${generator}\n${runSql(options, params)}`);
const seconds = Math.round((Date.now() - started) / 1000);

const cleaned = taggedJson(out, "LIMPIEZA");
if (cleaned)
  console.log(`Libros y Activos de prueba borrados: ${JSON.stringify(cleaned)}`);
const removed = taggedJson(out, "BORRADO");
if (removed) console.log(`Borrado: ${JSON.stringify(removed)}`);
const summary = taggedJson(out, "RESUMEN");
if (summary) for (const line of summaryLines(summary)) console.log(line);
console.log(
  `Listo en ${seconds} s.${options.mode === "plan" ? " No se escribió nada." : ""}`
);

if (summary && options.mode !== "plan") {
  const off = psql(
    db,
    `select string_agg(key, ',' order by key) from public.module_switches
      where not enabled and key in (${Object.keys(USED_MODULES).map(sqlText).join(", ")});`
  ).trim();
  if (off) {
    const names = off.split(",").map((key) => USED_MODULES[key] ?? key);
    console.log(
      `Apagados (enciéndelos en Configuración → Módulos para verlos): ${names.join(", ")}.`
    );
  }
  console.log("Para borrarlo: npm run demo:operacion -- --borrar");
}
