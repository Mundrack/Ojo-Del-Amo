// Lógica pura de `npm run ci:local` (fila 1.9 del plan de la fase 2; docs/08,
// «npm run ci:local»): las opciones, el plan de pasos, la lectura de
// `supabase status`, la guardia de «solo esta máquina» y los textos del
// resumen. No corre comandos ni usa la red, para probarla sin Docker en
// tests/unit/ci-local.test.ts. Lo que corre vive en scripts/ci-local.mjs.

/** La CLI que fija la CI (`supabase/setup-cli`) y `scripts/generar-tipos.mjs`: con otra, los tipos podrían salir distintos. */
export const SUPABASE_CLI_PINNED = "supabase@2.120.0";
/** La CLI para `status` y `functions serve`, como los demás scripts locales (`ai-semana`). */
export const SUPABASE_CLI = "supabase@2";

/** Claves de `supabase status -o env` que usa la revisión. Sus valores nunca se imprimen. */
export const REQUIRED_STATUS_KEYS = [
  "API_URL",
  "ANON_KEY",
  "SERVICE_ROLE_KEY",
  "JWT_SECRET",
  "DB_URL",
];

/** Hosts que cuentan como «esta máquina». Cualquier otro (producción incluida) se rechaza. */
const LOCAL_HOSTS = new Set(["127.0.0.1", "localhost", "[::1]"]);

/**
 * El admin de las pruebas en el Supabase local: se crea si falta y se queda.
 * No es el del dueño (OWNER_LOCAL_ADMIN_EMAIL): ese tiene su app
 * autenticadora y las e2e se quedarían en la pantalla del código (B2 del plan
 * de cierre, docs/dueno/planes/plan-cierre-2026-10-23.md).
 */
export const LOCAL_ADMIN_EMAIL = "pruebas@local.test";
/** El admin con el que el dueño revisa su base local: ci:local nunca lo usa ni le quita nada. */
export const OWNER_LOCAL_ADMIN_EMAIL = "admin@local.test";
/** Su contraseña si no viene ADMIN_PASSWORD: solo vale en el Supabase local. */
export const DEFAULT_LOCAL_ADMIN_PASSWORD = "DemoLocal-2026-xyz";
/** Contraseña del cliente de prueba de cada corrida (solo vale en el Supabase local). */
export const TEST_CLIENT_PASSWORD = "ClienteLocal-2026-xyz";

/** Lo deja el paso build: contra qué Supabase se armó `.next`. Las e2e lo exigen. */
export const BUILD_MARKER = ".next/ci-local.json";
/** Dirección de las e2e: la de playwright.config.ts (Auth y csp.spec.ts esperan el puerto 3000). */
export const E2E_BASE_URL = "http://127.0.0.1:3000";
/** Espera a las Edge Functions como la CI: hasta 60 intentos, cada 3 s. */
export const FUNCTIONS_WAIT = { attempts: 60, intervalMs: 3_000 };
/** Día ficticio de las corridas del vigilante con archivos de prueba (el mismo de la CI). */
export const VIGILANTE_FIXTURE_DAY = "2098-12-20";

/**
 * Variables de la terminal que no pasan a los pasos: apuntarían a otra base
 * (la de producción de .env.local, por ejemplo), a otro servidor o a archivos
 * de tokens. Lo que un paso necesita lo pone ci-local con los valores locales.
 */
export const BLOCKED_ENV_KEYS = [
  "NEXT_PUBLIC_SUPABASE_URL",
  "NEXT_PUBLIC_SUPABASE_ANON_KEY",
  "SUPABASE_JWT_SECRET",
  "ADMIN_EMAIL",
  "ADMIN_PASSWORD",
  "TEST_CLIENT_EMAIL",
  "TEST_CLIENT_PASSWORD",
  "LEGAL_WATCH_TOKEN",
  "DATABASE_URL",
  "SUPABASE_DB_URL",
  "DB_URL",
  "DB_CONTAINER",
  "PSQL_DOCKER",
  "VIGILANTE_URL",
  "VIGILANTE_TOKEN",
  "VIGILANTE_TOKEN_FILE",
  "GITHUB_TOKEN",
  "GITHUB_TOKEN_FILE",
  "PLAYWRIGHT_BASE_URL",
];

