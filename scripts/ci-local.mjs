#!/usr/bin/env node
/**
 * `npm run ci:local`: la revisión pesada de la CI en esta máquina (fila 1.9 del
 * plan de la fase 2; docs/08, «npm run ci:local»). Hace lo mismo que el job
 * `schema` de .github/workflows/ci.yml, contra el Supabase LOCAL que ya está
 * levantado, con un cronómetro por paso y un resumen al final.
 *
 *   npm run ci:local                      todos los pasos; para en el primer fallo
 *   npm run ci:local -- --seguir          sigue aunque un paso falle
 *   npm run ci:local -- --sin-e2e         sin Playwright (y --sin-build, sin el build)
 *   npm run ci:local -- --con-vigilante   suma el vigilante (necesita pdftotext)
 *   npm run ci:local -- --solo esquema    un paso, con lo que necesita antes
 *
 * Nunca toca producción: se niega si `supabase status` no apunta a esta
 * máquina, no lee .env.local, no deja pasar a los pasos las variables que
 * apuntarían a otra base y no imprime ninguna clave. Las e2e corren solo sobre
 * un build que hizo ci:local contra este Supabase y nunca reusan un servidor
 * abierto. El cliente de prueba se borra al final; el admin de las pruebas
 * (pruebas@local.test) se queda. El del dueño (admin@local.test, con su app
 * autenticadora) no se usa ni se toca. La lógica pura está en ci-local-pure.mjs.
 */
import { spawn, spawnSync } from "node:child_process";
import { createHash, randomBytes } from "node:crypto";
import {
  closeSync,
  existsSync,
  mkdirSync,
  openSync,
  readFileSync,
  rmSync,
  statSync,
  writeFileSync,
} from "node:fs";
import { connect } from "node:net";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import {
  BUILD_MARKER,
  canClearFactors,
  checkStatus,
  dbContainer,
  DEFAULT_LOCAL_ADMIN_PASSWORD,
  E2E_BASE_URL,
  edgeRuntimeContainer,
  expandSqlIncludes,
  firstDifference,
  formatDuration,
  FUNCTIONS_WAIT,
  HISTORY_DIR,
  historyFileName,
  isLocalBuildMarker,
  isShellSafeArg,
  LOCAL_ADMIN_EMAIL,
  mfaGuardMessage,
  normalizeTypes,
  parseArgs,
  parseJobActive,
  parsePlaywrightSummary,
  parseSchemaSummary,
  parseStatusEnv,
  planSteps,
  playwrightDetail,
  projectIdFromConfig,
  resumenMarkdown,
  sqlLiteral,
  sqlSuiteFiles,
  stepEnv,
  STEPS,
  summaryLines,
  SUPABASE_CLI,
  SUPABASE_CLI_PINNED,
  TEST_ACCOUNT_DELETE_SQL,
  TEST_ACCOUNT_INSERT_SQL,
  TEST_CLIENT_PASSWORD,
  testClientEmail,
  UNPAID_EXPIRY_PAUSE_SQL,
  UNPAID_EXPIRY_STATE_SQL,
  unpaidExpiryLine,
  unpaidExpiryRestoreSql,
  usage,
  verdict,
  VIGILANTE_FIXTURE_DAY,
} from "./ci-local-pure.mjs";

const ROOT = fileURLToPath(new URL("..", import.meta.url));
const IS_WINDOWS = process.platform === "win32";
/** npm y npx son .cmd en Windows: solo corren con consola. */
const WINDOWS_SHIMS = new Set(["npm", "npx"]);
const EXIT_FAILED = 1;
const EXIT_USAGE = 2;
const EXIT_INTERRUPTED = 130;
/** Salida máxima que se guarda de un comando (los tipos generados pesan ~1 MB). */
const MAX_OUTPUT_BYTES = 64 * 1024 * 1024;
/** Tiempo máximo de una llamada a la API local. */
const FETCH_TIMEOUT_MS = 10_000;
/** Tiempo máximo para ver si algo escucha en el puerto de las e2e. */
const PORT_PROBE_TIMEOUT_MS = 1_000;
/** Líneas del final que se muestran cuando algo falla. */
const TAIL_LINES = 40;
/** Líneas del error de `supabase status` que se muestran (el motivo, sin ruido). */
const STATUS_ERROR_LINES = 3;
/** Líneas del registro de `functions serve` que se muestran si no arrancan. */
const FUNCTIONS_LOG_LINES = 15;
/** Bytes del token del vigilante, como `openssl rand -hex 32` en la CI. */
const WATCH_TOKEN_BYTES = 32;
const HTTP_OK = 200;
const HTTP_UNPROCESSABLE = 422;
const NODE_FLAGS = ["--disable-warning=MODULE_TYPELESS_PACKAGE_JSON"];
const SUITE_FILE = "scripts/sql/suite.json";
/** Las pruebas con dos sesiones a la vez (paso `candado`). */
const LOCK_CHECKS = [
  "scripts/verificar-candado-ia.mjs",
  "scripts/verificar-bloqueo-reservas.mjs",
  "scripts/verificar-bloqueo-stock.mjs",
];
/** La prueba de carga de create_order (paso `carga`, T4). */
const LOAD_CHECK = "scripts/carga/create-order.mjs";
const VIGILANTE_RUN_CHECK = "scripts/sql/verificar-vigilante-corrida.sql";
const VIGILANTE_PDF = "tests/fixtures/vigilante/registro-oficial-prueba.pdf";

