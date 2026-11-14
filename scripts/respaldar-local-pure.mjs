// Lógica pura de `scripts/respaldar-local.mjs` (B3.1 del plan de cierre): qué
// tablas guarda el respaldo de la base LOCAL del dueño, cómo se arman los
// comandos de pg_dump y pg_restore, el SQL de la restauración y la
// comparación de las filas. No corre comandos: se prueba en
// tests/unit/respaldar-local.test.ts sin Docker.

/**
 * Lo que se guarda: los datos del dueño, no el esquema (lo rehacen las
 * migraciones con `supabase db reset`). En `auth`, las cuentas, sus apps
 * autenticadoras y sus identidades (las sesiones se vuelven a abrir); en
 * Storage, los buckets y las filas de los archivos (los archivos mismos
 * viven en el contenedor de Storage y no viajan); Vault y las tareas de
 * pg_cron. Nunca las tablas de migraciones de Auth y Storage.
 */
export const BACKUP_TABLES = Object.freeze([
  "public.*",
  "auth.users",
  "auth.identities",
  "auth.mfa_factors",
  "storage.buckets",
  "storage.objects",
  "vault.secrets",
  "cron.job",
]);

/** Las tablas de `public` que no se guardan: se llenan solas y pesan. */
export const SKIPPED_PUBLIC_TABLES = Object.freeze(["public.rate_limits"]);

/**
 * Secuencias de fuera de `public` que van con sus tablas (las de `public`
 * entran con `public.*`): sin la de pg_cron, la próxima tarea nueva podría
 * repetir el id de una restaurada.
 */
export const BACKUP_SEQUENCES = Object.freeze(["cron.jobid_seq"]);

/** Dónde quedan los respaldos: fuera del repositorio, en las herramientas de la laptop. */
export const BACKUP_DIR = "../herramientas-claude/respaldos-local";

/** El superusuario del contenedor local: el único que restaura Auth, Vault y pg_cron. */
export const LOCAL_SUPERUSER = "supabase_admin";

/** El nombre de la carpeta de un respaldo: fecha y hora de Quito. */
export function backupFolderName(date) {
  const quito = new Date(date.getTime() - 5 * 60 * 60 * 1000);
  const iso = quito.toISOString();
  return `${iso.slice(0, 10)}-${iso.slice(11, 13)}${iso.slice(14, 16)}`;
}

/**
 * El nombre libre para un respaldo nuevo (F-251): si ya hay uno de ese minuto,
 * `-2`, `-3`… El orden por nombre sigue siendo el de la hora, así que «el
 * último» de `--ensayo` es el más nuevo.
 * @param {string} name el de `backupFolderName`
 * @param {(candidate: string) => boolean} taken si ya existe esa carpeta
 */
export function freeBackupFolderName(name, taken) {
  if (!taken(name)) return name;
  let n = 2;
  while (taken(`${name}-${n}`)) n++;
  return `${name}-${n}`;
}

/** Los argumentos de pg_dump dentro del contenedor: solo datos, formato propio. */
export function pgDumpArgs(outFile) {
  return [
    "-U",
    LOCAL_SUPERUSER,
    "-d",
    "postgres",
    "--data-only",
    "--format=custom",
    ...[...BACKUP_TABLES, ...BACKUP_SEQUENCES].map((t) => `--table=${t}`),
    ...SKIPPED_PUBLIC_TABLES.map((t) => `--exclude-table=${t}`),
    "-f",
    outFile,
  ];
}

/** La consulta que lista las tablas guardadas, para contar sus filas antes y después. */
export function tablesQuery() {
  const exact = BACKUP_TABLES.filter((t) => !t.endsWith(".*"))
    .map((t) => `'${t}'`)
    .join(", ");
  const skipped = SKIPPED_PUBLIC_TABLES.map((t) => `'${t}'`).join(", ");
  return [
    "select table_schema || '.' || table_name from information_schema.tables",
    "where table_type = 'BASE TABLE' and (",
    `  (table_schema = 'public' and table_schema || '.' || table_name not in (${skipped}))`,
    `  or table_schema || '.' || table_name in (${exact})`,
    ") order by 1;",
  ].join("\n");
}