/**
 * Los pasos, en el orden del job `schema` de .github/workflows/ci.yml.
 * `needs` es lo que `--solo` corre antes porque el paso lo usa: las funciones
 * servidas, los usuarios, los límites en cero y la corrida de conservación
 * que la suite busca cuando corre como en la CI.
 * @type {ReadonlyArray<{id: string, title: string, needs: string[]}>}
 */
export const STEPS = Object.freeze([
  { id: "funciones", title: "Edge Functions servidas (como la CI)", needs: [] },
  { id: "tipos", title: "Tipos de la base al día (lib/database.types.ts)", needs: [] },
  { id: "usuarios", title: "Admin y cliente de prueba", needs: [] },
  {
    id: "limites",
    title:
      "Límites de intentos en cero, la pila marcada como local y la cuenta de prueba para transferir",
    needs: [],
  },
  { id: "privilegios", title: "Privilegios contra la lista blanca", needs: [] },
  { id: "conservacion", title: "Jobs de conservación como postgres", needs: [] },
  // D82: varias pruebas SQL crean transferencias del público (la cuenta de prueba).
  {
    id: "sql",
    title: "Pruebas SQL como postgres (scripts/sql/suite.json)",
    needs: ["limites"],
  },
  {
    id: "candado",
    title:
      "Dos sesiones a la vez: el candado de la IA y los bloqueos de reservas y stock",
    needs: [],
  },
  {
    id: "vigilante",
    title: "Vigilante con los archivos de prueba",
    needs: ["funciones"],
  },
  {
    id: "esquema",
    title: "Suite del esquema (verify:schema)",
    needs: ["funciones", "usuarios", "limites", "conservacion"],
  },
  {
    id: "carga",
    title: "Carga: create_order de a uno y 100 pedidos de la web a la vez",
    needs: ["limites"],
  },
  { id: "build", title: "Build contra el Supabase local", needs: [] },
  {
    id: "e2e",
    title: "Pruebas e2e (Playwright)",
    needs: ["funciones", "usuarios", "limites"],
  },
]);

/** Los ids de los pasos, en orden. */
export const STEP_IDS = STEPS.map((step) => step.id);

/** Opciones sin valor y el campo que encienden. */
const FLAGS = {
  "--seguir": "keepGoing",
  "--sin-e2e": "skipE2e",
  "--sin-build": "skipBuild",
  "--con-vigilante": "withWatcher",
  "--limpiar-factores-pruebas": "clearTestFactors",
  "--guardar": "save",
  "--ayuda": "help",
  "--help": "help",
  "-h": "help",
};

/**
 * @typedef {object} CiLocalOptions
 * @property {boolean} keepGoing   --seguir: no parar en el primer fallo
 * @property {boolean} skipE2e     --sin-e2e: sin Playwright
 * @property {boolean} skipBuild   --sin-build: sin el build
 * @property {boolean} withWatcher --con-vigilante: suma el vigilante
 * @property {boolean} clearTestFactors --limpiar-factores-pruebas: quita las apps del admin de pruebas
 * @property {boolean} save        --guardar: deja el resumen en docs/historial/pruebas
 * @property {string | null} only  --solo <paso>
 * @property {boolean} help        --ayuda
 */

/**
 * Lee las opciones de la línea de comandos.
 * @param {string[]} argv lo que va después de `npm run ci:local --`
 * @returns {{ok: true, options: CiLocalOptions} | {ok: false, error: string}}
 */