const log = (line) => console.log(`  ${line}`);
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
/** Deja correr lo pendiente (como un Ctrl+C) entre paso y paso. */
const yieldToEvents = () => new Promise((resolve) => setImmediate(resolve));

/** Muestra las últimas líneas de una salida, para ver por qué falló algo. */
function printTail(text, lines = TAIL_LINES) {
  for (const line of text.trimEnd().split(/\r?\n/).slice(-lines)) log(`│ ${line}`);
}

/**
 * Corre un comando y espera. Sin consola, salvo npm y npx en Windows (con
 * argumentos que no necesitan comillas). Sin `capture` ni `input`, la salida
 * va directo a la terminal.
 * @returns {{ok: boolean, stdout: string, stderr: string}}
 */
function run(
  command,
  args,
  { env = stepEnv(process.env, {}), capture = false, input } = {}
) {
  const shell = IS_WINDOWS && WINDOWS_SHIMS.has(command);
  if (shell && !args.every(isShellSafeArg)) {
    throw new Error(`Argumento que no puede ir por la consola: ${args.join(" ")}`);
  }
  const result = spawnSync(command, args, {
    cwd: ROOT,
    env,
    input,
    shell,
    windowsHide: true,
    encoding: "utf8",
    maxBuffer: MAX_OUTPUT_BYTES,
    stdio: capture || input !== undefined ? "pipe" : "inherit",
  });
  if (result.error) return { ok: false, stdout: "", stderr: result.error.message };
  return {
    ok: result.status === 0,
    stdout: result.stdout ?? "",
    stderr: result.stderr ?? "",
  };
}

/**
 * Corre un comando largo con su salida en la terminal mientras pasa y, a la
 * vez, guardada (hasta MAX_OUTPUT_BYTES) para leer su resumen al terminar.
 * @returns {Promise<{ok: boolean, output: string}>}
 */
function runTee(command, args, { env = stepEnv(process.env, {}) } = {}) {
  const shell = IS_WINDOWS && WINDOWS_SHIMS.has(command);
  if (shell && !args.every(isShellSafeArg)) {
    throw new Error(`Argumento que no puede ir por la consola: ${args.join(" ")}`);
  }
  return new Promise((resolve) => {
    const child = spawn(command, args, {
      cwd: ROOT,
      env,
      shell,
      windowsHide: true,
      stdio: ["ignore", "pipe", "pipe"],
    });
    let output = "";
    const keep = (chunk, stream) => {
      stream.write(chunk);
      if (output.length < MAX_OUTPUT_BYTES) output += chunk.toString("utf8");
    };
    child.stdout.on("data", (c) => keep(c, process.stdout));
    child.stderr.on("data", (c) => keep(c, process.stderr));
    child.on("error", (e) => resolve({ ok: false, output: `${output}\n${e.message}` }));
    child.on("close", (code) => resolve({ ok: code === 0, output }));
  });
}

/** psql dentro del contenedor de la base local, como postgres, con el SQL por la entrada. */
function psql(ctx, sql, extraArgs = []) {
  const args = [
    "exec",
    "-i",
    ctx.dbContainer,
    "psql",
    "-X",
    "-U",
    "postgres",
    "-d",
    "postgres",
  ];
  return run("docker", [...args, "-v", "ON_ERROR_STOP=1", ...extraArgs], { input: sql });
}

/** Una consulta con salida en crudo: devuelve el texto o lanza con el error de psql. */
function query(ctx, sql) {
  const result = psql(ctx, sql, ["-q", "-At"]);
  if (!result.ok) throw new Error((result.stderr || result.stdout).trim());
  return result.stdout.trim();
}

/** Una llamada a la API local, con tiempo máximo. */
function api(ctx, path, init) {
  return fetch(`${ctx.apiUrl}${path}`, {
    ...init,
    signal: AbortSignal.timeout(FETCH_TIMEOUT_MS),
  });
}

/** Cabeceras con la clave de servicio LOCAL (crear y borrar usuarios, como la CI). */
function serviceHeaders(ctx) {
  return {
    apikey: ctx.serviceKey,
    Authorization: `Bearer ${ctx.serviceKey}`,
    "Content-Type": "application/json",
  };
}

