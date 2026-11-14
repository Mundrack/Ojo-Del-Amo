/**
 * Lo común de las pruebas con dos sesiones a la vez (`verificar-candado-ia`,
 * `verificar-bloqueo-reservas` y `verificar-bloqueo-stock`, paso `candado` de
 * `npm run ci:local`): solo corren contra el Supabase local, cada sesión es un
 * `psql` propio y se avisan con candados de aviso, que se miran en `pg_locks`
 * (se lee de nuevo en cada consulta; `pg_stat_activity`, no: queda fijo dentro
 * de la transacción).
 *
 *   DB_URL=postgresql://… node scripts/verificar-…mjs          (la CI)
 *   PSQL_DOCKER=supabase_db_<proyecto> node scripts/verificar-…mjs
 *                                    (la laptop sin psql: el del contenedor)
 *
 * DB_URL se pasa por el entorno y nunca se lee de `.env.local`.
 */
import { spawn } from "node:child_process";

/** Lo más que una sesión espera a la otra (s): si se pasa, falla. */
export const WAIT_S = 20;

/**
 * El psql de la prueba: el de la máquina con DB_URL o, con PSQL_DOCKER, el del
 * contenedor local. Fuera del Supabase local corta con el código 2 y dice por
 * qué (`why`: lo que la prueba escribe mientras corre).
 * @param {string} why
 * @returns {(sql: string) => Promise<{code: number, out: string}>}
 */
export function localPsql(why) {
  const dbUrl = process.env.DB_URL ?? "";
  const docker = process.env.PSQL_DOCKER ?? "";
  let host = "";
  try {
    host = new URL(dbUrl).hostname;
  } catch {
    host = "";
  }
  if (
    docker
      ? !docker.startsWith("supabase_db_")
      : !["127.0.0.1", "localhost"].includes(host)
  ) {
    console.error(
      `${why}: solo corre contra el Supabase local (DB_URL de \`supabase status -o env\` o PSQL_DOCKER).`
    );
    process.exit(2);
  }
  const [command, args] = docker
    ? ["docker", ["exec", "-i", docker, "psql", "-U", "postgres", "-d", "postgres"]]
    : ["psql", [dbUrl]];
  return (sql) =>
    new Promise((resolve) => {
      const child = spawn(
        command,
        [...args, "-X", "-q", "-At", "-v", "ON_ERROR_STOP=1"],
        {
          stdio: ["pipe", "pipe", "pipe"],
        }
      );
      let out = "";
      child.stdout.on("data", (d) => (out += d));
      child.stderr.on("data", (d) => (out += d));
      child.on("error", (err) => resolve({ code: 2, out: `${out}${err.message}` }));
      child.on("close", (code) => resolve({ code: code ?? 1, out }));
      child.stdin.end(sql);
    });
}

/**
 * La clave (SQL) de un candado de aviso de la prueba.
 * @param {string} name
 */
export const signalKey = (name) => `hashtextextended(${sqlText(name)}, 0)`;

/**
 * ¿Alguien tiene el candado de aviso `name`? (Condición SQL sobre pg_locks.)
 * @param {string} name
 */
export const signalHeld = (name) =>
  `exists (select 1 from pg_locks where locktype = 'advisory' and objsubid = 1 and granted
             and ((classid::bigint << 32) | objid::bigint) = ${signalKey(name)})`;

/**
 * ¿Quien tiene el candado de aviso `name` está esperando otro bloqueo?
 * @param {string} name
 */
export const holderIsWaiting = (name) =>
  `exists (select 1 from pg_locks w
             where not w.granted
               and w.pid in (select pid from pg_locks where locktype = 'advisory' and objsubid = 1 and granted
                               and ((classid::bigint << 32) | objid::bigint) = ${signalKey(name)}))`;

/**
 * Espera, dentro de un bloque plpgsql que declara `v_until`, a que se cumpla
 * `condition`; si se pasa la hora, falla con `message`.
 * @param {string} condition
 * @param {string} message
 */
export const waitFor = (condition, message) => `
  loop
    exit when ${condition};
    if clock_timestamp() > v_until then
      raise exception 'FALLA bloqueo: %', ${sqlText(message)};
    end if;
    perform pg_sleep(0.05);
  end loop;`;

/**
 * Un texto como literal de SQL (con sus comillas duplicadas).
 * @param {string} text
 */
export function sqlText(text) {
  return `'${String(text).replaceAll("'", "''")}'`;
}

/**
 * Corre las dos sesiones a la vez y junta sus fallas (con lo que escribieron).
 * @param {(sql: string) => Promise<{code: number, out: string}>} psql
 * @param {Array<[string, string]>} sessions  pares [nombre, sql]
 * @returns {Promise<string[]>}
 */
export async function runTogether(psql, sessions) {
  const results = await Promise.all(sessions.map(([, sql]) => psql(sql)));
  return results.flatMap((r, i) =>
    r.code === 0 ? [] : [`Sesión ${sessions[i][0]}:\n${r.out.trim()}`]
  );
}