export function parseArgs(argv) {
  /** @type {CiLocalOptions} */
  const options = {
    keepGoing: false,
    skipE2e: false,
    skipBuild: false,
    withWatcher: false,
    clearTestFactors: false,
    save: false,
    only: null,
    help: false,
  };
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (Object.hasOwn(FLAGS, arg)) {
      options[FLAGS[arg]] = true;
    } else if (arg === "--solo" || arg.startsWith("--solo=")) {
      const value = arg === "--solo" ? argv[++i] : arg.slice("--solo=".length);
      if (!value || value.startsWith("-")) {
        return {
          ok: false,
          error: "A --solo le falta el paso (por ejemplo: --solo esquema).",
        };
      }
      options.only = value;
    } else {
      return { ok: false, error: `No conozco la opción «${arg}».` };
    }
  }
  if (options.only !== null && !STEP_IDS.includes(options.only)) {
    return {
      ok: false,
      error: `No hay un paso «${options.only}». Los pasos son: ${STEP_IDS.join(", ")}.`,
    };
  }
  if (
    options.only !== null &&
    (options.skipE2e || options.skipBuild || options.withWatcher)
  ) {
    return {
      ok: false,
      error: "--solo no se combina con --sin-e2e, --sin-build ni --con-vigilante.",
    };
  }
  return { ok: true, options };
}

/**
 * El texto de `--ayuda`.
 * @returns {string}
 */
export function usage() {
  return [
    "Uso: npm run ci:local -- [opciones]",
    "",
    "Repite en esta máquina la revisión pesada de la CI (job schema de ci.yml)",
    "contra el Supabase LOCAL ya levantado. Nunca contra producción.",
    "",
    "Opciones:",
    "  --seguir          no para en el primer fallo",
    "  --sin-e2e         sin las pruebas de Playwright",
    "  --sin-build       sin el build (las e2e usan el último build de ci:local)",
    "  --con-vigilante   suma el vigilante con archivos de prueba (necesita pdftotext)",
    `  --limpiar-factores-pruebas  quita las apps autenticadoras de ${LOCAL_ADMIN_EMAIL}`,
    "                    (las deja una e2e de MFA cortada; nunca toca las del dueño)",
    "  --guardar         deja el resumen de la corrida en docs/historial/pruebas/",
    "  --solo <paso>     un solo paso, con lo que necesita antes",
    "  --ayuda           este texto",
    "",
    `Pasos: ${STEP_IDS.join(", ")}`,
  ].join("\n");
}

/**
 * Los pasos que tocan, en el orden de la CI.
 * @param {CiLocalOptions} options
 * @returns {string[]} ids de STEPS
 */
export function planSteps(options) {
  if (options.only !== null) {
    const step = STEPS.find((s) => s.id === options.only);
    const wanted = new Set([...(step?.needs ?? []), options.only]);
    return STEP_IDS.filter((id) => wanted.has(id));
  }
  const skipped = new Set([
    ...(options.withWatcher ? [] : ["vigilante"]),
    ...(options.skipBuild ? ["build"] : []),
    ...(options.skipE2e ? ["e2e"] : []),
  ]);
  return STEP_IDS.filter((id) => !skipped.has(id));
}

/**
 * Lee la salida de `supabase status -o env` (líneas CLAVE="valor"); ignora
 * avisos y líneas vacías.
 * @param {string} text
 * @returns {Record<string, string>}
 */
export function parseStatusEnv(text) {
  /** @type {Record<string, string>} */
  const env = {};
  for (const line of text.split(/\r?\n/)) {
    const match = /^([A-Z][A-Z0-9_]*)=(.*)$/.exec(line.trim());
    if (match) env[match[1]] = match[2].trim().replace(/^"(.*)"$/, "$1");
  }
  return env;
}

/**
 * ¿La URL apunta a esta máquina? Mira solo el host: 127.0.0.1, localhost o ::1.
 * @param {unknown} value
 * @returns {boolean}
 */
export function isLocalUrl(value) {
  if (typeof value !== "string") return false;
  try {
    return LOCAL_HOSTS.has(new URL(value).hostname);
  } catch {
    return false;
  }
}

/**
 * El host de una URL, sin usuario ni contraseña, para los mensajes.
 * @param {string} value
 * @returns {string}
 */
function hostOf(value) {
  try {
    return new URL(value).host || "(sin host)";
  } catch {
    return "(no es una URL)";
  }
}

/**
 * Revisa lo que devolvió `supabase status`: las cinco claves, y que la API y
 * la base sean de esta máquina. Los mensajes nombran claves y hosts, nunca
 * valores.
 * @param {Record<string, string>} env
 * @returns {{ok: true} | {ok: false, error: string}}
 */
