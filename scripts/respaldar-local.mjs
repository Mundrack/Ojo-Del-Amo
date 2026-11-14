#!/usr/bin/env node
/**
 * Respaldo de la base LOCAL del dueño (B3.1 del plan de cierre; docs/08,
 * «Respaldo de la base local»). Antes de un `npx supabase db reset` o de una
 * corrida que la reescribe, guarda los datos con los que el dueño revisa la
 * app: sus cuentas y su app autenticadora, su configuración, los modelos y
 * fotos cargados (las filas; los archivos se quedan en el contenedor de
 * Storage), Vault y las tareas de pg_cron. El esquema no: lo rehacen las
 * migraciones.
 *
 *   node scripts/respaldar-local.mjs                         guarda uno nuevo
 *   node scripts/respaldar-local.mjs --ensayo [carpeta]      lee el respaldo y cuenta sus filas
 *   node scripts/respaldar-local.mjs --restaurar <carpeta>   lo vuelve a cargar
 *   node scripts/respaldar-local.mjs --restaurar <carpeta> --probar
 *                                    lo carga, cuenta sus filas y lo deshace
 *
 * Se niega si `supabase status` no apunta a esta máquina. Restaurar exige la
 * misma lista de migraciones que tenía la base al respaldar (si no, el
 * esquema cambió) y compara las filas de cada tabla al terminar. Los
 * respaldos quedan fuera del repositorio, en ../herramientas-claude: tienen
 * datos de prueba y las claves de Vault de la base local, así que se borran
 * cuando ya no hacen falta. La lógica pura está en respaldar-local-pure.mjs.
 */
import { spawnSync } from "node:child_process";
import {
  existsSync,
  mkdirSync,
  readdirSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { countCopyRows } from "../lib/backup-pure.ts";
import {
  checkStatus,
  dbContainer,
  parseStatusEnv,
  projectIdFromConfig,
  SUPABASE_CLI,
} from "./ci-local-pure.mjs";
import {
  BACKUP_DIR,
  backupFolderName,
  countDifferences,
  countQuery,
  freeBackupFolderName,
  includeFileSql,
  LOCAL_SUPERUSER,
  parseCounts,
  pgDumpArgs,
  RESTORE_FILES,
  restoreSql,
  sameMigrations,
  STORAGE_HOST_QUERY,
  storageOrigin,
  tablesQuery,
} from "./respaldar-local-pure.mjs";

const ROOT = fileURLToPath(new URL("..", import.meta.url));
const IS_WINDOWS = process.platform === "win32";
const DUMP_IN_CONTAINER = "/tmp/respaldo-local.dump";
const DUMP_FILE = "datos.dump";
const META_FILE = "conteos.json";
const MAX_OUTPUT_BYTES = 512 * 1024 * 1024;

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

/** El contenedor de la base y la URL de la API, solo si `supabase status` es de esta máquina. */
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
  return { db: dbContainer(projectId), apiUrl: env.API_URL };
}

const localDb = () => localStack().db;

/** Una consulta como el superusuario local; devuelve el texto o se detiene con el error. */
function query(db, sql) {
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
      LOCAL_SUPERUSER,
      "-d",
      "postgres",
      "-v",
      "ON_ERROR_STOP=1",
    ],
    { input: sql }
  );
  if (!r.ok) fail(`psql: ${(r.stderr || r.stdout).trim()}`);
  return r.stdout.trim();
}

const lines = (text) => text.split(/\r?\n/).filter(Boolean);
const migrationsOf = (db) =>
  lines(
    query(db, "select version from supabase_migrations.schema_migrations order by 1;")
  );
const countsOf = (db, tables) => parseCounts(query(db, countQuery(tables)));

/** El SQL de los datos de un respaldo, escrito por pg_restore dentro del contenedor. */
function dataSqlOf(db, folder) {
  const copy = run("docker", [
    "cp",
    join(folder, DUMP_FILE),
    `${db}:${DUMP_IN_CONTAINER}`,
  ]);
  if (!copy.ok) fail(`docker cp: ${copy.stderr.trim()}`);
  const r = run("docker", [
    "exec",
    db,
    "pg_restore",
    "--data-only",
    "-f",
    "-",
    DUMP_IN_CONTAINER,
  ]);
  run("docker", ["exec", db, "rm", "-f", DUMP_IN_CONTAINER]);
  if (!r.ok) fail(`pg_restore: ${r.stderr.trim()}`);
  return r.stdout;
}

function latestFolder() {
  const base = resolve(ROOT, BACKUP_DIR);
  const folders = existsSync(base)
    ? readdirSync(base)
        .filter((f) => existsSync(join(base, f, META_FILE)))
        .sort()
    : [];
  if (folders.length === 0) fail(`No hay respaldos en ${base}.`);
  return join(base, folders.at(-1));
}

function readMeta(folder) {
  const path = join(folder, META_FILE);
  if (!existsSync(path))
    fail(`${folder} no tiene ${META_FILE}: no es un respaldo de este script.`);
  return JSON.parse(readFileSync(path, "utf8"));
}

function report(differences, okText) {
  if (differences.length === 0) return console.log(okText);
  for (const [t, a, b] of differences)
    console.error(`  ✗ ${t}: ${a} filas en el respaldo, ${b} ahora`);
  fail(`${differences.length} tablas no coinciden.`);
}

