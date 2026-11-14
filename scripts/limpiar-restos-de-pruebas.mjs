#!/usr/bin/env node
/**
 * Limpieza de los restos de pruebas en la base LOCAL del dueño (lote 2b,
 * 3-nov-2026; F-331; decisiones 51 y 62 del dueño, 30-oct; docs/08,
 * «Limpieza de restos de pruebas en la base local»). Lo que las pruebas
 * automáticas dejaron (roles, fichas, cuentas @ci.test, el bien, el gasto de
 * sueldos del sembrador, las semanas de Marketing, los clientes frecuentes
 * retirados en el acto, los turnos y alertas de caja, el asiento manual, los
 * motorizados y los platos) se reconoce por patrones exactos y se limpia por
 * el camino de la app. Nunca una cuenta de dueño (admin). Lo de la IA
 * simulada entra solo con --incluir-ia-simulada: en la pila local toda la IA
 * es simulada, así que puede ser del dueño. Nunca contra producción (R6): se niega si
 * `supabase status` no es de esta máquina, corre con el psql del contenedor
 * como postgres y usa la clave de servicio que da `supabase status` (nunca
 * un .env, nunca se imprime).
 *
 *   node scripts/limpiar-restos-de-pruebas.mjs                                  lista (no escribe)
 *   node scripts/limpiar-restos-de-pruebas.mjs --confirmar --respaldo=<carpeta> limpia
 *   … --incluir-ia-simulada   suma lo de la IA simulada (en local toda la IA es
 *                             simulada: solo si el dueño no generó Marketing propio)
 *
 * Antes: node scripts/respaldar-local.mjs (la carpeta que imprime va en
 * --respaldo; su lista de migraciones tiene que ser la de la base). Lo corre
 * el orquestador. El SQL está en scripts/sql/limpiar-restos-de-pruebas.sql;
 * lo puro, en limpiar-restos-de-pruebas-pure.mjs.
 */