export function checkStatus(env) {
  const missing = REQUIRED_STATUS_KEYS.filter((key) => !env[key]);
  if (missing.length > 0) {
    return {
      ok: false,
      error: `\`supabase status\` no devolvió ${missing.join(", ")}: ¿está levantado el Supabase local?`,
    };
  }
  for (const [key, what] of [
    ["API_URL", "La API"],
    ["DB_URL", "La base"],
  ]) {
    if (!isLocalUrl(env[key])) {
      return {
        ok: false,
        error: `${what} de \`supabase status\` no es de esta máquina (${hostOf(env[key])}). ci:local solo corre contra el Supabase local.`,
      };
    }
  }
  return { ok: true };
}

/**
 * El `project_id` de supabase/config.toml, saneado como lo hace la CLI al
 * nombrar los contenedores: lo que no sea letra, número, «_», «.» o «-» pasa
 * a «_», y no empieza con «_», «.» ni «-».
 * @param {string} toml
 * @returns {string | null}
 */
export function projectIdFromConfig(toml) {
  const match = /^\s*project_id\s*=\s*"([^"]*)"/m.exec(toml);
  if (!match) return null;
  const id = match[1].replace(/[^a-zA-Z0-9_.-]+/g, "_").replace(/^[_.-]+/, "");
  return id || null;
}

/**
 * El contenedor de la base local: ahí corre psql, así la laptop no lo necesita.
 * @param {string} projectId
 * @returns {string}
 */
export function dbContainer(projectId) {
  return `supabase_db_${projectId}`;
}

/**
 * El contenedor que levanta `supabase functions serve`.
 * @param {string} projectId
 * @returns {string}
 */
export function edgeRuntimeContainer(projectId) {
  return `supabase_edge_runtime_${projectId}`;
}

/** Un nombre de prueba de la lista: `verificar-algo.sql`, sin carpetas (no sale de scripts/sql). */
const SQL_SUITE_FILE = /^verificar-[a-z0-9-]+\.sql$/;

/**
 * Valida scripts/sql/suite.json y devuelve sus pruebas, en orden.
 * @param {unknown} suite el JSON ya leído
 * @returns {string[]}
 * @throws {Error} si la lista falta, está vacía o nombra algo que no es una prueba
 */
export function sqlSuiteFiles(suite) {
  const files =
    suite && typeof suite === "object" && "archivos" in suite ? suite.archivos : null;
  if (!Array.isArray(files) || files.length === 0) {
    throw new Error("scripts/sql/suite.json no tiene la lista «archivos».");
  }
  const bad = files.filter((f) => typeof f !== "string" || !SQL_SUITE_FILE.test(f));
  if (bad.length > 0) {
    throw new Error(
      `scripts/sql/suite.json nombra algo que no es una prueba: ${bad.join(", ")}`
    );
  }
  return files;
}

/** Lo que una prueba incluye con `\ir`: un archivo de scripts/sql, sin carpetas. */
const SQL_INCLUDE_FILE = /^[a-z0-9-]+\.sql$/;
const SQL_INCLUDE_LINE = /^\\ir[ \t]+(\S+)[ \t]*\r?$/gm;

/**
 * Reemplaza cada línea `\ir archivo.sql` de una prueba por ese archivo de
 * scripts/sql (las pruebas del sembrador incluyen sembrar-operacion.sql,
 * B5). ci-local le pasa el SQL a psql por la entrada, donde `\ir` no tiene
 * una carpeta desde la cual leer; en la CI, `psql -f` sí la tiene y lo
 * resuelve solo. Sin carpetas ni inclusiones anidadas.
 * @param {string} sql la prueba
 * @param {(name: string) => string} read lee un archivo de scripts/sql
 * @returns {string}
 * @throws {Error} si incluye algo fuera de scripts/sql o un archivo que incluye otro
 */
export function expandSqlIncludes(sql, read) {
  return sql.replace(SQL_INCLUDE_LINE, (_, name) => {
    if (!SQL_INCLUDE_FILE.test(name)) {
      throw new Error(
        `\\ir solo incluye un archivo de scripts/sql, sin carpetas: ${name}`
      );
    }
    const included = read(name);
    if (/^\\ir[ \t]/m.test(included)) {
      throw new Error(`${name} incluye otro archivo: no se anidan`);
    }
    return included;
  });
}