/** Corta la corrida antes de empezar, con un mensaje claro. */
function abort(lines) {
  for (const line of lines) console.error(line);
  process.exit(EXIT_USAGE);
}

/** Lee `supabase status`, comprueba que todo sea de esta máquina y arma el contexto. */
function prepare() {
  const status = run("npx", ["--yes", SUPABASE_CLI, "status", "-o", "env"], {
    capture: true,
  });
  if (!status.ok) {
    abort([
      "No pude leer `supabase status`: ¿está encendido Docker y levantado el Supabase local?",
      `Levántalo como la CI: npx ${SUPABASE_CLI} start -x studio,imgproxy,edge-runtime,logflare,vector,pg_prove`,
      ...status.stderr.trim().split(/\r?\n/).slice(-STATUS_ERROR_LINES),
    ]);
  }
  const env = parseStatusEnv(status.stdout);
  const check = checkStatus(env);
  if (!check.ok) abort([check.error]);
  const projectId = projectIdFromConfig(
    readFileSync(join(ROOT, "supabase/config.toml"), "utf8")
  );
  if (!projectId) abort(["supabase/config.toml no tiene project_id."]);
  const container = dbContainer(projectId);
  const running = run("docker", ["inspect", "-f", "{{.State.Running}}", container], {
    capture: true,
  });
  if (running.stdout.trim() !== "true")
    abort([`El contenedor ${container} no está corriendo.`]);
  return {
    apiUrl: env.API_URL,
    anonKey: env.ANON_KEY,
    serviceKey: env.SERVICE_ROLE_KEY,
    jwtSecret: env.JWT_SECRET,
    dbUrl: env.DB_URL,
    dbContainer: container,
    edgeContainer: edgeRuntimeContainer(projectId),
    admin: {
      email: LOCAL_ADMIN_EMAIL,
      password: process.env.ADMIN_PASSWORD || DEFAULT_LOCAL_ADMIN_PASSWORD,
    },
    client: {
      email: testClientEmail(Date.now()),
      password: TEST_CLIENT_PASSWORD,
      id: null,
    },
    watchToken: null,
    functions: null,
    /** F-269: cómo estaba unpaid-expiry antes de que `limites` la pausara (null: no la pausó). */
    unpaidExpiry: null,
    /** El detalle de cada paso para el resumen (B4.1): «37/37 pruebas SQL»… */
    details: {},
  };
}

/** El entorno de la suite, del build y de las e2e: como la CI (CI=1) y todo local. */
function suiteEnv(ctx, extra = {}) {
  return stepEnv(process.env, {
    CI: "1",
    NEXT_PUBLIC_SUPABASE_URL: ctx.apiUrl,
    NEXT_PUBLIC_SUPABASE_ANON_KEY: ctx.anonKey,
    SUPABASE_JWT_SECRET: ctx.jwtSecret,
    ADMIN_EMAIL: ctx.admin.email,
    ADMIN_PASSWORD: ctx.admin.password,
    TEST_CLIENT_EMAIL: ctx.client.email,
    TEST_CLIENT_PASSWORD: ctx.client.password,
    LEGAL_WATCH_TOKEN: "",
    ...extra,
  });
}

// ------------------------------------------------------------- funciones

/** ¿Responden las Edge Functions? Lo mismo que espera la CI (OPTIONS a staff-accounts). */
async function functionsUp(ctx) {
  try {
    const res = await api(ctx, "/functions/v1/staff-accounts", { method: "OPTIONS" });
    return res.status === HTTP_OK;
  } catch {
    return false;
  }
}

/** `supabase functions serve` en segundo plano, con su salida en un archivo temporal. */
function startFunctions() {
  const logFile = join(tmpdir(), `ci-local-funciones-${process.pid}.log`);
  const fd = openSync(logFile, "w");
  const child = spawn("npx", ["--yes", SUPABASE_CLI, "functions", "serve"], {
    cwd: ROOT,
    env: stepEnv(process.env, {}),
    stdio: ["ignore", fd, fd],
    shell: IS_WINDOWS,
    detached: !IS_WINDOWS,
    windowsHide: true,
  });
  closeSync(fd);
  child.on("error", () => {}); // si no arranca, lo dice la espera
  return { child, logFile };
}

/** Apaga las Edge Functions que levantó ci-local; si ya estaban servidas, no las toca. */
function stopFunctions(ctx) {
  const started = ctx.functions;
  if (!started) return;
  ctx.functions = null;
  const { pid } = started.child;
  if (pid && IS_WINDOWS)
    run("taskkill", ["/pid", String(pid), "/T", "/F"], { capture: true });
  if (pid && !IS_WINDOWS) {
    try {
      process.kill(-pid, "SIGINT");
    } catch {
      // ya había terminado
    }
  }
  // Sin la señal de la CLI su contenedor queda vivo: se quita aparte.
  run("docker", ["rm", "-f", ctx.edgeContainer], { capture: true });
}

