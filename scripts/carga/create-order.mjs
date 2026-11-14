/**
 * T4 (B9.4, docs/08 «Prueba de carga»): muchos clientes piden a la vez por
 * la web. Cada usuario virtual llama a `create_order` por PostgREST con la
 * clave pública, el mismo camino que la web, contra el Supabase LOCAL: un
 * pedido para llevar por transferencia (la captura llega después, B6.1) de
 * un plato de prueba sin receta (no toca el stock). Cada uno tiene su
 * dirección (`cf-connecting-ip`, la que escribe Cloudflare) y su teléfono,
 * así los topes por IP y por teléfono no frenan la prueba; el tope global
 * (120 pedidos en 10 minutos) sí vale, y por eso el objetivo es 100.
 *
 * Dos fases: primero 20 pedidos de a uno (T5: el p95 de create_order sin
 * carga no pasa de 1 s) y después los usuarios a la vez (T4). Mide la
 * latencia (p50, p95, p99), los errores y el ritmo; con `--guardar` deja el
 * resumen en docs/historial/pruebas/. Al terminar, aunque falle, borra con
 * service_role lo que creó: los pedidos (por su nombre), el plato y los
 * contadores de los topes. Sale con 1 si un pedido falló o el p95 de a uno
 * pasó el límite.
 *
 * Uso: node scripts/carga/create-order.mjs [--usuarios 50] [--pedidos 2]
 *      [--de-a-uno 20] [--guardar]
 * (lo corre `npm run ci:local`, paso `carga`, con las claves del Supabase local).
 */
import { createHmac, randomUUID } from "node:crypto";
import { execFileSync } from "node:child_process";
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import {
  fakeIp,
  fakePhone,
  loadProblems,
  parseLoadArgs,
  summarize,
  summaryLine,
} from "./carga-pure.mjs";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
const HISTORY_DIR = "docs/historial/pruebas";
const API_URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const ANON = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";
const SECRET = process.env.SUPABASE_JWT_SECRET ?? "";
/** Vida del token de service_role, en segundos (como el de las e2e). */
const SERVICE_TOKEN_TTL_S = 900;
const DISH_PRICE = 5;
/** Una categoría sin marcas (no es de extras ni solo para reservas), como en las e2e. */
const DISH_CATEGORY = "entradas";
const PREFIX = "zz carga";
const ORDER_SCOPES = ["order_ip_min", "order_ip_hour", "order_phone_hour"];

/** La versión de la política que create_order exige al público (fuente: lib/legal.ts). */
function privacyVersion() {
  const source = readFileSync(join(ROOT, "lib/legal.ts"), "utf8");
  const match = source.match(/PRIVACY_VERSION\s*=\s*"(\d{4}-\d{2}-\d{2})"/);
  if (!match) throw new Error("No encontré PRIVACY_VERSION en lib/legal.ts");
  return match[1];
}

/** Token de service_role firmado con el secreto del Supabase local. */
function serviceToken() {
  const b64 = (o) => Buffer.from(JSON.stringify(o)).toString("base64url");
  const now = Math.floor(Date.now() / 1000);
  const head = b64({ alg: "HS256", typ: "JWT" });
  const body = b64({
    role: "service_role",
    iss: "supabase-demo",
    iat: now,
    exp: now + SERVICE_TOKEN_TTL_S,
  });
  const signature = createHmac("sha256", SECRET)
    .update(`${head}.${body}`)
    .digest("base64url");
  return `${head}.${body}.${signature}`;
}