/**
 * Los tipos como los escribe scripts/generar-tipos.mjs (sin BOM y con LF).
 * @param {string} text
 * @returns {string}
 */
export function normalizeTypes(text) {
  return text.replace(/^﻿/, "").replace(/\r\n/g, "\n");
}

/**
 * La primera línea en que dos textos difieren (contando desde 1), o null si
 * son iguales.
 * @param {string} current lo que está en el repo
 * @param {string} expected lo que sale de la base
 * @returns {{line: number, current: string, expected: string} | null}
 */
export function firstDifference(current, expected) {
  if (current === expected) return null;
  const a = current.split("\n");
  const b = expected.split("\n");
  const end = "(fin del archivo)";
  for (let i = 0; i < Math.max(a.length, b.length); i++) {
    if (a[i] !== b[i])
      return { line: i + 1, current: a[i] ?? end, expected: b[i] ?? end };
  }
  return null;
}

/**
 * Un texto como literal de SQL (comillas simples duplicadas), para lo que va
 * por la entrada de psql.
 * @param {string} value
 * @returns {string}
 */
export function sqlLiteral(value) {
  return `'${String(value).replaceAll("'", "''")}'`;
}

/** Lo que puede ir sin comillas por una consola, en Windows y en POSIX. */
const SHELL_SAFE_ARG = /^[\w@.:=/-]+$/;

/**
 * ¿El argumento puede pasar por una consola sin comillas? npm y npx son .cmd
 * en Windows y solo corren con consola: ci-local no les pasa otra cosa.
 * @param {string} arg
 * @returns {boolean}
 */
export function isShellSafeArg(arg) {
  return SHELL_SAFE_ARG.test(arg);
}

/**
 * El entorno de un paso: el de la terminal sin BLOCKED_ENV_KEYS, más lo que
 * el paso necesita.
 * @param {Record<string, string | undefined>} base normalmente process.env
 * @param {Record<string, string>} extra
 * @returns {Record<string, string | undefined>}
 */
export function stepEnv(base, extra) {
  const env = { ...base };
  for (const key of BLOCKED_ENV_KEYS) delete env[key];
  return { ...env, ...extra };
}

/**
 * Correo del cliente de prueba de una corrida (la suite lo borra al final,
 * como en la CI; si no llega a hacerlo, lo borra ci-local).
 * @param {number} now milisegundos desde 1970
 * @returns {string}
 */
export function testClientEmail(now) {
  return `cliente-${now}@local.test`;
}

/**
 * ¿ci:local puede quitar las apps autenticadoras de esta cuenta? Solo las del
 * admin de pruebas (una e2e de MFA cortada a medias deja la suya); las del
 * dueño, nunca.
 * @param {string} email
 * @returns {boolean}
 */
export function canClearFactors(email) {
  return email === LOCAL_ADMIN_EMAIL && email !== OWNER_LOCAL_ADMIN_EMAIL;
}

/**
 * El aviso del paso `usuarios` cuando el admin de las e2e tiene una app
 * autenticadora verificada: con ella el panel pide el código y las e2e se
 * quedarían en esa pantalla. Null si no tiene ninguna.
 * @param {string} email el admin de las e2e
 * @param {number} verifiedFactors cuántas apps verificadas tiene
 * @returns {string[] | null}
 */
export function mfaGuardMessage(email, verifiedFactors) {
  if (!(verifiedFactors > 0)) return null;
  const apps =
    verifiedFactors === 1
      ? "una app autenticadora"
      : `${verifiedFactors} apps autenticadoras`;
  return [
    `${email} tiene ${apps}: el panel le pide el código y las e2e se quedarían en esa pantalla.`,
    canClearFactors(email)
      ? "Suele quedar de una e2e de MFA cortada a medias. Repite con --limpiar-factores-pruebas para quitarla."
      : `ci:local no limpia esa cuenta: las e2e entran con ${LOCAL_ADMIN_EMAIL}.`,
  ];
}