async function stepFunctions(ctx) {
  if (await functionsUp(ctx)) {
    log("Ya responden.");
    return true;
  }
  log(
    `No responden: las levanto en segundo plano (npx ${SUPABASE_CLI} functions serve).`
  );
  ctx.functions = startFunctions();
  for (let i = 0; i < FUNCTIONS_WAIT.attempts; i++) {
    await sleep(FUNCTIONS_WAIT.intervalMs);
    if (await functionsUp(ctx)) {
      log("Listas. Las apago al terminar.");
      return true;
    }
    if (ctx.functions.child.exitCode !== null) break;
  }
  log("No arrancaron. Lo último que dijeron:");
  printTail(readFileSync(ctx.functions.logFile, "utf8"), FUNCTIONS_LOG_LINES);
  log(
    `Levántalas a mano en otra terminal (npx ${SUPABASE_CLI} functions serve) y repite.`
  );
  stopFunctions(ctx);
  return false;
}

// ------------------------------------------------------------- base

function stepTypes() {
  const args = ["--yes", SUPABASE_CLI_PINNED, "gen", "types", "typescript", "--local"];
  const result = run("npx", [...args, "--schema", "public"], { capture: true });
  if (!result.ok) {
    printTail(result.stderr);
    return false;
  }
  const current = normalizeTypes(
    readFileSync(join(ROOT, "lib/database.types.ts"), "utf8")
  );
  const diff = firstDifference(current, normalizeTypes(result.stdout));
  if (!diff) {
    log("lib/database.types.ts coincide con las migraciones.");
    return true;
  }
  log(`lib/database.types.ts no coincide con las migraciones (línea ${diff.line}):`);
  log(`  en el repo:    ${diff.current.trim()}`);
  log(`  según la base: ${diff.expected.trim()}`);
  log("Regenéralos con el Supabase local levantado: npm run types:gen (docs/08).");
  return false;
}

/** Crea el usuario ya confirmado por la API de Auth, como la CI, si no existe. */
async function ensureUser(ctx, user) {
  const res = await api(ctx, "/auth/v1/admin/users", {
    method: "POST",
    headers: serviceHeaders(ctx),
    body: JSON.stringify({
      email: user.email,
      password: user.password,
      email_confirm: true,
    }),
  });
  const body = await res.json().catch(() => ({}));
  if (res.ok) return { created: true, id: body.id ?? null };
  const exists =
    res.status === HTTP_UNPROCESSABLE &&
    (body.error_code === "email_exists" ||
      /already been registered/i.test(body.msg ?? ""));
  if (exists) return { created: false, id: null };
  throw new Error(
    `Auth respondió ${res.status} al crear ${user.email}: ${body.msg ?? "sin detalle"}`
  );
}

/** ¿Entra con esa contraseña? (Si el admin ya existía, pudo tener otra.) */
async function canSignIn(ctx, user) {
  const res = await api(ctx, "/auth/v1/token?grant_type=password", {
    method: "POST",
    headers: { apikey: ctx.anonKey, "Content-Type": "application/json" },
    body: JSON.stringify({ email: user.email, password: user.password }),
  });
  return res.ok;
}

/**
 * El admin de las e2e no puede tener una app autenticadora: el panel le pediría
 * el código (B2 del plan de cierre). Con --limpiar-factores-pruebas se quitan,
 * solo si la cuenta es la de pruebas; las del dueño nunca.
 */
function checkAdminFactors(ctx, options) {
  const email = sqlLiteral(ctx.admin.email);
  const userIs = `user_id = (select id from auth.users where email = ${email})`;
  const verified = Number(
    query(
      ctx,
      `select count(*) from auth.mfa_factors where ${userIs} and status = 'verified';`
    )
  );
  const message = mfaGuardMessage(ctx.admin.email, verified);
  if (!message) return true;
  if (options.clearTestFactors && canClearFactors(ctx.admin.email)) {
    const removed = query(
      ctx,
      `with gone as (delete from auth.mfa_factors where ${userIs} returning 1) select count(*) from gone;`
    );
    log(
      `Quité ${removed} app(s) autenticadora(s) de ${ctx.admin.email} (--limpiar-factores-pruebas).`
    );
    return true;
  }
  for (const line of message) log(line);
  return false;
}