/** Una consulta que cuenta las filas de cada tabla, una línea «tabla|filas». */
export function countQuery(tables) {
  if (tables.length === 0) return "select 1 where false;";
  return (
    tables
      .map((t) => {
        const [schema, name] = t.split(".");
        return `select '${t}' || '|' || count(*) from "${schema}"."${name}"`;
      })
      .join("\nunion all\n") + ";"
  );
}

/** Lee la salida «tabla|filas» de countQuery. */
export function parseCounts(text) {
  const out = {};
  for (const line of text.split(/\r?\n/)) {
    const m = /^([a-z_]+\.[a-z0-9_]+)\|(\d+)$/.exec(line.trim());
    if (m) out[m[1]] = Number(m[2]);
  }
  return out;
}

/** Las tablas cuyas filas no coinciden: [tabla, antes, después]. */
export function countDifferences(before, after) {
  const tables = [...new Set([...Object.keys(before), ...Object.keys(after)])].sort();
  return tables
    .filter((t) => (before[t] ?? 0) !== (after[t] ?? 0))
    .map((t) => [t, before[t] ?? 0, after[t] ?? 0]);
}

/**
 * Los archivos de la restauración dentro del contenedor de la base (F-233):
 * el volcado, el SQL de sus datos y el script que los carga. Por la entrada
 * estándar de `docker exec` el SQL de un respaldo grande se cortaba
 * («spawnSync docker EOF»), así que psql lo lee de un archivo.
 */
export const RESTORE_FILES = Object.freeze({
  dump: "/tmp/restaurar-datos.dump",
  data: "/tmp/restaurar-datos.sql",
  script: "/tmp/restaurar.sql",
});

/** La línea de psql que lee un archivo del contenedor; solo de /tmp y sin rarezas. */
export function includeFileSql(path) {
  if (!/^\/tmp\/[a-z0-9._-]+$/.test(path))
    throw new Error(`Archivo para \\i inválido: ${path}`);
  return `\\i ${path}`;
}

/**
 * El host de Storage con el que la base valida los comprobantes (F-233).
 * `app_storage_host()` nace con el de producción; `app-local.mjs host-local`
 * lo cambia por el de la pila local para que la base acepte lo que sube la
 * app local, y un `db reset` lo devuelve al de producción. Los CHECK
 * `orders_receipt_url_fmt` y `reservation_payments_receipt` comparan con él,
 * así que el respaldo lo anota y la restauración lo repone antes de cargar.
 */
export const STORAGE_HOST_QUERY = "select public.app_storage_host();";

/** Un origen `http(s)://host[:puerto]`, sin ruta ni nada más, o null. */
export function storageOrigin(value) {
  if (typeof value !== "string") return null;
  return /^https?:\/\/[a-z0-9.-]+(:[0-9]{1,5})?$/.test(value) ? value : null;
}

/** El SQL que repone `app_storage_host()` con ese origen, como `host-local`. */
export function storageHostSql(origin) {
  const host = storageOrigin(origin);
  if (!host) throw new Error(`Host de Storage inválido: ${origin}`);
  return `create or replace function public.app_storage_host() returns text language sql immutable as $$ select '${host}' $$;`;
}

/**
 * El SQL de la restauración, en una transacción: sin disparadores ni llaves
 * (`session_replication_role = replica`), repone el host de Storage si se
 * da, vacía las tablas guardadas y carga los datos (el SQL de pg_restore o,
 * desde F-233, la línea `\i` que lo lee). O entra todo o no entra nada. Con
 * `trial`, cuenta las filas cargadas y lo deshace: prueba el respaldo sin
 * cambiar la base.
 * @param {string[]} tables
 * @param {string} dataSql
 * @param {{ storageHost?: string, trial?: boolean }} [options]
 */
export function restoreSql(tables, dataSql, { storageHost, trial = false } = {}) {
  const list = tables.map((t) => {
    const [schema, name] = t.split(".");
    return `"${schema}"."${name}"`;
  });
  return [
    "begin;",
    "set local session_replication_role = replica;",
    ...(storageHost ? [storageHostSql(storageHost)] : []),
    `truncate ${list.join(", ")} cascade;`,
    dataSql.trim(),
    ...(trial ? [countQuery(tables), "rollback;"] : ["commit;"]),
    "",
  ].join("\n");
}

/** ¿Se puede restaurar? Solo si las migraciones de la base son las del respaldo. */
export function sameMigrations(saved, current) {
  return JSON.stringify([...saved].sort()) === JSON.stringify([...current].sort());
}