/**
 * ¿El build de `.next` lo hizo ci:local contra este Supabase local, y nadie
 * lo rehízo después? Las e2e no corren sobre otro: uno hecho con .env.local
 * apuntaría a producción.
 * @param {unknown} marker el JSON de BUILD_MARKER, o null si no existe
 * @param {string} apiUrl la API local de esta corrida
 * @param {number | null} buildIdMtimeMs cuándo se escribió `.next/BUILD_ID` (null si no hay build)
 * @returns {boolean}
 */
export function isLocalBuildMarker(marker, apiUrl, buildIdMtimeMs) {
  if (!marker || typeof marker !== "object") return false;
  if (!("apiUrl" in marker) || !("builtAt" in marker)) return false;
  const builtAt = typeof marker.builtAt === "string" ? Date.parse(marker.builtAt) : NaN;
  if (buildIdMtimeMs === null || Number.isNaN(builtAt) || buildIdMtimeMs > builtAt)
    return false;
  return marker.apiUrl === apiUrl && isLocalUrl(apiUrl);
}

const MS_PER_SECOND = 1_000;
const SECONDS_PER_MINUTE = 60;

/**
 * Una duración legible: «4,2 s» o «3 min 5 s».
 * @param {number} ms milisegundos
 * @returns {string}
 */
export function formatDuration(ms) {
  if (ms < SECONDS_PER_MINUTE * MS_PER_SECOND) {
    return `${(ms / MS_PER_SECOND).toFixed(1).replace(".", ",")} s`;
  }
  const total = Math.round(ms / MS_PER_SECOND);
  return `${Math.floor(total / SECONDS_PER_MINUTE)} min ${total % SECONDS_PER_MINUTE} s`;
}

/** La marca de cada resultado en el resumen. */
const MARKS = { ok: "✓", fail: "✗", pending: "–" };

/**
 * @typedef {object} StepResult
 * @property {string} title
 * @property {"ok" | "fail" | "pending"} status pending: no llegó a correr
 * @property {number} ms
 */

/**
 * Las líneas del resumen final, alineadas: marca, paso y tiempo.
 * @param {StepResult[]} results
 * @returns {string[]}
 */
export function summaryLines(results) {
  const width = Math.max(0, ...results.map((r) => r.title.length));
  return results.map((r) => {
    const time = r.status === "pending" ? "sin correr" : formatDuration(r.ms);
    return `  ${MARKS[r.status]} ${r.title.padEnd(width)}  ${time}`;
  });
}

/**
 * La última línea del resumen.
 * @param {StepResult[]} results
 * @returns {string}
 */
export function verdict(results) {
  const failed = results.filter((r) => r.status === "fail").length;
  if (failed === 0) {
    return `Todo en verde (${results.length} ${results.length === 1 ? "paso" : "pasos"}).`;
  }
  return failed === 1
    ? "Falló 1 paso: el detalle está arriba."
    : `Fallaron ${failed} pasos: el detalle está arriba.`;
}

// ------------------------------------------- la tarea unpaid-expiry (F-269)

/**
 * La tarea de pg_cron que cancela cada 15 minutos los pedidos viejos sin
 * pagar (4.2). Las pruebas siembran algunos a propósito, así que el paso
 * `limites` la pausa; al terminar, ci:local la devuelve como estaba.
 */
export const UNPAID_EXPIRY_JOB = "unpaid-expiry";
/** Cómo está la tarea antes de pausarla: «t», «f» o nada si no existe en esta base. */
export const UNPAID_EXPIRY_STATE_SQL = `select active from cron.job where jobname = ${sqlLiteral(UNPAID_EXPIRY_JOB)};`;
/** La pausa del paso `limites`. */
export const UNPAID_EXPIRY_PAUSE_SQL = `select count(cron.alter_job(jobid, active := false)) from cron.job where jobname = ${sqlLiteral(UNPAID_EXPIRY_JOB)};`;

/**
 * Lee la salida de UNPAID_EXPIRY_STATE_SQL: true (activa), false (pausada) o
 * null si la tarea no existe. Otra cosa es un error: sin saber cómo estaba,
 * no se pausa.
 * @param {string} text la salida de `psql -At`
 * @returns {boolean | null}
 */