async function stepUsers(ctx, options) {
  const admin = await ensureUser(ctx, ctx.admin);
  log(`Admin ${ctx.admin.email}: ${admin.created ? "creado" : "ya existía"}.`);
  const email = sqlLiteral(ctx.admin.email);
  const promoted = query(
    ctx,
    `update public.profiles set role = 'admin' where email = ${email} returning email;`
  );
  if (!promoted) {
    log("No encontré su perfil en public.profiles.");
    return false;
  }
  if (!checkAdminFactors(ctx, options)) return false;
  if (!(await canSignIn(ctx, ctx.admin))) {
    log("No entra con esa contraseña: el admin local ya existía con otra.");
    log("Pásala en la variable ADMIN_PASSWORD (o borra ese usuario en el Studio local).");
    return false;
  }
  ctx.client.id = (await ensureUser(ctx, ctx.client)).id;
  log(`Cliente de prueba ${ctx.client.email}: creado (se borra al final).`);
  return true;
}

/** Borra el cliente de prueba si la suite no lo borró (la API responde 404 y no pasa nada). */
async function deleteTestClient(ctx) {
  const { id } = ctx.client;
  if (!id) return;
  ctx.client.id = null;
  await api(ctx, `/auth/v1/admin/users/${id}`, {
    method: "DELETE",
    headers: serviceHeaders(ctx),
  }).catch(() => null);
}

function stepRateLimits(ctx) {
  const count = query(
    ctx,
    "with gone as (delete from public.rate_limits returning 1) select count(*) from gone;"
  );
  log(`${count} filas borradas: la suite empieza sin intentos de corridas anteriores.`);
  // 4.2: unpaid-expiry cancela cada 15 minutos los pedidos viejos sin pagar,
  // y las pruebas siembran algunos a propósito (de 2024 en Órdenes): en las
  // corridas de prueba se pausa. Su regla la prueba verificar-pedidos-vencidos.sql.
  // F-269: antes se guarda cómo estaba, y al terminar se devuelve así
  // (restoreUnpaidExpiry, también con Ctrl+C); si ya estaba pausada, sigue así.
  const before = parseJobActive(query(ctx, UNPAID_EXPIRY_STATE_SQL));
  query(ctx, UNPAID_EXPIRY_PAUSE_SQL);
  if (!ctx.unpaidExpiry) ctx.unpaidExpiry = { before };
  // 6.9: la pila se marca como local en Vault (jobs_base_url de kong), como en
  // la CI: así la base acepta el servicio de push simulado (push_endpoint_ok).
  // Sin el token, jobs_post sigue sin despertar a nadie.
  query(
    ctx,
    "do $$ begin if not exists (select 1 from vault.secrets where name = 'jobs_base_url') then perform vault.create_secret('http://kong:8000/functions/v1', 'jobs_base_url', 'La pila local de pruebas'); end if; end $$;"
  );
  // D82 (F-349): la web ofrece la transferencia solo con una cuenta guardada
  // y las pruebas crean transferencias del público. Sin cuenta, una de prueba
  // que se borra al final (removeTestAccount, también con Ctrl+C); una cuenta
  // que ya estaba no se toca.
  if (query(ctx, TEST_ACCOUNT_INSERT_SQL) && !ctx.testAccount) {
    ctx.testAccount = true;
    log("Cuenta de prueba para transferir: creada (se borra al final).");
  }
  return true;
}

/**
 * D82: borra la cuenta de prueba si la puso el paso `limites`, una sola vez
 * (solo si sigue con todos sus datos de prueba). Devuelve la línea del
 * resumen, o null si no la puso.
 */
function removeTestAccount(ctx) {
  if (!ctx.testAccount) return null;
  ctx.testAccount = false;
  try {
    query(ctx, TEST_ACCOUNT_DELETE_SQL);
    return "Cuenta de prueba para transferir: borrada.";
  } catch (error) {
    return `Cuenta de prueba para transferir: no se pudo borrar: ${error instanceof Error ? error.message : String(error)}`;
  }
}

/**
 * F-269: devuelve unpaid-expiry al estado en que estaba antes de la corrida,
 * si el paso `limites` la pausó, una sola vez. Devuelve la línea del resumen,
 * o null si no la pausó.
 */
function restoreUnpaidExpiry(ctx) {
  const state = ctx.unpaidExpiry;
  if (!state) return null;
  ctx.unpaidExpiry = null;
  if (state.before !== null) {
    try {
      query(ctx, unpaidExpiryRestoreSql(state.before));
    } catch (error) {
      state.error = error instanceof Error ? error.message : String(error);
    }
  }
  return unpaidExpiryLine(state);
}

function stepPrivileges(ctx) {
  // Con DB_CONTAINER usa el psql del contenedor (en la laptop no hay psql).
  const env = stepEnv(process.env, { DB_URL: ctx.dbUrl, DB_CONTAINER: ctx.dbContainer });
  const result = run(process.execPath, ["scripts/verificar-privilegios.mjs"], {
    env,
    capture: true,
  });
  const lines = result.stdout.trim().split(/\r?\n/);
  if (!result.ok) {
    printTail(`${result.stdout}\n${result.stderr}`);
    return false;
  }
  log(lines[0]);
  log(lines.at(-1));
  return true;
}