function backup() {
  const db = localDb();
  const tables = lines(query(db, tablesQuery()));
  const counts = countsOf(db, tables);
  // F-251: dos respaldos del mismo minuto no se pisan.
  const base = resolve(ROOT, BACKUP_DIR);
  const name = freeBackupFolderName(backupFolderName(new Date()), (n) =>
    existsSync(join(base, n))
  );
  const folder = join(base, name);
  mkdirSync(folder, { recursive: true });
  const dump = run("docker", ["exec", db, "pg_dump", ...pgDumpArgs(DUMP_IN_CONTAINER)]);
  if (!dump.ok) fail(`pg_dump: ${dump.stderr.trim()}`);
  const copy = run("docker", [
    "cp",
    `${db}:${DUMP_IN_CONTAINER}`,
    join(folder, DUMP_FILE),
  ]);
  run("docker", ["exec", db, "rm", "-f", DUMP_IN_CONTAINER]);
  if (!copy.ok) fail(`docker cp: ${copy.stderr.trim()}`);
  const meta = {
    creado: new Date().toISOString(),
    tablas: tables,
    filas: counts,
    migraciones: migrationsOf(db),
    // F-233: con este host los comprobantes del respaldo cumplen sus CHECK.
    storageHost: query(db, STORAGE_HOST_QUERY),
  };
  writeFileSync(join(folder, META_FILE), `${JSON.stringify(meta, null, 2)}\n`);
  const total = Object.values(counts).reduce((a, b) => a + b, 0);
  console.log(
    `Respaldo local en ${folder}: ${tables.length} tablas, ${total} filas, ${meta.migraciones.length} migraciones.`
  );
}

function rehearse(folderArg) {
  const folder = folderArg ? resolve(folderArg) : latestFolder();
  const meta = readMeta(folder);
  const counts = countCopyRows(dataSqlOf(localDb(), folder));
  const expected = Object.fromEntries(
    Object.entries(meta.filas).filter(([, n]) => n > 0)
  );
  const found = Object.fromEntries(Object.entries(counts).filter(([, n]) => n > 0));
  report(
    countDifferences(expected, found),
    `Ensayo: el respaldo ${folder} se lee entero y trae las mismas filas (${meta.tablas.length} tablas).`
  );
}

/**
 * Corre el script de la restauración dentro del contenedor (F-233): el volcado
 * y el script entran con `docker cp`, pg_restore escribe el SQL de los datos
 * en un archivo de ahí y psql lo lee con `\i`; nada grande pasa por la entrada
 * estándar. Devuelve la salida de psql, o el error; los archivos se borran
 * siempre.
 */
function loadInContainer(db, folder, script) {
  const local = join(tmpdir(), `restaurar-local-${process.pid}.sql`);
  try {
    writeFileSync(local, script);
    const steps = [
      ["cp", join(folder, DUMP_FILE), `${db}:${RESTORE_FILES.dump}`],
      [
        "exec",
        db,
        "pg_restore",
        "--data-only",
        "-f",
        RESTORE_FILES.data,
        RESTORE_FILES.dump,
      ],
      ["cp", local, `${db}:${RESTORE_FILES.script}`],
      [
        "exec",
        db,
        "psql",
        "-X",
        "-q",
        "-At",
        "-U",
        LOCAL_SUPERUSER,
        "-d",
        "postgres",
        "-v",
        "ON_ERROR_STOP=1",
        "-f",
        RESTORE_FILES.script,
      ],
    ];
    let out = "";
    for (const args of steps) {
      const r = run("docker", args);
      if (!r.ok) return { error: `docker ${args[0]}: ${(r.stderr || r.stdout).trim()}` };
      out = r.stdout;
    }
    return { out };
  } finally {
    run("docker", [
      "exec",
      db,
      "rm",
      "-f",
      RESTORE_FILES.dump,
      RESTORE_FILES.data,
      RESTORE_FILES.script,
    ]);
    rmSync(local, { force: true });
  }
}

function restore(folderArg, { trial = false } = {}) {
  if (!folderArg)
    fail("Uso: node scripts/respaldar-local.mjs --restaurar <carpeta> [--probar]");
  const folder = resolve(folderArg);
  const meta = readMeta(folder);
  const { db, apiUrl } = localStack();
  if (!sameMigrations(meta.migraciones, migrationsOf(db))) {
    fail(
      "Las migraciones de la base no son las del respaldo: el esquema cambió y los datos no calzarían. Restaura antes de aplicar migraciones nuevas."
    );
  }
  // Los respaldos de antes de F-233 no anotan el host: la base del dueño usa
  // el de la pila local (`app-local.mjs host-local`).
  const storageHost = meta.storageHost ?? new URL(apiUrl).origin;
  if (!storageOrigin(storageHost))
    fail(`El respaldo anota un host de Storage inválido: ${storageHost}`);
  const script = restoreSql(meta.tablas, includeFileSql(RESTORE_FILES.data), {
    storageHost,
    trial,
  });
  const result = loadInContainer(db, folder, script);
  if (result.error) fail(`La restauración no entró (no cambió nada): ${result.error}`);
  if (trial) {
    return report(
      countDifferences(meta.filas, parseCounts(result.out)),
      `Prueba: ${folder} entra entero con el host de Storage ${storageHost} y trae las mismas filas (${meta.tablas.length} tablas). Se deshizo: la base no cambió.`
    );
  }
  console.log(`Comprobantes: la base acepta los de ${storageHost}, como al respaldar.`);
  report(
    countDifferences(meta.filas, countsOf(db, meta.tablas)),
    `Restaurado ${folder}: las ${meta.tablas.length} tablas tienen las mismas filas que al respaldar.`
  );
}

const [mode, folderArg, option] = process.argv.slice(2);
if (!mode) backup();
else if (mode === "--ensayo") rehearse(folderArg);
else if (mode === "--restaurar" && (!option || option === "--probar"))
  restore(folderArg, { trial: option === "--probar" });
else
  fail(
    "Uso: node scripts/respaldar-local.mjs [--ensayo [carpeta] | --restaurar <carpeta> [--probar]]"
  );