export function parseJobActive(text) {
  const value = text.trim();
  if (value === "") return null;
  if (value === "t" || value === "f") return value === "t";
  throw new Error(`No entiendo el estado de ${UNPAID_EXPIRY_JOB}: «${value}».`);
}

/**
 * La sentencia que devuelve la tarea al estado que tenía antes de la corrida.
 * @param {boolean} active el que guardó el paso `limites`
 * @returns {string}
 */
export function unpaidExpiryRestoreSql(active) {
  if (typeof active !== "boolean") {
    throw new TypeError(`El estado de ${UNPAID_EXPIRY_JOB} tiene que ser true o false.`);
  }
  return `select count(cron.alter_job(jobid, active := ${active})) from cron.job where jobname = ${sqlLiteral(UNPAID_EXPIRY_JOB)};`;
}

/**
 * La línea del resumen: cómo estaba la tarea antes de la corrida y qué pasó
 * al devolverla.
 * @param {{before: boolean | null, error?: string}} state
 * @returns {string}
 */
export function unpaidExpiryLine(state) {
  if (state.before === null) return `${UNPAID_EXPIRY_JOB}: no existe en esta base.`;
  const was = state.before ? "estaba activa" : "ya estaba pausada antes de la corrida";
  if (state.error)
    return `${UNPAID_EXPIRY_JOB}: ${was} y no se pudo devolver: ${state.error}`;
  return `${UNPAID_EXPIRY_JOB}: ${was}; ${state.before ? "devuelta" : "sigue pausada"}.`;
}

// ------------------------------------------- la cuenta de prueba para transferir (D82)

/**
 * D82 (F-349): la web ofrece la transferencia solo con una cuenta guardada
 * (`get_payment_options.transfer`), y las pruebas crean transferencias del
 * público. Si la base no tiene cuenta, el paso `limites` pone esta y
 * ci:local la borra al terminar. Nunca va en supabase/seed.sql: la semilla
 * también se aplica al levantar un proyecto nuevo (docs/08), y la web de ese
 * restaurante ofrecería transferir a una cuenta que no existe.
 */
export const TEST_BANK_ACCOUNT = Object.freeze({
  bank: "Banco de prueba (ci:local)",
  accountType: "Ahorros",
  accountNumber: "0000000001",
  holder: "Cuenta de prueba de ci:local",
});
const TEST_ACCOUNT_COLUMNS = {
  bank: TEST_BANK_ACCOUNT.bank,
  account_type: TEST_BANK_ACCOUNT.accountType,
  account_number: TEST_BANK_ACCOUNT.accountNumber,
  holder_name: TEST_BANK_ACCOUNT.holder,
};
/** La crea solo si la base no tiene cuenta (nunca pisa una de verdad): devuelve 1 si la creó. */
export const TEST_ACCOUNT_INSERT_SQL = `insert into public.payment_settings (id, ${Object.keys(
  TEST_ACCOUNT_COLUMNS
).join(", ")}) values (1, ${Object.values(TEST_ACCOUNT_COLUMNS)
  .map(sqlLiteral)
  .join(", ")}) on conflict (id) do nothing returning id;`;
/** La borra solo si sigue siendo la de prueba, con todos sus datos: nunca una cuenta de verdad. */
export const TEST_ACCOUNT_DELETE_SQL = `delete from public.payment_settings where id = 1 and ${Object.entries(
  TEST_ACCOUNT_COLUMNS
)
  .map(([column, value]) => `${column} = ${sqlLiteral(value)}`)
  .join(" and ")} returning id;`;

// ------------------------------------------- el registro de cada corrida (B4.1)

/** Dónde queda el resumen de cada corrida con --guardar (registro de ejecución, ISO/IEC/IEEE 29119-3). */
export const HISTORY_DIR = "docs/historial/pruebas";

/**
 * Lo que dijo la suite del esquema al terminar: «2372/2372 verificaciones correctas».
 * @param {string} text toda su salida
 * @returns {{ok: number, total: number} | null}
 */