function stepRetention(ctx) {
  log(
    `run_scheduled_retention: ${query(ctx, "select public.run_scheduled_retention('cron');")}`
  );
  log(
    `clear_old_delivery_coords: ${query(ctx, "select public.clear_old_delivery_coords();")}`
  );
  // D64: la tarea diaria del contacto vencido (contact-retention-daily).
  log(
    `contact_retention_daily: ${query(ctx, "select public.contact_retention_daily();")}`
  );
  const jobs = query(
    ctx,
    "select jobname || ' · ' || schedule || ' · ' || active from cron.job order by 1;"
  );
  for (const job of jobs.split(/\r?\n/)) log(`  ${job}`);
  return true;
}

function stepSql(ctx, options) {
  const files = sqlSuiteFiles(JSON.parse(readFileSync(join(ROOT, SUITE_FILE), "utf8")));
  let allOk = true;
  let passed = 0;
  for (const file of files) {
    const started = Date.now();
    const readSql = (name) => readFileSync(join(ROOT, "scripts/sql", name), "utf8");
    const result = psql(ctx, expandSqlIncludes(readSql(file), readSql));
    log(`${result.ok ? "✓" : "✗"} ${file} (${formatDuration(Date.now() - started)})`);
    if (result.ok) {
      passed += 1;
      continue;
    }
    allOk = false;
    printTail(result.stderr || result.stdout);
    if (!options.keepGoing) break;
  }
  ctx.details.sql = `${passed}/${files.length} pruebas SQL`;
  return allOk;
}

/**
 * Las pruebas con dos sesiones a la vez (no caben en un solo psql): el candado
 * de ai_reserve, el orden de los bloqueos en las cuentas de una reserva
 * (F-69) y el de los insumos en la tarea de vencidos (F-16a). Con
 * PSQL_DOCKER, sus psql son los del contenedor (en la laptop no hay psql).
 */
function stepLock(ctx) {
  const env = stepEnv(process.env, { PSQL_DOCKER: ctx.dbContainer });
  for (const check of LOCK_CHECKS) {
    const result = run(process.execPath, [check], { env, capture: true });
    if (!result.ok) {
      printTail(`${result.stdout}\n${result.stderr}`);
      return false;
    }
    log(result.stdout.trim().split(/\r?\n/).at(-1));
  }
  return true;
}

/**
 * T4 (B9.4): muchos pedidos de la web a la vez, por la API y con las claves
 * del Supabase local (`scripts/carga/create-order.mjs` borra lo que crea).
 * Con --guardar, su resumen JSON va a docs/historial/pruebas.
 */
function stepLoad(ctx, options) {
  const args = [LOAD_CHECK, ...(options.save ? ["--guardar"] : [])];
  const result = run(process.execPath, args, { env: suiteEnv(ctx), capture: true });
  if (!result.ok) {
    printTail(`${result.stdout}\n${result.stderr}`);
    return false;
  }
  const lines = result.stdout.trim().split(/\r?\n/);
  for (const line of lines) log(line);
  ctx.details.carga = lines[0];
  return true;
}

/** El token del vigilante en Vault: el que ya hay o uno nuevo (en la CI lo crea su paso). */
function ensureWatchToken(ctx) {
  if (ctx.watchToken) return ctx.watchToken;
  const existing = query(
    ctx,
    "select decrypted_secret from vault.decrypted_secrets where name = 'legal_watch_token';"
  );
  if (existing) {
    ctx.watchToken = existing;
    return existing;
  }
  const token = randomBytes(WATCH_TOKEN_BYTES).toString("hex");
  query(
    ctx,
    `select vault.create_secret(${sqlLiteral(token)}, 'legal_watch_token', 'Token del vigilante (npm run ci:local)');`
  );
  ctx.watchToken = token;
  return token;
}

/** ¿Existe el programa? (Cualquier código de salida sirve: solo importa que arranque.) */
function hasCommand(command, args) {
  return !spawnSync(command, args, { stdio: "ignore", windowsHide: true }).error;
}