import { spawnSync } from "node:child_process";
import { existsSync, readFileSync } from "node:fs";
import { join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import {
  checkStatus,
  dbContainer,
  OWNER_LOCAL_ADMIN_EMAIL,
  parseStatusEnv,
  projectIdFromConfig,
  SUPABASE_CLI,
} from "./ci-local-pure.mjs";
import {
  applySql,
  authDeleteUrl,
  authUsersToDelete,
  iaSimuladaLines,
  listSql,
  parseArgs,
  redact,
  storageDeleteRequests,
  summaryLines,
  taggedJson,
} from "./limpiar-restos-de-pruebas-pure.mjs";
import { sameMigrations } from "./respaldar-local-pure.mjs";
import { sqlText } from "./sembrar-operacion-pure.mjs";

const ROOT = fileURLToPath(new URL("..", import.meta.url));
const SQL_FILE = "scripts/sql/limpiar-restos-de-pruebas.sql";
const META_FILE = "conteos.json";
const IS_WINDOWS = process.platform === "win32";
const MAX_OUTPUT_BYTES = 64 * 1024 * 1024;
const HTTP_NOT_FOUND = 404;
/** Lo que otra sesión puede causar al mismo tiempo: se intenta una vez más. */
const LOCK_ERROR =
  /deadlock detected|40P01|lock timeout|could not obtain lock|canceling statement due to lock/;

const fail = (message) => {
  console.error(redact(message));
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

/** El contenedor de la base, la API y su clave de servicio, solo si `supabase status` es de esta máquina. */
function localStack() {
  const status = run("npx", ["--yes", SUPABASE_CLI, "status", "-o", "env"]);
  if (!status.ok)
    fail("No pude leer `supabase status`: ¿está levantado el Supabase local?");
  const env = parseStatusEnv(status.stdout);
  const check = checkStatus(env);
  if (!check.ok) fail(check.error);
  const projectId = projectIdFromConfig(
    readFileSync(join(ROOT, "supabase/config.toml"), "utf8")
  );
  if (!projectId) fail("supabase/config.toml no tiene project_id.");
  return {
    db: dbContainer(projectId),
    apiUrl: env.API_URL,
    serviceKey: env.SERVICE_ROLE_KEY,
  };
}

/** SQL como postgres por el psql del contenedor; un bloqueo con otra sesión se intenta otra vez. */
function psql(db, sql) {
  const args = ["exec", "-i", db, "psql", "-X", "-q", "-At", "-U", "postgres"];
  for (let attempt = 1; ; attempt += 1) {
    const r = run("docker", [...args, "-d", "postgres", "-v", "ON_ERROR_STOP=1"], {
      input: sql,
    });
    if (r.ok) return r.stdout;
    const text = (r.stderr || r.stdout).trim();
    if (attempt > 1 || !LOCK_ERROR.test(text)) fail(`psql: ${text}`);
    console.warn("Un bloqueo con otra sesión: se intenta otra vez.");
  }
}

const tagged = (stdout, tag) =>
  (stdout.split(/\r?\n/).find((l) => l.startsWith(`${tag}:`)) ?? "").slice(
    tag.length + 1
  );

const parsed = parseArgs(process.argv.slice(2), {
  hasBackup: (folder) => existsSync(join(resolve(folder), META_FILE)),
});
if (!parsed.ok) fail(parsed.error);
const { options } = parsed;
const { db, apiUrl, serviceKey } = localStack();
const sqlFile = readFileSync(join(ROOT, SQL_FILE), "utf8");

// El dueño de la base local hace todo (o el primer admin, en otra base local).
const actor = psql(
  db,
  `select id from public.profiles where role = 'admin'
    order by (email = ${sqlText(OWNER_LOCAL_ADMIN_EMAIL)}) desc, created_at limit 1;`
).trim();
if (!actor)
  fail("La base local no tiene una cuenta de dueño (admin) que haga la limpieza.");

const sqlOptions = { iaSimulada: options.iaSimulada };
const listed = psql(db, listSql(sqlFile, actor, sqlOptions));
const lote = taggedJson(listed, "LOTE") ?? [];
const blocked = tagged(listed, "PRECONDICION");
console.log("Lo que reconoce como de las pruebas (por grupo, tabla y acción):");
for (const line of summaryLines(lote)) console.log(`  ${line}`);
// Siempre: cuánto hay de la IA simulada y si entra (en local toda la IA es simulada).
for (const line of iaSimuladaLines(taggedJson(listed, "IA_SIMULADA"))) console.log(line);
if (options.mode === "listar") {
  console.log(
    blocked
      ? `No se podría limpiar: ${blocked}`
      : "Para limpiarlo: --confirmar --respaldo=<carpeta> (antes, node scripts/respaldar-local.mjs)."
  );
  process.exit(0);
}
if (blocked) fail(`No se limpia: ${blocked}`);
if (!lote.some((row) => row.grupo !== "se_queda")) {
  console.log("Nada que limpiar.");
  process.exit(0);
}

// El respaldo de antes, de esta misma base (las mismas migraciones): con él se vuelve atrás.
const meta = JSON.parse(readFileSync(join(resolve(options.respaldo), META_FILE), "utf8"));
const migrations = psql(
  db,
  "select version from supabase_migrations.schema_migrations order by 1;"
)
  .split(/\r?\n/)
  .filter(Boolean);
if (!Array.isArray(meta.migraciones) || !sameMigrations(meta.migraciones, migrations))
  fail(
    `El respaldo ${options.respaldo} es de otra lista de migraciones: haz uno nuevo con node scripts/respaldar-local.mjs.`
  );

// Una transacción: o entra todo o nada.
const result = taggedJson(psql(db, applySql(sqlFile, actor, sqlOptions)), "RESULTADO");
if (!result)
  fail("La limpieza no devolvió su resultado: revisa la base antes de repetirla.");
console.log(`La base quedó limpia: ${JSON.stringify(result.acciones)}`);
// Nunca la cuenta de quien limpia (antes de llamar a ninguna API).
const accounts = authUsersToDelete(result.auth_users, actor);
if (!accounts.ok) fail(accounts.error);

// Después, los archivos y las cuentas por sus API (una cuenta que ya no estaba, 404, cuenta como hecha).
const headers = { apikey: serviceKey, Authorization: `Bearer ${serviceKey}` };
let failures = 0;
for (const req of storageDeleteRequests(apiUrl, result.storage)) {
  const res = await fetch(req.url, {
    method: "DELETE",
    headers: { ...headers, "Content-Type": "application/json" },
    body: JSON.stringify(req.body),
  }).catch(() => null);
  if (!res?.ok) {
    failures += 1;
    console.error(
      `Storage ${req.bucket}: HTTP ${res?.status ?? "sin respuesta"} al borrar ${req.body.prefixes.length} archivos.`
    );
  }
}
for (const id of accounts.ids) {
  const res = await fetch(authDeleteUrl(apiUrl, id), { method: "DELETE", headers }).catch(
    () => null
  );
  if (!res?.ok && res?.status !== HTTP_NOT_FOUND) {
    failures += 1;
    console.error(
      `Auth: HTTP ${res?.status ?? "sin respuesta"} al borrar la cuenta ${id}.`
    );
  }
}
console.log(
  `Archivos: ${result.storage.length} · cuentas: ${accounts.ids.length}` +
    (failures
      ? ` · ${failures} llamadas fallaron: corre otra vez para reintentarlas.`
      : ".")
);

const left = taggedJson(psql(db, listSql(sqlFile, actor, sqlOptions)), "LOTE") ?? [];
console.log("Queda:");
for (const line of summaryLines(left)) console.log(`  ${line}`);
if (result.acciones?.gasto_anulado)
  console.log(
    "D70: con el gasto anulado, la próxima generación de asientos (la tarea de cada día o «Generar» en Contabilidad) propone la reversión de cada mes que ya estaba en los libros, con la fecha de hoy: revísalas y apruébalas."
  );
if (result.acciones?.bienes_borrados)
  console.log(
    "El bien de prueba que nunca entró en los libros se borró: darlo de baja habría creado un asiento de baja de un bien sin su compra."
  );
if (result.acciones?.baja)
  console.log(
    `La baja del bien de prueba quedó el ${result.acciones.baja}; con Contabilidad encendida, la próxima generación propone su asiento.`
  );
process.exit(failures ? 1 : 0);