export function parseSchemaSummary(text) {
  const matches = [...text.matchAll(/(\d+)\/(\d+) verificaciones correctas/g)];
  const last = matches.at(-1);
  return last ? { ok: Number(last[1]), total: Number(last[2]) } : null;
}

/**
 * Lo que dijo Playwright al terminar: cuántas bien, fallidas, inestables
 * (pasaron al reintento) y saltadas. Null si no llegó a resumir.
 * @param {string} text toda su salida
 * @returns {{passed: number, failed: number, flaky: number, skipped: number} | null}
 */
export function parsePlaywrightSummary(text) {
  const count = (word) => {
    const all = [...text.matchAll(new RegExp(String.raw`^\s*(\d+) ${word}\b`, "gm"))];
    return all.length ? Number(all.at(-1)[1]) : 0;
  };
  const summary = {
    passed: count("passed"),
    failed: count("failed"),
    flaky: count("flaky"),
    skipped: count("skipped"),
  };
  return Object.values(summary).some((n) => n > 0) ? summary : null;
}

/**
 * El texto del detalle de las e2e para el resumen.
 * @param {{passed: number, failed: number, flaky: number, skipped: number}} s
 * @returns {string}
 */
export function playwrightDetail(s) {
  return `${s.passed} bien, ${s.failed} fallidas, ${s.flaky} inestables, ${s.skipped} saltadas`;
}

/**
 * El nombre del archivo del registro: la fecha de Quito y la rama (sin «/»).
 * Con `taken`, el primero libre (-2, -3…) si ese día ya hubo otra corrida.
 * @param {Date} date
 * @param {string} branch
 * @param {(name: string) => boolean} [taken]
 * @returns {string}
 */
export function historyFileName(date, branch, taken = () => false) {
  const day = new Date(date.getTime() - 5 * 60 * 60 * 1000).toISOString().slice(0, 10);
  const safe =
    branch.replace(/[^a-zA-Z0-9_-]+/g, "-").replace(/^-+|-+$/g, "") || "sin-rama";
  const base = `${day}-${safe}`;
  if (!taken(`${base}.md`)) return `${base}.md`;
  for (let n = 2; ; n++) if (!taken(`${base}-${n}.md`)) return `${base}-${n}.md`;
}

/**
 * La hora de Quito de una fecha: «2026-10-23 14:05».
 * @param {Date} date
 * @returns {string}
 */
export function quitoTime(date) {
  const iso = new Date(date.getTime() - 5 * 60 * 60 * 1000).toISOString();
  return `${iso.slice(0, 10)} ${iso.slice(11, 16)}`;
}

/**
 * @typedef {object} RunRecord
 * @property {Date} startedAt
 * @property {number} ms
 * @property {string} branch
 * @property {string} commit
 * @property {string[]} flags las opciones de la línea de comandos
 * @property {(StepResult & {detail?: string})[]} results
 * @property {string} [source] de dónde salió, si se reconstruyó de un registro viejo
 */

/**
 * El resumen en Markdown de una corrida (B4.1 del plan de cierre).
 * @param {RunRecord} run
 * @returns {string}
 */
export function resumenMarkdown(run) {
  const rows = run.results.map(
    (r) =>
      `| ${r.title} | ${MARKS[r.status]} | ${r.status === "pending" ? "sin correr" : formatDuration(r.ms)} | ${r.detail ?? ""} |`
  );
  return [
    `# ci:local · ${quitoTime(run.startedAt)} (Quito) · ${run.branch}`,
    "",
    `- **Commit:** \`${run.commit}\` (rama \`${run.branch}\`)`,
    `- **Opciones:** ${run.flags.length ? run.flags.map((f) => `\`${f}\``).join(" ") : "ninguna"}`,
    `- **Duración:** ${formatDuration(run.ms)}`,
    `- **Veredicto:** ${verdict(run.results)}`,
    ...(run.source ? [`- **Fuente:** ${run.source}`] : []),
    "",
    "| Paso | Resultado | Tiempo | Detalle |",
    "| --- | --- | --- | --- |",
    ...rows,
    "",
  ].join("\n");
}