function stepWatcher(ctx) {
  if (!hasCommand("pdftotext", ["-v"])) {
    log("Falta pdftotext (poppler). En Windows corre ci:local desde Git Bash, que lo");
    log("trae; en Linux, sudo apt-get install poppler-utils. O quita --con-vigilante.");
    return false;
  }
  const env = stepEnv(process.env, {
    VIGILANTE_URL: `${ctx.apiUrl}/functions/v1/legal-watch`,
    VIGILANTE_TOKEN: ensureWatchToken(ctx),
  });
  const fixture = ["--fixture", "tests/fixtures/vigilante", "--sin-issues"];
  // Como la CI: la norma nace una vez, la segunda corrida no la repite y
  // --forzar suma una vista.
  for (const extra of [[], [], ["--forzar"]]) {
    const args = [
      ...NODE_FLAGS,
      "scripts/vigilante.mjs",
      ...fixture,
      "--hoy",
      VIGILANTE_FIXTURE_DAY,
    ];
    const result = run(process.execPath, [...args, ...extra], { env, capture: true });
    log(`Corrida ${extra.join(" ") || "normal"}: ${result.ok ? "bien" : "falló"}.`);
    if (!result.ok) {
      printTail(`${result.stdout}\n${result.stderr}`);
      return false;
    }
  }
  const sha = createHash("sha256")
    .update(readFileSync(join(ROOT, VIGILANTE_PDF)))
    .digest("hex");
  const check = psql(ctx, readFileSync(join(ROOT, VIGILANTE_RUN_CHECK), "utf8"), [
    "-q",
    "-v",
    `sha=${sha}`,
  ]);
  if (!check.ok) {
    printTail(check.stderr || check.stdout);
    return false;
  }
  log("verificar-vigilante-corrida.sql: bien.");
  return true;
}

async function stepSchema(ctx) {
  // Con el token, §8x prueba la puerta del vigilante completa, como en la CI.
  const env = suiteEnv(ctx, { LEGAL_WATCH_TOKEN: ensureWatchToken(ctx) });
  const result = await runTee(
    process.execPath,
    [...NODE_FLAGS, "scripts/verificar-esquema.mjs"],
    { env }
  );
  const summary = parseSchemaSummary(result.output);
  if (summary)
    ctx.details.esquema = `${summary.ok}/${summary.total} verificaciones correctas`;
  return result.ok;
}

// ------------------------------------------------------------- web

function stepBuild(ctx) {
  const marker = join(ROOT, BUILD_MARKER);
  rmSync(marker, { force: true });
  const ok = run("npm", ["run", "build"], { env: suiteEnv(ctx) }).ok;
  if (ok) {
    const stamp = { apiUrl: ctx.apiUrl, builtAt: new Date().toISOString() };
    writeFileSync(marker, `${JSON.stringify(stamp)}\n`);
  }
  return ok;
}

/** El JSON que dejó el último build de ci:local, o null. */
function readBuildMarker() {
  try {
    return JSON.parse(readFileSync(join(ROOT, BUILD_MARKER), "utf8"));
  } catch {
    return null;
  }
}

/** Cuándo se escribió `.next/BUILD_ID` (el último build, sea de quien sea), o null. */
function buildIdMtime() {
  try {
    return statSync(join(ROOT, ".next/BUILD_ID")).mtimeMs;
  } catch {
    return null;
  }
}

/** ¿Algo responde ya en esa dirección? */
function portInUse(baseUrl) {
  const { hostname, port } = new URL(baseUrl);
  return new Promise((resolve) => {
    const socket = connect({ host: hostname, port: Number(port) });
    const done = (inUse) => {
      socket.destroy();
      resolve(inUse);
    };
    socket.setTimeout(PORT_PROBE_TIMEOUT_MS, () => done(false));
    socket.once("connect", () => done(true));
    socket.once("error", () => done(false));
  });
}

async function stepE2e(ctx) {
  if (!isLocalBuildMarker(readBuildMarker(), ctx.apiUrl, buildIdMtime())) {
    log(
      "El build de .next no lo hizo ci:local contra este Supabase: podría apuntar a producción."
    );
    log("Haz antes el build: npm run ci:local -- --solo build");
    return false;
  }
  if (await portInUse(E2E_BASE_URL)) {
    log(
      `Algo ya escucha en ${E2E_BASE_URL} (¿npm run dev?). Ciérralo: puede usar producción.`
    );
    return false;
  }
  const env = suiteEnv(ctx, { PLAYWRIGHT_BASE_URL: E2E_BASE_URL });
  // T3 (B9.4): tres specs corren también en WebKit (docs/07); si ya están
  // los dos navegadores, esto solo lo comprueba.
  if (!run("npx", ["playwright", "install", "chromium", "webkit"], { env }).ok) {
    log("No se pudieron instalar Chromium y WebKit de Playwright.");
    return false;
  }
  // Para repetir solo unas pruebas tras arreglarlas (docs/08):
  // CI_LOCAL_E2E_ONLY="tests/e2e/a.spec.ts:779 tests/e2e/b.spec.ts" npm run
  // ci:local -- --solo e2e. Solo rutas y líneas (letras, números, - _ . / :):
  // van a la consola. Sin la variable, todas, como la CI.
  const only = (process.env.CI_LOCAL_E2E_ONLY ?? "").split(/\s+/).filter(Boolean);
  if (only.some((x) => !/^[\w./:-]+$/.test(x))) {
    log(
      "CI_LOCAL_E2E_ONLY lleva solo rutas de specs con su línea (tests/e2e/x.spec.ts:12)."
    );
    return false;
  }
  if (only.length) log(`Solo estas e2e: ${only.join(" ")}.`);
  const result = await runTee("npx", ["playwright", "test", "--workers=1", ...only], {
    env,
  });
  const summary = parsePlaywrightSummary(result.output);
  if (summary) ctx.details.e2e = playwrightDetail(summary);
  return result.ok;
}