/** Una llamada a PostgREST con service_role (crear y borrar lo de la prueba). */
async function service(method, path, body) {
  const res = await fetch(`${API_URL}/rest/v1/${path}`, {
    method,
    headers: {
      apikey: ANON,
      Authorization: `Bearer ${serviceToken()}`,
      "Content-Type": "application/json",
      Prefer: "return=representation",
    },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  if (!res.ok) throw new Error(`${method} ${path}: ${res.status} ${await res.text()}`);
  return res.status === 204 ? null : res.json();
}

/**
 * Borra los contadores de los topes de la prueba (y el global, que comparten
 * todos): al empezar, entre las dos fases y al terminar.
 */
async function clearLimits(options) {
  const keys = [];
  for (let i = 0; i < Math.max(options.users, options.sequential); i++)
    keys.push(fakeIp(i), fakePhone(i));
  const list = keys.map((k) => `"${k}"`).join(",");
  await service(
    "DELETE",
    `rate_limits?scope=in.(${ORDER_SCOPES.join(",")})&key=in.(${list})`
  );
  await service("DELETE", "rate_limits?scope=eq.order_global");
}

/**
 * D123 (docs/09): el público pide solo dentro del horario y la carga corre a
 * cualquier hora; lo que mide no es el horario. Abre el local todo el día
 * (00:00 a 00:00) con service_role y devuelve cómo dejar cada día como
 * estaba. Sin filas de horario no hace nada: la base no frena (no_hours).
 */
async function openAllDay() {
  const before = await service(
    "GET",
    "business_hours?select=id,opens_at,closes_at,closed"
  );
  if (before.length > 0)
    await service("PATCH", "business_hours?id=not.is.null", {
      opens_at: "00:00",
      closes_at: "00:00",
      closed: false,
    });
  return async () => {
    for (const h of before)
      await service("PATCH", `business_hours?id=eq.${h.id}`, {
        opens_at: h.opens_at,
        closes_at: h.closes_at,
        closed: h.closed,
      });
  };
}

/** Un pedido de la web del cliente `index`: lo que tarda y, si falló, su código. */
async function placeOrder({ index, name, dishId, consent }) {
  const started = performance.now();
  let error = null;
  try {
    const res = await fetch(`${API_URL}/rest/v1/rpc/create_order`, {
      method: "POST",
      headers: {
        apikey: ANON,
        Authorization: `Bearer ${ANON}`,
        "Content-Type": "application/json",
        "cf-connecting-ip": fakeIp(index),
      },
      body: JSON.stringify({
        p_order: {
          consent_version: consent,
          customer_name: name,
          customer_phone: fakePhone(index),
          order_type: "para_llevar",
          payment_method: "transferencia",
          client_ref: randomUUID(),
        },
        p_items: [{ menu_item_id: dishId, quantity: 1 }],
      }),
    });
    const json = await res.json().catch(() => null);
    if (!res.ok) error = `http_${res.status}`;
    else if (!json?.ok) error = json?.error ?? "sin_ok";
  } catch {
    error = "red";
  }
  return { ms: performance.now() - started, error };
}

/** T5: los pedidos de a uno, cada uno de otro cliente (sin carga ni topes). */
async function runSequential(options, tag, dishId, consent) {
  const started = performance.now();
  const samples = [];
  for (let i = 0; i < options.sequential; i++) {
    const name = `${PREFIX} ${tag} s${i + 1}`;
    samples.push(await placeOrder({ index: i, name, dishId, consent }));
  }
  return summarize(samples, performance.now() - started);
}

/** T4: los usuarios a la vez; cada uno pide sus pedidos uno tras otro. */
async function runLoad(options, tag, dishId, consent) {
  const started = performance.now();
  const perUser = await Promise.all(
    Array.from({ length: options.users }, async (_, user) => {
      const samples = [];
      for (let n = 0; n < options.ordersPerUser; n++) {
        const name = `${PREFIX} ${tag} ${user + 1}-${n + 1}`;
        samples.push(await placeOrder({ index: user, name, dishId, consent }));
      }
      return samples;
    })
  );
  return summarize(perUser.flat(), performance.now() - started);
}

/** El commit de la corrida, para el resumen guardado. */
function commit() {
  try {
    return execFileSync("git", ["rev-parse", "--short", "HEAD"], { cwd: ROOT })
      .toString()
      .trim();
  } catch {
    return "sin-commit";
  }
}

function saveSummary(options, sequential, burst) {
  const at = new Date();
  const stamp = at.toISOString().slice(0, 16).replace(/[:T]/g, "-");
  const dir = join(ROOT, HISTORY_DIR);
  mkdirSync(dir, { recursive: true });
  const name = `carga-create-order-${stamp}.json`;
  const record = {
    prueba: "create_order por PostgREST, como la web: de a uno (T5) y a la vez (T4)",
    fecha: at.toISOString(),
    commit: commit(),
    usuarios: options.users,
    pedidos_por_usuario: options.ordersPerUser,
    pedidos_de_a_uno: options.sequential,
    de_a_uno: sequential,
    a_la_vez: burst,
    problemas: loadProblems(sequential, burst),
  };
  writeFileSync(join(dir, name), `${JSON.stringify(record, null, 2)}\n`);
  console.log(`Resumen guardado en ${HISTORY_DIR}/${name}.`);
}

async function main() {
  const options = parseLoadArgs(process.argv.slice(2));
  const host = API_URL ? new URL(API_URL).hostname : "";
  if (host !== "127.0.0.1" && host !== "localhost")
    throw new Error(
      "Solo contra el Supabase local (NEXT_PUBLIC_SUPABASE_URL en 127.0.0.1)."
    );
  if (!ANON || !SECRET)
    throw new Error(
      "Faltan NEXT_PUBLIC_SUPABASE_ANON_KEY o SUPABASE_JWT_SECRET (ci:local los pone)."
    );
  const tag = `${Date.now()}`;
  const consent = privacyVersion();
  let failed = true;
  let restoreHours = null;
  try {
    restoreHours = await openAllDay();
    await clearLimits(options);
    const [dish] = await service("POST", "menu_items", {
      name: `${PREFIX} ${tag} plato`,
      category: DISH_CATEGORY,
      price: DISH_PRICE,
      is_active: true,
    });
    const sequential = await runSequential(options, tag, dish.id, consent);
    // El tope global cuenta las dos fases: se vuelve a empezar de cero.
    await clearLimits(options);
    const burst = await runLoad(options, tag, dish.id, consent);
    console.log(
      `A la vez (${options.users} × ${options.ordersPerUser}): ${summaryLine(burst)}`
    );
    console.log(`De a uno (${options.sequential}): ${summaryLine(sequential)}`);
    if (options.save) saveSummary(options, sequential, burst);
    const problems = loadProblems(sequential, burst);
    for (const problem of problems) console.error(`Falla: ${problem}`);
    failed = problems.length > 0;
  } finally {
    // Primero los pedidos (el plato no se borra mientras un pedido lo usa).
    // Cada paso por su lado: si uno falla, los demás igual se intentan.
    const name = encodeURIComponent(`${PREFIX} ${tag} *`);
    const cleanup = [
      () => service("DELETE", `orders?customer_name=like.${name}`),
      () => service("DELETE", `menu_items?name=like.${name}`),
      () => clearLimits(options),
      async () => restoreHours?.(),
    ];
    for (const step of cleanup) {
      await step().catch((error) => {
        failed = true;
        console.error(
          `No se pudo limpiar: ${error instanceof Error ? error.message : error}`
        );
      });
    }
  }
  process.exitCode = failed ? 1 : 0;
}

try {
  await main();
} catch (error) {
  console.error(
    `La prueba de carga se detuvo: ${error instanceof Error ? error.message : error}`
  );
  process.exitCode = 1;
}