// ------------------------------------------------------------- corrida

const RUNNERS = {
  funciones: stepFunctions,
  tipos: stepTypes,
  usuarios: stepUsers,
  limites: stepRateLimits,
  privilegios: stepPrivileges,
  conservacion: stepRetention,
  sql: stepSql,
  candado: stepLock,
  vigilante: stepWatcher,
  esquema: stepSchema,
  carga: stepLoad,
  build: stepBuild,
  e2e: stepE2e,
};

/** Corre el plan paso a paso, con cronómetro; sin --seguir para en el primer fallo. */
async function runPlan(ctx, plan, options) {
  const results = [];
  let stopped = false;
  for (const [index, id] of plan.entries()) {
    await yieldToEvents();
    const { title } = STEPS.find((step) => step.id === id);
    if (stopped) {
      results.push({ title, status: "pending", ms: 0 });
      continue;
    }
    console.log(`\n▶ [${index + 1}/${plan.length}] ${title}`);
    const started = Date.now();
    let ok = false;
    try {
      ok = await RUNNERS[id](ctx, options);
    } catch (error) {
      log(`Error: ${error instanceof Error ? error.message : String(error)}`);
    }
    const ms = Date.now() - started;
    log(`${ok ? "✓" : "✗"} ${formatDuration(ms)}`);
    results.push({ title, status: ok ? "ok" : "fail", ms, detail: ctx.details[id] });
    if (!ok && !options.keepGoing) stopped = true;
  }
  return results;
}

async function main() {
  const parsed = parseArgs(process.argv.slice(2));
  if (!parsed.ok) abort([parsed.error, "", usage()]);
  const { options } = parsed;
  if (options.help) {
    console.log(usage());
    return;
  }
  const ctx = prepare();
  const plan = planSteps(options);
  console.log(
    `ci:local contra ${ctx.apiUrl} (${ctx.dbContainer}): ${plan.length} ${plan.length === 1 ? "paso" : "pasos"}.`
  );
  process.once("SIGINT", () => {
    stopFunctions(ctx);
    const line = restoreUnpaidExpiry(ctx);
    if (line) console.log(`\n${line}`);
    const account = removeTestAccount(ctx);
    if (account) console.log(account);
    process.exit(EXIT_INTERRUPTED);
  });
  const started = Date.now();
  let results = [];
  let unpaid = null;
  let account = null;
  try {
    results = await runPlan(ctx, plan, options);
  } finally {
    stopFunctions(ctx);
    await deleteTestClient(ctx);
    unpaid = restoreUnpaidExpiry(ctx);
    account = removeTestAccount(ctx);
  }
  const ms = Date.now() - started;
  console.log(`\nResumen de ci:local (${formatDuration(ms)}):`);
  for (const line of summaryLines(results)) console.log(line);
  if (unpaid) console.log(`  ${unpaid}`);
  if (account) console.log(`  ${account}`);
  console.log(verdict(results));
  if (options.save) saveHistory({ startedAt: new Date(started), ms, results });
  process.exitCode = results.some((r) => r.status === "fail") ? EXIT_FAILED : 0;
}

/** --guardar: el resumen de la corrida en docs/historial/pruebas (B4.1, 29119-3). */
function saveHistory({ startedAt, ms, results }) {
  const git = (args) => run("git", args, { capture: true }).stdout.trim();
  const branch = git(["rev-parse", "--abbrev-ref", "HEAD"]) || "sin-rama";
  const commit = git(["rev-parse", "--short", "HEAD"]) || "sin-commit";
  const dir = join(ROOT, HISTORY_DIR);
  mkdirSync(dir, { recursive: true });
  const name = historyFileName(startedAt, branch, (f) => existsSync(join(dir, f)));
  const flags = process.argv.slice(2);
  writeFileSync(
    join(dir, name),
    resumenMarkdown({ startedAt, ms, branch, commit, flags, results })
  );
  console.log(`Resumen guardado en ${HISTORY_DIR}/${name}.`);
}

try {
  await main();
} catch (error) {
  console.error(
    `ci:local se detuvo: ${error instanceof Error ? error.message : String(error)}`
  );
  process.exitCode = EXIT_FAILED;
}
