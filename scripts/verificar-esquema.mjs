#!/usr/bin/env node
/**
 * Verificación reproducible del esquema de El Ojo del Amo.
 *
 * Ejecuta, contra el proyecto Supabase configurado en .env.local, las pruebas
 * que sostienen las invariantes de docs/03 (pedidos), docs/06 (roles) y el
 * modelo de seguridad de docs/02: precios del servidor, RLS por rol, bloqueo de
 * escalada de privilegios, listado del bucket, stock bajo concurrencia,
 * devolución/re-reserva de stock, pista de auditoría y LOPDP (consentimiento,
 * alergias con autorización, cédula por algoritmo y, solo contra un Supabase
 * local, la política de conservación).
 *
 *   node scripts/verificar-esquema.mjs
 *
 * Requiere en .env.local: NEXT_PUBLIC_SUPABASE_URL, NEXT_PUBLIC_SUPABASE_ANON_KEY,
 * ADMIN_EMAIL y ADMIN_PASSWORD (la del usuario admin de la app).
 * Opcional: TEST_CLIENT_EMAIL / TEST_CLIENT_PASSWORD de un cliente YA CONFIRMADO
 * (con "Confirm email" activo no se puede crear uno desde aquí); si no existen,
 * las pruebas de cliente se omiten. Ese cliente se ELIMINA al final (prueba de
 * delete_my_account).
 *
 * Solo usa fetch: no necesita dependencias ni acceso directo a Postgres.
 *
 * Regla B13 (docs/00, H06b): fuera del Supabase local el script solo escribe
 * filas propias (las marcadas con TAG). Las secciones que tocan la receta y el
 * stock reales (6 y 7) se omiten salvo con `--allow-remote`, y al terminar
 * (también si algo falla) la limpieza restaura lo que tocó y reactiva los
 * límites. Nunca borra pedidos ajenos: cada borrado va por id.
 *
 * H06c (auditoría 2, parte B): §4b recorre la matriz rol × función con los
 * tres tokens (anon, cliente, admin); §3, §5b, §7b y §8 prueban columna por
 * columna discard_receipt, el límite por teléfono y los derechos LOPDP; §8b
 * hace un registro real con metadatos (solo contra el Supabase local).
 *
 * H16: §8d prueba los consentimientos por finalidad, la cédula del programa
 * (HMAC), el vínculo de pedidos y el plazo de 24 meses (solo local: registra
 * miembros que la API no borra). El guardián de customer_consents como
 * postgres está en scripts/sql/verificar-guardian-consentimientos.sql.
 *
 * H17: §8e prueba los motorizados, el despacho, el pago al motorizado, el
 * costo de los envíos y los derechos (solo local: registra motorizados que la
 * API no borra). El plazo de los desactivados, con fechas simuladas, está en
 * scripts/sql/verificar-plazo-motorizados.sql.
 *
 * H21: §8f prueba el acceso a las tablas del módulo de IA, la captura y el
 * tablero; los cálculos exactos (engagement, outlier y cobertura) están en
 * scripts/sql/verificar-ia-datos.sql.
 */
import { existsSync, readFileSync } from "node:fs";
import { createHash, createHmac } from "node:crypto";
import forge from "node-forge";
import { DEMO_BARRIOS, DEMO_JITTER_DEG } from "../lib/demo/locations.ts";
import { sourceFingerprint } from "../lib/translate/menu-batch.ts";

// En CI no existe .env.local: las variables llegan por el entorno del proceso.
const envFile = existsSync(".env.local")
  ? Object.fromEntries(
      readFileSync(".env.local", "utf8")
        .split("\n")
        .filter((l) => /^[A-Z_]+=/.test(l))
        .map((l) => {
          const i = l.indexOf("=");
          return [l.slice(0, i), l.slice(i + 1).trim()];
        })
    )
  : {};
const env = (k) => process.env[k] ?? envFile[k];
const U = env("NEXT_PUBLIC_SUPABASE_URL");
const K = env("NEXT_PUBLIC_SUPABASE_ANON_KEY");
const ADMIN = { email: env("ADMIN_EMAIL"), password: env("ADMIN_PASSWORD") };
const CLIENT = { email: env("TEST_CLIENT_EMAIL"), password: env("TEST_CLIENT_PASSWORD") };
if (!U || !K || !ADMIN.email || !ADMIN.password) {
  console.error(
    "Faltan variables: NEXT_PUBLIC_SUPABASE_URL, NEXT_PUBLIC_SUPABASE_ANON_KEY, ADMIN_EMAIL, ADMIN_PASSWORD"
  );
  process.exit(2);
}
/** Filas que PostgREST devuelve como mucho por consulta (`max_rows` de supabase/config.toml). */
const POSTGREST_MAX_ROWS = 1000;
const TAG = "VERIF " + Math.random().toString(16).slice(2, 8);
/**
 * Versión de la política aceptada (lib/legal.ts): create_order la exige al
 * público. D122: la del 2026-11-04 (los servidores en Estados Unidos), que
 * la base sube en 20261104160000; `verificar-esquema-guard.test.ts` exige
 * que sea `PRIVACY_VERSION`.
 */
const CONSENT = "2026-11-04";
const SECONDS_PER_MINUTE = 60;
/** Segundos de minuto que necesitan las 62 consultas de seguimiento (§5, límite por IP). */
const TRACK_LIMIT_MARGIN_S = 20;
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
/** La política de conservación solo se ejercita contra un Supabase local (CI). */
const IS_LOCAL = U.includes("127.0.0.1") || U.includes("localhost");
/** Fuera del Supabase local, lo compartido (receta y stock) solo se toca con --allow-remote. */
const ALLOW_REMOTE = process.argv.includes("--allow-remote");
const CAN_TOUCH_SHARED = IS_LOCAL || ALLOW_REMOTE;
/**
 * Stock mínimo del Rack mientras corre la suite (la limpieza devuelve el
 * original): en la base de la laptop, que dura, cada `pedidos.spec` descuenta
 * dos y el stock se acaba entre corridas (2026-10-15).
 */
const SUITE_MIN_RACK_STOCK = 30;

// Estado que la limpieza necesita aunque la suite se caiga a mitad.
let admin = null;
let client = null;
/** Cuentas que crea §8b (solo local): se eliminan al final aunque algo falle. */
let signupTokens = [];
let rack = null;
let oveja = null;
/** Stock del insumo de la receta de prueba de §8w (P4/P4b): de sobra para sus pedidos. */
const P4_STOCK = 50;
let inv = null;
let origQty = null;
let origRecipe = null;
let origTargetBatch = 0;
let clientOrderId = null;
/**
 * Los dos pedidos del cliente de prueba de §8r (G06). Al suprimir su cuenta
 * (§8) pasan a «Cliente eliminado» y el borrado por la marca de la suite no
 * los encuentra: quedaban dos por corrida, «nueva», a la vista en Órdenes
 * (2026-10-15). La limpieza los borra por id.
 */
let g06OrderIds = [];
let objName = null;
/**
 * Rutas (`AAAA-MM-DD/<uuid>.png`) de los comprobantes que sube
 * `receiptUrl()`: al anonimizar o suprimir esos pedidos, la base los encola
 * en `receipt_cleanup_queue`, y la limpieza borra esas filas por su ruta
 * exacta (1.7, revisión pr-1). Nunca por un patrón: en producción puede haber
 * filas reales del mismo día.
 */
const receiptPaths = [];
/**
 * Las capturas que `receiptUrl()` subió de verdad al bucket (F-85: desde la
 * migración 20261028010000, create_order y create_reservation exigen el
 * archivo); `removeUploadedReceipts()` las borra al terminar, por su ruta.
 */
const uploadedReceipts = [];
/** Rutas por tanda al borrar de la cola, para no pasar el largo máximo de la URL. */
const RECEIPT_PATH_BATCH = 20;
/** Perfil del negocio antes de §7e (solo local): se restaura en la limpieza. */
let origBusiness = null;
/**
 * D123 (docs/09): las siete filas del horario como estaban al empezar
 * (business_hours), o null si no se cambió. Mientras corre
 * la suite el local abre todo el día y la limpieza lo devuelve (regla B13).
 */
let origHours = null;
/** Los siete días de 00:00 a 00:00: el día entero (D123). */
const ALL_DAY_HOURS = [0, 1, 2, 3, 4, 5, 6].map((weekday) => ({
  weekday,
  closed: false,
  opens: "00:00",
  closes: "00:00",
}));
/** La ficha del negocio y su horario como los pide update_business_profile. */
const businessPayload = (row, hours) => ({
  ...row,
  founded_year: row.founded_year ?? "",
  lat: row.lat ?? "",
  lng: row.lng ?? "",
  hours: hours.map((h) => ({
    weekday: h.weekday,
    closed: h.closed,
    opens: h.opens_at ? String(h.opens_at).slice(0, 5) : "",
    closes: h.closes_at ? String(h.closes_at).slice(0, 5) : "",
  })),
});
/**
 * D113 (B13): el emisor del SRI y la dirección del establecimiento 001 de la
 * matriz antes de §8o (solo local): save_sri_issuer reescribe todo lo de la
 * factura y la prueba pone «VERIF … matriz» y «VERIF … local». Se restauran
 * en la limpieza (en la base del dueño quedaban en cada factura).
 */
const ISSUER_RESTORE_FIELDS = [
  "trade_name",
  "head_office_address",
  "special_taxpayer",
  "withholding_agent",
  "tourism_registry",
  "luaf_until",
  "service_charge_pct",
  "final_consumer_cap",
  "card_payment_code",
  "provider_ruc",
  "sender_email",
  "copy_email",
  "cert_warning_days",
];
let origIssuer = null;
let origEstablishment = null;
/** §7f: si la suite se cae con la exigencia de MFA encendida, la limpieza la apaga. */
let mfaSwitchedOn = false;
let mintAal2 = null;

// ----------------------------------------------------------------- helpers
const headers = (token, extra = {}) => ({
  apikey: K,
  "Content-Type": "application/json",
  ...(token ? { Authorization: `Bearer ${token}` } : {}),
  ...extra,
});
async function api(method, path, { token, body, prefer, extraHeaders } = {}) {
  const r = await fetch(`${U}${path}`, {
    method,
    headers: headers(token, {
      ...(prefer ? { Prefer: prefer } : {}),
      ...(extraHeaders ?? {}),
    }),
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const text = await r.text();
  let json = null;
  try {
    json = JSON.parse(text);
  } catch {
    /* vacío */
  }
  return { status: r.status, json, text };
}
const rest = (method, q, o) => api(method, `/rest/v1/${q}`, o);
const rpc = (name, args, token, extraHeaders) =>
  api("POST", `/rest/v1/rpc/${name}`, { token, body: args, extraHeaders });
async function login(email, password) {
  const r = await api("POST", "/auth/v1/token?grant_type=password", {
    body: { email, password },
  });
  return r.json?.access_token
    ? { token: r.json.access_token, uid: r.json.user.id }
    : null;
}
/**
 * Cobra un pedido pendiente (3.3): desde la migración 20261016020000 el cobro
 * va solo por `confirm_payment`; el PATCH de `payment_status` lo rechaza la
 * base (`orders_action_guard`), también al dueño.
 */
const charge = (orderId, token, extra = {}) =>
  rpc(
    "confirm_payment",
    { p: { order_id: orderId, from: "pendiente", ...extra } },
    token
  );
/**
 * Revierte un cobro (3.4, R35; en dos pasos desde P4c, F-30) con una sesión
 * NUEVA de `who` (por defecto el dueño): pide con `request_revert` y decide
 * con `decide_refund`, que exige su contraseña de hace menos de 5 minutos, el
 * permiso y que no decida lo que pidió (salvo el dueño). Si la decisión no
 * pasa, retira la solicitud para dejar el pedido como estaba. Devuelve la
 * respuesta del paso que falló o la de la decisión.
 */
async function revertCharge(orderId, who = ADMIN, extra = {}) {
  const fresh = await login(who.email, who.password);
  const asked = await rpc(
    "request_revert",
    { p: { order_id: orderId, reason_code: "marked_by_mistake", ...extra } },
    fresh?.token
  );
  if (!asked.json?.ok) return asked;
  const decided = await rpc(
    "decide_refund",
    { p: { request_id: asked.json.request_id, approve: true } },
    fresh?.token
  );
  if (!decided.json?.ok) {
    await rpc(
      "decide_refund",
      {
        p: {
          request_id: asked.json.request_id,
          approve: false,
          note: "verify:schema: se retira",
        },
      },
      fresh?.token
    );
  }
  return decided;
}

const results = [];
function check(name, ok, detail = "") {
  results.push({ ok, name, detail });
  console.log(`${ok ? "  ✓" : "  ✗"} ${name}${detail ? "  — " + detail : ""}`);
}
const section = (t) => console.log(`\n${t}`);
/** Tablas que ni anon ni el cliente leen: sin privilegio de tabla o sin policy (pruebas-13). */
const INTERNAL_TABLES = [
  "app_settings",
  "payment_settings",
  "rate_limits",
  "receipt_cleanup_queue",
  "receipt_upload_slots",
];
const noRows = (r) => r.status >= 400 || (Array.isArray(r.json) && r.json.length === 0);
/** Cédula sintética válida por módulo 10 (provincia 17, tercer dígito 0): nunca una real. */
function syntheticCedula() {
  const digits = [
    1,
    7,
    0,
    ...Array.from({ length: 6 }, () => Math.floor(Math.random() * 10)),
  ];
  let sum = 0;
  digits.forEach((d, i) => {
    let v = d * (i % 2 === 0 ? 2 : 1);
    if (v > 9) v -= 9;
    sum += v;
  });
  return digits.join("") + ((10 - (sum % 10)) % 10);
}
/** Segundos de vida de una sesión simulada (§8o, §8q, §8u). */
const MINTED_SESSION_S = 600;
/**
 * Sesión simulada de `sub`, firmada con el secreto JWT del Supabase local:
 * `aal`, `amr` y `session_id` como los arma Supabase Auth ({method,
 * timestamp} por cada forma de entrar). Por defecto parece la
 * reautenticación fuerte de 2.5 (contraseña y código de ahora, aal2); `ageS`
 * la envejece y `methods` cambia lo que trae. Su `session_id` no existe en
 * auth.sessions: desde la revisión adversaria (SA-1) `recent_strong_auth`
 * exige además que la sesión exista y la haya subido a aal2 la app TOTP más
 * vieja de la persona, registrada hace más de 24 horas, y eso no se fabrica
 * por la API. Por eso aquí toda sesión firmada recibe reauth_required: es la
 * prueba de que un JWT bien formado no alcanza; el caso que sí cumple vive en
 * scripts/sql/verificar-automatizaciones.sql, que siembra la sesión y el
 * factor. null fuera del Supabase local o sin SUPABASE_JWT_SECRET: quien la
 * usa omite su prueba.
 */
function mintSession(
  sub,
  { aal = "aal2", methods = ["totp", "password"], ageS = 0 } = {}
) {
  const secret = env("SUPABASE_JWT_SECRET");
  if (!IS_LOCAL || !secret || !sub) return null;
  const b64 = (o) => Buffer.from(JSON.stringify(o)).toString("base64url");
  const now = Math.floor(Date.now() / 1000);
  const head = b64({ alg: "HS256", typ: "JWT" });
  const body = b64({
    sub,
    role: "authenticated",
    aud: "authenticated",
    aal,
    amr: methods.map((method) => ({ method, timestamp: now - ageS })),
    session_id: crypto.randomUUID(),
    iss: `${U}/auth/v1`,
    iat: now,
    exp: now + MINTED_SESSION_S,
  });
  const sig = createHmac("sha256", secret).update(`${head}.${body}`).digest("base64url");
  return `${head}.${body}.${sig}`;
}

/**
 * Token de service_role firmado con el secreto del Supabase local, para
 * sembrar y limpiar lo que una prueba necesita sin pasar por las RPC del
 * dueño (§8o: el decreto y el catastro, que desde 2.5 piden la app del dueño).
 * Desde D51 (migración 20261029110000) por la API a un pedido solo se le
 * cambia el estado, también al dueño: las fechas de los pedidos de prueba se
 * mueven con este token. Con `asUser` lleva el `sub` (y aal2) de esa persona:
 * `orders_state_changed_at` deja fijar `state_changed_at` solo al dueño, como
 * en las suites SQL con sus claims. null fuera del Supabase local o sin
 * SUPABASE_JWT_SECRET.
 */
function mintServiceRole(asUser = null) {
  const secret = env("SUPABASE_JWT_SECRET");
  if (!IS_LOCAL || !secret) return null;
  const b64 = (o) => Buffer.from(JSON.stringify(o)).toString("base64url");
  const now = Math.floor(Date.now() / 1000);
  const head = b64({ alg: "HS256", typ: "JWT" });
  const body = b64({
    role: "service_role",
    iss: "supabase-demo",
    ...(asUser ? { sub: asUser, aal: "aal2" } : {}),
    iat: now,
    exp: now + MINTED_SESSION_S,
  });
  const sig = createHmac("sha256", secret).update(`${head}.${body}`).digest("base64url");
  return `${head}.${body}.${sig}`;
}

/**
 * D56 (migración 20261029180000): apagar `admin_mfa_required` o
 * `staff_mfa_required` pide la reautenticación fuerte, que ni la sesión real
 * de la suite ni una firmada tienen (una sesión firmada no está en
 * auth.sessions). Las pruebas que encienden la exigencia la apagan con
 * service_role, como el SQL Editor del procedimiento de docs/08: si no se
 * apagara, quedaría encendida para el resto de la corrida. null fuera del
 * Supabase local o sin SUPABASE_JWT_SECRET (quien la usa no enciende nada).
 */
async function switchOffAsService(key) {
  const service = mintServiceRole();
  if (!service) return null;
  return rest("PATCH", `app_settings?key=eq.${key}`, {
    token: service,
    body: { value: false },
  });
}

/**
 * D97 (migración 20261030130000): guardar la primera cuenta bancaria pide la
 * reautenticación fuerte, que la sesión de la suite no tiene. Cuando la base
 * no tiene cuenta (en la CI y en `ci:local` siempre la tiene: la ponen ellas,
 * D82), la suite siembra la suya con service_role, como lo hacen la CI y
 * `ci:local`, y la borra igual al terminar. null fuera del Supabase local o
 * sin SUPABASE_JWT_SECRET.
 */
async function insertTestAccountAsService() {
  const service = mintServiceRole();
  if (!service) return null;
  return rest("POST", "payment_settings", {
    token: service,
    prefer: "return=minimal",
    body: {
      id: 1,
      bank: "Banco de prueba",
      account_type: "Ahorros",
      account_number: "1234567890",
      holder_name: `${TAG} titular`,
      show_holder_id: false,
    },
  });
}

/**
 * Borra una cuenta de prueba con la API de administración de Auth
 * (service_role): desde F-155 el personal no borra la suya con
 * `delete_my_account`. El id sale del propio token.
 */
async function deleteTestAccount(token) {
  const service = mintServiceRole();
  if (!token || !service) return;
  const sub = JSON.parse(Buffer.from(token.split(".")[1], "base64url").toString()).sub;
  if (sub) await api("DELETE", `/auth/v1/admin/users/${sub}`, { token: service });
}

/**
 * F-164 (S15): el RUC y la razón social del negocio solo los cambia el dueño
 * reautenticado; para armar un escenario, las pruebas los fijan con
 * service_role (el disparador los copia a la entidad legal, como el panel).
 */
async function setBusinessIdentity(ruc, legalName) {
  const service = mintServiceRole();
  if (!service) return null;
  return rest("PATCH", "business_profile?tenant_id=not.is.null", {
    token: service,
    body: { ruc: ruc || null, legal_name: legalName || null },
  });
}

/**
 * Pausa (minutos > 0) o reactiva (0) los límites de intentos; la pausa caduca
 * sola. D79 (migración 20261029330000; F-351): ponerle una fecha por
 * `set_app_setting` pide la reautenticación fuerte, que la suite no tiene, así
 * que la pausa escribe la fila con service_role, como el SQL Editor (docs/08),
 * y vuelve con la fila cambiada; null fuera del Supabase local o sin
 * SUPABASE_JWT_SECRET. Reactivar (null) no la pide: sigue por `set_app_setting`
 * con la sesión del dueño, y la fila queda en null como antes. Una pausa o una
 * reactivación que no se aplicó lo avisa donde pasa (verificación del frente,
 * 3-nov): las secciones de los límites fallarían después, lejos de la causa.
 */
/**
 * D123: abre el local todo el día con la sesión del dueño
 * (update_business_profile) y guarda las filas del horario de antes en
 * `origHours` para la limpieza. Sin ninguna fila de horario no hace nada: la
 * base no frena (no_hours). Con un horario incompleto no lo toca y lo dice:
 * update_business_profile pide los siete días y no se podría devolver.
 */
async function openAllDay() {
  const row = (await rest("GET", "business_profile?select=*", { token: admin.token }))
    .json?.[0];
  const hours =
    (
      await rest(
        "GET",
        "business_hours?select=weekday,opens_at,closes_at,closed&order=weekday",
        { token: admin.token }
      )
    ).json ?? [];
  if (!row || hours.length === 0) return;
  if (hours.length !== 7) {
    check("D123: el horario tiene sus siete días para abrir el local todo el día", false);
    return;
  }
  const before = businessPayload(row, hours);
  const r = await rpc(
    "update_business_profile",
    { p: { ...before, hours: ALL_DAY_HOURS } },
    admin.token
  );
  check(
    "D123: el local abre todo el día mientras corre la suite",
    r.json?.ok === true,
    JSON.stringify(r.json)
  );
  if (r.json?.ok === true) origHours = hours;
}

async function pauseLimits(minutes) {
  if (!minutes) {
    const resumed = await rpc(
      "set_app_setting",
      { p_key: "rate_limits_disabled_until", p_value: null },
      admin?.token
    );
    if (resumed.json?.ok !== true) {
      warnLimits("la reactivación", `HTTP ${resumed.status} ${resumed.text}`);
    }
    return resumed;
  }
  const service = mintServiceRole();
  if (!service) {
    warnLimits("la pausa", "hace falta SUPABASE_JWT_SECRET y el Supabase local");
    return null;
  }
  const paused = await rest("PATCH", "app_settings?key=eq.rate_limits_disabled_until", {
    token: service,
    prefer: "return=representation",
    body: {
      value: new Date(Date.now() + minutes * 60e3).toISOString(),
      updated_at: new Date().toISOString(),
    },
  });
  const applied =
    paused.status === 200 && Array.isArray(paused.json) && paused.json.length === 1;
  if (!applied) warnLimits("la pausa", `HTTP ${paused.status} ${paused.text}`);
  return paused;
}

/** Caracteres de la respuesta en el aviso de `pauseLimits`: lo justo para ver la causa. */
const LIMITS_WARNING_DETAIL_CHARS = 120;
/** El aviso de `pauseLimits` cuando no se aplicó: no es una aserción, es la causa junto a ella. */
function warnLimits(what, detail) {
  const shown = detail.slice(0, LIMITS_WARNING_DETAIL_CHARS);
  console.warn(
    `  ⚠ D79: ${what} de los límites de intentos no se aplicó (${shown}); lo que sigue puede fallar por eso.`
  );
}

/**
 * F-85: borra del bucket las capturas que subió `receiptUrl()`, por su ruta
 * exacta y en tandas (nunca por un patrón). Corre después de la limpieza,
 * que borra sus pedidos.
 */
async function removeUploadedReceipts() {
  if (!admin?.token || !uploadedReceipts.length) return;
  let failed = 0;
  for (let i = 0; i < uploadedReceipts.length; i += RECEIPT_PATH_BATCH) {
    const res = await fetch(`${U}/storage/v1/object/payment-receipts`, {
      method: "DELETE",
      headers: headers(admin.token),
      body: JSON.stringify({
        prefixes: uploadedReceipts.slice(i, i + RECEIPT_PATH_BATCH),
      }),
    }).catch(() => null);
    if (res?.status !== 200) failed += 1;
  }
  check(
    "las capturas que subió la suite se borran del bucket (F-85)",
    failed === 0,
    `${uploadedReceipts.length} capturas, ${failed} tandas con error`
  );
}

// ------------------------------------------------------------------ pruebas
async function main() {
  section("1. Lectura pública (anon)");
  const cats = await rest("GET", "menu_categories?select=key");
  check(
    "menu_categories legible por anon",
    cats.status === 200 && cats.json.length >= 14,
    `${cats.json?.length ?? cats.status} categorías`
  );
  const menu = await rest(
    "GET",
    "menu_items?select=id,name,price,variants,is_active&limit=200"
  );
  check(
    "menu_items legible por anon (solo activos)",
    menu.status === 200 && menu.json.length > 0 && menu.json.every((m) => m.is_active),
    `${menu.json?.length ?? menu.status} platos`
  );
  rack = menu.json?.find((m) => m.name === "Rack de Cordero") ?? null;
  oveja = menu.json?.find((m) => m.name === "Oveja Negra") ?? null;
  check("seed de la carta presente (Rack de Cordero y Oveja Negra)", !!rack && !!oveja);
  if (!rack || !oveja) return;
  // D51 (migración 20261029110000): anon ya no tiene ningún privilegio sobre
  // orders (antes leía 0 filas, sin policy): la base lo niega con 42501.
  const anonOrders = await rest("GET", "orders?select=*&limit=1");
  check(
    "anon NO lee orders (sin privilegio, D51)",
    (anonOrders.status === 401 || anonOrders.status === 403) &&
      anonOrders.json?.code === "42501",
    `HTTP ${anonOrders.status} ${anonOrders.json?.code ?? ""}`
  );
  // D106 (migración 20261030170000; docs/09): anon ya no tiene SELECT en las
  // tablas que ninguna policy le abre (antes leía 0 filas por la RLS): la base
  // lo niega con 42501, como orders desde D51. Lo que cambia es el porqué
  // (falta el privilegio); que anon no lee estas tablas, no.
  for (const t of [
    "order_items",
    "profiles",
    "inventory_items",
    "purchases",
    "recipes",
    "expenses",
    "order_events",
  ]) {
    const r = await rest("GET", `${t}?select=*&limit=1`);
    check(
      `anon NO lee ${t} (sin privilegio, D106)`,
      (r.status === 401 || r.status === 403) && r.json?.code === "42501",
      `HTTP ${r.status} ${r.json?.code ?? ""}`
    );
  }

  // Tablas internas (pruebas-13, docs/26): payment_settings se prueba en §4.
  for (const t of INTERNAL_TABLES.filter((x) => x !== "payment_settings")) {
    const r = await rest("GET", `${t}?select=*&limit=1`);
    check(`anon NO lee ${t}`, noRows(r), `HTTP ${r.status}, n=${r.json?.length ?? "-"}`);
  }

  section("2. Escrituras directas bloqueadas (anon)");
  // Supabase concede EXECUTE a anon por defecto: las funciones internas se
  // revocan a mano (migración 20261009170000).
  for (const [fn, args] of [
    [
      "rate_limit_hit",
      {
        p_scope: "order_phone_hour",
        p_key: "0999999999",
        p_limit: 1,
        p_window_seconds: 60,
      },
    ],
    ["rate_limits_active", {}],
    ["set_app_setting", { p_key: "x", p_value: null }],
  ]) {
    const r = await rpc(fn, args);
    check(`anon NO ejecuta ${fn}`, r.status >= 400, `HTTP ${r.status}`);
  }
  const ins = await rest("POST", "orders", {
    body: { customer_name: TAG, order_type: "para_llevar", total: 0.01 },
  });
  check("anon NO inserta en orders", ins.status >= 400, `HTTP ${ins.status}`);
  const insI = await rest("POST", "order_items", {
    body: { order_id: "00000000-0000-0000-0000-000000000000", name: "x", quantity: 1 },
  });
  check("anon NO inserta en order_items", insI.status >= 400, `HTTP ${insI.status}`);

  section("3. Bucket de comprobantes");
  const day = new Date().toISOString().slice(0, 10);
  const png = Buffer.from(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==",
    "base64"
  );
  // F-174: la ruta la da la base; sin reservarla, la policy no deja subir.
  const unreserved = `${day}/deadbeef${Math.random().toString(16).slice(2, 6)}.png`;
  const upNo = await fetch(`${U}/storage/v1/object/payment-receipts/${unreserved}`, {
    method: "POST",
    headers: { apikey: K, "Content-Type": "image/png" },
    body: png,
  });
  check(
    "anon NO sube a una ruta que no reservó (F-174)",
    upNo.status >= 400,
    `HTTP ${upNo.status}`
  );
  const slot = await rpc("reserve_receipt_upload", { p_mime: "image/png" });
  objName = slot.json?.path ?? "";
  check(
    "reserve_receipt_upload da la ruta de la captura (F-174)",
    /^\d{4}-\d{2}-\d{2}\/[0-9a-f]{32}\.png$/.test(objName),
    JSON.stringify(slot.json)
  );
  const up = await fetch(`${U}/storage/v1/object/payment-receipts/${objName}`, {
    method: "POST",
    headers: { apikey: K, "Content-Type": "image/png" },
    body: png,
  });
  check(
    "anon puede subir un comprobante con la ruta correcta",
    up.status === 200,
    `HTTP ${up.status}`
  );
  const dNone = await rpc("discard_receipt", { p_path: `${day}/deadbeef0000.png` });
  check(
    "discard_receipt no encola rutas que no existen (not_found)",
    dNone.json?.ok === false && dNone.json?.error === "not_found",
    JSON.stringify(dNone.json)
  );
  const dOk = await rpc("discard_receipt", { p_path: objName });
  check(
    "discard_receipt encola un comprobante huérfano que sí existe",
    dOk.json?.ok === true,
    JSON.stringify(dOk.json)
  );
  const dAgain = await rpc("discard_receipt", { p_path: objName });
  check(
    "discard_receipt es idempotente (la misma ruta dos veces → ok; una fila, se ve en §4)",
    dAgain.json?.ok === true,
    JSON.stringify(dAgain.json)
  );
  const dBad = await rpc("discard_receipt", { p_path: "../x.png" });
  check(
    "discard_receipt rechaza una ruta fuera del patrón (invalid_input)",
    dBad.json?.ok === false && dBad.json?.error === "invalid_input",
    JSON.stringify(dBad.json)
  );
  // 20 por minuto y por IP (pruebas-3): con rutas válidas de objetos que no
  // existen, la llamada 21 de esta sección responde rate_limited.
  const discardAttempts = [];
  for (let i = 0; i < 22 && !discardAttempts.includes("rate_limited"); i++) {
    const r = await rpc("discard_receipt", {
      p_path: `${day}/deadbeef${String(i).padStart(4, "0")}.png`,
    });
    discardAttempts.push(r.json?.error);
  }
  check(
    "la llamada 21 de discard_receipt desde la misma IP responde rate_limited",
    discardAttempts.includes("rate_limited") &&
      discardAttempts.filter((e) => e === "not_found").length >= 15,
    `rate_limited en la llamada ${discardAttempts.indexOf("rate_limited") + 4} de la sección`
  );
  const upBad = await fetch(
    `${U}/storage/v1/object/payment-receipts/cualquier-cosa.png`,
    { method: "POST", headers: { apikey: K, "Content-Type": "image/png" }, body: png }
  );
  check(
    "anon NO puede subir fuera del patrón de ruta",
    upBad.status >= 400,
    `HTTP ${upBad.status}`
  );
  const listAnon = await fetch(`${U}/storage/v1/object/list/payment-receipts`, {
    method: "POST",
    headers: headers(),
    body: JSON.stringify({ prefix: day, limit: 100 }),
  });
  const listAnonJson = await listAnon.json().catch(() => null);
  const anonSees =
    Array.isArray(listAnonJson) && listAnonJson.some((o) => objName.endsWith(o.name));
  check(
    "anon NO puede listar los comprobantes",
    !anonSees,
    `HTTP ${listAnon.status}, visibles=${Array.isArray(listAnonJson) ? listAnonJson.length : "n/a"}`
  );

  section("4. Admin");
  admin = await login(ADMIN.email, ADMIN.password);
  check("login admin", !!admin);
  if (!admin) return;
  // D123 (docs/09): el público pide solo dentro del horario y esta suite crea
  // pedidos y reservas de la web a cualquier hora. Lo que prueba no es el
  // horario (eso es scripts/sql/verificar-horario-de-pedidos.sql): mientras
  // corre, el local abre todo el día y la limpieza devuelve el horario. Fuera
  // del Supabase local, solo con --allow-remote (regla B13).
  if (CAN_TOUCH_SHARED) await openAllDay();
  // 1.7: el público paga por transferencia con comprobante (o con lo que la
  // web ofrezca para el tipo). create_order solo acepta URLs del bucket con
  // el host de app_storage_host(), que es el de producción también en la pila
  // local (docs/26 seguridad-bd-3 y pruebas-2): las pruebas arman la URL con
  // ese host. Desde F-85 (migración 20261028010000) el archivo tiene que
  // existir, ser de la última hora y no estar en otro pedido ni pago: cada
  // captura se sube de verdad justo antes de usarla, como la web (la ruta
  // que reserva la base y el Storage como anon), y se borra al terminar.
  const storageHost = (await rpc("app_storage_host", {}, admin.token)).json;
  let receiptSeq = 0;
  const receiptUrl = async () => {
    // Una dirección de prueba por captura (como §5b): si la pausa de los
    // límites vence a mitad de la suite, el tope de 10 por hora y conexión de
    // reserve_receipt_upload no frena las demás.
    receiptSeq += 1;
    const ip = `198.18.${Math.floor(receiptSeq / 250)}.${(receiptSeq % 250) + 1}`;
    const slot = await rpc("reserve_receipt_upload", { p_mime: "image/png" }, undefined, {
      "cf-connecting-ip": ip,
    });
    const path = slot.json?.path ?? "";
    const up = path
      ? await fetch(`${U}/storage/v1/object/payment-receipts/${path}`, {
          method: "POST",
          headers: { apikey: K, "Content-Type": "image/png" },
          body: png,
        })
      : null;
    if (up?.status === 200) uploadedReceipts.push(path);
    else
      check(
        "la captura de prueba se sube al bucket (F-85)",
        false,
        `${JSON.stringify(slot.json)} · HTTP ${up?.status ?? "-"}`
      );
    if (path) receiptPaths.push(path);
    return `${storageHost}/storage/v1/object/public/payment-receipts/${path}`;
  };
  /** Pago válido del público en cualquier tipo de pedido: transferencia con su captura subida. */
  const transfer = async () => ({
    payment_method: "transferencia",
    payment_receipt_url: await receiptUrl(),
  });
  // Estado original de lo que la suite va a tocar (stock y receta del Rack),
  // leído ANTES de cambiar nada, para restaurarlo en la limpieza (regla B13).
  inv =
    (
      await rest(
        "GET",
        `inventory_items?select=id,name,quantity&name=eq.Rack%20de%20cordero`,
        { token: admin.token }
      )
    ).json?.[0] ?? null;
  check("ítem de inventario encontrado", !!inv, inv?.name);
  if (!inv) return;
  origQty = Number(inv.quantity);
  origRecipe =
    (
      await rest(
        "GET",
        `recipes?menu_item_id=eq.${rack.id}&select=inventory_item_id,quantity_needed`,
        { token: admin.token }
      )
    ).json ?? [];
  origTargetBatch =
    (
      await rest("GET", `menu_items?id=eq.${rack.id}&select=target_batch`, {
        token: admin.token,
      })
    ).json?.[0]?.target_batch ?? 0;
  // Los pedidos de §5 con el Rack no dependen de lo que dejaron las e2e en
  // la base de la laptop: con el stock en 1, el segundo ya salía
  // out_of_stock (2026-10-15). Se sube a un mínimo y la limpieza lo devuelve
  // a `origQty` (regla B13). En la CI la base es nueva y el Rack no tiene receta.
  if (CAN_TOUCH_SHARED && origQty < SUITE_MIN_RACK_STOCK) {
    await rpc(
      "adjust_stock",
      { p: { id: inv.id, quantity: SUITE_MIN_RACK_STOCK, reason: "verify:schema" } },
      admin.token
    );
  }
  const privacy = await rest("GET", "app_settings?key=eq.privacy_version&select=value", {
    token: admin.token,
  });
  check(
    "app_settings.privacy_version coincide con la versión que usa la web",
    privacy.json?.[0]?.value === CONSENT,
    JSON.stringify(privacy.json?.[0]?.value)
  );
  // D79 (F-351): esta aserción esperaba que la sesión del dueño pausara los
  // límites con set_app_setting; desde D79 ponerles una fecha pide la
  // reautenticación fuerte (la suite no la tiene) y se parte en dos: el dueño
  // sin ella recibe reauth_required, y la suite los pausa con service_role
  // mientras corre (la pausa caduca sola).
  const unpaused = await rpc(
    "set_app_setting",
    {
      p_key: "rate_limits_disabled_until",
      p_value: new Date(Date.now() + 15 * 60e3).toISOString(),
    },
    admin.token
  );
  check(
    "D79: la sesión del dueño sin la reautenticación fuerte NO apaga los límites de intentos",
    unpaused.json?.ok === false && unpaused.json?.error === "reauth_required",
    JSON.stringify(unpaused.json)
  );
  const paused = await pauseLimits(15);
  check(
    "service_role pausa los límites de intentos mientras corre la suite",
    paused?.status === 200 && Array.isArray(paused.json) && paused.json.length === 1,
    paused
      ? `HTTP ${paused.status}`
      : "hace falta SUPABASE_JWT_SECRET y el Supabase local"
  );
  const ps = await rpc("get_payment_settings", {});
  check(
    "get_payment_settings legible por anon (sin exponer la tabla)",
    ps.status === 200 && (ps.json === null || typeof ps.json?.bank === "string"),
    ps.json ? "cuenta configurada" : "sin configurar"
  );
  const psTable = await rest("GET", "payment_settings?select=*");
  check(
    "anon NO lee la tabla payment_settings",
    psTable.status >= 400 || (Array.isArray(psTable.json) && psTable.json.length === 0),
    `HTTP ${psTable.status}`
  );
  const psSet = await rpc("set_app_setting", {
    p_key: "rate_limits_disabled_until",
    p_value: null,
  });
  check(
    "anon NO cambia la configuración",
    psSet.status >= 400 || psSet.json?.ok === false,
    `HTTP ${psSet.status}`
  );
  // La carpeta es el día de Quito que puso la base al reservar la ruta (F-174),
  // no el de UTC: desde las 19:00 de Quito, UTC ya va en el día siguiente.
  const listAdmin = await fetch(`${U}/storage/v1/object/list/payment-receipts`, {
    method: "POST",
    headers: headers(admin.token),
    body: JSON.stringify({ prefix: objName.split("/")[0] || day, limit: 100 }),
  });
  const listAdminJson = await listAdmin.json().catch(() => null);
  check(
    "admin SÍ puede listar los comprobantes",
    Array.isArray(listAdminJson) && listAdminJson.some((o) => objName.endsWith(o.name))
  );
  const delObj = await fetch(`${U}/storage/v1/object/payment-receipts`, {
    method: "DELETE",
    headers: headers(admin.token),
    body: JSON.stringify({ prefixes: [objName] }),
  });
  check(
    "admin puede borrar el comprobante de prueba",
    delObj.status === 200,
    `HTTP ${delObj.status}`
  );
  const queued = await rest(
    "GET",
    `receipt_cleanup_queue?path=eq.${encodeURIComponent(objName)}&select=path,reason`,
    { token: admin.token }
  );
  check(
    "el comprobante huérfano quedó una sola vez en la cola, con motivo orphan",
    queued.json?.length === 1 && queued.json[0].reason === "orphan",
    JSON.stringify(queued.json)
  );

  section("4b. Matriz rol × función (pruebas-4 / seguridad-bd-9, docs/26)");
  client =
    CLIENT.email && CLIENT.password ? await login(CLIENT.email, CLIENT.password) : null;
  if (!client) console.log("  (sin TEST_CLIENT_*: la columna del cliente se omite)");
  // Una fila por cada función de `public` que no es trigger (la lista blanca
  // scripts/funciones-publicas.json y tests/unit/funciones-publicas.test.ts
  // obligan a mantenerla completa). Qué se espera con cada token:
  //   denied    → PostgREST no la ejecuta (sin EXECUTE): HTTP 4xx
  //   forbidden → se ejecuta y la propia función niega: {ok:false, error:'forbidden'}
  //   runs      → se ejecuta (puede devolver un error de validación, nunca forbidden)
  //   empty     → se ejecuta y devuelve [] (SQL con `where is_admin()`)
  //   skip:§N   → no se llama aquí; se prueba en esa sección
  // Los argumentos son inválidos a propósito: ninguna fila escribe nada,
  // salvo dos que el propio caso exige y no tocan datos del negocio:
  // accept_confidentiality deja la aceptación de quien llama (y su huella) y
  // clock_in_out marca a quien llama si tiene una ficha activa (en la CI
  // nadie la tiene; el módulo está apagado en §4b).
  const ZERO = "00000000-0000-0000-0000-000000000000";
  const MATRIX = [
    ["create_order", { p_order: {}, p_items: [] }, "runs", "runs", "runs"],
    // Revisión de 2.3: la v1 ya no la llama nadie y sale de la API.
    ["track_orders", { p_ids: [] }, "denied", "denied", "denied"],
    ["track_orders_v2", { p_ids: [] }, "runs", "runs", "runs"],
    ["discard_receipt", { p_path: "x" }, "runs", "runs", "runs"],
    // F-174: la ruta reservada de una captura y la que mira la policy del bucket.
    ["reserve_receipt_upload", { p_mime: "image/gif" }, "runs", "runs", "runs"],
    ["receipt_slot_ok", { p_name: "x" }, "runs", "runs", "runs"],
    ["receipts_enqueue_orphans", {}, "denied", "denied", "denied"],
    // F-182: los archivos de facturas de prueba sin fila (solo service_role).
    ["invoice_orphan_files", { p_limit: 1 }, "denied", "denied", "denied"],
    // B11.5: la devolución del anticipo en dos pasos y «No llegó» (el
    // cliente, forbidden; el dueño con {} recibe not_found o invalid_input).
    ["request_reservation_refund", { p: {} }, "denied", "forbidden", "runs"],
    ["decide_reservation_refund", { p: {} }, "denied", "forbidden", "runs"],
    ["close_no_show_reservation", { p: {} }, "denied", "forbidden", "runs"],
    // F-214 y F-212: el rubro de un gasto y la nómina de la meta del mes.
    ["set_expense_category", { p: {} }, "denied", "forbidden", "runs"],
    ["finance_payroll_estimate", {}, "denied", "forbidden", "runs"],
    // F-189: el saldo del anticipo en la ficha (null a quien no cobra ni autoriza).
    ["advance_unused", { r: {} }, "denied", "runs", "runs"],
    ["reservation_advance_net", { p_reservation: ZERO }, "denied", "denied", "denied"],
    ["reservation_money_blocker", { p_reservation: ZERO }, "denied", "denied", "denied"],
    // F-189, F-191, F-196: internas.
    ["reservation_advance_unused", { p_reservation: ZERO }, "denied", "denied", "denied"],
    ["reservation_lock_accounts", { p_reservation: ZERO }, "denied", "denied", "denied"],
    [
      "reservation_refund_policy",
      { p_res: {}, p_code: "x" },
      "denied",
      "denied",
      "denied",
    ],
    [
      "reservation_cancel_accounts",
      { p_reservation: ZERO, p_code: "other", p_note: "x" },
      "denied",
      "denied",
      "denied",
    ],
    ["reservations_closeout_daily", {}, "denied", "denied", "denied"],
    ["acct_reservation_refund_target", { p_request: ZERO }, "denied", "denied", "denied"],
    [
      "acct_reservation_retained_target",
      { p_reservation: ZERO },
      "denied",
      "denied",
      "denied",
    ],
    // F-184: la clave guardada de un tope de intentos (interna).
    ["rate_limit_key", { p: "x" }, "denied", "denied", "denied"],
    // F-183: tachar el texto libre de la bitácora (interna).
    [
      "audit_redact_free_text",
      { p_target_type: "order", p_ids: [] },
      "denied",
      "denied",
      "denied",
    ],
    ["get_payment_settings", {}, "runs", "runs", "runs"],
    // 1.7: lectura pública de las formas de pago; escribirlas es solo del dueño
    // ({} no escribe nada: responde invalid_input).
    ["get_payment_options", {}, "runs", "runs", "runs"],
    // 6.7/6.8: los tonos del seguimiento, para el público.
    ["get_order_sounds", {}, "runs", "runs", "runs"],
    // 6.1: los locales y desde cuántas personas salen los especiales, para el público.
    ["get_guided_config", {}, "runs", "runs", "runs"],
    // D123: el horario de una sucursal para la web y el panel; el estado y el
    // rechazo son internos (los leen create_order y create_reservation).
    ["order_hours_status", { p: {} }, "runs", "runs", "runs"],
    [
      "branch_hours_state",
      { p_branch: ZERO, p_at: "2026-01-01T00:00:00Z" },
      "denied",
      "denied",
      "denied",
    ],
    [
      "order_hours_check",
      { p_branch: ZERO, p_at: "2026-01-01T00:00:00Z", p_reservation: false },
      "denied",
      "denied",
      "denied",
    ],
    // D126: el texto de los días del plato, interno (el mensaje de create_order).
    ["menu_weekdays_text", { p_days: [6, 0] }, "denied", "denied", "denied"],
    // D125: los feriados uno por uno, solo el administrador (is_admin() dentro).
    ["holiday_hours_list", {}, "denied", "forbidden", "runs"],
    ["save_holiday_hours", { p: {} }, "denied", "forbidden", "runs"],
    // 28-oct: lo que queda de cada plato, solo para el personal de «Nueva orden».
    ["menu_portions_available", {}, "denied", "forbidden", "runs"],
    // F-244 web: la regla de las porciones es interna; la web lee solo qué está agotado.
    ["menu_portions_compute", {}, "denied", "denied", "denied"],
    ["menu_sold_out", {}, "runs", "runs", "runs"],
    // 6.1 B: la reserva por cuentas. La web la crea ({} sin cuentas: invalid_input,
    // sin contar el intento); lo demás es del personal y lo interno no sale.
    ["create_reservation", { p_reservation: {}, p_accounts: {} }, "runs", "runs", "runs"],
    // 6.4 (B6.1): la captura después, para el público ({} sin pedido:
    // invalid_input, sin contar el intento); la marca de la tarjeta, para el
    // personal; las horas del plazo, internas.
    ["attach_order_receipt", { p: {} }, "runs", "runs", "runs"],
    ["order_receipt_missing", { o: {} }, "denied", "runs", "runs"],
    ["receipt_deadline_hours", { p_kind: "order" }, "denied", "denied", "denied"],
    // F-85: la regla de la captura (el archivo y su candado; si ya está en
    // uso), interna: la llaman attach_order_receipt, create_order y
    // create_reservation.
    ["receipt_claim", { p_url: "x" }, "denied", "denied", "denied"],
    ["receipt_in_use", { p_url: "x" }, "denied", "denied", "denied"],
    // 6.5 (B6.3): las alergias de la propia cuenta (apagado: feature_off, que
    // cuenta como «runs»); el interruptor, interno.
    ["get_my_allergens", {}, "denied", "runs", "runs"],
    ["save_my_allergens", { p: {} }, "denied", "runs", "runs"],
    ["forget_my_allergens", {}, "denied", "runs", "runs"],
    ["allergens_in_account_enabled", {}, "denied", "denied", "denied"],
    // B6.6: volver a la cocina con motivo (F-46) y «No retirado» (R1), del
    // personal. Desde la revisión de B6.6 (F-94, 20261027080000) el permiso va
    // antes de los datos: el cliente recibe forbidden; el dueño con {}, invalid_input.
    ["reopen_order", { p: {} }, "denied", "forbidden", "runs"],
    ["close_not_picked_up", { p: {} }, "denied", "forbidden", "runs"],
    // B6.7: cambiar la fecha, cancelar una cuenta sola y juntar dos cuentas,
    // del personal (el cliente recibe forbidden; {} sin datos: invalid_input).
    ["reschedule_reservation", { p: {} }, "denied", "forbidden", "runs"],
    ["cancel_reservation_account", { p: {} }, "denied", "forbidden", "runs"],
    ["merge_reservation_accounts", { p: {} }, "denied", "forbidden", "runs"],
    // Revisión de B6.7 (F-100): interna, la usan pasar y juntar platos.
    ["reservation_defer_stock", { p_order: ZERO }, "denied", "denied", "denied"],
    ["order_receipt_deadline", { o: {} }, "denied", "denied", "denied"],
    [
      "reservation_receipt_deadline",
      { p_reservation: ZERO },
      "denied",
      "denied",
      "denied",
    ],
    [
      "reservation_advance_expected",
      { p_reservation: ZERO },
      "denied",
      "denied",
      "denied",
    ],
    ["add_order_items", { p: {} }, "denied", "forbidden", "runs"],
    // F-247 (28-oct): agregar platos a una orden sin cobrar (el ticket de una
    // mesa o para llevar), solo el personal ({} sin platos: invalid_input); la
    // columna de la tarjeta (al cliente, false) y la regla, interna.
    ["append_order_items", { p: {} }, "denied", "forbidden", "runs"],
    ["order_accepts_items", { o: {} }, "denied", "runs", "runs"],
    ["order_items_blocker", { o: {} }, "denied", "denied", "denied"],
    ["register_reservation_payment", { p: {} }, "denied", "forbidden", "runs"],
    ["verify_reservation_payment", { p: {} }, "denied", "forbidden", "runs"],
    ["mark_reservation_seen", { p_reservation: ZERO }, "denied", "forbidden", "runs"],
    ["cancel_reservation", { p: {} }, "denied", "forbidden", "runs"],
    // 6.1 B-5: dividir la cuenta al llegar (22-oct), solo el personal.
    ["add_reservation_account", { p: {} }, "denied", "forbidden", "runs"],
    ["rename_reservation_account", { p: {} }, "denied", "forbidden", "runs"],
    ["move_reservation_item", { p: {} }, "denied", "forbidden", "runs"],
    ["order_advance_applied", { p_order: ZERO }, "denied", "denied", "denied"],
    ["order_reservation_locked", { p_order: ZERO }, "denied", "denied", "denied"],
    ["reservation_apply_advance", { p_reservation: ZERO }, "denied", "denied", "denied"],
    ["reservation_summary", { p_reservation: ZERO }, "denied", "denied", "denied"],
    // F-270 (D76): el toque que avisa al panel en vivo, interno.
    ["orders_touch", { p_ids: [] }, "denied", "denied", "denied"],
    ["reservation_touch_orders", { p_reservation: ZERO }, "denied", "denied", "denied"],
    [
      "acct_reservation_payment_target",
      { p_payment: ZERO },
      "denied",
      "denied",
      "denied",
    ],
    // 3b: el pago en línea solo lo escribe la Edge Function payphone (service_role).
    ["online_payment_prepare", { p: {} }, "denied", "denied", "denied"],
    ["online_payment_confirm", { p: {} }, "denied", "denied", "denied"],
    ["online_payment_voided", { p: {} }, "denied", "denied", "denied"],
    // F-140: la cola de anulaciones (service_role), sus internas y la columna de la tarjeta.
    ["online_payments_reverse_due", { p_limit: 1 }, "denied", "denied", "denied"],
    ["online_reverse_max_attempts", {}, "denied", "denied", "denied"],
    ["order_online_reverse", { o: {} }, "denied", "runs", "runs"],
    ["online_payment_reverse_info", { p: {} }, "denied", "runs", "runs"],
    ["update_payment_options", { p: {} }, "denied", "forbidden", "runs"],
    ["is_admin", {}, "runs", "runs", "runs"],
    ["is_translations", { p: {} }, "runs", "runs", "runs"],
    ["current_tenant_id", {}, "runs", "runs", "runs"],
    ["get_public_business_profile", {}, "runs", "runs", "runs"],
    ["update_business_profile", { p: {} }, "denied", "forbidden", "runs"],
    ["update_payment_settings", { p: {} }, "denied", "forbidden", "runs"],
    // D87 (F-344): el perfil de marca, solo el dueño (con {} no cambia nada o pide la
    // reautenticación: no escribe); la limpieza de sus listas es interna.
    ["update_marketing_profile", { p: {} }, "denied", "forbidden", "runs"],
    // D87: la ficha de un competidor, solo el dueño (con {} responde invalid_input sin escribir).
    ["save_competitor_profile", { p: {} }, "denied", "forbidden", "runs"],
    [
      "marketing_text_list",
      { p_value: [], p_items: 1, p_min: 1, p_max: 1 },
      "denied",
      "denied",
      "denied",
    ],
    ["validate_app_setting", { p_key: "x", p_value: null }, "denied", "denied", "denied"],
    [
      "run_scheduled_retention",
      { p_source: "manual", p_contact_days: 10, p_billing_years: 7 },
      "denied",
      "denied",
      "denied",
    ],
    // D63/D64 (F-273, F-274): la regla del contacto vencido y su tarea diaria, internas.
    [
      "anonymize_expired_contact",
      { p_contact_days: 90, p_source: "manual" },
      "denied",
      "denied",
      "denied",
    ],
    ["contact_retention_daily", {}, "denied", "denied", "denied"],
    ["get_retention_status", {}, "denied", "forbidden", "runs"],
    [
      "set_app_setting",
      { p_key: "NO-VALIDA", p_value: null },
      "denied",
      "forbidden",
      "runs",
    ],
    ["register_purchase", { p: {}, p_apply_stock: false }, "denied", "forbidden", "runs"],
    [
      "set_recipe",
      { p_menu_item_id: ZERO, p_target_batch: 1, p_rows: {} },
      "denied",
      "forbidden",
      "runs",
    ],
    // R6b-2: las compras se anulan (void_purchase); delete_purchase ya no es de la API.
    ["delete_purchase", { p_purchase_id: ZERO }, "denied", "denied", "denied"],
    [
      "void_purchase",
      { p_purchase_id: ZERO, p_reason: "verify:schema" },
      "denied",
      "forbidden",
      "runs",
    ],
    [
      "void_expense",
      { p_id: ZERO, p_reason: "verify:schema" },
      "denied",
      "forbidden",
      "runs",
    ],
    ["end_expense", { p_id: ZERO, p_last_day: day }, "denied", "forbidden", "runs"],
    [
      "mkt_archive_query",
      { p_id: ZERO, p_archived: true },
      "denied",
      "forbidden",
      "runs",
    ],
    ["daily_points", { p_from: day, p_to: day }, "denied", "empty", "runs"],
    // D50 (F-260): la cabecera de Órdenes (el cliente, forbidden).
    ["orders_kpis", {}, "denied", "forbidden", "runs"],
    [
      "mkt_sales_by_item",
      { p_from: day, p_to: day, p_filters: {} },
      "denied",
      "forbidden",
      "runs",
    ],
    [
      "mkt_sales_heatmap",
      { p_from: day, p_to: day, p_filters: {} },
      "denied",
      "forbidden",
      "runs",
    ],
    [
      "mkt_weekday_patterns",
      { p_from: day, p_to: day, p_filters: {} },
      "denied",
      "forbidden",
      "runs",
    ],
    [
      "mkt_item_affinity",
      { p_from: day, p_to: day, p_filters: {} },
      "denied",
      "forbidden",
      "runs",
    ],
    ["mkt_prep_suggestion", { p_date: day }, "denied", "forbidden", "runs"],
    // H19: el análisis por persona (admin; con el programa apagado responde module_disabled: «runs»).
    [
      "mkt_customer_insights",
      { p_from: day, p_to: day, p_filters: {} },
      "denied",
      "forbidden",
      "runs",
    ],
    [
      "mkt_top_customers_by_item",
      { p_from: day, p_to: day, p_filters: {} },
      "denied",
      "forbidden",
      "runs",
    ],
    [
      "mkt_customer_weekday_regularity",
      { p_from: day, p_to: day, p_filters: {} },
      "denied",
      "forbidden",
      "runs",
    ],
    [
      "mkt_person_orders",
      { p_from: day, p_to: day, p_filters: {} },
      "denied",
      "denied",
      "denied",
    ],
    [
      "mkt_people_guard",
      { p_from: day, p_to: day, p_filters: {} },
      "denied",
      "denied",
      "denied",
    ],
    ["mkt_frequent_min", {}, "denied", "denied", "denied"],
    // H20: sectores (admin).
    [
      "mkt_sales_by_zone",
      { p_from: day, p_to: day, p_filters: {} },
      "denied",
      "forbidden",
      "runs",
    ],
    ["mkt_zone_stats", { p_from: day, p_to: day }, "denied", "forbidden", "runs"],
    ["mkt_refresh_zone_stats", {}, "denied", "forbidden", "runs"],
    ["refresh_zone_daily_stats", {}, "denied", "denied", "denied"],
    // F-18: las ubicaciones de demostración (demo_set_delivery_locations y
    // demo_clear_delivery_locations) se borraron con la semilla R37.
    // G06: clientes y requerimientos de autoridad (customers.view / customers.export).
    ["customers_search", { p: {} }, "denied", "forbidden", "runs"],
    ["customer_record", { p: {} }, "denied", "forbidden", "runs"],
    ["authority_requests_list", {}, "denied", "forbidden", "runs"],
    ["authority_request_save", { p: {} }, "denied", "forbidden", "runs"],
    ["authority_request_decide", { p: {} }, "denied", "forbidden", "runs"],
    ["authority_request_export", { p: {} }, "denied", "forbidden", "runs"],
    ["authority_request_deliver", { p: {} }, "denied", "forbidden", "runs"],
    ["authority_file_prepare", { p: {} }, "denied", "forbidden", "runs"],
    ["authority_file_finalize_authorize", { p: {} }, "denied", "forbidden", "runs"],
    ["authority_file_release", { p: {} }, "denied", "forbidden", "runs"],
    ["authority_file_open", { p: {} }, "denied", "forbidden", "runs"],
    ["authority_file_finalize", { p_id: ZERO, p: {} }, "denied", "denied", "denied"],
    ["authority_files_to_remove", { p_limit: 1 }, "denied", "denied", "denied"],
    ["authority_files_mark_removed", { p_ids: [] }, "denied", "denied", "denied"],
    ["customers_guard", { p_perm: "x", p_mfa: false }, "denied", "denied", "denied"],
    ["digits_only", { p: "x" }, "denied", "denied", "denied"],
    // H34: movimientos de inventario.
    ["adjust_stock", { p: {} }, "denied", "forbidden", "runs"],
    ["inventory_movements_list", { p: {} }, "denied", "forbidden", "runs"],
    ["inventory_valuation", {}, "denied", "forbidden", "runs"],
    // D48 (F-307): la producción posible (el cliente, forbidden; solo lee).
    ["inventory_production_possible", { p_weeks: 8 }, "denied", "forbidden", "runs"],
    [
      "inventory_apply",
      { p_item: ZERO, p_kind: "x", p_qty: 1 },
      "denied",
      "denied",
      "denied",
    ],
    ["acct_inventory_day_target", { p_id: "x" }, "denied", "denied", "denied"],
    // D117: el stock por sucursal. El traslado, el mínimo de una sucursal y
    // las lecturas del panel (el cliente, forbidden); las ayudantes,
    // internas; inventory_view_branches la leen las policies (solo devuelve
    // lo de quien llama).
    ["transfer_stock", { p: {} }, "denied", "forbidden", "runs"],
    ["set_stock_minimum", { p: {} }, "denied", "forbidden", "runs"],
    ["my_inventory_branches", {}, "denied", "forbidden", "runs"],
    ["inventory_branch_stock", { p: {} }, "denied", "forbidden", "runs"],
    ["my_purchase_branches", {}, "denied", "forbidden", "runs"],
    ["inventory_view_branches", {}, "denied", "runs", "runs"],
    [
      "inventory_branch_quantity",
      { p_item: ZERO, p_branch: ZERO },
      "denied",
      "denied",
      "denied",
    ],
    ["menu_sold_out_ids", { p_branch: ZERO }, "denied", "denied", "denied"],
    ["menu_portions_map", { p_branch: ZERO }, "denied", "denied", "denied"],
    // H35: finanzas avanzadas (finance.view / expenses.manage).
    ["finance_pnl", { p_from: day, p_to: day }, "denied", "forbidden", "runs"],
    ["finance_dish_margin", { p_from: day, p_to: day }, "denied", "forbidden", "runs"],
    // P5b: las pérdidas y la calidad por plato.
    ["finance_losses", { p_from: day, p_to: day }, "denied", "forbidden", "runs"],
    [
      "mkt_dish_quality",
      { p_from: day, p_to: day, p_filters: {} },
      "denied",
      "forbidden",
      "runs",
    ],
    ["finance_cashflow", { p_from: day, p_to: day }, "denied", "forbidden", "runs"],
    ["save_budget", { p: {} }, "denied", "forbidden", "runs"],
    ["finance_budget_report", { p_month: day }, "denied", "forbidden", "runs"],
    ["finance_projection", { p_month: day }, "denied", "forbidden", "runs"],
    ["finance_household", { p_from: day, p_to: day }, "denied", "forbidden", "runs"],
    // D49 (pedido 5b): el mapa de calor de ventas (finance.view; el cliente, forbidden).
    [
      "finance_sales_heatmap",
      { p_from: day, p_to: day, p_filters: {} },
      "denied",
      "forbidden",
      "runs",
    ],
    ["finance_guard", { p_manage: false }, "denied", "denied", "denied"],
    ["finance_months_error", { p_from: day, p_to: day }, "denied", "denied", "denied"],
    ["finance_vat_between", { p_from: day, p_to: day }, "denied", "denied", "denied"],
    // D119: las líneas vendidas con su IVA, interna.
    ["finance_sale_tax_lines", { p_from: day, p_to: day }, "denied", "denied", "denied"],
    // H28: personalización por ingredientes.
    ["save_menu_item_components", { p: {} }, "denied", "forbidden", "runs"],
    // F-54: los alérgenos de un plato, de una vez.
    [
      "save_menu_item_allergens",
      { p_menu_item_id: ZERO, p_allergens: [] },
      "denied",
      "forbidden",
      "runs",
    ],
    // H29: el modelo 3D de un plato.
    ["save_menu_item_model", { p: {} }, "denied", "forbidden", "runs"],
    ["delete_menu_item_model", { p: {} }, "denied", "forbidden", "runs"],
    [
      "order_item_modifiers_error",
      { p_menu_item: ZERO, p_mods: [] },
      "denied",
      "denied",
      "denied",
    ],
    ["authority_subjects_error", { p: [] }, "denied", "denied", "denied"],
    [
      "authority_subject_data",
      { p_profile: ZERO, p_phone: null, p_identification: null, p_from: day, p_to: day },
      "denied",
      "denied",
      "denied",
    ],
    ["get_module_switches", {}, "runs", "runs", "runs"],
    // Con module_mapa apagado responde module_disabled: corre sin escribir.
    ["delivery_zone_for", { p_lat: 0, p_lng: 0 }, "runs", "runs", "runs"],
    ["delivery_location_info", { p_lat: 0, p_lng: 0 }, "denied", "denied", "denied"],
    // 6.1 (22-oct): el local más cercano a un domicilio, interna.
    [
      "delivery_origin",
      { p_lat: 0, p_lng: 0, p_branch: ZERO },
      "denied",
      "denied",
      "denied",
    ],
    ["delivery_fee_quote", { p_distance_km: 0 }, "denied", "denied", "denied"],
    ["delivery_fee_tiers_error", { p_value: [] }, "denied", "denied", "denied"],
    ["clear_old_delivery_coords", {}, "denied", "denied", "denied"],
    // G01: la bitácora se escribe solo por dentro y se lee con el permiso dentro.
    ["log_audit", { p_action: "x.y" }, "denied", "denied", "denied"],
    ["purge_old_audit_log", {}, "denied", "denied", "denied"],
    ["audit_log_list", { p: {} }, "denied", "forbidden", "runs"],
    // G02: escrituras del admin (con datos inválidos a propósito: no escriben).
    ["default_branch_id", {}, "denied", "denied", "denied"],
    // G03: las preguntas de permisos las hace cualquier sesión (las usan las
    // policies); las escrituras validan el permiso por dentro.
    ["has_permission", { p_key: "orders.view" }, "denied", "runs", "runs"],
    ["permission_branches", { p_key: "orders.view" }, "denied", "runs", "runs"],
    // 2.3: las evalúan las policies de pedidos con el rol que consulta; una
    // fila vacía no dice nada de nadie (§8z y verificar-ordenes-historial.sql
    // prueban la regla de verdad).
    ["orders_day_start", { p_at: "2026-10-15T05:10:00Z" }, "denied", "runs", "runs"],
    ["order_visible_without_history", { o: {} }, "denied", "runs", "runs"],
    ["my_permissions", {}, "denied", "runs", "runs"],
    [
      "bump_panel_access",
      { p_user: "00000000-0000-0000-0000-000000000000" },
      "denied",
      "denied",
      "denied",
    ],
    ["staff_permission_ok", {}, "denied", "denied", "denied"],
    ["holds_all_permissions", { p_keys: [] }, "denied", "denied", "denied"],
    ["audit_log_can_view", {}, "denied", "denied", "denied"],
    ["audit_action_area", { p_action: "hr.x" }, "denied", "denied", "denied"],
    ["audit_areas_for_me", {}, "denied", "denied", "denied"],
    ["operational_permission_keys", {}, "denied", "denied", "denied"],
    ["receipt_visible_to_staff", { p_name: "x" }, "denied", "runs", "runs"],
    [
      "reissue_invoice",
      { p_invoice: "00000000-0000-0000-0000-000000000000", p_reason: "x" },
      "denied",
      "forbidden",
      "runs",
    ],
    ["xml_safe_text", { p: "x" }, "denied", "denied", "denied"],
    [
      "credit_note_fits",
      { p_note: "00000000-0000-0000-0000-000000000000" },
      "denied",
      "denied",
      "denied",
    ],
    [
      "staff_member_in_scope",
      { p_user: "00000000-0000-0000-0000-000000000000", p_pending: {} },
      "denied",
      "runs",
      "runs",
    ],
    [
      "staff_roles_all_operational",
      { p_user: "00000000-0000-0000-0000-000000000000" },
      "denied",
      "denied",
      "denied",
    ],
    ["save_role", { p: {} }, "denied", "forbidden", "runs"],
    ["staff_access_overview", {}, "denied", "forbidden", "runs"],
    // G04: cuentas del personal. authorize la llama la Edge Function con el
    // JWT de quien pide; complete solo service_role.
    // F-156: la policy de staff_members la llama con los permisos de quien
    // consulta (solo dice si puede restablecer esa cuenta).
    [
      "staff_can_reset",
      { p_user: "00000000-0000-0000-0000-000000000000" },
      "denied",
      "runs",
      "runs",
    ],
    [
      "staff_account_authorize",
      { p_action: "create", p: {} },
      "denied",
      "forbidden",
      "runs",
    ],
    [
      "staff_account_complete",
      {
        p_action: "abort",
        p_member: "00000000-0000-0000-0000-000000000000",
        p_user: null,
        p_actor: null,
      },
      "denied",
      "denied",
      "denied",
    ],
    ["save_staff_member", { p: {} }, "denied", "forbidden", "runs"],
    // G05: turnos de caja. Las de cálculo son internas; las demás validan
    // permiso y estado por dentro.
    [
      "cash_expected",
      { p_session: "00000000-0000-0000-0000-000000000000" },
      "denied",
      "denied",
      "denied",
    ],
    [
      "cash_setting",
      { p_key: "cash_default_float", p_default: 1 },
      "denied",
      "denied",
      "denied",
    ],
    [
      "cash_open_tabs",
      { p_session: "00000000-0000-0000-0000-000000000000" },
      "denied",
      "denied",
      "denied",
    ],
    // D93 (F-259): los pedidos sin cobrar que pasan al turno siguiente (interna).
    [
      "cash_open_tab_ids",
      { p_session: "00000000-0000-0000-0000-000000000000" },
      "denied",
      "denied",
      "denied",
    ],
    [
      "cash_close",
      {
        p_session: "00000000-0000-0000-0000-000000000000",
        p_counted: 0,
        p_forced: false,
      },
      "denied",
      "denied",
      "denied",
    ],
    ["open_cash_session", { p: {} }, "denied", "runs", "runs"],
    ["register_cash_movement", { p: {} }, "denied", "runs", "runs"],
    ["decide_cash_movement", { p: {} }, "denied", "runs", "runs"],
    ["submit_cash_count", { p: {} }, "denied", "runs", "runs"],
    ["close_cash_session", { p: {} }, "denied", "runs", "runs"],
    ["review_cash_session", { p: {} }, "denied", "forbidden", "runs"],
    // G11: horarios y novedades; la clasificación de horas es interna.
    ["is_holiday", { p_day: "2026-10-09", p_scope: "EC" }, "denied", "denied", "denied"],
    // F-294 (D66): feriado o jornada suspendida por decreto, solo para las horas.
    [
      "is_non_working_day",
      { p_day: "2026-11-20", p_scope: "EC" },
      "denied",
      "denied",
      "denied",
    ],
    [
      "classify_work_hours",
      {
        p_start: "2026-10-14T13:00:00Z",
        p_end: "2026-10-14T21:00:00Z",
        p_daily_hours: null,
        p_rest_days: [6, 7],
        p_holiday_scope: "EC",
      },
      "denied",
      "denied",
      "denied",
    ],
    [
      "employee_month_hours",
      { p_employee: "00000000-0000-0000-0000-000000000000", p_month: "2026-10-01" },
      "denied",
      "denied",
      "denied",
    ],
    ["clock_in_out", {}, "denied", "runs", "runs"],
    ["my_clock_status", {}, "denied", "runs", "runs"],
    ["save_time_entry", { p: {} }, "denied", "forbidden", "runs"],
    ["save_work_shift", { p: {} }, "denied", "forbidden", "runs"],
    ["save_employee_rest_days", { p: {} }, "denied", "forbidden", "runs"],
    [
      "delete_work_shift",
      { p_id: "00000000-0000-0000-0000-000000000000" },
      "denied",
      "forbidden",
      "runs",
    ],
    ["save_employee_leave", { p: {} }, "denied", "forbidden", "runs"],
    [
      "delete_employee_leave",
      { p_id: "00000000-0000-0000-0000-000000000000" },
      "denied",
      "forbidden",
      "runs",
    ],
    ["employee_schedule_overview", { p: {} }, "denied", "runs", "runs"],
    [
      "classify_interval",
      {
        p_start: "2026-10-14T13:00:00Z",
        p_end: "2026-10-14T21:00:00Z",
        p_day_cap: 480,
        p_week_left: null,
        p_day_worked: 0,
        p_special_1: false,
        p_special_2: false,
        p_night_from: 19,
        p_night_to: 6,
      },
      "denied",
      "denied",
      "denied",
    ],
    [
      "employee_hours_detail",
      { p_employee: ZERO, p_from: "2026-10-01", p_to: "2026-10-31" },
      "denied",
      "denied",
      "denied",
    ],
    ["minutes_to_hours", { p: {} }, "denied", "denied", "denied"],
    [
      "payroll_period_locked",
      { p_from: "2026-10-01", p_to: "2026-10-31" },
      "denied",
      "denied",
      "denied",
    ],
    // G12: nómina; el cálculo y sus piezas son internos.
    [
      "payroll_income_tax",
      { p_base: 1000, p_on: "2026-10-01" },
      "denied",
      "denied",
      "denied",
    ],
    ["payroll_param_keys", {}, "denied", "denied", "denied"],
    [
      "payroll_calculate_slip",
      { p_run: ZERO, p_employee: ZERO },
      "denied",
      "denied",
      "denied",
    ],
    ["payroll_read_guard", {}, "denied", "denied", "denied"],
    ["payroll_slip_json", { p_slip: ZERO }, "denied", "denied", "denied"],
    // D54 (F-298): el gasto del mes de los décimos y los fondos de un rol (interna).
    ["payroll_slip_month_costs", { p_slip: ZERO }, "denied", "denied", "denied"],
    ["payroll_day_units", { p_day: "2026-10-31" }, "denied", "denied", "denied"],
    // D114: la remuneración mensual de la ficha (interna).
    [
      "payroll_monthly_remuneration",
      { p_employee: ZERO, p_on: "2026-10-31" },
      "denied",
      "denied",
      "denied",
    ],
    [
      "payroll_paid_units",
      { p_employee: ZERO, p_from: "2026-10-01", p_to: "2026-10-31" },
      "denied",
      "denied",
      "denied",
    ],
    ["payroll_inputs_fingerprint", { p_run: ZERO }, "denied", "denied", "denied"],
    ["payroll_params_changed", { p_run: ZERO }, "denied", "denied", "denied"],
    ["payroll_pending_notices", { p_run: ZERO }, "denied", "denied", "denied"],
    ["raise_salaries_to_minimum", { p: { run_id: ZERO } }, "denied", "forbidden", "runs"],
    // G13: anual y salidas (con module_rrhh apagado, el dueño recibe
    // module_disabled; nadie más pasa de forbidden).
    ["terminations_overview", {}, "denied", "forbidden", "runs"],
    [
      "termination_detail",
      { p: { termination_id: ZERO } },
      "denied",
      "forbidden",
      "runs",
    ],
    ["save_termination", { p: {} }, "denied", "forbidden", "runs"],
    ["simulate_termination", { p: {} }, "denied", "forbidden", "runs"],
    [
      "calculate_termination",
      { p: { termination_id: ZERO } },
      "denied",
      "forbidden",
      "runs",
    ],
    ["save_termination_line", { p: {} }, "denied", "forbidden", "runs"],
    ["delete_termination_line", { p_id: ZERO }, "denied", "forbidden", "runs"],
    ["advance_termination", { p: {} }, "denied", "forbidden", "runs"],
    ["cancel_termination", { p: {} }, "denied", "forbidden", "runs"],
    ["vacation_balances_overview", { p: {} }, "denied", "forbidden", "runs"],
    ["save_vacation_settlement", { p: {} }, "denied", "forbidden", "runs"],
    ["my_vacation_balance", {}, "denied", "runs", "runs"],
    ["profit_sharing_runs_overview", {}, "denied", "forbidden", "runs"],
    ["profit_sharing_run_detail", { p: { run_id: ZERO } }, "denied", "forbidden", "runs"],
    ["create_profit_sharing_run", { p: {} }, "denied", "forbidden", "runs"],
    ["calculate_profit_sharing", { p: { run_id: ZERO } }, "denied", "forbidden", "runs"],
    ["advance_profit_sharing_run", { p: {} }, "denied", "forbidden", "runs"],
    ["delete_profit_sharing_run", { p_id: ZERO }, "denied", "forbidden", "runs"],
    [
      "days_360",
      { p_from: "2026-01-01", p_to: "2026-12-31" },
      "denied",
      "denied",
      "denied",
    ],
    [
      "employee_earnings_months",
      { p_employee: ZERO, p_from: "2026-01-01", p_to: "2026-01-31" },
      "denied",
      "denied",
      "denied",
    ],
    ["employee_protected_status", { p_employee: ZERO }, "denied", "denied", "denied"],
    [
      "employee_vacation_balance",
      { p_employee: ZERO, p_on: "2026-01-01" },
      "denied",
      "denied",
      "denied",
    ],
    [
      "employee_vacation_balance_safe",
      { p_employee: ZERO, p_on: "2026-01-01" },
      "denied",
      "denied",
      "denied",
    ],
    ["is_own_id_number", { p_id_number: "x" }, "denied", "denied", "denied"],
    [
      "legal_choice",
      { p_key: "x", p_on: "2026-01-01", p_scope: "EC", p_allowed: [] },
      "denied",
      "denied",
      "denied",
    ],
    [
      "legal_month_day",
      { p_key: "x", p_on: "2026-01-01", p_scope: "EC", p_year: 2026 },
      "denied",
      "denied",
      "denied",
    ],
    [
      "legal_num_or_null",
      { p_key: "x", p_on: "2026-01-01", p_scope: "EC" },
      "denied",
      "denied",
      "denied",
    ],
    ["profit_sharing_compute", { p_run: ZERO }, "denied", "denied", "denied"],
    ["profit_sharing_inputs_fingerprint", { p_run: ZERO }, "denied", "denied", "denied"],
    ["termination_calculate", { p_id: ZERO }, "denied", "denied", "denied"],
    [
      "termination_compute",
      { p_employee: ZERO, p_on: "2026-01-01", p_cause: "other", p_opts: {} },
      "denied",
      "denied",
      "denied",
    ],
    ["termination_guard", {}, "denied", "denied", "denied"],
    ["termination_inputs_fingerprint", { p_id: ZERO }, "denied", "denied", "denied"],
    ["termination_param_keys", {}, "denied", "denied", "denied"],
    // G14a: calendario y declaraciones (con module_declaraciones apagado, el
    // dueño recibe module_disabled; nadie más pasa de forbidden).
    ["compliance_overview", {}, "denied", "forbidden", "runs"],
    ["compliance_calendar", { p: {} }, "denied", "forbidden", "runs"],
    ["compliance_obligation_detail", { p: {} }, "denied", "forbidden", "runs"],
    ["compliance_mark_done", { p: {} }, "denied", "forbidden", "runs"],
    ["compliance_set_status", { p: {} }, "denied", "forbidden", "runs"],
    ["save_compliance_settings", { p: {} }, "denied", "forbidden", "runs"],
    ["save_compliance_entity", { p: {} }, "denied", "forbidden", "runs"],
    ["compliance_data_sheet", { p: {} }, "denied", "forbidden", "runs"],
    ["compliance_receipt_prepare", { p: {} }, "denied", "forbidden", "runs"],
    ["compliance_receipt_finalize_authorize", { p: {} }, "denied", "forbidden", "runs"],
    ["compliance_receipt_release", { p: {} }, "denied", "forbidden", "runs"],
    ["compliance_receipt_open", { p: {} }, "denied", "forbidden", "runs"],
    ["compliance_receipt_discard", { p: {} }, "denied", "forbidden", "runs"],
    ["compliance_filing_calculate", { p: {} }, "denied", "forbidden", "runs"],
    [
      "compliance_filing_advance",
      { p: { action: "review" } },
      "denied",
      "forbidden",
      "runs",
    ],
    ["compliance_filing_correct", { p: {} }, "denied", "forbidden", "runs"],
    ["compliance_filings_list", { p: {} }, "denied", "forbidden", "runs"],
    ["compliance_filing_detail", { p: {} }, "denied", "forbidden", "runs"],
    ["compliance_receipt_finalize", { p_id: ZERO, p: {} }, "denied", "denied", "denied"],
    ["compliance_receipts_to_remove", { p_limit: 1 }, "denied", "denied", "denied"],
    ["compliance_receipts_mark_removed", { p_ids: [] }, "denied", "denied", "denied"],
    ["compliance_reminders_due", { p_limit: 1 }, "denied", "denied", "denied"],
    ["compliance_reminders_mark_sent", { p_items: [] }, "denied", "denied", "denied"],
    [
      "add_business_days",
      { p_from: "2026-01-01", p_days: 1, p_scope: "EC" },
      "denied",
      "denied",
      "denied",
    ],
    ["compliance_daily", {}, "denied", "denied", "denied"],
    [
      "compliance_dates",
      {
        p_kind: "x",
        p_entity: ZERO,
        p_region: null,
        p_period_start: "2026-01-01",
        p_scope: null,
      },
      "denied",
      "denied",
      "denied",
    ],
    ["compliance_employee_sync", { p_employee: ZERO }, "denied", "denied", "denied"],
    [
      "compliance_filing_dataset",
      { p_kind: "x", p_entity: ZERO, p_start: "2026-01-01", p_region: null, p_end: null },
      "denied",
      "denied",
      "denied",
    ],
    [
      "compliance_filing_period",
      { p_kind: "x", p_entity: ZERO, p_start: "2026-01-01", p_region: null },
      "denied",
      "denied",
      "denied",
    ],
    ["compliance_filing_store", { p_id: ZERO, p_data: {} }, "denied", "denied", "denied"],
    ["compliance_guard", { p_perms: [] }, "denied", "denied", "denied"],
    [
      "compliance_iess_dataset",
      { p_entity: ZERO, p_month: "2026-01-01" },
      "denied",
      "denied",
      "denied",
    ],
    ["compliance_obligation_json", { p_id: ZERO }, "denied", "denied", "denied"],
    ["compliance_reminder_recipients", {}, "denied", "denied", "denied"],
    ["compliance_reminder_thresholds", {}, "denied", "denied", "denied"],
    ["compliance_reminders_pending", {}, "denied", "denied", "denied"],
    [
      "compliance_runs_blockers",
      { p_from: "2026-01-01", p_to: "2026-01-31", p_entity: null },
      "denied",
      "denied",
      "denied",
    ],
    [
      "compliance_shift",
      { p_day: "2026-01-01", p_rule: "x", p_scope: "EC" },
      "denied",
      "denied",
      "denied",
    ],
    ["compliance_start_on", {}, "denied", "denied", "denied"],
    [
      "compliance_sync",
      { p_from: "2026-01-01", p_to: "2026-01-31" },
      "denied",
      "denied",
      "denied",
    ],
    ["compliance_threshold", { p_days_left: 1 }, "denied", "denied", "denied"],
    ["compliance_resync_recent", {}, "denied", "denied", "denied"],
    ["compliance_modules_enabled", {}, "denied", "runs", "runs"],
    [
      "compliance_upsert",
      { p_kind: "x", p_entity: ZERO, p_region: null, p_employee: null, p_dates: {} },
      "denied",
      "denied",
      "denied",
    ],
    [
      "compliance_window",
      { p_key: "x", p_on: "2026-01-01", p_scope: "EC", p_year: 2026, p_digit: 1 },
      "denied",
      "denied",
      "denied",
    ],
    [
      "compliance_withholding_dataset",
      { p_entity: ZERO, p_from: "2026-01-01", p_to: "2026-01-31" },
      "denied",
      "denied",
      "denied",
    ],
    [
      "entity_has_staff",
      { p_entity: ZERO, p_from: "2026-01-01", p_to: "2026-01-31", p_region: null },
      "denied",
      "denied",
      "denied",
    ],
    ["entity_holiday_scope", { p_entity: ZERO }, "denied", "denied", "denied"],
    [
      "holidays_loaded",
      { p_day: "2026-01-01", p_scope: "EC" },
      "denied",
      "denied",
      "denied",
    ],
    [
      "is_business_day",
      { p_day: "2026-01-01", p_scope: "EC" },
      "denied",
      "denied",
      "denied",
    ],
    [
      "legal_digit_value",
      { p_key: "x", p_on: "2026-01-01", p_digit: 1 },
      "denied",
      "denied",
      "denied",
    ],
    // Revisión de G14a.
    [
      "entity_accumulates",
      {
        p_entity: ZERO,
        p_which: "d13",
        p_from: "2026-01-01",
        p_to: "2026-01-31",
        p_region: null,
      },
      "denied",
      "denied",
      "denied",
    ],
    [
      "legal_entity_tax_profile",
      { p_entity: ZERO, p_on: "2026-01-01" },
      "denied",
      "denied",
      "denied",
    ],
    ["compliance_retire", { p_ids: [], p_note: "x" }, "denied", "denied", "denied"],
    [
      "user_covers_tenant",
      { p_user: ZERO, p_key: "payroll.review" },
      "denied",
      "denied",
      "denied",
    ],
    ["compliance_reminders_record", { p: {} }, "denied", "denied", "denied"],
    [
      "role_permission_branches_for",
      { p_user: ZERO, p_key: "x" },
      "denied",
      "denied",
      "denied",
    ],
    ["slip_legal_entity", { p_slip: ZERO }, "denied", "denied", "denied"],
    // G14b: anexo RDEP, formulario 107 y Salarios en Línea.
    ["save_employee_tax_year", { p: {} }, "denied", "forbidden", "runs"],
    ["employee_tax_year_detail", { p: {} }, "denied", "forbidden", "runs"],
    ["save_compliance_template", { p: {} }, "denied", "forbidden", "runs"],
    ["compliance_filing_export", { p: {} }, "denied", "forbidden", "runs"],
    ["tax_certificate", { p: {} }, "denied", "runs", "runs"],
    ["my_tax_certificates", {}, "denied", "runs", "runs"],
    ["compliance_filing_store_file", { p_id: ZERO, p: {} }, "denied", "denied", "denied"],
    ["employee_tax_year_keys", {}, "denied", "denied", "denied"],
    ["rdep_dataset", { p_entity: ZERO, p_year: 2026 }, "denied", "denied", "denied"],
    [
      "mdt_period",
      { p_kind: "x", p_start: "2026-01-01", p_region: null },
      "denied",
      "denied",
      "denied",
    ],
    [
      "mdt_row",
      {
        p_employee: ZERO,
        p_days: 0,
        p_amount: 0,
        p_monthly: false,
        p_dependents: 0,
        p_weekly: 40,
        p_hours: null,
      },
      "denied",
      "denied",
      "denied",
    ],
    [
      "mdt_slip_in_scope",
      { p_slip: ZERO, p_entity: ZERO, p_region: null },
      "denied",
      "denied",
      "denied",
    ],
    [
      "mdt_termination_lines",
      { p_employee: ZERO, p_concepts: [] },
      "denied",
      "denied",
      "denied",
    ],
    [
      "mdt_dataset",
      { p_kind: "x", p_entity: ZERO, p_start: "2026-01-01", p_region: null },
      "denied",
      "denied",
      "denied",
    ],
    [
      "compliance_annual_start",
      { p_kind: "x", p_year: 2026, p_region: null },
      "denied",
      "denied",
      "denied",
    ],
    [
      "rdep_current_filing",
      { p_entity: ZERO, p_year: 2026 },
      "denied",
      "denied",
      "denied",
    ],
    [
      "ir_exemptions",
      { p_employee: ZERO, p_age_on: "2026-01-01", p_on: "2026-01-01" },
      "denied",
      "denied",
      "denied",
    ],
    [
      "ir_personal_expense_rebate",
      {
        p_employee: ZERO,
        p_expenses: 0,
        p_on: "2026-01-01",
        p_dependents_on: "2026-01-01",
      },
      "denied",
      "denied",
      "denied",
    ],
    // El crítico de G14a: traslados con fecha y el régimen por ejercicio.
    ["save_entity_tax_history", { p: {} }, "denied", "forbidden", "runs"],
    [
      "legal_entity_tax_first_config",
      { p_entity: ZERO, p_regime: null },
      "denied",
      "denied",
      "denied",
    ],
    [
      "entity_keeps_books",
      { p_entity: ZERO, p_year: 2026 },
      "denied",
      "denied",
      "denied",
    ],
    ["employee_contracts", { p_employee: ZERO }, "denied", "denied", "denied"],
    ["staff_spans", { p_tenant: ZERO }, "denied", "denied", "denied"],
    [
      "employee_branch_on",
      { p_employee: ZERO, p_on: "2026-01-01" },
      "denied",
      "denied",
      "denied",
    ],
    [
      "employee_entity_on",
      { p_employee: ZERO, p_on: "2026-01-01" },
      "denied",
      "denied",
      "denied",
    ],
    // G08: vigilante normativo.
    ["platform_watch_overview", {}, "denied", "forbidden", "forbidden"],
    ["platform_detection_decide", { p: {} }, "denied", "forbidden", "forbidden"],
    ["legal_watch_token_ok", { p_token: "x" }, "denied", "denied", "denied"],
    ["legal_watch_sources", {}, "denied", "denied", "denied"],
    ["legal_watch_source_result", { p: {} }, "denied", "denied", "denied"],
    ["legal_watch_record", { p: {} }, "denied", "denied", "denied"],
    ["legal_watch_evidence_stored", { p: {} }, "denied", "denied", "denied"],
    ["legal_watch_evidence_path", { p_detection: ZERO }, "denied", "denied", "denied"],
    ["legal_watch_pending_alerts", { p: {} }, "denied", "denied", "denied"],
    ["legal_watch_mark_alerted", { p: {} }, "denied", "denied", "denied"],
    [
      "legal_watch_scheduled_checks",
      { p_on: "2026-01-01" },
      "denied",
      "denied",
      "denied",
    ],
    [
      "legal_watch_impact",
      { p_keys: [], p_scope: "EC", p_from: "2026-01-01" },
      "denied",
      "denied",
      "denied",
    ],
    ["legal_watch_upsert_detection", { p: {} }, "denied", "denied", "denied"],
    [
      "legal_watch_business_day",
      { p_year: 2026, p_month: 12, p_n: 10 },
      "denied",
      "denied",
      "denied",
    ],
    [
      "legal_watch_coverage_gaps",
      { p_on: "2026-01-01", p_horizon: 45 },
      "denied",
      "denied",
      "denied",
    ],
    [
      "legal_watch_expected_missing",
      { p_on: "2026-01-01" },
      "denied",
      "denied",
      "denied",
    ],
    ["purge_legal_watch_snapshots", {}, "denied", "denied", "denied"],
    // Revisión de G08.
    ["legal_watch_url_ok", { p_url: "https://x" }, "denied", "denied", "denied"],
    ["legal_watch_evidence_expected", { p_sha: "x" }, "denied", "denied", "denied"],
    [
      "legal_watch_close_health",
      { p_source: "x", p_kind: "broken", p_note: "x" },
      "denied",
      "denied",
      "denied",
    ],
    ["legal_watch_payroll_alerts", {}, "denied", "forbidden", "runs"],
    // G16a: contabilidad (con el módulo apagado, el dueño recibe module_disabled: «runs»).
    ["accounting_module_enabled", {}, "denied", "runs", "runs"],
    ["acct_overview", {}, "denied", "forbidden", "runs"],
    ["acct_save_settings", { p: {} }, "denied", "forbidden", "runs"],
    ["acct_chart", {}, "denied", "forbidden", "runs"],
    ["acct_save_account", { p: {} }, "denied", "forbidden", "runs"],
    ["acct_set_role_account", { p: {} }, "denied", "forbidden", "runs"],
    ["acct_save_manual_entry", { p: {} }, "denied", "forbidden", "runs"],
    ["acct_delete_draft", { p_id: ZERO }, "denied", "forbidden", "runs"],
    ["acct_approve_entries", { p: {} }, "denied", "forbidden", "runs"],
    ["acct_reverse_entry", { p: {} }, "denied", "forbidden", "runs"],
    ["acct_set_period_status", { p: {} }, "denied", "forbidden", "runs"],
    ["acct_entries_list", { p: {} }, "denied", "forbidden", "runs"],
    ["acct_entry_detail", { p: {} }, "denied", "forbidden", "runs"],
    ["acct_journal", { p: {} }, "denied", "forbidden", "runs"],
    ["acct_ledger", { p: {} }, "denied", "forbidden", "runs"],
    ["acct_trial_balance", { p: {} }, "denied", "forbidden", "runs"],
    ["acct_seed_chart", { p_tenant: ZERO }, "denied", "denied", "denied"],
    ["acct_guard", { p_perm: "x" }, "denied", "denied", "denied"],
    ["acct_entity", { p_entity: ZERO }, "denied", "denied", "denied"],
    [
      "acct_period_closed",
      { p_entity: ZERO, p_day: "2026-01-01" },
      "denied",
      "denied",
      "denied",
    ],
    ["acct_entry_totals", { p_entry: ZERO }, "denied", "denied", "denied"],
    [
      "acct_account_balance",
      { p_account: ZERO, p_entity: ZERO, p_to: "2026-01-01" },
      "denied",
      "denied",
      "denied",
    ],
    [
      "acct_number_period",
      { p_entity: ZERO, p_period: "2026-01-01" },
      "denied",
      "denied",
      "denied",
    ],
    // G16b: los asientos automáticos (con el módulo apagado, el dueño recibe module_disabled: «runs»).
    ["acct_generate", { p: {} }, "denied", "forbidden", "runs"],
    ["acct_preview", { p: {} }, "denied", "forbidden", "runs"],
    ["acct_classify_source", { p: {} }, "denied", "forbidden", "runs"],
    ["acct_classification_list", {}, "denied", "forbidden", "runs"],
    ["acct_statements", { p: {} }, "denied", "forbidden", "runs"],
    ["acct_reconciliation", { p: {} }, "denied", "forbidden", "runs"],
    ["acct_close_year", { p: {} }, "denied", "forbidden", "runs"],
    [
      "order_tax_lines",
      { p_order: ZERO, p_on: "2026-01-01" },
      "denied",
      "denied",
      "denied",
    ],
    [
      "expense_amount_between",
      { p_expense: ZERO, p_from: "2026-01-01", p_to: "2026-01-31" },
      "denied",
      "denied",
      "denied",
    ],
    [
      "acct_first_open_day",
      { p_entity: ZERO, p_day: "2026-01-01" },
      "denied",
      "denied",
      "denied",
    ],
    [
      "acct_upsert_auto_entry",
      {
        p_entity: ZERO,
        p_family: "x",
        p_key: "x",
        p_date: "2026-01-01",
        p_branch: null,
        p_memo: "x",
      },
      "denied",
      "denied",
      "denied",
    ],
    ["acct_rebuild_entry_lines", { p_entry: ZERO }, "denied", "denied", "denied"],
    [
      "acct_sync_source",
      { p_entity: ZERO, p_type: "x", p_id: "x", p_t: {}, p_lines: [] },
      "denied",
      "denied",
      "denied",
    ],
    [
      "acct_revenue_role",
      { p_kind: "x", p_rate_code: "x" },
      "denied",
      "denied",
      "denied",
    ],
    ["acct_order_target", { p_order: ZERO }, "denied", "denied", "denied"],
    ["acct_driver_cost_target", { p_order: ZERO }, "denied", "denied", "denied"],
    ["acct_source_account", { p_type: "x", p_id: ZERO }, "denied", "denied", "denied"],
    ["acct_cash_movement_target", { p_id: ZERO }, "denied", "denied", "denied"],
    ["acct_cash_close_target", { p_session: ZERO }, "denied", "denied", "denied"],
    ["acct_purchase_target", { p_id: ZERO }, "denied", "denied", "denied"],
    ["acct_expense_target", { p_id: "x" }, "denied", "denied", "denied"],
    ["acct_payroll_target", { p_id: "x" }, "denied", "denied", "denied"],
    ["acct_termination_target", { p_id: ZERO }, "denied", "denied", "denied"],
    ["acct_profit_sharing_target", { p_id: ZERO }, "denied", "denied", "denied"],
    ["acct_source_target", { p_type: "x", p_id: "x" }, "denied", "denied", "denied"],
    [
      "acct_sync_one",
      { p_type: "x", p_id: "x", p_defer: false },
      "denied",
      "denied",
      "denied",
    ],
    [
      "acct_generate_core",
      { p_from: "2026-01-01", p_to: "2026-01-31", p_after: null, p_limit: null },
      "denied",
      "denied",
      "denied",
    ],
    ["acct_generate_scheduled", {}, "denied", "denied", "denied"],
    [
      "acct_before_close",
      { p_entity: ZERO, p_period: "2026-01-01", p_end: "2026-01-31" },
      "denied",
      "denied",
      "denied",
    ],
    [
      "acct_role_balance",
      { p_entity: ZERO, p_role: "x", p_to: "2026-01-01" },
      "denied",
      "denied",
      "denied",
    ],
    [
      "acct_role_movement",
      { p_entity: ZERO, p_role: "x", p_from: "2026-01-01", p_to: "2026-01-31" },
      "denied",
      "denied",
      "denied",
    ],
    // G15: activos fijos (con el módulo apagado, el dueño recibe module_disabled: «runs»).
    ["asset_overview", {}, "denied", "forbidden", "runs"],
    ["asset_list", { p: {} }, "denied", "forbidden", "runs"],
    ["asset_detail", { p: {} }, "denied", "forbidden", "runs"],
    ["asset_save", { p: {} }, "denied", "forbidden", "runs"],
    ["asset_category_save", { p: {} }, "denied", "forbidden", "runs"],
    ["asset_settings_save", { p: {} }, "denied", "forbidden", "runs"],
    ["asset_close_month", { p: {} }, "denied", "forbidden", "runs"],
    ["asset_period_lines", { p: {} }, "denied", "forbidden", "runs"],
    ["asset_dispose", { p: {} }, "denied", "forbidden", "runs"],
    ["asset_document_prepare", { p: {} }, "denied", "forbidden", "runs"],
    ["asset_document_finalize_authorize", { p: {} }, "denied", "forbidden", "runs"],
    ["asset_document_release", { p: {} }, "denied", "forbidden", "runs"],
    ["asset_document_open", { p: {} }, "denied", "forbidden", "runs"],
    ["asset_document_discard", { p: {} }, "denied", "forbidden", "runs"],
    ["asset_close_year", { p: {} }, "denied", "forbidden", "runs"],
    ["asset_reports", { p: {} }, "denied", "forbidden", "runs"],
    ["asset_count_start", { p: {} }, "denied", "forbidden", "runs"],
    ["asset_count_scan", { p: {} }, "denied", "forbidden", "runs"],
    ["asset_count_close", { p: {} }, "denied", "forbidden", "runs"],
    ["asset_count_detail", { p: {} }, "denied", "forbidden", "runs"],
    ["asset_document_finalize", { p_id: ZERO, p: {} }, "denied", "denied", "denied"],
    ["asset_documents_to_remove", { p_limit: 1 }, "denied", "denied", "denied"],
    ["asset_documents_mark_removed", { p_ids: [ZERO] }, "denied", "denied", "denied"],
    ["asset_seed_categories", { p_tenant: ZERO }, "denied", "denied", "denied"],
    ["asset_guard", { p_perm: "x" }, "denied", "denied", "denied"],
    ["asset_cap_pct", { p_class: "x", p_on: "2026-01-01" }, "denied", "denied", "denied"],
    ["asset_first_period", { p_available: "2026-01-01" }, "denied", "denied", "denied"],
    ["asset_schedule", { p_asset: ZERO }, "denied", "denied", "denied"],
    ["asset_balances", { p_to: null }, "denied", "denied", "denied"],
    // Lote 4 (p3): ¿diciembre cerrado? La usan asset_close_year y asset_reports.
    ["asset_year_ready", { p_year: 2026 }, "denied", "denied", "denied"],
    ["asset_seed_accounts", { p_tenant: ZERO }, "denied", "denied", "denied"],
    ["acct_depreciation_target", { p_period: ZERO }, "denied", "denied", "denied"],
    ["acct_asset_event_target", { p_id: "x" }, "denied", "denied", "denied"],
    // Tercera revisión de RRHH.
    ["rehire_employee", { p: {} }, "denied", "forbidden", "runs"],
    [
      "covers_staff_member",
      { p_user: ZERO, p_extra: [], p_with_roles: false },
      "denied",
      "denied",
      "denied",
    ],
    [
      "legal_pending_notices",
      { p_keys: [], p_from: "2026-01-01", p_to: "2026-01-31" },
      "denied",
      "denied",
      "denied",
    ],
    ["legal_scope_in_use", { p_scope: "EC" }, "denied", "denied", "denied"],
    ["my_known_cedulas", {}, "denied", "denied", "denied"],
    ["profit_sharing_param_keys", {}, "denied", "denied", "denied"],
    ["role_permission_branches", { p_key: "hr.manage" }, "denied", "denied", "denied"],
    [
      "termination_lock_account",
      { p_employee: ZERO, p_on: "2026-01-01" },
      "denied",
      "denied",
      "denied",
    ],
    ["termination_options_error", { p_opts: {} }, "denied", "denied", "denied"],
    [
      "termination_sensitive_hint",
      { p_employee: ZERO, p_cause: "other" },
      "denied",
      "denied",
      "denied",
    ],
    [
      "termination_unlock_account",
      { p_employee: ZERO, p_state: {} },
      "denied",
      "denied",
      "denied",
    ],
    [
      "unpaid_leave_units",
      { p_employee: ZERO, p_from: "2026-01-01", p_to: "2026-01-31" },
      "denied",
      "denied",
      "denied",
    ],
    // Segunda revisión de RRHH: internas.
    [
      "holds_permissions_in_scope",
      { p_keys: [], p_branch: null, p_unit: null },
      "denied",
      "denied",
      "denied",
    ],
    ["holiday_scope", { p_branch: ZERO }, "denied", "denied", "denied"],
    ["is_own_employee", { p_employee: ZERO }, "denied", "denied", "denied"],
    ["own_employee_refusal", {}, "denied", "denied", "denied"],
    ["leave_payers", {}, "denied", "denied", "denied"],
    [
      "legal_versions_signature",
      { p_keys: [], p_from: "2026-01-01", p_to: "2026-01-31" },
      "denied",
      "denied",
      "denied",
    ],
    ["set_internal_regulation", { p: {} }, "denied", "forbidden", "runs"],
    ["has_tenant_permission", { p_key: "payroll.review" }, "denied", "runs", "runs"],
    ["calculate_payroll", { p: {} }, "denied", "forbidden", "runs"],
    ["create_payroll_run", { p: {} }, "denied", "forbidden", "runs"],
    ["delete_payroll_run", { p_id: ZERO }, "denied", "forbidden", "runs"],
    ["save_payroll_adjustment", { p: {} }, "denied", "forbidden", "runs"],
    ["delete_payroll_adjustment", { p_id: ZERO }, "denied", "forbidden", "runs"],
    ["advance_payroll_run", { p: {} }, "denied", "forbidden", "runs"],
    ["payroll_runs_overview", {}, "denied", "forbidden", "runs"],
    ["payroll_run_detail", { p: {} }, "denied", "forbidden", "runs"],
    // D54 (F-298): el rol general para el contador (el cliente, forbidden; el
    // dueño con {} recibe module_disabled o not_found: no escribe nada).
    ["payroll_run_export", { p: {} }, "denied", "forbidden", "runs"],
    ["payslip_detail", { p: {} }, "denied", "runs", "runs"],
    ["my_payslips", {}, "denied", "runs", "runs"],
    [
      "payroll_slip_is_own_closed",
      { p_run: ZERO, p_employee: ZERO },
      "denied",
      "runs",
      "runs",
    ],
    // G10: documentos del empleado; lo de Storage, solo la Edge Function.
    [
      "document_type_perm",
      { p_type: "00000000-0000-0000-0000-000000000000" },
      "denied",
      "denied",
      "denied",
    ],
    ["employee_document_prepare", { p: {} }, "denied", "runs", "runs"],
    ["employee_document_finalize_authorize", { p: {} }, "denied", "runs", "runs"],
    [
      "employee_document_finalize",
      { p_id: "00000000-0000-0000-0000-000000000000", p: {} },
      "denied",
      "denied",
      "denied",
    ],
    ["employee_document_release", { p: {} }, "denied", "forbidden", "runs"],
    ["employee_document_open", { p: {} }, "denied", "runs", "runs"],
    ["employee_document_hold", { p: {} }, "denied", "forbidden", "runs"],
    ["employee_document_discard", { p: {} }, "denied", "runs", "runs"],
    ["employee_documents_overview", { p: {} }, "denied", "forbidden", "runs"],
    ["save_document_type", { p: {} }, "denied", "forbidden", "runs"],
    ["employee_documents_to_remove", { p_limit: 1 }, "denied", "denied", "denied"],
    ["employee_documents_mark_removed", { p_ids: [] }, "denied", "denied", "denied"],
    // 6.9: los avisos con el teléfono bloqueado (apagados: la suscripción responde module_disabled).
    ["get_push_config", {}, "runs", "runs", "runs"],
    ["save_push_subscription", { p: {} }, "runs", "runs", "runs"],
    ["get_push_status", {}, "denied", "forbidden", "runs"],
    ["push_targets", { p: {} }, "denied", "denied", "denied"],
    ["push_result", { p: {} }, "denied", "denied", "denied"],
    ["push_store_keys", { p: {} }, "denied", "denied", "denied"],
    ["push_ready_for", { p_tenant: ZERO }, "denied", "denied", "denied"],
    ["push_enabled_for", { p_tenant: ZERO }, "denied", "denied", "denied"],
    ["push_endpoint_ok", { p_endpoint: "x" }, "denied", "denied", "denied"],
    // 8.2: la conservación de RRHH (solo la llama run_scheduled_retention).
    ["hr_anonymize_expired", {}, "denied", "denied", "denied"],
    ["hr_anonymized_snapshot", { p: {} }, "denied", "denied", "denied"],
    ["employee_on_legal_hold", { p_employee: ZERO }, "denied", "denied", "denied"],
    // G09: la ficha del empleado; con module_rrhh apagado o sin permiso, nada.
    [
      "labor_scope",
      { p_branch: "00000000-0000-0000-0000-000000000000" },
      "denied",
      "denied",
      "denied",
    ],
    ["set_branch_labor_region", { p: {} }, "denied", "forbidden", "runs"],
    ["has_confidentiality", {}, "denied", "runs", "runs"],
    ["accept_confidentiality", {}, "denied", "runs", "runs"],
    [
      "age_on",
      { p_birth: "2000-01-01", p_on: "2026-01-01" },
      "denied",
      "denied",
      "denied",
    ],
    [
      "employee_dependents_count",
      {
        p_employee: "00000000-0000-0000-0000-000000000000",
        p_purpose: "sri",
        p_on: "2026-01-01",
      },
      "denied",
      "denied",
      "denied",
    ],
    ["rrhh_guard", { p_perm: "hr.view" }, "denied", "denied", "denied"],
    ["save_job_position", { p: {} }, "denied", "forbidden", "runs"],
    ["save_employee", { p: {} }, "denied", "forbidden", "runs"],
    ["save_employee_dependents", { p: {} }, "denied", "forbidden", "runs"],
    ["save_employee_sensitive", { p: {} }, "denied", "forbidden", "runs"],
    ["read_employee_sensitive", { p: {} }, "denied", "forbidden", "runs"],
    ["my_employee_record", {}, "denied", "runs", "runs"],
    ["request_employee_correction", { p: {} }, "denied", "runs", "runs"],
    ["answer_employee_request", { p: {} }, "denied", "forbidden", "runs"],
    ["employees_overview", {}, "denied", "forbidden", "runs"],
    // G07: la ley es pública para quien tiene sesión; la consola, solo el
    // desarrollador (el admin del negocio recibe forbidden); lo interno, nadie.
    ["is_platform_admin", {}, "denied", "runs", "runs"],
    ["legal_param", { p_key: "sbu" }, "denied", "runs", "runs"],
    ["legal_param_full", { p_key: "sbu" }, "denied", "runs", "runs"],
    ["legal_num", { p_key: "sbu" }, "denied", "runs", "runs"],
    ["confirm_legal_notice", { p: {} }, "denied", "runs", "runs"],
    ["legal_value_in_text", { p_value: 1, p_text: "1" }, "denied", "denied", "denied"],
    ["platform_param_draft", { p: {} }, "denied", "forbidden", "forbidden"],
    ["platform_param_decide", { p: {} }, "denied", "forbidden", "forbidden"],
    ["platform_params_overview", {}, "denied", "forbidden", "forbidden"],
    // G05b: anulaciones y alertas (finance.view); lo interno, nadie.
    ["cash_voids_report", { p: {} }, "denied", "forbidden", "runs"],
    ["review_cash_alert", { p: {} }, "denied", "forbidden", "runs"],
    ["cash_voids", { p_since: "2026-01-01T00:00:00Z" }, "denied", "denied", "denied"],
    [
      "cash_alert_check",
      { p_person: "00000000-0000-0000-0000-000000000000", p_kind: "voids" },
      "denied",
      "denied",
      "denied",
    ],
    ["my_cash_context", {}, "denied", "runs", "runs"],
    ["cash_sessions_overview", {}, "denied", "forbidden", "runs"],
    ["temporary_grants_overview", {}, "denied", "forbidden", "runs"],
    // H25: facturación. Las de cálculo son internas; las del dueño validan
    // is_admin() por dentro; las de la firma, solo service_role.
    [
      "sri_access_key_check_digit",
      { p_digits: "41261533" },
      "denied",
      "denied",
      "denied",
    ],
    [
      "sri_tax_rate",
      {
        p_category: "general",
        p_date: "2026-10-12",
        p_regime: "general",
        p_tourism: false,
      },
      "denied",
      "denied",
      "denied",
    ],
    ["sri_rimpe_legend", { p_regime: "general" }, "denied", "denied", "denied"],
    ["save_sri_issuer", { p: {} }, "denied", "forbidden", "runs"],
    ["save_sri_establishment", { p: {} }, "denied", "forbidden", "runs"],
    ["save_sri_emission_point", { p: {} }, "denied", "forbidden", "runs"],
    ["save_tax_rate_period", { p: {} }, "denied", "forbidden", "runs"],
    ["save_menu_item_tax", { p: {} }, "denied", "forbidden", "runs"],
    [
      "prepare_invoice",
      { p_order: "00000000-0000-0000-0000-000000000000" },
      "denied",
      "forbidden",
      "runs",
    ],
    [
      "delete_test_invoice",
      { p_id: "00000000-0000-0000-0000-000000000000" },
      "denied",
      "forbidden",
      "runs",
    ],
    [
      "sri_certificate_authorize",
      { p_legal_entity: null },
      "denied",
      "forbidden",
      "runs",
    ],
    [
      "store_signing_certificate",
      {
        p_legal_entity: "00000000-0000-0000-0000-000000000000",
        p_p12_base64: "x",
        p_password: "x",
        p_meta: {},
        p_actor: null,
      },
      "denied",
      "denied",
      "denied",
    ],
    [
      "signing_certificate_for",
      { p_legal_entity: "00000000-0000-0000-0000-000000000000" },
      "denied",
      "denied",
      "denied",
    ],
    [
      "remove_signing_certificate",
      { p_legal_entity: "00000000-0000-0000-0000-000000000000" },
      "denied",
      "forbidden",
      "runs",
    ],
    // H26: envío al SRI. Todo es interno o de service_role salvo la
    // autorización del envío, que valida que sea el dueño.
    ["sri_retry_delay", { p_attempt: 1 }, "denied", "denied", "denied"],
    // H27: datos de factura y producción (dueño); purga (service_role).
    ["add_billing_to_order", { p: {} }, "denied", "forbidden", "runs"],
    // 28-oct: los datos del comprador por su cédula (quien cobra; el dueño
    // con una identificación vacía recibe invalid_billing_id y no escribe).
    ["billing_buyer_lookup", { p_id: "" }, "denied", "forbidden", "runs"],
    ["enable_sri_production", { p: {} }, "denied", "forbidden", "runs"],
    // Integraciones: quitar es del dueño; guardar y leer son de la Edge Function.
    ["remove_integration_secret", { p_provider: "email" }, "denied", "forbidden", "runs"],
    [
      "store_integration_secret",
      { p_provider: "email", p_value: "x", p_config: {}, p_check: {}, p_actor: null },
      "denied",
      "denied",
      "denied",
    ],
    ["integration_for", { p_provider: "email" }, "denied", "denied", "denied"],
    [
      "record_integration_check",
      { p_provider: "email", p_check: {} },
      "denied",
      "denied",
      "denied",
    ],
    [
      "integration_input_error",
      { p_provider: "email", p_value: "x", p_config: {} },
      "denied",
      "denied",
      "denied",
    ],
    // H27: notas de crédito (dueño); los datos del emisor son internos.
    ["issue_credit_note", { p: {} }, "denied", "forbidden", "runs"],
    [
      "dismiss_credit_note_request",
      { p_id: "00000000-0000-0000-0000-000000000000" },
      "denied",
      "forbidden",
      "runs",
    ],
    [
      "sri_issuer_snapshot",
      {
        p_entity: "00000000-0000-0000-0000-000000000000",
        p_establishment: "00000000-0000-0000-0000-000000000000",
      },
      "denied",
      "denied",
      "denied",
    ],
    ["invoices_expired", { p_limit: 1 }, "denied", "denied", "denied"],
    // D101 (F-372): el plazo de una factura de pruebas (interna).
    ["invoice_test_keep_until", { p_issue: day }, "denied", "denied", "denied"],
    [
      "purge_invoice",
      { p_invoice: "00000000-0000-0000-0000-000000000000" },
      "denied",
      "denied",
      "denied",
    ],
    [
      "delete_tax_rate_period",
      { p_id: "00000000-0000-0000-0000-000000000000" },
      "denied",
      "forbidden",
      "runs",
    ],
    // 2.5: Configuración → Automatizaciones, solo del dueño. El admin de la
    // suite entra solo con contraseña: set_automation le responde
    // reauth_required (cuenta como «runs»; §8u prueba la reautenticación). El
    // catálogo, la forma del horario, la reautenticación (que lee
    // auth.sessions y auth.mfa_factors) y su respuesta única son internas.
    ["list_automations", {}, "denied", "forbidden", "runs"],
    ["set_automation", { p: {} }, "denied", "forbidden", "runs"],
    ["automation_catalog", {}, "denied", "denied", "denied"],
    [
      "automation_schedule_ok",
      { p_kind: "daily", p_schedule: "0 9 * * *" },
      "denied",
      "denied",
      "denied",
    ],
    ["recent_strong_auth", {}, "denied", "denied", "denied"],
    ["reauth_required", {}, "denied", "denied", "denied"],
    // 3.3 y 3.4: cobrar y revertir solo por RPC ({} no cobra nada: el dueño
    // recibe invalid_input, o password_required al revertir si su sesión de
    // la suite ya tiene más de 5 minutos; las dos cuentan como «runs»). El
    // guardián del PATCH consulta order_has_invoice como authenticated (solo
    // responde sí o no); el resto es interno. F-18 borró is_demo_order.
    ["confirm_payment", { p: {} }, "denied", "forbidden", "runs"],
    // P4c: revert_payment queda como aviso (revert_request_required, también al cliente).
    ["revert_payment", { p: {} }, "denied", "runs", "runs"],
    ["request_revert", { p: {} }, "denied", "forbidden", "runs"],
    // D100 (F-256): corregir la forma de pago, con o sin factura ({} es
    // invalid_input para el dueño); lo demás es interno.
    ["request_payment_fix", { p: {} }, "denied", "forbidden", "runs"],
    ["order_payment_fix_case", { o: {} }, "denied", "denied", "denied"],
    ["order_payment_fix_apply", { o: {}, r: {} }, "denied", "denied", "denied"],
    [
      "sri_payment_code",
      { p_order: ZERO, p_method: "efectivo", p_card_code: "19" },
      "denied",
      "denied",
      "denied",
    ],
    [
      "sri_invoice_payments",
      { p_order: ZERO, p_payment: "01", p_total: 1, p_card_code: "19" },
      "denied",
      "denied",
      "denied",
    ],
    ["order_can_undo", { o: {} }, "denied", "runs", "runs"],
    ["order_has_invoice", { p_order: ZERO }, "denied", "runs", "runs"],
    // D52 (F-263): el paso siguiente de la cocina; el guardián del PATCH
    // (SECURITY INVOKER) la llama como authenticated, igual que order_has_invoice.
    [
      "order_kitchen_next",
      { p_status: "nueva", p_type: "restaurante" },
      "denied",
      "runs",
      "runs",
    ],
    ["recent_password_auth", {}, "denied", "denied", "denied"],
    ["password_reauth_required", {}, "denied", "denied", "denied"],
    [
      "order_reason_ok",
      { p_action: "revert", p_code: "other", p_note: "x" },
      "denied",
      "denied",
      "denied",
    ],
    ["sri_final_consumer_cap", { p_branch: ZERO }, "denied", "denied", "denied"],
    ["sri_buyer_required", { p_branch: ZERO, p_amount: 1 }, "denied", "denied", "denied"],
    // Revisión de P2: el importe de la factura (interno) y el tope de un
    // pedido para el cuadro «Cobrar» (el dueño recibe not_found con ZERO).
    [
      "sri_invoice_amount",
      { p_branch: ZERO, p_lines: [], p_fee: 0 },
      "denied",
      "denied",
      "denied",
    ],
    ["sri_order_invoice_amount", { p_order: ZERO }, "denied", "denied", "denied"],
    // F-136: el servicio en mesa (internas, sin EXECUTE por la API).
    ["service_charge_pct", { p_branch: ZERO }, "denied", "denied", "denied"],
    [
      "sri_lines_totals",
      { p_branch: ZERO, p_lines: [], p_fee: 0 },
      "denied",
      "denied",
      "denied",
    ],
    [
      "order_lines_service",
      { p_branch: ZERO, p_order_type: "restaurante", p_lines: [] },
      "denied",
      "denied",
      "denied",
    ],
    [
      "order_service_share",
      { p_order: ZERO, p_menu_item: ZERO, p_qty: 1, p_amount: 1 },
      "denied",
      "denied",
      "denied",
    ],
    ["get_charge_rule", { p_order: ZERO }, "denied", "forbidden", "runs"],
    // F-257 (D74): el servicio de unas líneas antes de «Cobrar» en «Nueva orden»;
    // el cliente, forbidden; el dueño con [] recibe empty_cart.
    [
      "quote_service_charge",
      { p_order_type: "restaurante", p_lines: [] },
      "denied",
      "forbidden",
      "runs",
    ],
    // D116: las sucursales de «Nueva orden» (el cliente, forbidden); las dos
    // ayudantes son internas.
    ["my_order_branches", {}, "denied", "forbidden", "runs"],
    [
      "branch_invoicing_gap",
      { p_branch: ZERO, p_entity: ZERO, p_web: false },
      "denied",
      "denied",
      "denied",
    ],
    [
      "payroll_month_branches",
      { p_tenant: ZERO, p_from: "2026-01-01", p_to: "2026-01-31" },
      "denied",
      "denied",
      "denied",
    ],
    // 3.2: Gerencia → Facturación (la urgencia es interna; la etiqueta, una columna calculada).
    [
      "invoice_urgency",
      { p_kind: "invoice", p_status: "x", p_since: null },
      "denied",
      "denied",
      "denied",
    ],
    ["invoices_list", { p: { group: "x" } }, "denied", "forbidden", "runs"],
    ["order_invoice_badge", { o: {} }, "denied", "runs", "runs"],
    ["dismiss_uninvoiced_sale", { p: {} }, "denied", "forbidden", "runs"],
    ["prepare_uninvoiced", { p: {} }, "denied", "forbidden", "runs"],
    // 3.5 (P4): cancelar y anular (el personal; el cliente, forbidden); las internas, sin EXECUTE.
    ["cancel_order", { p: {} }, "denied", "forbidden", "runs"],
    ["void_order", { p: {} }, "denied", "forbidden", "runs"],
    // P4b: la devolución en dos pasos; la marca de la tarjeta (al cliente, null).
    ["request_refund", { p: {} }, "denied", "forbidden", "runs"],
    ["decide_refund", { p: {} }, "denied", "forbidden", "runs"],
    // B9.1 (F-35): el vencimiento de las devoluciones lo corre solo pg_cron.
    ["refund_requests_expire", {}, "denied", "denied", "denied"],
    // B9.1: la purga semanal del historial de pg_cron, también solo de pg_cron.
    ["purge_cron_history", {}, "denied", "denied", "denied"],
    // B9.1 (S15): qué ajuste es sensible lo decide una función interna.
    [
      "setting_needs_strong_auth",
      { p_key: "x", p_old: null, p_new: null },
      "denied",
      "denied",
      "denied",
    ],
    ["order_refund_request", { o: {} }, "denied", "runs", "runs"],
    ["order_kitchen_started", { p_order: {} }, "denied", "denied", "denied"],
    ["order_was_delivered", { p_order: {} }, "denied", "denied", "denied"],
    // F-93: la columna de la tarjeta (solo el personal; el cliente recibe false).
    ["order_delivered_paid", { o: {} }, "denied", "runs", "runs"],
    ["order_void_waste", { p_order: {}, p_code: "x" }, "denied", "denied", "denied"],
    [
      "order_refund_execute",
      { p_order: {}, p_request: {} },
      "denied",
      "denied",
      "denied",
    ],
    ["order_in_my_tenant", { p_order_id: ZERO }, "denied", "denied", "denied"],
    // 4.4: el día de la venta de una reserva (interna, sin EXECUTE por la API).
    ["order_sale_at", { o: {} }, "denied", "denied", "denied"],
    // D50 (F-260): lo vendido sin el 10 % (interna, sin EXECUTE por la API).
    ["order_net_sale", { o: {} }, "denied", "denied", "denied"],
    // D73 (F-258): lo cobrado de un pedido, el 10 % que entró con él y el 10 %
    // dentro de una devolución (internas, sin EXECUTE por la API).
    ["order_cash_collected", { o: {} }, "denied", "denied", "denied"],
    ["order_service_collected", { o: {} }, "denied", "denied", "denied"],
    ["order_refund_service", { f: {} }, "denied", "denied", "denied"],
    // P6a: quitar un plato con devolución (la caja pide; el cliente, forbidden).
    ["request_item_removal", { p: {} }, "denied", "forbidden", "runs"],
    // D62 (F-254): quitar un plato sin cobrar (el cliente, forbidden; el
    // dueño con {} recibe not_found).
    ["remove_unpaid_item", { p: {} }, "denied", "forbidden", "runs"],
    ["order_removal_blocker", { p_order: {} }, "denied", "denied", "denied"],
    ["order_remove_item", { p_order: {}, p_req: {} }, "denied", "denied", "denied"],
    // P5: rehacer un plato y dar una cortesía (el personal; el cliente, forbidden).
    ["correct_order_item", { p: {} }, "denied", "forbidden", "runs"],
    ["add_courtesy_item", { p: {} }, "denied", "forbidden", "runs"],
    ["order_line_stock_needs", { p_line: ZERO, p_qty: 1 }, "denied", "denied", "denied"],
    // F-133: la receta de cada línea (su variante y el combo), interna.
    [
      "menu_variant_key",
      { p_menu_item: ZERO, p_ref: "x", p_label: "x" },
      "denied",
      "denied",
      "denied",
    ],
    [
      "recipe_lines_for",
      { p_menu_item: ZERO, p_variant_key: "x", p_combo: false },
      "denied",
      "denied",
      "denied",
    ],
    [
      "order_take_stock",
      { p_order: ZERO, p_kind: "merma", p_needs: {}, p_reason: "x" },
      "denied",
      "denied",
      "denied",
    ],
    // 4.2: la regla de los pedidos sin pagar vencidos es interna (la corre pg_cron).
    ["cancel_expired_unpaid", {}, "denied", "denied", "denied"],
    // B9.1 (F-16a): su tanda la cancela otra interna.
    ["cancel_unpaid_batch", { p_orders: [], p_notes: [] }, "denied", "denied", "denied"],
    [
      "billing_required_response",
      { p_branch: ZERO, p_public: true },
      "denied",
      "denied",
      "denied",
    ],
    [
      "order_mark_paid",
      { p_order: ZERO, p_method: null, p_provider_ref: null },
      "denied",
      "denied",
      "denied",
    ],
    [
      "sri_send_authorize",
      { p_invoice: "00000000-0000-0000-0000-000000000000" },
      "denied",
      "forbidden",
      "runs",
    ],
    // 3.1: la cola y «enviar todo lo pendiente» (el dueño o «enviar facturas»
    // sin cobrar ni caja; con el módulo apagado el dueño recibe
    // module_disabled: «runs»). La reserva es solo de service_role; el envío
    // inmediato, la separación de funciones y la petición de pg_net son
    // internas (§8o y scripts/sql/verificar-sri.sql §6–§8).
    ["sri_queue_authorize", {}, "denied", "forbidden", "runs"],
    [
      "sri_claim_invoices",
      { p_limit: 1, p_ids: null, p_force: false },
      "denied",
      "denied",
      "denied",
    ],
    [
      "sri_dispatch_now",
      { p_invoice: "00000000-0000-0000-0000-000000000000" },
      "denied",
      "denied",
      "denied",
    ],
    ["invoice_send_allowed", {}, "denied", "denied", "denied"],
    ["invoice_send_denied", {}, "denied", "denied", "denied"],
    ["jobs_post", { p_function: "x", p_body: {} }, "denied", "denied", "denied"],
    [
      "invoice_for_signing",
      { p_invoice: "00000000-0000-0000-0000-000000000000" },
      "denied",
      "denied",
      "denied",
    ],
    [
      "record_invoice_result",
      { p_invoice: "00000000-0000-0000-0000-000000000000", p: {} },
      "denied",
      "denied",
      "denied",
    ],
    ["sri_due_invoices", { p_limit: 1 }, "denied", "denied", "denied"],
    ["jobs_token_ok", { p_token: "x" }, "denied", "denied", "denied"],
    ["jobs_dispatch", { p_function: "x" }, "denied", "denied", "denied"],
    ["receipts_pending", { p_limit: 1 }, "denied", "denied", "denied"],
    ["receipts_mark_removed", { p_ids: [] }, "denied", "denied", "denied"],
    // F-373: la marca del panel (el dueño con [] recibe invalid_input).
    ["mark_receipts_removed", { p_ids: [] }, "denied", "forbidden", "runs"],
    [
      "delete_role",
      { p_id: "00000000-0000-0000-0000-000000000000" },
      "denied",
      "forbidden",
      "runs",
    ],
    ["assign_staff_role", { p: {} }, "denied", "forbidden", "runs"],
    [
      "revoke_staff_role",
      { p_id: "00000000-0000-0000-0000-000000000000" },
      "denied",
      "forbidden",
      "runs",
    ],
    ["grant_temporary_permission", { p: {} }, "denied", "forbidden", "forbidden"],
    [
      "revoke_temporary_permission",
      { p_id: "00000000-0000-0000-0000-000000000000" },
      "denied",
      "runs",
      "runs",
    ],
    ["save_legal_entity", { p: {} }, "denied", "forbidden", "runs"],
    ["create_org_unit_kind", { p_name: "" }, "denied", "forbidden", "runs"],
    ["save_org_unit", { p: {} }, "denied", "forbidden", "runs"],
    [
      "delete_org_unit",
      { p_id: "00000000-0000-0000-0000-000000000000" },
      "denied",
      "forbidden",
      "runs",
    ],
    ["save_branch", { p: {} }, "denied", "forbidden", "runs"],
    // 6.1 (22-oct): el punto de un local en el mapa, solo el dueño.
    ["set_branch_location", { p: {} }, "denied", "forbidden", "runs"],
    ["save_cash_register", { p: {} }, "denied", "forbidden", "runs"],
    [
      "delete_cash_register",
      { p_id: "00000000-0000-0000-0000-000000000000" },
      "denied",
      "forbidden",
      "runs",
    ],
    ["move_org_unit", { p: {} }, "denied", "forbidden", "runs"],
    ["move_branch", { p: {} }, "denied", "forbidden", "runs"],
    ["save_branch_permit", { p: {} }, "denied", "forbidden", "runs"],
    [
      "delete_branch_permit",
      { p_id: "00000000-0000-0000-0000-000000000000" },
      "denied",
      "forbidden",
      "runs",
    ],
    [
      "set_module_switch",
      // Clave inválida a propósito: la función corre sin escribir nada.
      { p_key: "module_x", p_enabled: false },
      "denied",
      "forbidden",
      "runs",
    ],
    ["is_module_enabled", { p_key: "module_mapa" }, "denied", "denied", "denied"],
    // H16: finalidad o cédula inválidas a propósito; ninguna fila escribe.
    ["set_my_consent", { p_purpose: "x", p_granted: true }, "denied", "runs", "runs"],
    [
      "register_loyalty_member",
      { p_name: "", p_cedula: "x", p_promotions: false, p_form_signed: false },
      "denied",
      "forbidden",
      "runs",
    ],
    ["find_loyalty_member", { p_cedula: "x" }, "denied", "forbidden", "runs"],
    [
      "withdraw_member_consent",
      { p_member_id: ZERO, p_purpose: "x" },
      "denied",
      "forbidden",
      "runs",
    ],
    ["loyalty_cedula_hmac", { p_cedula: "x" }, "denied", "denied", "denied"],
    ["unlink_old_loyalty", {}, "denied", "denied", "denied"],
    // H17: ids que no existen o datos vacíos a propósito; ninguna fila escribe.
    ["save_delivery_driver", { p: {} }, "denied", "forbidden", "runs"],
    [
      "set_driver_active",
      { p_driver_id: ZERO, p_active: false },
      "denied",
      "forbidden",
      "runs",
    ],
    [
      "dispatch_order",
      { p_order_id: ZERO, p_driver_id: ZERO, p_driver_cost: 0 },
      "denied",
      "forbidden",
      "runs",
    ],
    [
      "mark_driver_paid",
      { p_order_id: ZERO, p_paid: false },
      "denied",
      "forbidden",
      "runs",
    ],
    ["delivery_costs", { p_from: day, p_to: day }, "denied", "forbidden", "runs"],
    ["purge_inactive_drivers", {}, "denied", "denied", "denied"],
    // H21: el rango y la ventana son válidos pero solo leen.
    ["mkt_competitor_board", { p_from: day, p_to: day }, "denied", "forbidden", "runs"],
    ["mkt_inventory_coverage", { p_weeks: 0 }, "denied", "forbidden", "runs"],
    [
      "post_engagement",
      {
        p_platform: "instagram",
        p_views: 0,
        p_likes: 0,
        p_comments: 0,
        p_shares: 0,
        p_saves: 0,
      },
      "denied",
      "denied",
      "denied",
    ],
    ["competitor_board_rows", { p_from: day, p_to: day }, "denied", "denied", "denied"],
    ["inventory_coverage_rows", { p_weeks: 4 }, "denied", "denied", "denied"],
    // H22: cargas vacías a propósito; la función responde invalid_input sin escribir.
    ["ai_log_run", { p: {} }, "denied", "forbidden", "runs"],
    ["ai_save_week", { p: {} }, "denied", "forbidden", "runs"],
    ["ai_save_script", { p: {} }, "denied", "forbidden", "runs"],
    // H23b: lo interno y lo de service_role (la Edge Function ai-weekly) no sale por la API.
    ["ai_actor_allowed", {}, "denied", "denied", "denied"],
    ["ai_quotas", {}, "denied", "denied", "denied"],
    [
      "ai_insert_proposal",
      {
        p_brief: ZERO,
        p: {},
        p_variant_of: null,
        p_origin: "resumen",
        p_rejected_reason: null,
      },
      "denied",
      "denied",
      "denied",
    ],
    ["ai_add_proposal", { p: {} }, "denied", "forbidden", "runs"],
    // B8.2: el historial. Las fotos y la versión siguiente son internas; editar
    // es del dueño (con un id que no existe: not_found, sin escribir).
    ["ai_proposal_snapshot", { p: {} }, "denied", "denied", "denied"],
    ["ai_script_snapshot", { s: {} }, "denied", "denied", "denied"],
    [
      "ai_add_version",
      { p_proposal: ZERO, p_kind: "proposal", p_content: {}, p_author: "ia", p_at: null },
      "denied",
      "denied",
      "denied",
    ],
    [
      "ai_script_prompts_error",
      { p_scenes: [], p_images: [], p_video: null },
      "denied",
      "denied",
      "denied",
    ],
    ["ai_edit_proposal", { p_id: ZERO, p: {} }, "denied", "forbidden", "runs"],
    ["ai_edit_script", { p_proposal_id: ZERO, p: {} }, "denied", "forbidden", "runs"],
    ["ai_week_input", { p_week_start: day }, "denied", "denied", "denied"],
    ["ai_proposal_context", { p_proposal_id: ZERO }, "denied", "denied", "denied"],
    // Arreglo de la IA (2026-10-15): el tope semanal en la base. La reserva va
    // vacía a propósito (invalid_input, sin escribir); el estado solo lee.
    ["ai_weekly_cap_max", {}, "denied", "denied", "denied"],
    ["ai_weekly_cap", {}, "denied", "denied", "denied"],
    ["ai_spent_this_week", {}, "denied", "denied", "denied"],
    ["ai_usd_ceil", { p_value: 0.1 }, "denied", "denied", "denied"],
    ["ai_reserve", { p: {} }, "denied", "forbidden", "runs"],
    ["ai_budget_status", {}, "denied", "forbidden", "runs"],
    // Fila 1.8 (2026-10-15): el tope mensual, lo gastado y de quién es una reserva; todo interno.
    ["ai_monthly_cap_max", {}, "denied", "denied", "denied"],
    ["ai_monthly_cap", {}, "denied", "denied", "denied"],
    [
      "ai_spent_since",
      { p_from: `${day}T00:00:00Z`, p_provider: "anthropic", p_step: null },
      "denied",
      "denied",
      "denied",
    ],
    // B8.5: los topes y lo gastado de los medios son internos; los frenos, del dueño.
    ["ai_image_weekly_cap_max", {}, "denied", "denied", "denied"],
    ["ai_image_weekly_cap", {}, "denied", "denied", "denied"],
    ["ai_video_monthly_cap_max", {}, "denied", "denied", "denied"],
    ["ai_video_monthly_cap", {}, "denied", "denied", "denied"],
    ["ai_image_spent_this_week", {}, "denied", "denied", "denied"],
    ["ai_video_spent_this_month", {}, "denied", "denied", "denied"],
    ["ai_total_spent_this_month", {}, "denied", "denied", "denied"],
    ["ai_recent_stops", { p_limit: 1 }, "denied", "forbidden", "runs"],
    // B8.6: las imágenes. Pedir, confirmar, descartar y la etiqueta son del
    // dueño (con un id que no existe: not_found o invalid_input, sin escribir);
    // lo de la Edge Function y la conservación, de service_role.
    [
      "ai_request_media",
      { p_proposal_id: ZERO, p_kind: "imagen", p_scene_index: 0 },
      "denied",
      "forbidden",
      "runs",
    ],
    ["ai_media_context", { p_id: ZERO }, "denied", "denied", "denied"],
    ["ai_media_finish", { p: {} }, "denied", "denied", "denied"],
    ["ai_media_fail_stale", {}, "denied", "denied", "denied"],
    ["ai_media_editable", { p_id: ZERO }, "denied", "denied", "denied"],
    ["ai_media_mark_real", { p_id: ZERO, p_value: true }, "denied", "forbidden", "runs"],
    ["ai_discard_media", { p_id: ZERO, p_reason: "x" }, "denied", "forbidden", "runs"],
    ["ai_confirm_label", { p_id: ZERO }, "denied", "forbidden", "runs"],
    ["ai_media_to_remove", { p_limit: 1 }, "denied", "denied", "denied"],
    // D85: la copia de lo enviado y lo recibido la guarda solo la Edge Function (service_role).
    ["ai_save_run_io", { p: {} }, "denied", "denied", "denied"],
    ["ai_media_mark_removed", { p_ids: [] }, "denied", "denied", "denied"],
    // D88: el video subido. La ruta la mira la policy de subida (el personal y
    // el dueño la ejecutan: false con una ruta que no existe); cerrar la
    // subida es del dueño (con un id que no existe: invalid_state, sin
    // escribir); la línea de la etiqueta es interna.
    ["ai_media_upload_allowed", { p_name: "x" }, "denied", "runs", "runs"],
    [
      "ai_media_mark_uploaded",
      { p_id: ZERO, p_made_with_ai: true },
      "denied",
      "forbidden",
      "runs",
    ],
    ["ai_label_line", { p_images: true, p_video: false }, "denied", "denied", "denied"],
    ["ai_spent_this_month", {}, "denied", "denied", "denied"],
    ["ai_reservation_owner", {}, "denied", "denied", "denied"],
    // H24: el recolector de fuentes oficiales entra con service_role (la Edge Function sources-collect).
    ["collector_targets", { p_platform: "youtube" }, "denied", "denied", "denied"],
    ["collector_upsert_posts", { p: {} }, "denied", "denied", "denied"],
    ["collector_record_run", { p: {} }, "denied", "denied", "denied"],
    // H23a: ids que no existen o decisiones inválidas; nada se escribe.
    [
      "ai_decide_proposal",
      { p_id: ZERO, p_decision: "x", p_reason: "" },
      "denied",
      "forbidden",
      "runs",
    ],
    ["ai_mark_purchase", { p_id: ZERO, p_status: "x" }, "denied", "forbidden", "runs"],
    // H31a: rangos de un día; las dos solo leen.
    [
      "finance_range_breakdown",
      { p_from: day, p_to: day },
      "denied",
      "forbidden",
      "runs",
    ],
    ["finance_day_detail", { p_day: day }, "denied", "forbidden", "runs"],
    [
      "mkt_explore",
      {
        p_from: day,
        p_to: day,
        p_dimensions: ["day"],
        p_metrics: ["orders"],
        p_filters: {},
      },
      "denied",
      "forbidden",
      "runs",
    ],
    [
      "mkt_save_query",
      {
        p_name: "x",
        p_from: day,
        p_to: day,
        // Dimensión inválida a propósito: la función corre (200) sin guardar nada.
        p_dimensions: ["persona"],
        p_metrics: ["orders"],
        p_filters: {},
      },
      "denied",
      "forbidden",
      "runs",
    ],
    [
      "mkt_explore_error",
      { p_dimensions: ["day"], p_metrics: ["orders"] },
      "denied",
      "denied",
      "denied",
    ],
    [
      "mkt_orders",
      { p_from: day, p_to: day, p_filters: {} },
      "denied",
      "denied",
      "denied",
    ],
    [
      "mkt_orders_by_sale",
      { p_from: day, p_to: day, p_filters: {} },
      "denied",
      "denied",
      "denied",
    ],
    [
      "mkt_filters_error",
      { p_from: day, p_to: day, p_filters: {} },
      "denied",
      "denied",
      "denied",
    ],
    ["try_date", { p: day }, "denied", "denied", "denied"],
    ["household_purchase_totals", { p_from: day, p_to: day }, "denied", "empty", "runs"],
    [
      "anonymize_old_orders",
      { p_contact_days: 10, p_billing_years: 7 },
      "denied",
      "forbidden",
      "runs",
    ],
    ["request_ip_headers", {}, "denied", "forbidden", "runs"],
    ["export_my_data", {}, "denied", "runs", "runs"],
    ["delete_my_account", {}, "denied", "skip:§8", "forbidden"],
    // F-238: el perfil que le falta a la propia cuenta (los dos ya lo tienen:
    // created false, no escribe nada).
    ["ensure_my_profile", {}, "denied", "runs", "runs"],
    // Internas: nadie las ejecuta por la API (migraciones 20261009170000 y 20261010150000).
    [
      "rate_limit_hit",
      { p_scope: "x", p_key: "x", p_limit: 1, p_window_seconds: 60 },
      "denied",
      "denied",
      "denied",
    ],
    ["rate_limits_active", {}, "denied", "denied", "denied"],
    ["client_ip", {}, "denied", "denied", "denied"],
    ["is_valid_cedula", { p: "x" }, "denied", "denied", "denied"],
    ["ruc_mod11_ok", { p: "x", p_weights: [1] }, "denied", "denied", "denied"],
    ["is_valid_billing_id", { p: "x" }, "denied", "denied", "denied"],
    ["try_uuid", { p: "x" }, "denied", "denied", "denied"],
    ["try_timestamptz", { p: "x" }, "denied", "denied", "denied"],
    ["try_int", { p: "x" }, "denied", "denied", "denied"],
    ["try_numeric", { p: "x" }, "denied", "denied", "denied"],
    ["receipt_path", { p: "x" }, "denied", "denied", "denied"],
    // Las evalúa el CHECK orders_receipt_url_fmt con el rol que escribe la
    // fila (el admin es `authenticated`); anon nunca escribe en orders.
    ["app_storage_host", {}, "denied", "runs", "runs"],
    ["is_receipt_url", { p: "x" }, "denied", "runs", "runs"],
    // B7.1: la cola de traducción. Todo es interno o de service_role (la Edge
    // Function translate); el estado y el reintento, solo del dueño (con
    // browser_free el reintento responde invalid_state y no escribe nada).
    ["ai_translation_cap_max", {}, "denied", "denied", "denied"],
    ["ai_translation_cap", {}, "denied", "denied", "denied"],
    ["ai_translation_spent_this_month", {}, "denied", "denied", "denied"],
    ["translation_targets", {}, "denied", "denied", "denied"],
    ["translation_clean", { p: "x" }, "denied", "denied", "denied"],
    ["translation_fingerprint", { p: "x" }, "denied", "denied", "denied"],
    ["translation_option_field", { p_key: "x" }, "denied", "denied", "denied"],
    ["translation_engine", {}, "denied", "denied", "denied"],
    [
      "translation_field_state",
      { p_source: "x", p_text: "x", p_mark: "x" },
      "denied",
      "denied",
      "denied",
    ],
    ["translation_name_missing", { p_tr: {} }, "denied", "denied", "denied"],
    ["translation_compact", { p: {} }, "denied", "denied", "denied"],
    ["translation_item_sources", { p_item: {} }, "denied", "denied", "denied"],
    ["translation_from_api", {}, "denied", "denied", "denied"],
    [
      "translation_supersede",
      { p_entity: "x", p_id: "x", p_field: "x", p_keep_text: "x" },
      "denied",
      "denied",
      "denied",
    ],
    [
      "translation_enqueue",
      { p_entity: "x", p_id: "x", p_field: "x", p_text: "x" },
      "denied",
      "denied",
      "denied",
    ],
    [
      "translation_queue_item",
      { p_id: "x", p_sources: {}, p_tr: {}, p_auto: {} },
      "denied",
      "denied",
      "denied",
    ],
    ["translation_jobs_claim", { p_limit: 1 }, "denied", "denied", "denied"],
    ["translation_job_fail", { p: {} }, "denied", "denied", "denied"],
    [
      "translation_apply_dish",
      { p_job: {}, p_lang: "x", p_spanish: "x", p_texts: {} },
      "denied",
      "denied",
      "denied",
    ],
    [
      "translation_apply_component",
      { p_job: {}, p_lang: "x", p_spanish: "x", p_texts: {} },
      "denied",
      "denied",
      "denied",
    ],
    [
      "translation_apply_category",
      { p_job: {}, p_lang: "x", p_spanish: "x", p_texts: {} },
      "denied",
      "denied",
      "denied",
    ],
    ["translation_apply", { p: {} }, "denied", "denied", "denied"],
    ["translation_queue_status", {}, "denied", "forbidden", "runs"],
    ["translation_retry_failed", {}, "denied", "forbidden", "runs"],
  ];
  const judge = (kind, r) => {
    if (kind === "denied") return r.status >= 400;
    if (kind === "forbidden")
      return r.status === 200 && r.json?.ok === false && r.json?.error === "forbidden";
    if (kind === "empty")
      return r.status === 200 && Array.isArray(r.json) && r.json.length === 0;
    if (kind === "runs") return r.status === 200 && r.json?.error !== "forbidden";
    return false;
  };
  const roles = [
    ["anon", undefined],
    ["cliente", client?.token],
    ["admin", admin.token],
  ];
  for (const [fn, args, ...expected] of MATRIX) {
    for (let i = 0; i < roles.length; i++) {
      const [role, token] = roles[i];
      const kind = expected[i];
      if (kind.startsWith("skip") || (role === "cliente" && !client)) continue;
      const r = await rpc(fn, args, token);
      check(
        `${role} → ${fn}: ${kind}`,
        judge(kind, r),
        `HTTP ${r.status} ${r.json?.error ?? ""}`
      );
    }
  }

  section("5. create_order: precios del servidor y validaciones");
  // Desde 1.7 el público paga con lo que la web ofrece para el tipo
  // (transferencia con comprobante vale en todos); §5d prueba la regla.
  const o1 = await rpc("create_order", {
    p_order: {
      consent_version: CONSENT,
      customer_name: TAG,
      order_type: "para_llevar",
      ...(await transfer()),
      payment_status: "pagada",
      status: "entregado",
      total: 0.01,
    },
    p_items: [{ menu_item_id: rack.id, quantity: 2, unit_price: 0.01 }],
  });
  check(
    "precio manipulado ignorado (2 × Rack)",
    o1.json?.ok && Number(o1.json.total) === Number(rack.price) * 2,
    `total=${o1.json?.total}`
  );
  const o1row = await rest(
    "GET",
    `orders?id=eq.${o1.json?.order_id}&select=status,payment_status`,
    { token: admin.token }
  );
  check(
    "público nace nueva/pendiente aunque pida pagada/entregado",
    o1row.json?.[0]?.status === "nueva" &&
      o1row.json?.[0]?.payment_status === "pendiente",
    JSON.stringify(o1row.json?.[0])
  );
  const o2 = await rpc("create_order", {
    p_order: {
      consent_version: CONSENT,
      customer_name: TAG,
      order_type: "para_llevar",
      ...(await transfer()),
    },
    p_items: [
      { menu_item_id: oveja.id, variant_label: "Doble", quantity: 1, combo: true },
    ],
  });
  const dobleP = oveja.variants.find((v) => v.label === "Doble").price;
  check(
    "variante por label + combo",
    o2.json?.ok && Number(o2.json.total) === dobleP + 2,
    `total=${o2.json?.total} (esperado ${dobleP + 2})`
  );
  const casos = [
    [
      "carrito vacío → empty_cart",
      {
        p_order: {
          consent_version: CONSENT,
          customer_name: TAG,
          order_type: "para_llevar",
        },
        p_items: [],
      },
      "empty_cart",
    ],
    [
      "cantidad 150 → invalid_quantity",
      {
        p_order: {
          consent_version: CONSENT,
          customer_name: TAG,
          order_type: "para_llevar",
        },
        p_items: [{ menu_item_id: rack.id, quantity: 150 }],
      },
      "invalid_quantity",
    ],
    [
      "id basura → invalid_items (sin excepción)",
      {
        p_order: {
          consent_version: CONSENT,
          customer_name: TAG,
          order_type: "para_llevar",
        },
        p_items: [{ menu_item_id: "local-rack", quantity: 1 }],
      },
      "invalid_items",
    ],
    [
      "método de pago inválido → invalid_payment_method",
      {
        p_order: {
          consent_version: CONSENT,
          customer_name: TAG,
          order_type: "para_llevar",
          payment_method: "bitcoin",
        },
        p_items: [{ menu_item_id: rack.id, quantity: 1 }],
      },
      "invalid_payment_method",
    ],
    [
      "reserva sin fecha → invalid_reservation",
      {
        p_order: {
          consent_version: CONSENT,
          customer_name: TAG,
          order_type: "reserva",
          people_count: 2,
        },
        p_items: [{ menu_item_id: rack.id, quantity: 1 }],
      },
      "invalid_reservation",
    ],
    [
      "comprobante de otro dominio → invalid_input",
      {
        p_order: {
          consent_version: CONSENT,
          customer_name: TAG,
          order_type: "para_llevar",
          payment_receipt_url: "https://sitio-ajeno.example/x.png",
        },
        p_items: [{ menu_item_id: rack.id, quantity: 1 }],
      },
      "invalid_input",
    ],
    [
      "factura sin cédula válida → invalid_billing_id",
      {
        p_order: {
          consent_version: CONSENT,
          customer_name: TAG,
          order_type: "para_llevar",
          billing_type: "factura",
          billing_id: "12-34",
        },
        p_items: [{ menu_item_id: rack.id, quantity: 1 }],
      },
      "invalid_billing_id",
    ],
    [
      "pedido sin consentimiento → missing_consent (LOPDP)",
      {
        p_order: { customer_name: TAG, order_type: "para_llevar" },
        p_items: [{ menu_item_id: rack.id, quantity: 1 }],
      },
      "missing_consent",
    ],
    [
      "alergia sin autorización → missing_consent (dato de salud)",
      {
        p_order: {
          customer_name: TAG,
          order_type: "para_llevar",
          consent_version: CONSENT,
          allergy_notes: "maní",
        },
        p_items: [{ menu_item_id: rack.id, quantity: 1 }],
      },
      "missing_consent",
    ],
    [
      "factura con RUC sin establecimiento (000) → invalid_billing_id",
      {
        p_order: {
          customer_name: TAG,
          order_type: "para_llevar",
          consent_version: CONSENT,
          billing_type: "factura",
          billing_id: ["17900", "00002", "000"].join(""),
        },
        p_items: [{ menu_item_id: rack.id, quantity: 1 }],
      },
      "invalid_billing_id",
    ],
    [
      "factura con dígito verificador incorrecto → invalid_billing_id (módulo 10)",
      {
        p_order: {
          customer_name: TAG,
          order_type: "para_llevar",
          consent_version: CONSENT,
          billing_type: "factura",
          billing_id: ["1710034", "066"].join(""),
        },
        p_items: [{ menu_item_id: rack.id, quantity: 1 }],
      },
      "invalid_billing_id",
    ],
    [
      "teléfono con letras → invalid_input (7 a 15 dígitos)",
      {
        p_order: {
          consent_version: CONSENT,
          customer_name: TAG,
          order_type: "para_llevar",
          customer_phone: "abc",
        },
        p_items: [{ menu_item_id: rack.id, quantity: 1 }],
      },
      "invalid_input",
    ],
    [
      "domicilio sin dirección → invalid_input (la base lo exige, no solo React)",
      {
        p_order: {
          consent_version: CONSENT,
          customer_name: TAG,
          order_type: "domicilio",
          customer_phone: "0991234567",
        },
        p_items: [{ menu_item_id: rack.id, quantity: 1 }],
      },
      "invalid_input",
    ],
    [
      "domicilio sin teléfono → invalid_input",
      {
        p_order: {
          consent_version: CONSENT,
          customer_name: TAG,
          order_type: "domicilio",
          address: "Calle de prueba 123",
        },
        p_items: [{ menu_item_id: rack.id, quantity: 1 }],
      },
      "invalid_input",
    ],
    [
      "reserva en el año 9999 → invalid_reservation (tope de 90 días)",
      {
        p_order: {
          consent_version: CONSENT,
          customer_name: TAG,
          order_type: "reserva",
          customer_phone: "0991234567",
          people_count: 2,
          reservation_at: "9999-01-01T12:00:00Z",
        },
        p_items: [{ menu_item_id: rack.id, quantity: 1 }],
      },
      "invalid_reservation",
    ],
    [
      "factura con correo inválido → invalid_input",
      {
        p_order: {
          consent_version: CONSENT,
          customer_name: TAG,
          order_type: "para_llevar",
          billing_type: "factura",
          billing_id: ["17900", "00002", "001"].join(""),
          billing_email: "hola@",
        },
        p_items: [{ menu_item_id: rack.id, quantity: 1 }],
      },
      "invalid_input",
    ],
    [
      "política aceptada en una versión vieja → consent_outdated",
      {
        p_order: {
          consent_version: "2020-01-01",
          customer_name: TAG,
          order_type: "para_llevar",
        },
        p_items: [{ menu_item_id: rack.id, quantity: 1 }],
      },
      "consent_outdated",
    ],
    [
      // D81 (F-339): una versión que nunca se publicó tampoco vale.
      "política aceptada en una versión que no existe (2999-12-31) → consent_outdated",
      {
        p_order: {
          consent_version: "2999-12-31",
          customer_name: TAG,
          order_type: "para_llevar",
        },
        p_items: [{ menu_item_id: rack.id, quantity: 1 }],
      },
      "consent_outdated",
    ],
  ];
  for (const [nombre, args, esperado] of casos) {
    const r = await rpc("create_order", args);
    check(
      nombre,
      r.status === 200 && r.json?.ok === false && r.json.error === esperado,
      `${r.status} ${r.json?.error ?? r.text.slice(0, 80)}`
    );
  }
  // El SRI no publica algoritmo para el RUC de sociedades: uno que no pasa el
  // módulo 11 se acepta por formato (migración 20261009200000, docs/22 §2.4).
  const rucSociedad = await rpc("create_order", {
    p_order: {
      customer_name: TAG,
      order_type: "para_llevar",
      ...(await transfer()),
      consent_version: CONSENT,
      billing_type: "factura",
      billing_name: TAG,
      billing_id: ["17900", "00002", "001"].join(""),
    },
    p_items: [{ menu_item_id: rack.id, quantity: 1 }],
  });
  check(
    "factura con RUC de sociedad sin módulo 11 → se acepta",
    rucSociedad.status === 200 && rucSociedad.json?.ok === true,
    `${rucSociedad.status} ${rucSociedad.json?.error ?? ""}`
  );
  const cf = await rpc("create_order", {
    p_order: {
      consent_version: CONSENT,
      customer_name: TAG,
      order_type: "para_llevar",
      ...(await transfer()),
      customer_phone: "(099) 123-4567",
      billing_email: "alguien@example.com",
    },
    p_items: [{ menu_item_id: rack.id, quantity: 1 }],
  });
  const cfRow = await rest(
    "GET",
    `orders?id=eq.${cf.json?.order_id}&select=billing_email,customer_phone`,
    { token: admin.token }
  );
  check(
    "consumidor final no guarda billing_email y el teléfono queda normalizado",
    cf.json?.ok === true &&
      cfRow.json?.[0]?.billing_email === null &&
      cfRow.json?.[0]?.customer_phone === "0991234567",
    JSON.stringify(cfRow.json?.[0])
  );
  const ref = crypto.randomUUID();
  const idemPayment = await transfer();
  const mkIdem = () =>
    rpc("create_order", {
      p_order: {
        consent_version: CONSENT,
        customer_name: `${TAG} idem`,
        order_type: "para_llevar",
        ...idemPayment,
        client_ref: ref,
      },
      p_items: [{ menu_item_id: oveja.id, variant_label: "Normal", quantity: 1 }],
    });
  const idem1 = await mkIdem();
  const idem2 = await mkIdem();
  const idemRows = await rest("GET", `orders?client_ref=eq.${ref}&select=id`, {
    token: admin.token,
  });
  check(
    "la misma client_ref devuelve el mismo pedido sin crear otro (idempotencia, DR42)",
    idem1.json?.ok === true &&
      idem2.json?.ok === true &&
      idem1.json.order_id === idem2.json.order_id &&
      idem2.json.duplicate === true &&
      idemRows.json?.length === 1,
    `${idem1.json?.order_id} / ${idem2.json?.order_id} / filas=${idemRows.json?.length}`
  );
  const oAdmCanc = await rpc(
    "create_order",
    {
      p_order: {
        consent_version: CONSENT,
        customer_name: TAG,
        order_type: "restaurante",
        table_number: 3,
        status: "cancelada",
        payment_status: "pagada",
        // F-129 (20261027160000): un pedido que se registra cobrado dice cómo se pagó.
        payment_method: "efectivo",
      },
      p_items: [{ menu_item_id: rack.id, quantity: 1 }],
    },
    admin.token
  );
  const oAdmRow = await rest(
    "GET",
    `orders?id=eq.${oAdmCanc.json?.order_id}&select=status,payment_status,paid_at`,
    { token: admin.token }
  );
  check(
    "admin fija pago pero NO puede crear en cancelada",
    oAdmRow.json?.[0]?.payment_status === "pagada" &&
      oAdmRow.json?.[0]?.status !== "cancelada" &&
      !!oAdmRow.json?.[0]?.paid_at,
    JSON.stringify(oAdmRow.json?.[0])
  );
  // H11a: el pedido que registra el admin no es suyo.
  const oAdmWho = await rest(
    "GET",
    `orders?id=eq.${oAdmCanc.json?.order_id}&select=customer_id,created_by`,
    { token: admin.token }
  );
  check(
    "un pedido creado por el admin queda sin customer_id y con created_by = admin (H11a)",
    oAdmWho.json?.[0]?.customer_id === null &&
      oAdmWho.json?.[0]?.created_by === admin.uid,
    JSON.stringify(oAdmWho.json?.[0])
  );
  const mine = await rest("GET", `orders?customer_id=eq.${admin.uid}&select=id`, {
    token: admin.token,
  });
  check(
    "ningún pedido queda a nombre del admin (corrección del historial idempotente, H11a)",
    mine.status === 200 && Array.isArray(mine.json) && mine.json.length === 0,
    `n=${mine.json?.length}`
  );

  section("5b. Límite de intentos y tope de pedidos sin pagar");
  await pauseLimits(0);
  const attempts = [];
  for (let i = 0; i < 25; i++)
    attempts.push(
      (
        await rpc("create_order", {
          p_order: {
            consent_version: CONSENT,
            customer_name: TAG,
            order_type: "para_llevar",
          },
          p_items: [],
        })
      ).json?.error
    );
  const limitedAt = attempts.indexOf("rate_limited");
  check(
    "intentos seguidos desde la misma IP terminan en rate_limited (10 por minuto)",
    attempts.slice(0, 10).every((e) => e === "empty_cart") && limitedAt >= 10,
    `primer rate_limited en el intento ${limitedAt + 1}`
  );
  await pauseLimits(15);
  const phone =
    "0999" +
    Math.floor(Math.random() * 1e6)
      .toString()
      .padStart(6, "0");
  // El tope no depende del stock: un plato sin receta. Con el Rack, lo que
  // otras corridas dejan en una base que dura (cada `pedidos.spec` descuenta
  // dos Rack) lo convertía en out_of_stock antes del sexto pedido (2026-10-15).
  const withRecipe = new Set(
    (
      (await rest("GET", "recipes?select=menu_item_id", { token: admin.token })).json ??
      []
    ).map((r) => r.menu_item_id)
  );
  const unpaidDish =
    (
      (
        await rest(
          "GET",
          "menu_items?select=id&is_active=eq.true&price=not.is.null&variants=is.null&order=name",
          { token: admin.token }
        )
      ).json ?? []
    ).find((m) => !withRecipe.has(m.id)) ?? rack;
  const unpaid = [];
  for (let i = 0; i < 6; i++)
    unpaid.push(
      (
        await rpc("create_order", {
          p_order: {
            consent_version: CONSENT,
            customer_name: `${TAG} u${i}`,
            order_type: "para_llevar",
            ...(await transfer()),
            customer_phone: phone,
          },
          p_items: [{ menu_item_id: unpaidDish.id, quantity: 1 }],
        })
      ).json
    );
  check(
    "el sexto pedido sin pagar del mismo teléfono se rechaza (too_many_unpaid)",
    unpaid.slice(0, 5).every((r) => r?.ok) && unpaid[5]?.error === "too_many_unpaid",
    unpaid.map((r) => (r?.ok ? "ok" : r?.error)).join(",")
  );
  // 10 pedidos por hora y por teléfono (pruebas-19). Desde una sola IP el
  // intento 11 caería antes por el límite de IP (10/min). En el Supabase local
  // no hay Cloudflare delante y client_ip() toma `cf-connecting-ip` tal cual
  // llega, así que cada intento simula una IP distinta y solo cuenta el
  // teléfono (en producción Cloudflare pisa esa cabecera). Con el carrito
  // vacío no se crea ningún pedido. El límite de 40/h por IP no se ejercita:
  // necesitaría 41 intentos repartidos en más de cuatro minutos.
  await pauseLimits(0);
  const phoneLimited =
    "0998" +
    Math.floor(Math.random() * 1e6)
      .toString()
      .padStart(6, "0");
  const emptyFrom = (phoneNumber, ip) =>
    rpc(
      "create_order",
      {
        p_order: {
          consent_version: CONSENT,
          customer_name: TAG,
          order_type: "para_llevar",
          customer_phone: phoneNumber,
        },
        p_items: [],
      },
      undefined,
      { "cf-connecting-ip": ip }
    );
  const byPhone = [];
  for (let i = 0; i < 11; i++)
    byPhone.push((await emptyFrom(phoneLimited, `198.51.100.${i + 1}`)).json?.error);
  const otherPhone = (await emptyFrom("0997000001", "198.51.100.200")).json?.error;
  check(
    "el intento 11 del mismo teléfono en una hora responde rate_limited aunque cambie la IP",
    byPhone.slice(0, 10).every((e) => e === "empty_cart") &&
      byPhone[10] === "rate_limited",
    byPhone.join(",")
  );
  check(
    "otro teléfono desde otra IP sigue pasando (el límite es por teléfono)",
    otherPhone === "empty_cart",
    String(otherPhone)
  );
  await pauseLimits(15);

  section("5c. track_orders_v2 y límites por cabecera (H06b)");
  await pauseLimits(0);
  const emptyOrder = () =>
    rpc(
      "create_order",
      {
        p_order: {
          consent_version: CONSENT,
          customer_name: TAG,
          order_type: "para_llevar",
        },
        p_items: [],
      },
      undefined
    );
  for (let i = 0; i < 11; i++) await emptyOrder();
  const spoofed = [];
  for (let i = 0; i < 3; i++)
    spoofed.push(
      (
        await rpc(
          "create_order",
          {
            p_order: {
              consent_version: CONSENT,
              customer_name: TAG,
              order_type: "para_llevar",
            },
            p_items: [],
          },
          undefined,
          { "X-Forwarded-For": `203.0.113.${i + 1}` }
        )
      ).json?.error
    );
  check(
    "inventar X-Forwarded-For no evita el límite por IP (client_ip usa la cabecera del proxy)",
    spoofed.every((e) => e === "rate_limited"),
    spoofed.join(",")
  );
  const tv = await rpc("track_orders_v2", { p_ids: [o1.json?.order_id] });
  const tvRow = tv.json?.orders?.[0];
  check(
    "track_orders_v2 devuelve {ok, orders} con los ítems y sin teléfono ni dirección",
    tv.json?.ok === true &&
      tv.json.orders?.length === 1 &&
      tvRow?.items?.length === 1 &&
      !("customer_phone" in (tvRow ?? {})) &&
      !("address" in (tvRow ?? {})),
    JSON.stringify(tv.json).slice(0, 140)
  );
  const tvNone = await rpc("track_orders_v2", { p_ids: [crypto.randomUUID()] });
  check(
    "un uuid inexistente devuelve ok con lista vacía (no un error)",
    tvNone.json?.ok === true && tvNone.json.orders?.length === 0,
    JSON.stringify(tvNone.json)
  );
  const many = await rpc("track_orders_v2", {
    p_ids: Array.from({ length: 25 }, () => o1.json?.order_id),
  });
  check(
    "más de 20 ids se recortan a 20",
    many.json?.ok === true && many.json.orders.length <= 20,
    `filas=${many.json?.orders?.length}`
  );
  // `rate_limit_hit` cuenta por minuto fijo: si las 62 consultas cruzaran el
  // cambio de minuto, el contador volvería a cero y la 61 pasaría (falló así
  // una vez en la CI). Con poco minuto por delante, se espera al siguiente.
  const secondsLeft =
    SECONDS_PER_MINUTE - (Math.floor(Date.now() / 1000) % SECONDS_PER_MINUTE);
  if (secondsLeft < TRACK_LIMIT_MARGIN_S) await sleep((secondsLeft + 1) * 1000);
  let limitedTrack = null;
  for (let i = 0; i < 62; i++) {
    const r = await rpc("track_orders_v2", { p_ids: [o1.json?.order_id] });
    if (r.json?.ok === false) {
      limitedTrack = r.json;
      break;
    }
  }
  check(
    "la consulta 61 de seguimiento desde la misma IP devuelve rate_limited (no una lista vacía)",
    limitedTrack?.error === "rate_limited",
    JSON.stringify(limitedTrack)
  );
  await pauseLimits(15);

  section("5d. Formas de pago por tipo de pedido y comprobante obligatorio (1.7)");
  {
    const dish = { menu_item_id: oveja.id, variant_label: "Normal", quantity: 1 };
    const DAY_MS = 86_400_000;
    const TYPES = ["restaurante", "para_llevar", "domicilio", "reserva"];
    const OPTION_KEYS = ["card_on_site", "cash_on_pickup", "cash_on_delivery"];
    let phoneSeq = 0;
    /** Pedido mínimo de un tipo; `extra` trae la forma de pago (y el comprobante). */
    const payOrder = (type, extra, token, items = [dish]) => {
      phoneSeq += 1;
      return rpc(
        "create_order",
        {
          p_order: {
            consent_version: CONSENT,
            customer_name: `${TAG} pagos`,
            // Un teléfono por pedido: el tope de 5 sin pagar no se mezcla aquí.
            customer_phone: `097777${String(phoneSeq).padStart(4, "0")}`,
            order_type: type,
            ...(type === "domicilio" ? { address: "Av. de prueba 1.7" } : {}),
            ...(type === "reserva"
              ? {
                  people_count: 4,
                  reservation_at: new Date(Date.now() + 2 * DAY_MS).toISOString(),
                }
              : {}),
            ...extra,
          },
          p_items: items,
        },
        token
      );
    };
    const outcome = async (type, extra, token) =>
      (await payOrder(type, extra, token)).json?.error ?? "ok";

    const optsRes = await rpc("get_payment_options", {});
    const opts = optsRes.json ?? {};
    // 3.3: también si se factura y el tope de consumidor final (el pago de la web avisa del tope).
    // 3b: y la tarjeta en línea (apagada sin las claves de PayPhone).
    // F-136: y el % de servicio, que la web avisa (solo en el local).
    // D82 (F-349, docs/09): y si hay cuenta guardada para la transferencia;
    // sin ella la web no la ofrece. Por esa decisión la lista suma `transfer`.
    const PUBLIC_OPTION_KEYS = [
      ...OPTION_KEYS,
      "invoicing_on",
      "final_consumer_cap",
      "card_online",
      "service_charge_pct",
      "transfer",
    ];
    check(
      "anon lee get_payment_options: los tres interruptores, si se factura, el tope, el servicio y si hay cuenta para transferir, y nada más",
      optsRes.status === 200 &&
        Object.keys(opts).sort().join(",") === [...PUBLIC_OPTION_KEYS].sort().join(",") &&
        OPTION_KEYS.every((k) => typeof opts[k] === "boolean") &&
        typeof opts.invoicing_on === "boolean" &&
        typeof opts.final_consumer_cap === "number" &&
        typeof opts.service_charge_pct === "number" &&
        typeof opts.transfer === "boolean",
      JSON.stringify(opts)
    );

    // Lo que la web nunca ofrece al público, con cualquier interruptor.
    const never = [];
    for (const [type, method] of [
      ["restaurante", "pendiente"],
      ["para_llevar", "pendiente"],
      ["domicilio", "tarjeta"],
      ["domicilio", "pendiente"],
      ["reserva", "efectivo"],
      ["reserva", "tarjeta"],
      ["reserva", "pendiente"],
    ])
      never.push(`${type}+${method}=${await outcome(type, { payment_method: method })}`);
    const reservationCard = await payOrder("reserva", { payment_method: "tarjeta" });
    check(
      "el público recibe payment_not_allowed en lo que la web nunca ofrece (pendiente, tarjeta a domicilio, reserva sin transferencia)",
      never.every((s) => s.endsWith("=payment_not_allowed")) &&
        reservationCard.json?.message === "Las reservas se pagan por transferencia.",
      `${never.join(" · ")} / ${reservationCard.json?.message}`
    );

    // 6.4 (B6.1): sin comprobante entra con su plazo para subirlo (2 horas;
    // 24 si es una reserva). El ciclo completo por la API está en §5e.
    const HOUR_MS = 3_600_000;
    const noReceipt = [];
    for (const type of TYPES) {
      const res = (await payOrder(type, { payment_method: "transferencia" })).json;
      const hours = res?.receipt_deadline_at
        ? Math.round((Date.parse(res.receipt_deadline_at) - Date.now()) / HOUR_MS)
        : null;
      noReceipt.push(`${type}=${res?.error ?? "ok"}:${hours}h`);
    }
    check(
      "una transferencia del público sin comprobante entra con su plazo en los cuatro tipos (2 horas; 24 la reserva)",
      noReceipt.every((s) => s.endsWith(s.startsWith("reserva=") ? "=ok:24h" : "=ok:2h")),
      noReceipt.join(" · ")
    );

    const always = [
      `restaurante+efectivo=${await outcome("restaurante", { payment_method: "efectivo" })}`,
    ];
    for (const type of TYPES)
      always.push(`${type}+transferencia=${await outcome(type, await transfer())}`);
    check(
      "el efectivo en la mesa y la transferencia con comprobante valen siempre (la reserva con platos también)",
      always.every((s) => s.endsWith("=ok")),
      always.join(" · ")
    );

    const reservationNoDishes = await payOrder(
      "reserva",
      await transfer(),
      undefined,
      []
    );
    check(
      "la reserva del público sin platos responde empty_cart (solo el panel reserva sin platos)",
      reservationNoDishes.json?.error === "empty_cart",
      JSON.stringify(reservationNoDishes.json)
    );

    // El tope de personas (1 a 50) también lo hace cumplir la base: si una
    // versión nueva de create_order lo pierde, la constraint de la tabla
    // respondería internal_error en vez de invalid_input (revisión pr-4).
    const people = [];
    for (const n of [0, 51, "muchos"])
      people.push(
        `${n}=${await outcome("reserva", { ...(await transfer()), people_count: n })}`
      );
    check(
      "una reserva del público para 0, 51 o «muchos» personas responde invalid_input (de 1 a 50)",
      people.every((r) => r.endsWith("=invalid_input")),
      people.join(" · ")
    );

    /** Tarjeta en el local y efectivo al retirar o contra entrega siguen a su interruptor. */
    const followsOptions = async (o) => {
      const got = [];
      for (const [type, method, on] of [
        ["restaurante", "tarjeta", o.card_on_site],
        ["para_llevar", "tarjeta", o.card_on_site],
        ["para_llevar", "efectivo", o.cash_on_pickup],
        ["domicilio", "efectivo", o.cash_on_delivery],
      ]) {
        const e = await outcome(type, { payment_method: method });
        got.push({
          ok: e === (on ? "ok" : "payment_not_allowed"),
          label: `${type}+${method}=${e}`,
        });
      }
      return got;
    };
    const current = await followsOptions(opts);
    check(
      "con los interruptores actuales, create_order acepta o rechaza la tarjeta en el local y el efectivo al retirar o contra entrega",
      current.every((g) => g.ok),
      current.map((g) => g.label).join(" · ")
    );

    const staffGot = [
      `domicilio+efectivo=${await outcome("domicilio", { payment_method: "efectivo" }, admin.token)}`,
      `reserva+pendiente=${await outcome("reserva", { payment_method: "pendiente" }, admin.token)}`,
      `para_llevar+transferencia sin comprobante=${await outcome("para_llevar", { payment_method: "transferencia" }, admin.token)}`,
    ];
    check(
      "el dueño registra cualquier forma de pago (domicilio en efectivo, reserva pendiente, transferencia sin comprobante)",
      staffGot.every((s) => s.endsWith("=ok")),
      staffGot.join(" · ")
    );

    const anonWrite = await rpc("update_payment_options", { p: { card_on_site: false } });
    const badValue = await rpc(
      "update_payment_options",
      { p: { card_on_site: "sí" } },
      admin.token
    );
    const badKey = await rpc(
      "update_payment_options",
      { p: { bitcoin: true } },
      admin.token
    );
    check(
      "update_payment_options: anon no la ejecuta y el dueño solo manda las tres claves con true o false (invalid_input, sin escribir)",
      anonWrite.status >= 400 &&
        badValue.json?.error === "invalid_input" &&
        badKey.json?.error === "invalid_input",
      `HTTP ${anonWrite.status} / ${badValue.json?.error} / ${badKey.json?.error}`
    );

    // Cambiar los interruptores toca configuración compartida: solo en local
    // (regla B13), y se deja todo como estaba en el finally.
    if (!IS_LOCAL) {
      console.log(
        "  (los interruptores solo se cambian contra el Supabase local: son configuración compartida)"
      );
    } else {
      const hadAccount =
        (await rest("GET", "payment_settings?id=eq.1&select=id", { token: admin.token }))
          .json?.length === 1;
      let createdAccount = false;
      try {
        if (!hadAccount) {
          const notConfigured = await rpc(
            "update_payment_options",
            { p: { card_on_site: false } },
            admin.token
          );
          check(
            "sin la cuenta guardada, update_payment_options responde not_configured",
            notConfigured.json?.error === "not_configured",
            JSON.stringify(notConfigured.json)
          );
          // D97 (docs/09): la primera cuenta pide la reautenticación fuerte,
          // que la suite no tiene; antes la creaba update_payment_settings con
          // la sesión del dueño. Ahora la siembra con service_role, como la CI.
          const account = await insertTestAccountAsService();
          createdAccount = account?.status === 201;
          check(
            "sin la cuenta guardada, la suite siembra la suya con service_role (D97)",
            createdAccount,
            `HTTP ${account?.status ?? "sin SUPABASE_JWT_SECRET"} ${account?.text ?? ""}`
          );
        }
        // Bitácora (revisión aud-1): la última fila antes de invertir, para
        // leer después solo lo que dejó esta prueba.
        const lastAuditId = async () =>
          Number(
            (
              await rest("GET", "audit_log?select=id&order=id.desc&limit=1", {
                token: admin.token,
              })
            ).json?.[0]?.id ?? 0
          );
        const paymentActions = encodeURIComponent(
          '"config.payment_option_switched","config.payment_updated"'
        );
        const paymentAuditSince = async (id) =>
          (
            await rest(
              "GET",
              `audit_log?select=action,target_type,target_id,detail&id=gt.${id}&action=in.(${paymentActions})&order=id`,
              { token: admin.token }
            )
          ).json ?? [];
        const beforeFlip = await lastAuditId();
        const flipped = Object.fromEntries(OPTION_KEYS.map((k) => [k, !opts[k]]));
        const saved = await rpc("update_payment_options", { p: flipped }, admin.token);
        const readBack = (await rpc("get_payment_options", {})).json;
        check(
          "el dueño invierte los tres interruptores: la respuesta y get_payment_options lo reflejan",
          saved.json?.ok === true &&
            OPTION_KEYS.every(
              (k) => saved.json?.[k] === flipped[k] && readBack?.[k] === flipped[k]
            ),
          `${JSON.stringify(saved.json)} / ${JSON.stringify(readBack)}`
        );
        const afterFlip = await followsOptions(flipped);
        check(
          "con los interruptores invertidos, create_order sigue a cada uno",
          afterFlip.every((g) => g.ok),
          afterFlip.map((g) => g.label).join(" · ")
        );
        const flipLog = await paymentAuditSince(beforeFlip);
        const switchedLog = flipLog.filter(
          (r) => r.action === "config.payment_option_switched"
        );
        const beforeSame = await lastAuditId();
        await rpc("update_payment_options", { p: flipped }, admin.token);
        const sameLog = await paymentAuditSince(beforeSame);
        check(
          "la bitácora anota cada interruptor (clave y {enabled}), no «Editó los datos para transferencias», y guardar lo mismo no deja filas",
          switchedLog.length === OPTION_KEYS.length &&
            OPTION_KEYS.every((k) =>
              switchedLog.some(
                (r) =>
                  r.target_type === "payment_option" &&
                  r.target_id === k &&
                  r.detail?.enabled === flipped[k] &&
                  Object.keys(r.detail ?? {}).length === 1
              )
            ) &&
            !flipLog.some((r) => r.action === "config.payment_updated") &&
            sameLog.length === 0,
          `${JSON.stringify(flipLog)} / al repetir: ${sameLog.length} filas`
        );
      } finally {
        // D55 (20261029170000): payment_settings no se escribe por la API,
        // tampoco el dueño; la cuenta de prueba se borra con service_role.
        // Se devuelven solo los tres interruptores: `opts` trae también
        // invoicing_on, el tope, el servicio, card_online y, desde D82,
        // transfer, y update_payment_options rechaza toda clave que no sea
        // suya (invalid_input, como comprueba «badKey» arriba). Desde D82
        // ci:local siembra la cuenta antes de la suite, así que esta rama
        // ahora sí corre: con `opts` entero no restauraba nada, la tarjeta en
        // el local quedaba apagada y el pedido abandonado de §7b (DR39) no
        // llegaba a crearse (corrida completa del 4-nov).
        if (createdAccount)
          await rest("DELETE", "payment_settings?id=eq.1", { token: mintServiceRole() });
        else if (hadAccount) {
          const original = Object.fromEntries(OPTION_KEYS.map((k) => [k, opts[k]]));
          const back = await rpc("update_payment_options", { p: original }, admin.token);
          if (back.json?.ok !== true)
            console.log(`  (no se pudieron devolver las formas de pago: ${back.text})`);
        }
        const restored = (await rpc("get_payment_options", {})).json;
        check(
          "las formas de pago quedan como estaban",
          OPTION_KEYS.every((k) => restored?.[k] === opts[k]),
          JSON.stringify(restored)
        );
      }
    }
  }

  section("5e. Comprobante después (6.4, B6.1): sin captura, subirla y la cocina");
  {
    const line = { menu_item_id: oveja.id, variant_label: "Normal", quantity: 1 };
    const HOUR_MS = 3_600_000;
    let seq = 0;
    /**
     * Un pedido de la web por transferencia (un teléfono por pedido), sin
     * captura o, para F-85, con la que se le pase.
     */
    const bare = (url) => {
      seq += 1;
      return rpc("create_order", {
        p_order: {
          consent_version: CONSENT,
          customer_name: `${TAG} comprobante`,
          customer_phone: `097666${String(seq).padStart(4, "0")}`,
          order_type: "para_llevar",
          payment_method: "transferencia",
          ...(url ? { payment_receipt_url: url } : {}),
        },
        p_items: [line],
      });
    };
    /** Sube una captura como anon, con la ruta que arma la app; devuelve su URL canónica. */
    const uploaded = [];
    const upload = async () => {
      // F-174: primero la ruta reservada, como la app.
      const slot = await rpc("reserve_receipt_upload", { p_mime: "image/png" });
      const path = slot.json?.path ?? `${day}/00000000.png`;
      const res = await fetch(`${U}/storage/v1/object/payment-receipts/${path}`, {
        method: "POST",
        headers: { apikey: K, "Content-Type": "image/png" },
        body: png,
      });
      if (res.status === 200) uploaded.push(path);
      return `${storageHost}/storage/v1/object/public/payment-receipts/${path}`;
    };
    const attach = (orderId, url, ip) =>
      rpc(
        "attach_order_receipt",
        { p: { order_id: orderId, receipt_url: url } },
        undefined,
        ip ? { "cf-connecting-ip": ip } : undefined
      );
    const toKitchen = (orderId) =>
      rest("PATCH", `orders?id=eq.${orderId}`, {
        token: admin.token,
        body: { status: "preparando" },
      });
    try {
      const created = (await bare()).json;
      const id = created?.order_id;
      const hours = created?.receipt_deadline_at
        ? Math.round((Date.parse(created.receipt_deadline_at) - Date.now()) / HOUR_MS)
        : null;
      check(
        "la transferencia del público sin captura entra pendiente, con 2 horas para subirla",
        created?.ok === true && hours === 2,
        JSON.stringify(created)
      );
      const tracked = (await rpc("track_orders_v2", { p_ids: [id] })).json?.orders?.[0];
      check(
        "el seguimiento dice que falta la captura y hasta cuándo, sin ninguna URL",
        tracked?.has_receipt === false &&
          !!tracked?.receipt_deadline_at &&
          !JSON.stringify(tracked).includes("payment-receipts"),
        JSON.stringify(tracked)
      );
      const early = await toKitchen(id);
      check(
        "sin captura la cocina no la empieza, tampoco el dueño (receipt_missing)",
        early.status >= 400 && early.json?.details === "receipt_missing",
        `HTTP ${early.status} ${JSON.stringify(early.json)}`
      );
      const fake = `${storageHost}/storage/v1/object/public/payment-receipts/${day}/${crypto.randomUUID()}.png`;
      const missing = (await attach(id, fake)).json;
      check(
        "una URL sin archivo en el bucket no se liga (receipt_not_found)",
        missing?.error === "receipt_not_found",
        JSON.stringify(missing)
      );
      // F-85 (migración 20261028010000): al crear vale la misma regla.
      const fakeCreate = (await bare(fake)).json;
      check(
        "create_order tampoco acepta una URL sin archivo en el bucket (receipt_not_found, F-85)",
        fakeCreate?.error === "receipt_not_found",
        JSON.stringify(fakeCreate)
      );
      const fileUrl = await upload();
      const ok = (await attach(id, fileUrl)).json;
      check(
        "anon sube la captura y la liga con la llave del pedido",
        ok?.ok === true,
        JSON.stringify(ok)
      );
      const again = (await attach(id, await upload())).json;
      check(
        "una captura subida no se reemplaza desde la web (receipt_exists)",
        again?.error === "receipt_exists",
        JSON.stringify(again)
      );
      const other = (await bare()).json?.order_id;
      const stolen = (await attach(other, fileUrl)).json;
      check(
        "la captura de otro pedido no sirve (in_use)",
        stolen?.error === "in_use",
        JSON.stringify(stolen)
      );
      const reused = (await bare(fileUrl)).json;
      check(
        "create_order tampoco crea otro pedido con esa captura (in_use, F-85)",
        reused?.error === "in_use",
        JSON.stringify(reused)
      );
      const kitchen = await toKitchen(id);
      check(
        "con la captura (sin verificar) la cocina sí la empieza",
        kitchen.status < 300,
        `HTTP ${kitchen.status} ${JSON.stringify(kitchen.json)}`
      );
      // Cinco intentos por hora y por pedido: desde IPs distintas, solo
      // cuenta el pedido (como el límite por teléfono de §5b).
      await pauseLimits(0);
      const tries = [];
      for (let i = 0; i < 6; i++)
        tries.push((await attach(other, fake, `198.51.100.${150 + i}`)).json?.error);
      await pauseLimits(15);
      check(
        "el sexto intento de la hora para el mismo pedido responde rate_limited aunque cambie la IP",
        tries.slice(0, 5).every((e) => e === "receipt_not_found") &&
          tries[5] === "rate_limited",
        tries.join(",")
      );
    } finally {
      if (uploaded.length)
        await fetch(`${U}/storage/v1/object/payment-receipts`, {
          method: "DELETE",
          headers: headers(admin.token),
          body: JSON.stringify({ prefixes: uploaded }),
        });
      // Si el borrado de los pedidos las encola, la limpieza las quita (§9).
      receiptPaths.push(...uploaded);
    }
  }

  if (!CAN_TOUCH_SHARED) {
    console.log(
      "  (secciones 6 y 7 omitidas: tocan la receta y el stock reales; usa el Supabase local o --allow-remote)"
    );
  } else {
    section("6. Stock bajo concurrencia (20 pedidos simultáneos vs 10 unidades)");
    const rec = await rpc(
      "set_recipe",
      {
        p_menu_item_id: rack.id,
        p_target_batch: 10,
        p_rows: [{ inventory_item_id: inv.id, quantity_needed: 1 }],
      },
      admin.token
    );
    check(
      "set_recipe (RPC transaccional)",
      rec.json?.ok === true,
      JSON.stringify(rec.json)
    );
    await rpc(
      "adjust_stock",
      { p: { id: inv.id, quantity: 10, reason: "verify:schema" } },
      admin.token
    );
    const stock = async () =>
      Number(
        (
          await rest("GET", `inventory_items?id=eq.${inv.id}&select=quantity`, {
            token: admin.token,
          })
        ).json[0].quantity
      );
    // F-85: las 20 capturas se suben antes (y antes de medir): los pedidos
    // salen a la vez, cada uno con la suya.
    const payments = await Promise.all(Array.from({ length: 20 }, () => transfer()));
    const t0 = Date.now();
    const res = await Promise.all(
      Array.from({ length: 20 }, (_, i) =>
        rpc("create_order", {
          p_order: {
            consent_version: CONSENT,
            customer_name: `${TAG} c${i}`,
            order_type: "para_llevar",
            ...payments[i],
          },
          p_items: [{ menu_item_id: rack.id, quantity: 1 }],
        }).then((r) => r.json)
      )
    );
    const okN = res.filter((r) => r?.ok).length,
      oosN = res.filter((r) => r?.error === "out_of_stock").length;
    const ids = new Set(res.filter((r) => r?.ok).map((r) => r.order_id));
    check(
      "exactamente 10 aceptados y 10 agotados",
      okN === 10 && oosN === 10,
      `ok=${okN} out_of_stock=${oosN} en ${Date.now() - t0} ms`
    );
    check(
      "stock final exactamente 0 (nunca negativo)",
      (await stock()) === 0,
      `stock=${await stock()}`
    );
    check("10 ids únicos", ids.size === 10);
    check(
      "mensaje de agotado redactado",
      (res.find((r) => r?.error === "out_of_stock")?.message || "").includes(
        "Se nos acabó"
      )
    );
    const okIds = [...ids];

    section("7. Cancelar, reactivar, borrar");
    const setStatus = (id, status) =>
      rest("PATCH", `orders?id=eq.${id}`, {
        token: admin.token,
        body: { status },
        prefer: "return=representation",
      });
    // 3.5 (P4): se cancela con motivo y contraseña (cancel_order); el PATCH a
    // «cancelada» lo rechaza la base, también al dueño (R35). Estos pedidos son
    // por transferencia con la captura sin verificar: desde F-40 (6.4) se
    // cancelan solo con el motivo payment_not_received.
    const cancelOrder = (id, token = admin.token) =>
      rpc(
        "cancel_order",
        { p: { order_id: id, reason_code: "payment_not_received" } },
        token
      );
    const patchCancel = await setStatus(okIds[0], "cancelada");
    check(
      "P4 · cancelar por PATCH da 403, también al dueño (se cancela con «Cancelar»)",
      patchCancel.status === 403 && /Cancelar/.test(patchCancel.text ?? ""),
      `HTTP ${patchCancel.status}`
    );
    const firstCancels = [];
    for (const id of okIds) firstCancels.push(await cancelOrder(id));
    check(
      "cancelar 10 devuelve 10",
      firstCancels.every((r) => r.json?.ok === true) && (await stock()) === 10,
      `stock=${await stock()} · ${firstCancels.find((r) => r.json?.ok !== true)?.json?.error ?? "ok"}`
    );
    const again = [];
    for (const id of okIds.slice(0, 3)) again.push(await cancelOrder(id));
    check(
      "cancelar dos veces no duplica (la segunda responde invalid_state)",
      (await stock()) === 10 && again.every((r) => r.json?.error === "invalid_state")
    );
    for (const id of okIds.slice(0, 3)) await setStatus(id, "preparando");
    check(
      "reactivar 3 vuelve a descontar 3",
      (await stock()) === 7,
      `stock=${await stock()}`
    );
    await rpc(
      "adjust_stock",
      { p: { id: inv.id, quantity: 0, reason: "verify:schema" } },
      admin.token
    );
    const reactFail = await setStatus(okIds[3], "preparando");
    check(
      "reactivar sin stock se rechaza",
      reactFail.status >= 400 && /stock/i.test(reactFail.text),
      `HTTP ${reactFail.status}`
    );
    const bad = await setStatus(okIds[4], "entregado");
    check("cancelada → entregado se rechaza", bad.status >= 400, `HTTP ${bad.status}`);
    await rpc(
      "adjust_stock",
      { p: { id: inv.id, quantity: 7, reason: "verify:schema" } },
      admin.token
    );
    // P4c (R6): por la API nadie borra pedidos, tampoco el dueño. La limpieza
    // de pruebas va con service_role: el pedido activo devuelve su stock y deja
    // su evento «eliminado».
    const ownerDel = await rest("DELETE", `orders?id=eq.${okIds[0]}`, {
      token: admin.token,
    });
    const ownerLeft = (
      await rest("GET", `orders?id=eq.${okIds[0]}&select=id`, { token: admin.token })
    ).json?.length;
    const del = await rest("DELETE", `orders?id=eq.${okIds[0]}`, {
      token: mintServiceRole(),
    });
    check(
      "R6: el dueño no borra pedidos por la API; con service_role, borrar un pedido activo devuelve su stock",
      ownerDel.status >= 400 &&
        ownerLeft === 1 &&
        del.status === 204 &&
        (await stock()) === 8,
      `dueño ${ownerDel.status}/${ownerLeft} · service ${del.status} · stock=${await stock()}`
    );
    const ev = await rest(
      "GET",
      `order_events?order_id=eq.${okIds[0]}&select=event,from_status,to_status&order=id`,
      { token: admin.token }
    );
    const evs = (ev.json || []).map((e) => e.event);
    check(
      "pista de auditoría completa incl. eliminado",
      evs.includes("creado") && evs.includes("estado") && evs.includes("eliminado"),
      evs.join(" → ")
    );
    const delNote = await rest(
      "GET",
      `order_events?order_id=eq.${okIds[0]}&event=eq.eliminado&select=note`,
      { token: admin.token }
    );
    check(
      "el evento «eliminado» no guarda el nombre del cliente (H11a)",
      typeof delNote.json?.[0]?.note === "string" &&
        !delNote.json[0].note.includes(TAG) &&
        /^total /.test(delNote.json[0].note),
      JSON.stringify(delNote.json?.[0])
    );
    // 3.3: el cobro va por confirm_payment; el PATCH del cobro (con una fecha
    // inventada) lo rechaza la base, también al dueño.
    const fakePaid = await rest("PATCH", `orders?id=eq.${okIds[1]}`, {
      token: admin.token,
      body: { payment_status: "pagada", paid_at: "2016-01-01T00:00:00Z" },
      prefer: "return=representation",
    });
    const paidRpc = await charge(okIds[1], admin.token);
    const paidRow = (
      await rest("GET", `orders?id=eq.${okIds[1]}&select=paid_at,payment_status`, {
        token: admin.token,
      })
    ).json?.[0];
    const paidAt = Date.parse(paidRow?.paid_at ?? "");
    check(
      "paid_at lo fija la base al cobrar con confirm_payment; el PATCH del cobro (también del dueño) da 403",
      fakePaid.status === 403 &&
        paidRpc.json?.ok === true &&
        paidRow?.payment_status === "pagada" &&
        Math.abs(paidAt - Date.now()) < 5 * 60e3,
      `PATCH ${fakePaid.status} · ${paidRpc.json?.error ?? "ok"} · ${paidRow?.paid_at}`
    );
    const dupRecipe = await rpc(
      "set_recipe",
      {
        p_menu_item_id: rack.id,
        p_target_batch: 10,
        p_rows: [
          { inventory_item_id: inv.id, quantity_needed: 1 },
          { inventory_item_id: inv.id, quantity_needed: 2 },
        ],
      },
      admin.token
    );
    check(
      "set_recipe rechaza un ingrediente repetido con invalid_input",
      dupRecipe.json?.ok === false && dupRecipe.json?.error === "invalid_input",
      JSON.stringify(dupRecipe.json)
    );
  }

  section("7b. LOPDP: consentimiento, alergias y política de conservación");
  const normal = { menu_item_id: oveja.id, variant_label: "Normal", quantity: 1 };
  const oAl = await rpc("create_order", {
    p_order: {
      customer_name: TAG + " alergia",
      order_type: "para_llevar",
      ...(await transfer()),
      consent_version: CONSENT,
      allergy_notes: "maní",
      health_consent: true,
    },
    p_items: [normal],
  });
  const oAlRow = await rest(
    "GET",
    `orders?id=eq.${oAl.json?.order_id}&select=consent_version,consent_at,allergy_notes,health_consent_at`,
    { token: admin.token }
  );
  check(
    "el pedido guarda consentimiento y alergia solo con autorización",
    oAlRow.json?.[0]?.consent_version === CONSENT &&
      !!oAlRow.json?.[0]?.consent_at &&
      oAlRow.json?.[0]?.allergy_notes === "maní" &&
      !!oAlRow.json?.[0]?.health_consent_at,
    JSON.stringify(oAlRow.json?.[0])
  );
  const anonDenied = await rpc("anonymize_old_orders", {});
  check(
    "anonymize_old_orders no la ejecuta el público",
    anonDenied.status >= 400 ||
      (anonDenied.json?.ok === false && anonDenied.json?.error === "forbidden"),
    `HTTP ${anonDenied.status}`
  );
  if (!IS_LOCAL) {
    console.log("  (conservación omitida: solo se ejercita contra un Supabase local)");
  } else {
    // Pedido abandonado: nadie lo cerró en 10 días → la retención lo cancela (DR39).
    // Revisión de P4 (20261016046000): sin comprobante (una transferencia con
    // comprobante ya pagó y no se cancela sola) y viejo también en su último
    // cambio de estado (desde ahí cuenta un reactivado).
    const oAb = await rpc("create_order", {
      p_order: {
        customer_name: TAG + " abandonado",
        order_type: "para_llevar",
        // Tarjeta en el local: sin comprobante (el efectivo al retirar puede
        // estar apagado en Configuración → Pagos).
        payment_method: "tarjeta",
        consent_version: CONSENT,
      },
      p_items: [normal],
    });
    const tenDaysAgo = new Date(Date.now() - 10 * 24 * 3600 * 1000).toISOString();
    // D51: por la API ni el dueño mueve fechas; se mueven «a mano» con
    // service_role y el sub del dueño (su excepción de state_changed_at).
    await rest("PATCH", `orders?id=eq.${oAb.json?.order_id}`, {
      token: mintServiceRole(admin.uid),
      body: { created_at: tenDaysAgo, state_changed_at: tenDaysAgo },
    });
    // Pedido "viejo": entregado hace 100 días, con todo el contacto que la
    // retención debe retirar (pruebas-7: también notas, referencia,
    // autorización de salud y notas por ítem).
    const oOld = await rpc("create_order", {
      p_order: {
        customer_name: TAG + " viejo",
        customer_phone: "0999999999",
        order_type: "domicilio",
        ...(await transfer()),
        address: "Calle de prueba 123",
        delivery_reference: "Portón verde",
        notes: "Tocar el timbre",
        consent_version: CONSENT,
        allergy_notes: "lácteos",
        health_consent: true,
      },
      p_items: [{ ...normal, notes: "sin cebolla" }],
    });
    const oldId = oOld.json?.order_id;
    // Facturas: a los 90 días se retira el contacto pero la facturación se
    // conserva 7 años; a los 8 años se retira también la facturación.
    const mkFactura = async (suffix) =>
      rpc("create_order", {
        p_order: {
          customer_name: `${TAG} ${suffix}`,
          customer_phone: "0999999998",
          order_type: "para_llevar",
          ...(await transfer()),
          consent_version: CONSENT,
          billing_type: "factura",
          billing_name: `${TAG} ${suffix}`,
          billing_id: syntheticCedula(),
          billing_email: "factura@example.com",
          billing_address: "Av. de prueba 456",
        },
        p_items: [normal],
      });
    const fac100Id = (await mkFactura("factura 100d")).json?.order_id;
    const fac8yId = (await mkFactura("factura 8a")).json?.order_id;
    const daysAgo = (n) => new Date(Date.now() - n * 24 * 3600 * 1000).toISOString();
    for (const [id, days] of [
      [oldId, 100],
      [fac100Id, 100],
      [fac8yId, 8 * 366],
    ]) {
      // D51: la fecha, con service_role (por la API solo cambia el estado). D52
      // (F-263): «Entregado» también, porque por la API un pedido en «Nueva» ya
      // no salta a «Entregado» (la cocina avanza un paso a la vez); antes iba en
      // un PATCH aparte con la sesión del dueño.
      await rest("PATCH", `orders?id=eq.${id}`, {
        token: mintServiceRole(),
        body: { status: "entregado", created_at: daysAgo(days) },
      });
    }
    const anonBad = await rpc(
      "anonymize_old_orders",
      { p_contact_days: 10, p_billing_years: 7 },
      admin.token
    );
    check(
      "anonymize_old_orders rechaza plazos menores al mínimo (invalid_input) sin tocar nada",
      anonBad.json?.ok === false && anonBad.json?.error === "invalid_input",
      JSON.stringify(anonBad.json)
    );
    const anonRun = await rpc("anonymize_old_orders", {}, admin.token);
    check(
      "anonymize_old_orders (admin) retira el contacto de los pedidos cerrados antiguos",
      anonRun.json?.ok === true && anonRun.json.contact_anonymized >= 3,
      JSON.stringify(anonRun.json)
    );
    const abRow = (
      await rest("GET", `orders?id=eq.${oAb.json?.order_id}&select=status`, {
        token: admin.token,
      })
    ).json?.[0];
    check(
      "un pedido abandonado 10 días queda cancelado por la retención (DR39)",
      anonRun.json?.abandoned_cancelled >= 1 && abRow?.status === "cancelada",
      // Si el pedido ni se creó (p. ej., la tarjeta en el local apagada), se
      // ve aquí y no solo «undefined».
      `${oAb.json?.order_id ? "creado" : `sin crear: ${oAb.text}`} / ${JSON.stringify(abRow)}`
    );
    const OLD_COLS =
      "customer_name,customer_phone,address,delivery_reference,notes,allergy_notes,health_consent_at,anonymized_at,total,billing_name,billing_id,billing_email,billing_address";
    const rowOf = async (id) =>
      (await rest("GET", `orders?id=eq.${id}&select=${OLD_COLS}`, { token: admin.token }))
        .json?.[0];
    const oldRow = await rowOf(oldId);
    const oldEvents = (
      await rest("GET", `order_events?order_id=eq.${oldId}&select=event`, {
        token: admin.token,
      })
    ).json;
    const oldItems =
      (
        await rest("GET", `order_items?order_id=eq.${oldId}&select=notes`, {
          token: admin.token,
        })
      ).json ?? [];
    check(
      "el pedido antiguo queda sin nombre, teléfono, dirección, referencia, notas, alergia ni autorización; conserva monto y rastro",
      oldRow?.customer_name === "Cliente" &&
        oldRow?.customer_phone === null &&
        oldRow?.address === null &&
        oldRow?.delivery_reference === null &&
        oldRow?.notes === null &&
        oldRow?.allergy_notes === null &&
        oldRow?.health_consent_at === null &&
        !!oldRow?.anonymized_at &&
        Number(oldRow?.total) > 0 &&
        oldItems.length === 1 &&
        oldItems[0].notes === null &&
        (oldEvents || []).some((e) => e.event === "anonimizado"),
      JSON.stringify(oldRow)
    );
    const fac100 = await rowOf(fac100Id);
    check(
      "la factura de 100 días pierde el contacto pero conserva nombre y datos de facturación (7 años)",
      fac100?.customer_phone === null &&
        !!fac100?.anonymized_at &&
        fac100?.customer_name === `${TAG} factura 100d` &&
        !!fac100?.billing_name &&
        !!fac100?.billing_id &&
        fac100?.billing_email === "factura@example.com" &&
        !!fac100?.billing_address,
      JSON.stringify(fac100)
    );
    const fac8y = await rowOf(fac8yId);
    check(
      "la factura de 8 años queda también sin nombre ni datos de facturación",
      anonRun.json?.billing_anonymized >= 1 &&
        fac8y?.customer_name === "Cliente" &&
        fac8y?.billing_name === null &&
        fac8y?.billing_id === null &&
        fac8y?.billing_email === null &&
        fac8y?.billing_address === null,
      JSON.stringify(fac8y)
    );
    // H08: cada corrida deja su fila en retention_runs (origen manual aquí).
    const runs = await rest(
      "GET",
      "retention_runs?select=source,ok,contact_anonymized,billing_anonymized,receipts_queued,finished_at&order=started_at.desc&limit=5",
      { token: admin.token }
    );
    const manualRun = (runs.json ?? []).find((r) => r.source === "manual");
    check(
      "la corrida manual quedó registrada en retention_runs con sus conteos",
      !!manualRun &&
        manualRun.ok === true &&
        !!manualRun.finished_at &&
        manualRun.contact_anonymized === anonRun.json?.contact_anonymized &&
        manualRun.billing_anonymized === anonRun.json?.billing_anonymized,
      JSON.stringify(manualRun)
    );
    if (process.env.CI) {
      const cronRun = (runs.json ?? []).find((r) => r.source === "cron");
      check(
        "la corrida del job (lanzada como postgres en la CI) quedó registrada y en verde",
        !!cronRun && cronRun.ok === true,
        JSON.stringify(cronRun)
      );
    }
    const status = await rpc("get_retention_status", {}, admin.token);
    check(
      "get_retention_status devuelve la última corrida, la cola y el job mensual",
      status.json?.ok === true &&
        status.json.last_run?.source === "manual" &&
        typeof status.json.queued_receipts === "number" &&
        status.json.job?.schedule === "0 8 1 * *" &&
        status.json.job?.active === true,
      JSON.stringify(status.json).slice(0, 160)
    );
    const anonAgain = await rpc("anonymize_old_orders", {}, admin.token);
    check(
      "una segunda corrida no cambia nada (idempotente)",
      anonAgain.json?.ok === true &&
        anonAgain.json.abandoned_cancelled === 0 &&
        anonAgain.json.contact_anonymized === 0 &&
        anonAgain.json.billing_anonymized === 0,
      JSON.stringify(anonAgain.json)
    );
    const fresh = (
      await rest("GET", `orders?id=eq.${oAl.json?.order_id}&select=allergy_notes`, {
        token: admin.token,
      })
    ).json?.[0];
    check(
      "el pedido reciente conserva su alergia (todavía dentro del plazo)",
      fresh?.allergy_notes === "maní"
    );
    for (const id of [oldId, fac100Id, fac8yId])
      await rest("DELETE", `orders?id=eq.${id}`, { token: mintServiceRole() });
  }

  section("7c. Compras: hogar, borrado con stock y daily_points (H05)");
  const todayEC = new Date().toLocaleDateString("en-CA", {
    timeZone: "America/Guayaquil",
  });
  const stockOf = async () =>
    Number(
      (
        await rest("GET", `inventory_items?id=eq.${inv.id}&select=quantity`, {
          token: admin.token,
        })
      ).json?.[0]?.quantity
    );
  const purchasesToday = async () =>
    Number(
      (await rpc("daily_points", { p_from: todayEC, p_to: todayEC }, admin.token))
        .json?.[0]?.purchases ?? 0
    );
  await rpc(
    "adjust_stock",
    { p: { id: inv.id, quantity: 5, reason: "verify:schema" } },
    admin.token
  );
  const basePurchases = await purchasesToday();

  const buyRest = await rpc(
    "register_purchase",
    {
      p: {
        item_name: `${TAG} compra`,
        inventory_item_id: inv.id,
        quantity: 3,
        unit: "unidad",
        unit_price: 2,
        scope: "restaurante",
      },
      p_apply_stock: true,
    },
    admin.token
  );
  check(
    "compra del restaurante suma al stock y a daily_points",
    buyRest.json?.ok === true &&
      (await stockOf()) === 8 &&
      (await purchasesToday()) === basePurchases + 6,
    `stock=${await stockOf()} compras=${await purchasesToday()}`
  );
  const delRest = await rpc(
    "void_purchase",
    { p_purchase_id: buyRest.json?.purchase_id, p_reason: "verify:schema" },
    admin.token
  );
  check(
    "void_purchase devuelve el stock que sumó la compra y la saca de daily_points (R6b-2)",
    delRest.json?.ok === true &&
      delRest.json?.stock_adjusted === true &&
      (await stockOf()) === 5 &&
      (await purchasesToday()) === basePurchases,
    `stock=${await stockOf()} ${delRest.json?.message ?? delRest.text.slice(0, 80)}`
  );

  const buyHome = await rpc(
    "register_purchase",
    {
      p: {
        item_name: `${TAG} hogar`,
        inventory_item_id: inv.id,
        quantity: 2,
        unit: "unidad",
        unit_price: 5,
        scope: "hogar",
      },
      p_apply_stock: true,
    },
    admin.token
  );
  const homeRow = (
    await rest(
      "GET",
      `purchases?id=eq.${buyHome.json?.purchase_id}&select=scope,stock_applied,inventory_item_id`,
      { token: admin.token }
    )
  ).json?.[0];
  check(
    "compra del hogar: no toca el stock ni daily_points",
    buyHome.json?.ok === true &&
      homeRow?.scope === "hogar" &&
      homeRow?.stock_applied === false &&
      homeRow?.inventory_item_id === null &&
      (await stockOf()) === 5 &&
      (await purchasesToday()) === basePurchases,
    `stock=${await stockOf()} fila=${JSON.stringify(homeRow)}`
  );
  // D89 (F-317, F-318): por la API, la fecha va del mes en curso o de 7 días
  // atrás a hoy (la bandera de mantenimiento ojo.purchase_backfill no vale
  // para el authenticator) y, ligada a un insumo, la compra va en su unidad.
  const oldBuy = await rpc(
    "register_purchase",
    {
      p: {
        item_name: `${TAG} compra vieja`,
        quantity: 1,
        unit: "unidad",
        unit_price: 1,
        scope: "restaurante",
        purchased_at: "2025-06-02T12:00:00-05:00",
      },
      p_apply_stock: false,
    },
    admin.token
  );
  check(
    "una compra de hace más de un año no entra por la API (D89, F-317)",
    oldBuy.json?.ok === false && oldBuy.json?.error === "invalid_date",
    JSON.stringify(oldBuy.json)
  );
  const otherUnit = await rpc(
    "register_purchase",
    {
      p: {
        // El Rack de cordero se lleva en «unidad» (supabase/seed.sql).
        item_name: `${TAG} compra en botellas`,
        inventory_item_id: inv.id,
        quantity: 1,
        unit: "botella",
        unit_price: 1,
        scope: "restaurante",
      },
      p_apply_stock: true,
    },
    admin.token
  );
  check(
    "una compra en otra unidad que la del insumo no entra ni suma (D89, F-318)",
    otherUnit.json?.ok === false &&
      otherUnit.json?.error === "invalid_unit" &&
      (await stockOf()) === 5,
    `stock=${await stockOf()} ${JSON.stringify(otherUnit.json)}`
  );
  // F-330 (b): un gasto en 0 tampoco entra por la API (CHECK amount > 0).
  const zeroName = `${TAG} gasto en cero`;
  const zeroExpense = await rest("POST", "expenses", {
    token: admin.token,
    body: {
      scope: "restaurante",
      name: zeroName,
      amount: 0,
      frequency: "mensual",
      start_date: todayEC,
    },
  });
  check(
    "un gasto en 0 no entra por la API (F-330)",
    zeroExpense.status === 400 && zeroExpense.json?.code === "23514",
    `HTTP ${zeroExpense.status} ${zeroExpense.json?.code ?? ""}`
  );
  if (zeroExpense.status < 300 && mintServiceRole()) {
    // Si entró (sin la migración), se borra por su nombre (regla B13).
    await rest("DELETE", `expenses?name=eq.${encodeURIComponent(zeroName)}`, {
      token: mintServiceRole(),
    });
  }
  const homeTotals = await rpc(
    "household_purchase_totals",
    { p_from: todayEC, p_to: todayEC },
    admin.token
  );
  check(
    "household_purchase_totals cuenta la compra del hogar",
    Number(homeTotals.json?.[0]?.total ?? 0) >= 10,
    JSON.stringify(homeTotals.json)
  );
  const anonDel = await rpc("void_purchase", {
    p_purchase_id: buyHome.json?.purchase_id,
    p_reason: "verify:schema",
  });
  check(
    "anon NO puede anular compras",
    anonDel.status >= 400 || anonDel.json?.ok === false,
    `HTTP ${anonDel.status}`
  );
  const anonTotals = await rpc("household_purchase_totals", {
    p_from: todayEC,
    p_to: todayEC,
  });
  check(
    "anon NO lee las compras del hogar",
    anonTotals.status >= 400 ||
      (Array.isArray(anonTotals.json) && anonTotals.json.length === 0),
    `HTTP ${anonTotals.status}`
  );
  const delHome = await rpc(
    "void_purchase",
    { p_purchase_id: buyHome.json?.purchase_id, p_reason: "verify:schema" },
    admin.token
  );
  check(
    "anular una compra del hogar no toca el inventario",
    delHome.json?.ok === true &&
      delHome.json?.stock_adjusted === false &&
      (await stockOf()) === 5,
    `stock=${await stockOf()}`
  );
  // R6b-2: anuladas no se borran por la API; la limpieza va con service_role.
  for (const id of [buyRest.json?.purchase_id, buyHome.json?.purchase_id].filter(Boolean))
    await rest("DELETE", `purchases?id=eq.${id}`, { token: mintServiceRole() });

  section("7d. Fotos de la carta: bucket menu-images (H05b)");
  const imgPath = `platos/${crypto.randomUUID()}.png`;
  const imgUrl = `${U}/storage/v1/object/menu-images/${imgPath}`;
  const imgPublic = `${U}/storage/v1/object/public/menu-images/${imgPath}`;
  const imgAnonUp = await fetch(imgUrl, {
    method: "POST",
    headers: { apikey: K, "Content-Type": "image/png" },
    body: png,
  });
  check(
    "anon NO puede subir fotos de la carta",
    imgAnonUp.status >= 400,
    `HTTP ${imgAnonUp.status}`
  );
  const imgAdminUp = await fetch(imgUrl, {
    method: "POST",
    headers: { ...headers(admin.token), "Content-Type": "image/png" },
    body: png,
  });
  check(
    "admin sube una foto con la ruta correcta",
    imgAdminUp.status === 200,
    `HTTP ${imgAdminUp.status}`
  );
  const imgBadUp = await fetch(
    `${U}/storage/v1/object/menu-images/otra-carpeta/foto.png`,
    {
      method: "POST",
      headers: { ...headers(admin.token), "Content-Type": "image/png" },
      body: png,
    }
  );
  check(
    "ni el admin sube fuera del patrón de ruta",
    imgBadUp.status >= 400,
    `HTTP ${imgBadUp.status}`
  );
  const imgRead = await fetch(imgPublic);
  check(
    "cualquiera lee la foto por su URL pública",
    imgRead.status === 200,
    `HTTP ${imgRead.status}`
  );
  await fetch(`${U}/storage/v1/object/menu-images`, {
    method: "DELETE",
    headers: headers(),
    body: JSON.stringify({ prefixes: [imgPath] }),
  });
  check(
    "anon NO puede borrar fotos de la carta",
    (await fetch(imgPublic)).status === 200,
    "la foto sigue publicada"
  );
  const longUrl = "https://x.example/" + "a".repeat(500);
  const tooLong = await rest("PATCH", `inventory_items?id=eq.${inv.id}`, {
    token: admin.token,
    body: { image_url: longUrl },
  });
  check(
    "la URL de la foto de un ingrediente tiene tope de 500",
    tooLong.status >= 400,
    `HTTP ${tooLong.status}`
  );
  await fetch(`${U}/storage/v1/object/menu-images`, {
    method: "DELETE",
    headers: headers(admin.token),
    body: JSON.stringify({ prefixes: [imgPath] }),
  });
  check(
    "el admin borra la foto y deja de publicarse",
    (await fetch(imgPublic)).status >= 400,
    "borrada"
  );

  section("7e. Configuración del negocio (H07)");
  const bp = await rpc("get_public_business_profile", {});
  check(
    "anon lee el perfil público del negocio por RPC, sin columnas internas",
    bp.status === 200 &&
      typeof bp.json?.trade_name === "string" &&
      Array.isArray(bp.json?.phones) &&
      bp.json.phones.length >= 1 &&
      Array.isArray(bp.json?.hours) &&
      bp.json.hours.length === 7 &&
      typeof bp.json?.retention?.contact_days === "number" &&
      !("updated_at" in bp.json) &&
      !("tenant_id" in bp.json),
    JSON.stringify(bp.json).slice(0, 120)
  );
  for (const t of [
    "tenants",
    "business_profile",
    "business_hours",
    // D125: la decisión de cada feriado, solo el administrador.
    "business_hours_exceptions",
    "retention_runs",
  ]) {
    const r = await rest("GET", `${t}?select=*&limit=1`);
    check(`anon NO lee ${t}`, noRows(r), `HTTP ${r.status}`);
  }
  const tid = await rpc("current_tenant_id", {});
  check(
    "anon ejecuta current_tenant_id() (la usan DEFAULT y policies) y recibe un uuid",
    tid.status === 200 && /^[0-9a-f-]{36}$/.test(String(tid.json)),
    String(tid.json)
  );
  const profileRow = (
    await rest("GET", "business_profile?select=*", { token: admin.token })
  ).json?.[0];
  const hoursRows =
    (
      await rest(
        "GET",
        "business_hours?select=weekday,opens_at,closes_at,closed&order=weekday",
        {
          token: admin.token,
        }
      )
    ).json ?? [];
  check(
    "admin lee la fila del negocio y su horario",
    !!profileRow && hoursRows.length === 7
  );
  if (profileRow) {
    const base = businessPayload(profileRow, hoursRows);
    const rejects = [
      ["teléfono con letras", { ...base, phones: ["abc"] }],
      // El RUC se valida por formato (docs/22 §2.4): 13 dígitos y establecimiento ≠ 000.
      ["RUC con establecimiento 000", { ...base, ruc: "1234567890000" }],
      ["horario con seis días", { ...base, hours: base.hours.slice(0, 6) }],
      [
        "hora sin formato HH:MM",
        { ...base, hours: base.hours.map((h) => ({ ...h, opens: "9am" })) },
      ],
      ["correo de privacidad inválido", { ...base, privacy_email: "hola@" }],
      ["red sin https", { ...base, facebook_url: "http://facebook.com/x" }],
      ["latitud sin longitud", { ...base, lat: "-0.1", lng: "" }],
    ];
    for (const [nombre, payload] of rejects) {
      const r = await rpc("update_business_profile", { p: payload }, admin.token);
      check(
        `update_business_profile rechaza ${nombre} (invalid_input)`,
        r.json?.ok === false && r.json?.error === "invalid_input",
        JSON.stringify(r.json).slice(0, 100)
      );
    }
    if (CAN_TOUCH_SHARED) {
      origBusiness = base;
      const changed = await rpc(
        "update_business_profile",
        { p: { ...base, phones: ["0999000111", ...base.phones.slice(1)] } },
        admin.token
      );
      const bp2 = await rpc("get_public_business_profile", {});
      check(
        "el admin cambia el teléfono y la RPC pública lo devuelve",
        changed.json?.ok === true && bp2.json?.phones?.[0] === "0999000111",
        JSON.stringify(bp2.json?.phones)
      );
      const restored = await rpc("update_business_profile", { p: base }, admin.token);
      const bp3 = await rpc("get_public_business_profile", {});
      check(
        "y vuelve al original (horario incluido)",
        restored.json?.ok === true &&
          JSON.stringify(bp3.json?.phones) === JSON.stringify(bp.json?.phones) &&
          JSON.stringify(bp3.json?.hours) === JSON.stringify(bp.json?.hours),
        JSON.stringify(bp3.json?.phones)
      );
      if (restored.json?.ok === true) origBusiness = null;
    }
  }
  const badPay = await rpc(
    "update_payment_settings",
    {
      p: {
        bank: "Banco",
        account_type: "ahorros",
        account_number: "12",
        holder_name: "x",
      },
    },
    admin.token
  );
  check(
    "update_payment_settings rechaza un número de cuenta de 2 dígitos",
    badPay.json?.ok === false && badPay.json?.error === "invalid_input",
    JSON.stringify(badPay.json)
  );
  const badVersion = await rpc(
    "set_app_setting",
    { p_key: "privacy_version", p_value: "no-es-fecha" },
    admin.token
  );
  const badKey = await rpc(
    "set_app_setting",
    { p_key: "clave_rara", p_value: 1 },
    admin.token
  );
  const badDays = await rpc(
    "set_app_setting",
    { p_key: "contact_retention_days", p_value: 5 },
    admin.token
  );
  check(
    "set_app_setting valida la clave y el valor (fecha mal formada, clave desconocida, plazo bajo el mínimo)",
    badVersion.json?.error === "invalid_input" &&
      badKey.json?.error === "invalid_input" &&
      badDays.json?.error === "invalid_input",
    [badVersion.json?.error, badKey.json?.error, badDays.json?.error].join(",")
  );
  const privacyStill = await rest(
    "GET",
    "app_settings?key=eq.privacy_version&select=value",
    {
      token: admin.token,
    }
  );
  check(
    "privacy_version sigue intacta tras el rechazo",
    privacyStill.json?.[0]?.value === CONSENT
  );

  section("7f. MFA del admin: is_admin() exige aal2 con el interruptor encendido (H09)");
  // Sesiones simuladas: solo contra el Supabase local, cuyo secreto JWT
  // publica `supabase status`. Firmar un token con `aal` permite probar la
  // exigencia sin registrar un factor real (lo hace la e2e mfa.spec.ts).
  const jwtSecret = env("SUPABASE_JWT_SECRET");
  if (!IS_LOCAL || !jwtSecret) {
    console.log("  (omitido: hace falta SUPABASE_JWT_SECRET y el Supabase local)");
  } else {
    const b64 = (o) => Buffer.from(JSON.stringify(o)).toString("base64url");
    const mint = (aal) => {
      const now = Math.floor(Date.now() / 1000);
      const head = b64({ alg: "HS256", typ: "JWT" });
      const body = b64({
        sub: admin.uid,
        role: "authenticated",
        aud: "authenticated",
        aal,
        amr: [{ method: aal === "aal2" ? "totp" : "password", timestamp: now }],
        iss: `${U}/auth/v1`,
        iat: now,
        exp: now + 600,
      });
      const sig = createHmac("sha256", jwtSecret)
        .update(`${head}.${body}`)
        .digest("base64url");
      return `${head}.${body}.${sig}`;
    };
    const aal1 = mint("aal1");
    const aal2 = mint("aal2");
    mintAal2 = aal2;
    const who = await rest("GET", "profiles?select=role", { token: aal2 });
    check(
      "una sesión simulada firmada con el secreto local vale como el admin",
      who.status === 200 && who.json?.some((r) => r.role === "admin"),
      `HTTP ${who.status} ${JSON.stringify(who.json)}`
    );
    const badFlag = await rpc(
      "set_app_setting",
      { p_key: "admin_mfa_required", p_value: "si" },
      aal2
    );
    check(
      "admin_mfa_required solo acepta true o false",
      badFlag.json?.ok === false && badFlag.json?.error === "invalid_input",
      JSON.stringify(badFlag.json)
    );
    const on = await rpc(
      "set_app_setting",
      { p_key: "admin_mfa_required", p_value: true },
      aal2
    );
    mfaSwitchedOn = on.json?.ok === true;
    check("la sesión aal2 enciende la exigencia", mfaSwitchedOn, JSON.stringify(on.json));
    // Se mira una tabla que solo lee el admin (inventory_items, sembrada):
    // orders también deja ver los pedidos propios, y el admin de la CI crea
    // alguno en las secciones anteriores.
    const stockAal1 = await rest("GET", "inventory_items?select=id&limit=1", {
      token: aal1,
    });
    const settingAal1 = await rpc(
      "set_app_setting",
      { p_key: "admin_mfa_required", p_value: false },
      aal1
    );
    const headersAal1 = await rpc("request_ip_headers", {}, aal1);
    check(
      "con la exigencia encendida, aal1 no es admin: RLS devuelve vacío y las RPC responden forbidden",
      stockAal1.status === 200 &&
        Array.isArray(stockAal1.json) &&
        stockAal1.json.length === 0 &&
        settingAal1.json?.error === "forbidden" &&
        headersAal1.json?.error === "forbidden",
      `inventory=${stockAal1.json?.length} setting=${settingAal1.json?.error} headers=${headersAal1.json?.error}`
    );
    const stockAal2 = await rest("GET", "inventory_items?select=id&limit=1", {
      token: aal2,
    });
    check(
      "la misma tabla sí se ve con aal2 (la prueba anterior no pasa por estar vacía)",
      stockAal2.status === 200 &&
        Array.isArray(stockAal2.json) &&
        stockAal2.json.length === 1,
      `HTTP ${stockAal2.status} n=${stockAal2.json?.length}`
    );
    const realAdmin = await rpc("request_ip_headers", {}, admin.token);
    check(
      "la sesión real del admin (solo contraseña) también queda fuera mientras esté encendida",
      realAdmin.json?.error === "forbidden",
      JSON.stringify(realAdmin.json).slice(0, 80)
    );
    const flagAal2 = await rest(
      "GET",
      "app_settings?key=eq.admin_mfa_required&select=value",
      {
        token: aal2,
      }
    );
    check(
      "con aal2 todo funciona (lee app_settings y ve el interruptor encendido)",
      flagAal2.status === 200 && flagAal2.json?.[0]?.value === true,
      JSON.stringify(flagAal2.json)
    );
    // D56 (20261029180000): apagarla pide la reautenticación fuerte, que esta
    // sesión firmada no tiene (no está en auth.sessions): aunque traiga el
    // motivo, la base responde reauth_required y la exigencia sigue encendida.
    const weakOff = await rpc(
      "set_app_setting",
      { p_key: "admin_mfa_required", p_value: false, p_reason: "verify:schema" },
      aal2
    );
    const stillOn = await rest(
      "GET",
      "app_settings?key=eq.admin_mfa_required&select=value",
      { token: aal2 }
    );
    check(
      "apagar la exigencia sin la reautenticación fuerte responde reauth_required y sigue encendida (D56)",
      weakOff.json?.error === "reauth_required" && stillOn.json?.[0]?.value === true,
      `${JSON.stringify(weakOff.json)} · ${JSON.stringify(stillOn.json)}`
    );
    // La suite la apaga con service_role, como el procedimiento de docs/08.
    const off = await switchOffAsService("admin_mfa_required");
    const offOk = off !== null && off.status >= 200 && off.status < 300;
    if (offOk) mfaSwitchedOn = false;
    const realAgain = await rpc("request_ip_headers", {}, admin.token);
    check(
      "apagada la exigencia, la sesión real del admin vuelve a funcionar",
      offOk && realAgain.json?.ok === true,
      `HTTP ${off?.status} / ${realAgain.json?.ok}`
    );
  }

  section("8b. Interruptores por módulo y comprobantes privados (H14)");
  {
    const before = await rpc("get_module_switches", {});
    const on = await rpc(
      "set_module_switch",
      { p_key: "module_mapa", p_enabled: true },
      admin.token
    );
    const after = await rpc("get_module_switches", {});
    const off = await rpc(
      "set_module_switch",
      { p_key: "module_mapa", p_enabled: false },
      admin.token
    );
    check(
      "los interruptores nacen apagados, el admin enciende module_mapa y la web lo ve; luego se apaga",
      before.json?.ok === true &&
        before.json?.data?.module_mapa === false &&
        on.json?.ok === true &&
        after.json?.data?.module_mapa === true &&
        off.json?.ok === true,
      `${JSON.stringify(before.json?.data)} → ${JSON.stringify(after.json?.data)}`
    );
    const bad = await rpc(
      "set_module_switch",
      { p_key: "module_hack", p_enabled: true },
      admin.token
    );
    const direct = await rest("PATCH", "module_switches?key=eq.module_mapa", {
      token: admin.token,
      body: { enabled: true },
    });
    const directRead = await rest(
      "GET",
      "module_switches?select=key,enabled&key=eq.module_mapa",
      {
        token: admin.token,
      }
    );
    check(
      "un módulo desconocido se rechaza; el UPDATE directo por REST no cambia nada",
      bad.json?.error === "invalid_input" &&
        (direct.status >= 400 || directRead.json?.[0]?.enabled === false),
      `${bad.json?.error} / PATCH ${direct.status} / enabled=${directRead.json?.[0]?.enabled}`
    );
    // Bucket privado: la URL pública de un comprobante ya no abre.
    const probe = await fetch(
      `${U}/storage/v1/object/public/payment-receipts/2026-01-01/00000000.png`
    );
    check(
      "el bucket de comprobantes es privado: la URL pública responde 4xx",
      probe.status >= 400 && probe.status < 500,
      `HTTP ${probe.status}`
    );
  }

  section("8c. Ubicación de entrega (H15a): zonas, create_order y conservación");
  {
    const switches = await rpc("get_module_switches", {});
    const mapaBefore = switches.json?.data?.module_mapa === true;
    const offZone = mapaBefore
      ? null
      : await rpc("delivery_zone_for", { p_lat: -0.1855, p_lng: -78.4853 });
    const created = [];
    const deliveryOrder = async (location, extra = {}) =>
      rpc("create_order", {
        p_order: {
          customer_name: `${TAG} entrega`,
          customer_phone: "0999999997",
          order_type: "domicilio",
          ...(await transfer()),
          address: "Av. de prueba 789",
          consent_version: CONSENT,
          ...(location ? { location } : {}),
          ...extra,
        },
        p_items: [normal],
      });
    try {
      if (offZone) {
        const offOrder = await deliveryOrder({ lat: -0.1855, lng: -78.4853 });
        if (offOrder.json?.order_id) created.push(offOrder.json.order_id);
        const offRow = await rest(
          "GET",
          `order_delivery?order_id=eq.${offOrder.json?.order_id}&select=order_id`,
          { token: admin.token }
        );
        check(
          "con module_mapa apagado, el mapa responde module_disabled y create_order ignora la ubicación",
          offZone.json?.error === "module_disabled" &&
            offOrder.json?.ok === true &&
            (offRow.json ?? []).length === 0,
          `${offZone.json?.error} / ${offOrder.json?.error ?? "ok"} / filas ${offRow.json?.length}`
        );
      }
      await rpc(
        "set_module_switch",
        { p_key: "module_mapa", p_enabled: true },
        admin.token
      );
      const known = [
        [-0.1855, -78.4853, "Iñaquito"],
        [-0.2201, -78.5123, "Centro Histórico"],
        [-0.2006, -78.4318, "Cumbayá"],
        [-0.0022, -78.4558, "San Antonio de Pichincha"],
        [-0.2983, -78.5559, "Quitumbe"],
      ];
      const zones = [];
      for (const [lat, lng] of known) {
        zones.push(
          (await rpc("delivery_zone_for", { p_lat: lat, p_lng: lng })).json?.zone
        );
      }
      check(
        "la zona sale bien para 5 lugares conocidos de Quito",
        zones.every((z, i) => z === known[i][2]),
        zones.join(" | ")
      );
      const outside = await Promise.all(
        [
          [-2.1894, -79.8891],
          [-0.3326, -78.4482],
        ].map(([lat, lng]) => rpc("delivery_zone_for", { p_lat: lat, p_lng: lng }))
      );
      const outsideOrder = await deliveryOrder({ lat: -2.1894, lng: -79.8891 });
      const badSource = await deliveryOrder({
        lat: -0.18,
        lng: -78.48,
        source: "satelite",
      });
      check(
        "un punto fuera de Quito se rechaza (out_of_coverage) y una ubicación mal formada da invalid_location",
        outside.every((r) => r.json?.error === "out_of_coverage") &&
          outsideOrder.json?.error === "out_of_coverage" &&
          badSource.json?.error === "invalid_location",
        `${outside.map((r) => r.json?.error).join(",")} / ${outsideOrder.json?.error} / ${badSource.json?.error}`
      );
      const onOrder = await deliveryOrder({
        lat: -0.185537,
        lng: -78.485318,
        source: "gps",
        accuracy_m: 12.6,
      });
      if (onOrder.json?.order_id) created.push(onOrder.json.order_id);
      const onRow = (
        await rest(
          "GET",
          `order_delivery?order_id=eq.${onOrder.json?.order_id}&select=lat,lng,source,accuracy_m,cell_id,zone_id`,
          { token: admin.token }
        )
      ).json?.[0];
      check(
        "create_order guarda la entrega con coordenadas redondeadas a 4 decimales, zona y celda",
        onOrder.json?.ok === true &&
          Number(onRow?.lat) === -0.1855 &&
          Number(onRow?.lng) === -78.4853 &&
          onRow?.source === "gps" &&
          onRow?.accuracy_m === 13 &&
          onRow?.cell_id === "-0.185,-78.485" &&
          !!onRow?.zone_id,
        JSON.stringify(onRow)
      );
      const anonRead = await rest("GET", "order_delivery?select=order_id&limit=1");
      const anonZones = await rest("GET", "delivery_zones?select=id&limit=1");
      check(
        "anon no puede leer order_delivery ni delivery_zones",
        (anonRead.status >= 400 || (anonRead.json ?? []).length === 0) &&
          (anonZones.status >= 400 || (anonZones.json ?? []).length === 0),
        `HTTP ${anonRead.status} / ${anonZones.status}`
      );
      if (IS_LOCAL && onOrder.json?.order_id) {
        // Conservación: entregado hace 100 días → anonymize_old_orders borra
        // las coordenadas (trigger) y deja zona y celda.
        const id = onOrder.json.order_id;
        // D51: la fecha, con service_role (por la API solo cambia el estado). D52
        // (F-263): «Entregado» también, porque por la API un domicilio en «Nueva»
        // ya no salta a «Entregado»; antes iba en un PATCH aparte con la sesión
        // del dueño.
        await rest("PATCH", `orders?id=eq.${id}`, {
          token: mintServiceRole(),
          body: {
            status: "entregado",
            created_at: new Date(Date.now() - 100 * 24 * 3600 * 1000).toISOString(),
          },
        });
        await rpc("anonymize_old_orders", {}, admin.token);
        const kept = (
          await rest(
            "GET",
            `order_delivery?order_id=eq.${id}&select=lat,lng,accuracy_m,zone_id,cell_id,coords_cleared_at`,
            { token: admin.token }
          )
        ).json?.[0];
        check(
          "a los 90 días las coordenadas se borran y la zona y la celda se conservan",
          kept?.lat === null &&
            kept?.lng === null &&
            kept?.accuracy_m === null &&
            !!kept?.zone_id &&
            kept?.cell_id === "-0.185,-78.485" &&
            !!kept?.coords_cleared_at,
          JSON.stringify(kept)
        );
      }
    } finally {
      await rpc(
        "set_module_switch",
        { p_key: "module_mapa", p_enabled: mapaBefore },
        admin.token
      );
      for (const id of created)
        await rest("DELETE", `orders?id=eq.${id}`, { token: mintServiceRole() });
    }
  }

  section("8c-bis. Tarifa de envío por distancia (DR22)");
  if (!CAN_TOUCH_SHARED || !profileRow) {
    console.log(
      "  (omitido: cambia el pin del local y los tramos; solo con permiso para tocar lo compartido)"
    );
  } else {
    const saved = (
      await rest(
        "GET",
        "app_settings?key=in.(delivery_fee_tiers,delivery_fee_beyond)&select=key,value",
        { token: admin.token }
      )
    ).json;
    const before = Object.fromEntries((saved ?? []).map((r) => [r.key, r.value]));
    const switches = await rpc("get_module_switches", {});
    const mapaBefore = switches.json?.data?.module_mapa === true;
    const base = businessPayload(profileRow, hoursRows);
    const setting = (key, value) =>
      rpc("set_app_setting", { p_key: key, p_value: value }, admin.token);
    // Pin del local en Iñaquito; cada pedido se marca a una distancia conocida
    // hacia el norte (la base redondea a 4 decimales, ~11 m).
    const STORE = { lat: -0.1855, lng: -78.4853 };
    const METERS_PER_DEGREE = 111_320;
    const at = (m) => ({
      lat: Number((STORE.lat + m / METERS_PER_DEGREE).toFixed(4)),
      lng: STORE.lng,
      source: "pin",
    });
    const created = [];
    // Un teléfono por pedido: el tope de 5 pedidos sin pagar por teléfono
    // (too_many_unpaid) no debe mezclarse con lo que se prueba aquí.
    let phone = 0;
    const feeOrder = async (meters, extra = {}, token) => {
      phone += 1;
      const r = await rpc(
        "create_order",
        {
          p_order: {
            customer_name: `${TAG} tarifa`,
            customer_phone: `09888800${String(phone).padStart(2, "0")}`,
            order_type: "domicilio",
            ...(await transfer()),
            address: "Av. de prueba 321",
            consent_version: CONSENT,
            location: at(meters),
            ...extra,
          },
          p_items: [normal],
        },
        token
      );
      if (r.json?.order_id) created.push(r.json.order_id);
      const row = r.json?.order_id
        ? (
            await rest(
              "GET",
              `orders?id=eq.${r.json.order_id}&select=subtotal,total,delivery_fee,delivery_fee_source`,
              { token: admin.token }
            )
          ).json?.[0]
        : null;
      return { r: r.json, row };
    };
    const charged = (o, fee, source) =>
      o.r?.ok === true &&
      Number(o.row?.delivery_fee) === fee &&
      Number(o.row?.total) === Number(o.row?.subtotal) + fee &&
      Number(o.r?.total) === Number(o.row?.total) &&
      (o.row?.delivery_fee_source ?? null) === source;
    try {
      const bad = await setting("delivery_fee_tiers", [
        { up_to_m: 300, fee: 1 },
        { up_to_m: 100, fee: 0 },
      ]);
      const badFee = await setting("delivery_fee_tiers", [{ up_to_m: 100, fee: 1.555 }]);
      check(
        "los tramos desordenados o con más de dos decimales se rechazan en la base",
        bad.json?.error === "invalid_input" && badFee.json?.error === "invalid_input",
        `${bad.json?.message} / ${badFee.json?.message}`
      );
      await setting("delivery_fee_tiers", [
        { up_to_m: 100, fee: 0 },
        { up_to_m: 300, fee: 1 },
        { up_to_m: 400, fee: 2 },
      ]);
      await setting("delivery_fee_beyond", "whatsapp");
      await rpc("update_business_profile", { p: { ...base, ...STORE } }, admin.token);
      origBusiness = base;
      await rpc(
        "set_module_switch",
        { p_key: "module_mapa", p_enabled: true },
        admin.token
      );

      const quote = await rpc("delivery_zone_for", {
        p_lat: at(250).lat,
        p_lng: STORE.lng,
      });
      check(
        "el mapa del checkout ya trae la tarifa del pin (250 m → $1)",
        quote.json?.ok === true &&
          quote.json?.fee_status === "quoted" &&
          Number(quote.json?.fee) === 1,
        JSON.stringify(quote.json)
      );
      const near = await feeOrder(50);
      const mid = await feeOrder(250, { delivery_fee: 0.01 });
      const far = await feeOrder(380);
      check(
        "create_order cobra $0, $1 y $2 a 50, 250 y 380 m, lo suma al total y el público no puede fijarla",
        charged(near, 0, "tarifa") &&
          charged(mid, 1, "tarifa") &&
          charged(far, 2, "tarifa"),
        [near, mid, far].map((o) => JSON.stringify(o.row)).join(" | ")
      );
      const beyondChat = await feeOrder(600);
      await setting("delivery_fee_beyond", "reject");
      const beyondNo = await feeOrder(600);
      const beyondAdmin = await feeOrder(600, {}, admin.token);
      check(
        "más allá del último tramo: con «whatsapp» entra sin tarifa; con «reject» el público recibe out_of_delivery_range y el admin sí puede",
        charged(beyondChat, 0, null) &&
          beyondNo.r?.error === "out_of_delivery_range" &&
          charged(beyondAdmin, 0, null),
        `${JSON.stringify(beyondChat.row)} / ${beyondNo.r?.error} / ${JSON.stringify(beyondAdmin.row)}`
      );
      const manual = await feeOrder(250, { delivery_fee: 3.5 }, admin.token);
      const tooHigh = await feeOrder(250, { delivery_fee: 150 }, admin.token);
      check(
        "el admin fija la tarifa a mano (manual) y la base limita de 0 a 100",
        charged(manual, 3.5, "manual") && tooHigh.r?.error === "invalid_input",
        `${JSON.stringify(manual.row)} / ${tooHigh.r?.error}`
      );
      await rpc(
        "update_business_profile",
        { p: { ...base, lat: "", lng: "" } },
        admin.token
      );
      const noPin = await feeOrder(250);
      check(
        "sin el pin del local no hay tarifa: el pedido entra y el envío se acuerda por WhatsApp",
        charged(noPin, 0, null),
        JSON.stringify(noPin.row)
      );
      if (created.length > 0) {
        const costs = await rpc(
          "delivery_costs",
          { p_from: "2020-01-01", p_to: "2020-01-02" },
          admin.token
        );
        check(
          "delivery_costs ya informa lo cobrado por envíos (charged)",
          costs.json?.ok === true && "charged" in (costs.json ?? {}),
          JSON.stringify(costs.json).slice(0, 120)
        );
      }
    } finally {
      for (const [key, value] of Object.entries(before)) await setting(key, value);
      await rpc(
        "set_module_switch",
        { p_key: "module_mapa", p_enabled: mapaBefore },
        admin.token
      );
      const restored = await rpc("update_business_profile", { p: base }, admin.token);
      if (restored.json?.ok === true) origBusiness = null;
      for (const id of created)
        await rest("DELETE", `orders?id=eq.${id}`, { token: mintServiceRole() });
    }
  }

  section(
    "8d. Clientes frecuentes (H16): consentimientos, cédula del programa y vínculo"
  );
  {
    const anonC = await rest("GET", "customer_consents?select=id&limit=1");
    const anonM = await rest("GET", "loyalty_members?select=id&limit=1");
    const anonGive = await rpc("set_my_consent", {
      p_purpose: "cliente_frecuente",
      p_granted: true,
    });
    check(
      "anon no lee customer_consents ni loyalty_members y no puede dar consentimientos",
      noRows(anonC) && noRows(anonM) && anonGive.status >= 400,
      `HTTP ${anonC.status} / ${anonM.status} / ${anonGive.status}`
    );
  }
  if (!IS_LOCAL || !client) {
    console.log(
      "  (resto omitido: registra miembros que la API no borra; solo contra el Supabase local y con TEST_CLIENT_*)"
    );
  } else {
    const switches = await rpc("get_module_switches", {});
    const clientesBefore = switches.json?.data?.module_clientes === true;
    const setClientes = (on) =>
      rpc("set_module_switch", { p_key: "module_clientes", p_enabled: on }, admin.token);
    const consent = (purpose, granted, token) =>
      rpc("set_my_consent", { p_purpose: purpose, p_granted: granted }, token);
    const mine = async (token) =>
      (
        await rest(
          "GET",
          "customer_consents?select=id,purpose,channel,text_version,withdrawn_at&order=id",
          { token }
        )
      ).json ?? [];
    const created = [];
    const memberOrder = async (token, memberId) => {
      const r = await rpc(
        "create_order",
        {
          p_order: {
            consent_version: CONSENT,
            customer_name: `${TAG} socio`,
            customer_phone: "0999999996",
            order_type: "restaurante",
            table_number: 4,
            payment_method: "efectivo",
            loyalty_member_id: memberId,
          },
          p_items: [normal],
        },
        token
      );
      if (r.json?.order_id) created.push(r.json.order_id);
      return r.json?.order_id ?? null;
    };
    const linkOf = async (orderId) =>
      (
        await rest("GET", `orders?id=eq.${orderId}&select=loyalty_member_id`, {
          token: admin.token,
        })
      ).json?.[0]?.loyalty_member_id;
    let signupToken = null;
    try {
      await setClientes(false);
      const ced = syntheticCedula();
      const offGive = await consent("cliente_frecuente", true, client.token);
      const offReg = await rpc(
        "register_loyalty_member",
        {
          p_name: `${TAG} socio`,
          p_cedula: ced,
          p_promotions: false,
          p_form_signed: true,
        },
        admin.token
      );
      check(
        "con module_clientes apagado no se da ningún consentimiento ni se registra a nadie",
        offGive.json?.error === "module_disabled" &&
          offReg.json?.error === "module_disabled",
        `${offGive.json?.error} / ${offReg.json?.error}`
      );
      await setClientes(true);

      // Web: cada finalidad se da y se retira por separado.
      const g1 = await consent("cliente_frecuente", true, client.token);
      const after1 = await mine(client.token);
      check(
        "dar «cliente frecuente» no da «promociones»: una fila, canal web y versión con fecha",
        g1.json?.ok === true &&
          after1.length === 1 &&
          after1[0].purpose === "cliente_frecuente" &&
          after1[0].channel === "web" &&
          /^\d{4}-\d{2}-\d{2}$/.test(after1[0].text_version) &&
          after1[0].withdrawn_at === null,
        JSON.stringify(after1)
      );
      await consent("contacto_promociones", true, client.token);
      const w1 = await consent("cliente_frecuente", false, client.token);
      const again = await consent("cliente_frecuente", false, client.token);
      const after2 = await mine(client.token);
      const active = after2.filter((c) => c.withdrawn_at === null).map((c) => c.purpose);
      check(
        "retirar «cliente frecuente» deja «promociones» vigente y conserva la fila con su fecha de retiro",
        w1.json?.ok === true &&
          again.json?.ok === true &&
          after2.length === 2 &&
          active.join() === "contacto_promociones" &&
          !!after2.find((c) => c.purpose === "cliente_frecuente")?.withdrawn_at,
        JSON.stringify(after2)
      );
      const offWithdraw = await (async () => {
        await setClientes(false);
        const r = await consent("contacto_promociones", false, client.token);
        await setClientes(true);
        return r;
      })();
      const regive = await consent("contacto_promociones", true, client.token);
      const after3 = await mine(client.token);
      check(
        "retirar se puede con el módulo apagado y volver a dar agrega una fila nueva (historia)",
        offWithdraw.json?.ok === true &&
          regive.json?.ok === true &&
          after3.length === 3 &&
          after3.filter((c) => c.withdrawn_at === null).length === 1,
        JSON.stringify(after3)
      );
      const firstId = after3[0]?.id;
      const patchAdmin = await rest("PATCH", `customer_consents?id=eq.${firstId}`, {
        token: admin.token,
        body: { text_version: "2000-01-01" },
      });
      const patchOwner = await rest("PATCH", `customer_consents?id=eq.${firstId}`, {
        token: client.token,
        body: { withdrawn_at: null },
      });
      const delAdmin = await rest("DELETE", `customer_consents?id=eq.${firstId}`, {
        token: admin.token,
      });
      const insOwner = await rest("POST", "customer_consents", {
        token: client.token,
        body: {
          profile_id: client.uid,
          purpose: "cliente_frecuente",
          text_version: "2026-10-11",
          channel: "web",
        },
      });
      const after4 = await mine(client.token);
      check(
        "nadie edita, borra ni inserta consentimientos directo por la API (ni el admin ni el titular)",
        patchAdmin.status >= 400 &&
          patchOwner.status >= 400 &&
          delAdmin.status >= 400 &&
          insOwner.status >= 400 &&
          JSON.stringify(after4) === JSON.stringify(after3),
        `HTTP ${patchAdmin.status} / ${patchOwner.status} / ${delAdmin.status} / ${insOwner.status}`
      );
      const exp = await rpc("export_my_data", {}, client.token);
      check(
        "export_my_data incluye los consentimientos con su historia",
        Array.isArray(exp.json?.consents) &&
          exp.json.consents.length === 3 &&
          !("tenant_id" in (exp.json.consents[0] ?? {})),
        `${exp.json?.consents?.length} consentimientos`
      );

      // Registro web: las casillas viajan en el signUp y no quedan en Auth.
      const email = `verif-h16-${Math.random().toString(16).slice(2, 10)}@ci.test`;
      const password = "Prueba-Registro-2026!";
      const su = await api("POST", "/auth/v1/signup", {
        body: {
          email,
          password,
          data: {
            full_name: "Prueba H16",
            consent_version: CONSENT,
            loyalty_optin: true,
            promotions_optin: false,
          },
        },
      });
      signupToken = su.json?.access_token ?? null;
      if (signupToken) signupTokens.push(signupToken);
      const suUid = su.json?.user?.id;
      const suMine = await mine(signupToken);
      const suMeta = (await api("GET", "/auth/v1/user", { token: signupToken })).json
        ?.user_metadata;
      check(
        "la casilla del registro crea solo el consentimiento marcado y no queda en los metadatos de Auth",
        suMine.length === 1 &&
          suMine[0].purpose === "cliente_frecuente" &&
          suMine[0].channel === "web" &&
          !!suMeta &&
          !("loyalty_optin" in suMeta) &&
          !("promotions_optin" in suMeta),
        `${JSON.stringify(suMine)} / ${JSON.stringify(suMeta)}`
      );
      const cross = await rest(
        "GET",
        `customer_consents?profile_id=eq.${suUid}&select=id`,
        { token: client.token }
      );
      check(
        "un cliente no ve los consentimientos de otro",
        noRows(cross),
        `HTTP ${cross.status}, ${cross.json?.length} filas`
      );
      const gone = await rpc("delete_my_account", {}, signupToken);
      const left = await rest(
        "GET",
        `customer_consents?profile_id=eq.${suUid}&select=id`,
        { token: admin.token }
      );
      check(
        "delete_my_account borra sus consentimientos (la cascada pasa el guardián)",
        gone.json?.ok === true && (left.json ?? []).length === 0,
        `${JSON.stringify(gone.json)} / ${left.json?.length} filas`
      );
      signupTokens = signupTokens.filter((t) => t !== signupToken);
      signupToken = null;

      // Local: cédula del programa, búsqueda, vínculo y retiro.
      const bad = await rpc(
        "register_loyalty_member",
        {
          p_name: `${TAG} socio`,
          // No pasa el módulo 10 (y el escáner de secretos no ve un número de 10 dígitos).
          p_cedula: ["12345", "67890"].join(""),
          p_promotions: false,
          p_form_signed: true,
        },
        admin.token
      );
      const unsigned = await rpc(
        "register_loyalty_member",
        {
          p_name: `${TAG} socio`,
          p_cedula: ced,
          p_promotions: false,
          p_form_signed: false,
        },
        admin.token
      );
      const byClient = await rpc(
        "register_loyalty_member",
        {
          p_name: `${TAG} socio`,
          p_cedula: ced,
          p_promotions: false,
          p_form_signed: true,
        },
        client.token
      );
      check(
        "una cédula inválida, sin formulario firmado o desde una cuenta cliente no se registra",
        bad.json?.error === "invalid_input" &&
          unsigned.json?.error === "invalid_input" &&
          byClient.json?.error === "forbidden",
        `${bad.json?.error} / ${unsigned.json?.error} / ${byClient.json?.error}`
      );
      const reg = await rpc(
        "register_loyalty_member",
        {
          p_name: `${TAG} socio`,
          p_cedula: ced,
          p_promotions: false,
          p_form_signed: true,
        },
        admin.token
      );
      const memberId = reg.json?.member?.id;
      const row = (
        await rest("GET", `loyalty_members?id=eq.${memberId}&select=*`, {
          token: admin.token,
        })
      ).json?.[0];
      check(
        "la cédula del programa se guarda como HMAC y últimos 3 dígitos, nunca en claro",
        reg.json?.ok === true &&
          reg.json.member.cedula === `*******${ced.slice(-3)}` &&
          /^[0-9a-f]{64}$/.test(row?.cedula_hmac ?? "") &&
          row?.cedula_last3 === ced.slice(-3) &&
          !JSON.stringify(row).includes(ced),
        JSON.stringify(reg.json?.member)
      );
      const found = await rpc("find_loyalty_member", { p_cedula: ced }, admin.token);
      const clientSees = await rest("GET", "loyalty_members?select=id&limit=1", {
        token: client.token,
      });
      check(
        "buscar por cédula encuentra al miembro enmascarado (sin promociones) y un cliente no ve miembros",
        found.json?.member?.id === memberId &&
          found.json.member.promotions === false &&
          noRows(clientSees),
        `${JSON.stringify(found.json)} / HTTP ${clientSees.status}`
      );
      const byAdmin = await memberOrder(admin.token, memberId);
      const byAnon = await memberOrder(undefined, memberId);
      check(
        "solo el admin vincula un pedido a un cliente frecuente; desde la web se ignora",
        !!byAdmin &&
          !!byAnon &&
          (await linkOf(byAdmin)) === memberId &&
          (await linkOf(byAnon)) === null,
        `${byAdmin} / ${byAnon}`
      );
      const wd = await rpc(
        "withdraw_member_consent",
        { p_member_id: memberId, p_purpose: "cliente_frecuente" },
        admin.token
      );
      const foundAfter = await rpc("find_loyalty_member", { p_cedula: ced }, admin.token);
      const afterWd = await memberOrder(admin.token, memberId);
      check(
        "al retirar el consentimiento el pedido se desvincula, el miembro deja de aparecer y no se vincula nada",
        wd.json?.ok === true &&
          (await linkOf(byAdmin)) === null &&
          foundAfter.json?.ok === true &&
          foundAfter.json.member === null &&
          (await linkOf(afterWd)) === null,
        `${JSON.stringify(wd.json)} / ${JSON.stringify(foundAfter.json)}`
      );

      // Plazo (DR23): con fechas simuladas, lo de más de 24 meses se desvincula.
      const reReg = await rpc(
        "register_loyalty_member",
        {
          p_name: `${TAG} socio`,
          p_cedula: ced,
          p_promotions: true,
          p_form_signed: true,
        },
        admin.token
      );
      // F-181 (20261027520000): al retirarse, su nombre y su cédula se
      // borraron; volver a registrarlo crea un socio nuevo.
      const newMemberId = reReg.json?.member?.id;
      const oldOrder = await memberOrder(admin.token, newMemberId);
      const freshOrder = await memberOrder(admin.token, newMemberId);
      // D51: la fecha, con service_role (por la API solo cambia el estado).
      await rest("PATCH", `orders?id=eq.${oldOrder}`, {
        token: mintServiceRole(),
        body: {
          created_at: new Date(Date.now() - 25 * 31 * 24 * 3600 * 1000).toISOString(),
        },
      });
      const anon = await rpc("anonymize_old_orders", {}, admin.token);
      check(
        "al volver a registrarlo es un socio nuevo (F-181); el vínculo de más de 24 meses se desvincula y el reciente se queda",
        !!newMemberId &&
          newMemberId !== memberId &&
          reReg.json.member.promotions === true &&
          anon.json?.ok === true &&
          typeof anon.json?.loyalty_unlinked === "number" &&
          (await linkOf(oldOrder)) === null &&
          (await linkOf(freshOrder)) === newMemberId,
        JSON.stringify(anon.json)
      );
      await rpc(
        "withdraw_member_consent",
        { p_member_id: newMemberId, p_purpose: "contacto_promociones" },
        admin.token
      );
      await rpc(
        "withdraw_member_consent",
        { p_member_id: newMemberId, p_purpose: "cliente_frecuente" },
        admin.token
      );
    } finally {
      if (signupToken) await rpc("delete_my_account", {}, signupToken);
      await setClientes(clientesBefore);
      for (const id of created)
        await rest("DELETE", `orders?id=eq.${id}`, { token: mintServiceRole() });
    }
  }

  section("8e. Envíos asistidos (H17): motorizados, despacho y costo");
  {
    const anonD = await rest("GET", "delivery_drivers?select=id&limit=1");
    const clientD = client
      ? await rest("GET", "delivery_drivers?select=id&limit=1", { token: client.token })
      : { status: 401, json: null };
    check(
      "anon y el cliente no ven a los motorizados",
      noRows(anonD) && noRows(clientD),
      `HTTP ${anonD.status} / ${clientD.status}`
    );
  }
  if (!IS_LOCAL) {
    console.log(
      "  (resto omitido: registra motorizados que la API no borra; solo contra el Supabase local)"
    );
  } else {
    const switches = await rpc("get_module_switches", {});
    const enviosBefore = switches.json?.data?.module_envios === true;
    const setEnvios = (on) =>
      rpc("set_module_switch", { p_key: "module_envios", p_enabled: on }, admin.token);
    const created = [];
    const drivers = [];
    const phone = () => "09" + String(Math.floor(Math.random() * 1e8)).padStart(8, "0");
    const deliveryOrder = async (token, extra = {}) => {
      const r = await rpc(
        "create_order",
        {
          p_order: {
            consent_version: CONSENT,
            customer_name: `${TAG} envío`,
            customer_phone: "0999999995",
            order_type: "domicilio",
            address: "Av. de prueba 321",
            payment_method: "efectivo",
            ...extra,
          },
          p_items: [normal],
        },
        token
      );
      if (r.json?.order_id) created.push(r.json.order_id);
      return r.json?.order_id ?? null;
    };
    const dispatch = (orderId, driverId, cost) =>
      rpc(
        "dispatch_order",
        { p_order_id: orderId, p_driver_id: driverId, p_driver_cost: cost },
        admin.token
      );
    const deliveryRow = async (orderId) =>
      (
        await rest(
          "GET",
          `order_delivery?order_id=eq.${orderId}&select=driver_id,driver_cost,dispatched_at,delivered_at,driver_paid_at`,
          { token: admin.token }
        )
      ).json?.[0];
    let signupToken = null;
    try {
      await setEnvios(false);
      const offSave = await rpc(
        "save_delivery_driver",
        { p: { alias: `${TAG} moto`, phone: phone(), permission: true } },
        admin.token
      );
      check(
        "con module_envios apagado no se registran motorizados",
        offSave.json?.error === "module_disabled",
        JSON.stringify(offSave.json)
      );
      await setEnvios(true);
      const p1 = phone();
      const noPerm = await rpc(
        "save_delivery_driver",
        { p: { alias: `${TAG} moto`, phone: p1 } },
        admin.token
      );
      const byClient = client
        ? await rpc(
            "save_delivery_driver",
            { p: { alias: `${TAG} moto`, phone: p1, permission: true } },
            client.token
          )
        : { json: { error: "forbidden" } };
      const saved = await rpc(
        "save_delivery_driver",
        { p: { alias: `${TAG} moto`, phone: p1, permission: true } },
        admin.token
      );
      if (saved.json?.id) drivers.push(saved.json.id);
      const dup = await rpc(
        "save_delivery_driver",
        { p: { alias: `${TAG} otra`, phone: p1, permission: true } },
        admin.token
      );
      check(
        "un motorizado se guarda solo con su permiso, desde el admin y sin teléfono repetido",
        noPerm.json?.error === "invalid_input" &&
          byClient.json?.error === "forbidden" &&
          saved.json?.ok === true &&
          dup.json?.error === "invalid_input",
        `${noPerm.json?.error} / ${byClient.json?.error} / ${saved.json?.ok} / ${dup.json?.error}`
      );
      const driverId = saved.json?.id;

      const table = await rpc(
        "create_order",
        {
          p_order: {
            consent_version: CONSENT,
            customer_name: `${TAG} envío`,
            order_type: "restaurante",
            table_number: 5,
            payment_method: "efectivo",
          },
          p_items: [normal],
        },
        admin.token
      );
      if (table.json?.order_id) created.push(table.json.order_id);
      const notDelivery = await dispatch(table.json?.order_id, driverId, 3);
      const orderId = await deliveryOrder(admin.token);
      const badCost = await dispatch(orderId, driverId, -1);
      const ok = await dispatch(orderId, driverId, 3.5);
      const status = (
        await rest("GET", `orders?id=eq.${orderId}&select=status`, { token: admin.token })
      ).json?.[0]?.status;
      const row = await deliveryRow(orderId);
      check(
        "despachar pone motorizado, costo y hora, y el pedido pasa a «En camino» en un solo paso",
        notDelivery.json?.error === "invalid_input" &&
          badCost.json?.error === "invalid_input" &&
          ok.json?.ok === true &&
          status === "motorizado" &&
          row?.driver_id === driverId &&
          Number(row?.driver_cost) === 3.5 &&
          !!row?.dispatched_at,
        `${notDelivery.json?.error} / ${badCost.json?.error} / ${status} / ${JSON.stringify(row)}`
      );
      const again = await dispatch(orderId, driverId, 3.5);
      check(
        "despachar un pedido en un estado que no corresponde falla (invalid_state)",
        again.json?.error === "invalid_state",
        JSON.stringify(again.json)
      );
      const paid = await rpc(
        "mark_driver_paid",
        { p_order_id: orderId, p_paid: true },
        admin.token
      );
      await rest("PATCH", `orders?id=eq.${orderId}`, {
        token: admin.token,
        body: { status: "entregado" },
      });
      const done = await deliveryRow(orderId);
      const day = new Date().toLocaleDateString("en-CA", {
        timeZone: "America/Guayaquil",
      });
      const costs = await rpc("delivery_costs", { p_from: day, p_to: day }, admin.token);
      const costsClient = client
        ? await rpc("delivery_costs", { p_from: day, p_to: day }, client.token)
        : { json: { error: "forbidden" } };
      check(
        "la entrega y el pago al motorizado se registran y el costo llega a delivery_costs (solo admin)",
        paid.json?.ok === true &&
          !!done?.driver_paid_at &&
          !!done?.delivered_at &&
          costs.json?.ok === true &&
          costs.json.deliveries >= 1 &&
          Number(costs.json.paid) >= 3.5 &&
          costsClient.json?.error === "forbidden",
        `${JSON.stringify(done)} / ${JSON.stringify(costs.json)?.slice(0, 160)}`
      );
      await rpc(
        "set_driver_active",
        { p_driver_id: driverId, p_active: false },
        admin.token
      );
      const other = await deliveryOrder(admin.token);
      const inactive = await dispatch(other, driverId, 2);
      check(
        "un motorizado desactivado ya no se puede elegir",
        inactive.json?.error === "invalid_input",
        JSON.stringify(inactive.json)
      );
      await rpc(
        "set_driver_active",
        { p_driver_id: driverId, p_active: true },
        admin.token
      );

      // Derechos: la exportación no lleva al motorizado y borrar la cuenta lo desvincula.
      const email = `verif-h17-${Math.random().toString(16).slice(2, 10)}@ci.test`;
      const su = await api("POST", "/auth/v1/signup", {
        body: {
          email,
          password: "Prueba-Registro-2026!",
          data: { full_name: "Prueba H17", consent_version: CONSENT },
        },
      });
      signupToken = su.json?.access_token ?? null;
      if (signupToken) signupTokens.push(signupToken);
      // El público no paga en efectivo un domicilio salvo que el dueño lo
      // encienda (1.7): la cuenta nueva paga por transferencia con comprobante.
      const own = await deliveryOrder(signupToken, await transfer());
      await dispatch(own, driverId, 4);
      const exp = await rpc("export_my_data", {}, signupToken);
      const expDelivery = exp.json?.orders?.find((o) => o.id === own)?.delivery;
      const gone = await rpc("delete_my_account", {}, signupToken);
      const after = await deliveryRow(own);
      check(
        "export_my_data trae el despacho sin motorizado ni costo, y borrar la cuenta desvincula al motorizado",
        !!expDelivery?.dispatched_at &&
          !("driver_id" in expDelivery) &&
          !("driver_cost" in expDelivery) &&
          gone.json?.ok === true &&
          after?.driver_id === null &&
          Number(after?.driver_cost) === 4,
        `${JSON.stringify(expDelivery)} / ${JSON.stringify(after)}`
      );
      signupTokens = signupTokens.filter((t) => t !== signupToken);
      signupToken = null;
    } finally {
      if (signupToken) await rpc("delete_my_account", {}, signupToken);
      for (const id of drivers)
        await rpc("set_driver_active", { p_driver_id: id, p_active: false }, admin.token);
      await setEnvios(enviosBefore);
      for (const id of created)
        await rest("DELETE", `orders?id=eq.${id}`, { token: mintServiceRole() });
      // F-331 (lote 2b): el motorizado de la suite tampoco queda en una base
      // que dura. El panel no borra (R6b-2): con service_role, como sus
      // pedidos, ya sin envíos.
      for (const id of drivers)
        await rest("DELETE", `delivery_drivers?id=eq.${id}`, {
          token: mintServiceRole(),
        });
    }
  }

  section("8f. Datos del módulo de IA (H21): captura, tablero y cobertura");
  {
    const tables = [
      "marketing_profile",
      "competitors",
      "competitor_posts",
      "weekly_briefs",
      "marketing_proposals",
      "proposal_scripts",
      "purchase_recommendations",
      "ai_runs",
      "proposal_media",
      // D87: las fichas de la competencia.
      "competitor_profiles",
    ];
    const anonReads = await Promise.all(
      tables.map((t) => rest("GET", `${t}?select=*&limit=1`))
    );
    const clientReads = client
      ? await Promise.all(
          tables.map((t) => rest("GET", `${t}?select=*&limit=1`, { token: client.token }))
        )
      : [];
    const day = new Date().toLocaleDateString("en-CA", { timeZone: "America/Guayaquil" });
    const boardClient = client
      ? await rpc("mkt_competitor_board", { p_from: day, p_to: day }, client.token)
      : { json: { error: "forbidden" } };
    const coverageClient = client
      ? await rpc("mkt_inventory_coverage", { p_weeks: 4 }, client.token)
      : { json: { error: "forbidden" } };
    check(
      "anon y el cliente no ven ninguna tabla del módulo de IA ni sus cálculos",
      anonReads.every(noRows) &&
        clientReads.every(noRows) &&
        boardClient.json?.error === "forbidden" &&
        coverageClient.json?.error === "forbidden",
      `${anonReads.map((r) => r.status).join(",")} / ${clientReads.map((r) => r.status).join(",")}`
    );
    const comp = await rest("POST", "competitors", {
      token: admin.token,
      prefer: "return=representation",
      body: {
        name: `${TAG} competencia`,
        platform: "instagram",
        handle: `verif_${TAG.slice(6)}`,
      },
    });
    const compId = comp.json?.[0]?.id;
    try {
      const badUrl = await rest("POST", "competitor_posts", {
        token: admin.token,
        body: {
          competitor_id: compId,
          url: "http://sin-https.example.com/p",
          post_type: "video_corto",
          published_at: new Date().toISOString(),
        },
      });
      const badLabel = await rest("POST", "competitor_posts", {
        token: admin.token,
        body: {
          competitor_id: compId,
          url: "https://example.com/verif/etiqueta",
          post_type: "video_corto",
          published_at: new Date().toISOString(),
          hook_type: "inventado",
        },
      });
      // Dentro del día de hoy en Ecuador a cualquier hora (antes, «hace 1 a 6
      // horas» caía en el día anterior entre las 00:00 y las 06:00).
      const dayStart = Date.parse(`${day}T00:00:00-05:00`);
      const posts = Array.from({ length: 6 }, (_, i) => ({
        competitor_id: compId,
        url: `https://example.com/verif/${TAG.slice(6)}/${i}`,
        post_type: "video_corto",
        published_at: new Date(
          Math.max(dayStart, Date.now() - (i + 1) * 6e4)
        ).toISOString(),
        views: i === 0 ? 90000 : 1000,
        likes: i === 0 ? 5000 : 100,
        comments: i === 0 ? 800 : 10,
        hook_type: i === 0 ? "pregunta" : "sin_gancho",
      }));
      const ins = await rest("POST", "competitor_posts", {
        token: admin.token,
        body: posts,
      });
      const board = await rpc(
        "mkt_competitor_board",
        { p_from: day, p_to: day },
        admin.token
      );
      const mine = (board.json?.data ?? []).filter((r) => r.competitor_id === compId);
      check(
        "la captura rechaza enlaces sin https y etiquetas fuera de la lista; el tablero marca solo el outlier",
        badUrl.status >= 400 &&
          badLabel.status >= 400 &&
          ins.status < 300 &&
          board.json?.ok === true &&
          mine.length === 6 &&
          mine.filter((r) => r.is_outlier === true).length === 1 &&
          mine[0].comments === 800 &&
          mine[0].is_outlier === true,
        `${badUrl.status} / ${badLabel.status} / ${ins.status} / ${JSON.stringify(mine.map((r) => [r.comments, r.engagement, r.is_outlier]))}`
      );
      const coverage = await rpc("mkt_inventory_coverage", { p_weeks: 4 }, admin.token);
      const badWeeks = await rpc("mkt_inventory_coverage", { p_weeks: 0 }, admin.token);
      const row = coverage.json?.data?.[0];
      check(
        "la cobertura responde por ingrediente con demanda, días, compra sugerida, tendencia y confianza",
        coverage.json?.ok === true &&
          Array.isArray(coverage.json.data) &&
          (!row ||
            ("daily_demand" in row &&
              "suggested_qty" in row &&
              ["sube", "baja", "estable"].includes(row.trend) &&
              ["alta", "media", "baja"].includes(row.forecast_confidence))) &&
          badWeeks.json?.error === "invalid_input",
        `${coverage.json?.data?.length} ingredientes / ${badWeeks.json?.error}`
      );
    } finally {
      // Borrar el competidor borra sus publicaciones (cascada). R6b-2: por la
      // API no se borra; la limpieza va con service_role.
      if (compId)
        await rest("DELETE", `competitors?id=eq.${compId}`, { token: mintServiceRole() });
    }
  }

  section("8g. Lote semanal de IA (H22): registro de corridas y guardado de la semana");
  {
    const p = {
      week_start: "2026-10-12",
      step: "resumen",
      model: "simulado",
      input_tokens: 0,
      output_tokens: 0,
      cost_usd: 0,
    };
    const byClient = client
      ? await rpc("ai_log_run", { p }, client.token)
      : { json: { error: "forbidden" } };
    const anonSave = await rpc("ai_save_week", { p: { week_start: "2026-10-12" } });
    check(
      "el lote semanal solo lo escribe el admin (anon sin EXECUTE, cliente forbidden)",
      byClient.json?.error === "forbidden" && anonSave.status >= 400,
      `${byClient.json?.error} / HTTP ${anonSave.status}`
    );
    const badRun = await rpc("ai_log_run", { p: { ...p, cost_usd: -1 } }, admin.token);
    const notMonday = await rpc(
      "ai_save_week",
      { p: { week_start: "2026-10-13" } },
      admin.token
    );
    const tooMany = await rpc(
      "ai_save_week",
      {
        p: {
          week_start: "2026-10-12",
          proposals: Array.from({ length: 6 }, (_, i) => ({ title: `x${i}` })),
        },
      },
      admin.token
    );
    check(
      "corridas con costo negativo, semanas que no empiezan en lunes y más de 5 propuestas se rechazan",
      badRun.json?.error === "invalid_input" &&
        notMonday.json?.error === "invalid_input" &&
        tooMany.json?.error === "invalid_input",
      `${badRun.json?.error} / ${notMonday.json?.error} / ${tooMany.json?.error}`
    );
  }
  if (!IS_LOCAL) {
    console.log(
      "  (resto omitido: guarda una semana que la API no borra; solo contra el Supabase local)"
    );
  } else {
    const week = "2026-01-05";
    const run = await rpc(
      "ai_log_run",
      {
        p: {
          week_start: week,
          step: "resumen",
          model: "simulado",
          input_tokens: 10,
          output_tokens: 5,
          cost_usd: 0.0125,
        },
      },
      admin.token
    );
    const proposalsOf = (n) =>
      Array.from({ length: n }, (_, i) => ({
        title: `${TAG} idea ${i}`,
        effort: "bajo",
        evidence: [{ post_ref: "p01", metric: "comments", value: 1 }],
        rubric_score: 70,
      }));
    const first = await rpc(
      "ai_save_week",
      { p: { week_start: week, summary_3_lines: "a\nb\nc", proposals: proposalsOf(3) } },
      admin.token
    );
    const again = await rpc(
      "ai_save_week",
      { p: { week_start: week, summary_3_lines: "a\nb\nc", proposals: proposalsOf(2) } },
      admin.token
    );
    // B8.2 (20261026010000): lo reemplazado al rehacer la semana ya no se
    // borra, queda como historial con superseded_at.
    const rows =
      (
        await rest(
          "GET",
          `marketing_proposals?brief_id=eq.${again.json?.brief_id}&select=id,title,superseded_at`,
          {
            token: admin.token,
          }
        )
      ).json ?? [];
    // La semana queda en la base entre corridas: se cuentan solo las de esta (TAG).
    const mine = rows.filter((r) => r.title?.startsWith(`${TAG} idea `));
    const vigentes = mine.filter((r) => r.superseded_at === null).length;
    check(
      "el costo queda en ai_runs y rehacer la semana reemplaza las propuestas sin decidir (idempotente; las reemplazadas quedan como historial)",
      run.json?.ok === true &&
        Number(run.json.week_spent) >= 0.0125 &&
        first.json?.proposals === 3 &&
        again.json?.brief_id === first.json?.brief_id &&
        rows.filter((r) => r.superseded_at === null).length === 2 &&
        vigentes === 2 &&
        mine.length - vigentes === 3,
      `${JSON.stringify(run.json)} / ${first.json?.proposals} → ${vigentes} vigentes y ${mine.length - vigentes} reemplazadas`
    );
  }

  section("8h. Decisiones del panel de contenido (H23a)");
  if (!IS_LOCAL) {
    console.log(
      "  (omitido: crea una semana que la API no borra; solo contra el Supabase local)"
    );
  } else {
    const week = "2026-01-12";
    // La semana queda en la base (la API no la borra): cada corrida filtra sus propias
    // propuestas por TAG para que repetir la suite en local no mezcle las anteriores.
    const saved = await rpc(
      "ai_save_week",
      {
        p: {
          week_start: week,
          summary_3_lines: "a\nb\nc",
          proposals: [0, 1].map((i) => ({
            title: `${TAG} decidir ${i}`,
            effort: "bajo",
            rubric_score: 70,
          })),
        },
      },
      admin.token
    );
    const ids = (
      (
        await rest(
          "GET",
          `marketing_proposals?brief_id=eq.${saved.json?.brief_id}&title=like.${encodeURIComponent(TAG)}*&select=id&order=title`,
          {
            token: admin.token,
          }
        )
      ).json ?? []
    ).map((r) => r.id);
    const byClient = client
      ? await rpc(
          "ai_decide_proposal",
          { p_id: ids[0], p_decision: "aprobada", p_reason: "" },
          client.token
        )
      : { json: { error: "forbidden" } };
    const noReason = await rpc(
      "ai_decide_proposal",
      { p_id: ids[1], p_decision: "descartada", p_reason: "" },
      admin.token
    );
    const approve = await rpc(
      "ai_decide_proposal",
      { p_id: ids[0], p_decision: "aprobada", p_reason: "" },
      admin.token
    );
    const again = await rpc(
      "ai_decide_proposal",
      { p_id: ids[0], p_decision: "aprobada", p_reason: "" },
      admin.token
    );
    const discard = await rpc(
      "ai_decide_proposal",
      { p_id: ids[1], p_decision: "descartada", p_reason: "No va con la marca" },
      admin.token
    );
    const resave = await rpc(
      "ai_save_week",
      { p: { week_start: week, summary_3_lines: "a\nb\nc", proposals: [] } },
      admin.token
    );
    const after =
      (
        await rest(
          "GET",
          `marketing_proposals?brief_id=eq.${saved.json?.brief_id}&title=like.${encodeURIComponent(TAG)}*&select=status,decline_reason&order=title`,
          {
            token: admin.token,
          }
        )
      ).json ?? [];
    check(
      "solo el admin decide, descartar exige motivo, el estado no se repite y rehacer la semana conserva lo decidido",
      byClient.json?.error === "forbidden" &&
        noReason.json?.error === "invalid_input" &&
        approve.json?.ok === true &&
        again.json?.error === "invalid_state" &&
        discard.json?.ok === true &&
        resave.json?.ok === true &&
        after.length === 2 &&
        after[0].status === "aprobada" &&
        after[1].status === "descartada" &&
        after[1].decline_reason === "No va con la marca",
      JSON.stringify(after)
    );
  }

  section("8i. Modales de Finanzas (H31a): las RPC cuadran con daily_points");
  {
    // Solo lectura: corre igual en la CI y en local. El rango es el más largo que
    // acepta el panel (MAX_RANGE_DAYS = 400 contando ambos extremos).
    const MAX_DAYS = 400;
    const MS_DAY = 86_400_000;
    const toKey = new Date().toLocaleDateString("en-CA", {
      timeZone: "America/Guayaquil",
    });
    const shift = (key, days) =>
      new Date(Date.parse(`${key}T12:00:00Z`) + days * MS_DAY).toISOString().slice(0, 10);
    const fromKey = shift(toKey, -(MAX_DAYS - 1));
    const cents = (n) => Math.round(Number(n ?? 0) * 100);
    const range = await rpc(
      "finance_range_breakdown",
      { p_from: fromKey, p_to: toKey },
      admin.token
    );
    const points =
      (await rpc("daily_points", { p_from: fromKey, p_to: toKey }, admin.token)).json ??
      [];
    const sumOf = (key) => points.reduce((s, p) => s + cents(p[key]), 0);
    const groupsOk = (groups) =>
      Array.isArray(groups) &&
      groups.reduce((s, g) => s + cents(g.total), 0) === cents(range.json?.revenue) &&
      groups.reduce((s, g) => s + Number(g.orders), 0) === Number(range.json?.orders);
    check(
      "finance_range_breakdown suma lo mismo que daily_points en 400 días (ingresos, pedidos y stock)",
      range.json?.ok === true &&
        points.length === MAX_DAYS &&
        cents(range.json.revenue) === sumOf("revenue") &&
        Number(range.json.orders) ===
          points.reduce((s, p) => s + Number(p.orders_count), 0) &&
        cents(range.json.stock) === sumOf("purchases") &&
        groupsOk(range.json.by_type) &&
        groupsOk(range.json.by_payment),
      `${JSON.stringify(range.json)?.slice(0, 160)} / ${points.length} días`
    );
    const tooLong = await rpc(
      "finance_range_breakdown",
      { p_from: shift(fromKey, -1), p_to: toKey },
      admin.token
    );
    const reversed = await rpc(
      "finance_range_breakdown",
      { p_from: toKey, p_to: fromKey },
      admin.token
    );
    const anonRange = await rpc("finance_range_breakdown", {
      p_from: toKey,
      p_to: toKey,
    });
    const clientRange = client
      ? await rpc("finance_range_breakdown", { p_from: toKey, p_to: toKey }, client.token)
      : { json: { error: "forbidden" } };
    check(
      "el rango de 401 días o al revés es invalid_input; anon no la ejecuta y el cliente recibe forbidden",
      tooLong.json?.error === "invalid_input" &&
        reversed.json?.error === "invalid_input" &&
        anonRange.status >= 400 &&
        clientRange.json?.error === "forbidden",
      `${tooLong.json?.error} / ${reversed.json?.error} / ${anonRange.status} / ${clientRange.json?.error}`
    );
    const day = await rpc("finance_day_detail", { p_day: toKey }, admin.token);
    const today =
      (await rpc("daily_points", { p_from: toKey, p_to: toKey }, admin.token))
        .json?.[0] ?? {};
    const orders = day.json?.orders ?? [];
    const purchases = day.json?.purchases ?? [];
    const contact = [
      "customer_phone",
      "address",
      "billing_id",
      "billing_email",
      "allergy_notes",
    ];
    const anonDay = await rpc("finance_day_detail", { p_day: toKey });
    const clientDay = client
      ? await rpc("finance_day_detail", { p_day: toKey }, client.token)
      : { json: { error: "forbidden" } };
    check(
      "finance_day_detail trae los pedidos y compras del día, sin datos de contacto, y solo para el admin",
      day.json?.ok === true &&
        orders.length === Number(today.orders_count ?? 0) &&
        orders.reduce((s, o) => s + cents(o.total), 0) === cents(today.revenue) &&
        purchases.reduce((s, p) => s + cents(p.total), 0) === cents(today.purchases) &&
        orders.every((o) => contact.every((k) => !(k in o))) &&
        anonDay.status >= 400 &&
        clientDay.json?.error === "forbidden",
      `${orders.length} pedidos / ${purchases.length} compras / ${anonDay.status} / ${clientDay.json?.error}`
    );
  }

  section("9. Marketing I (H11): ventas por plato, día y hora con pedidos sembrados");
  {
    // Septiembre de 2025: cuatro viernes (5, 12, 19, 26) con 3 unidades del plato A a las
    // 19:00 y cuatro martes (2, 9, 16, 23) con 1 a las 13:00; el quinto martes
    // (30) queda sin venta. Ningún otro pedido de la suite cae en ese mes.
    // Dos platos activos con precio y SIN receta: así el stock que dejan las
    // secciones anteriores no rechaza la siembra (create_order no exime al admin).
    const withRecipe = new Set(
      (
        (await rest("GET", "recipes?select=menu_item_id", { token: admin.token })).json ??
        []
      ).map((r) => r.menu_item_id)
    );
    const simple = (
      (
        await rest(
          "GET",
          "menu_items?select=id,name,price&is_active=eq.true&price=not.is.null&order=name",
          { token: admin.token }
        )
      ).json ?? []
    ).filter((m) => !withRecipe.has(m.id));
    const [itemA, itemB] = simple;
    check(
      "hay dos platos sin receta para sembrar marketing",
      Boolean(itemA && itemB),
      `n=${simple.length}`
    );
    const fridays = ["2025-09-05", "2025-09-12", "2025-09-19", "2025-09-26"];
    const tuesdays = ["2025-09-02", "2025-09-09", "2025-09-16", "2025-09-23"];
    const seeded = [];
    const seed = async (day, hour, qty) => {
      const r = await rpc(
        "create_order",
        {
          p_order: {
            customer_name: TAG,
            order_type: "restaurante",
            payment_method: "efectivo",
          },
          p_items: [
            { menu_item_id: itemA.id, quantity: qty },
            { menu_item_id: itemB.id, quantity: 1 },
          ],
        },
        admin.token
      );
      if (!r.json?.ok) return null;
      // D51: la fecha, con service_role (por la API solo cambia el estado).
      await rest("PATCH", `orders?id=eq.${r.json.order_id}`, {
        token: mintServiceRole(),
        body: { created_at: `${day}T${String(hour).padStart(2, "0")}:00:00-05:00` },
      });
      seeded.push(r.json.order_id);
      return r.json.order_id;
    };
    try {
      for (const d of fridays) await seed(d, 19, 3);
      for (const d of tuesdays) await seed(d, 13, 1);
      check(
        "se sembraron 8 pedidos de marketing",
        seeded.length === 8,
        `n=${seeded.length}`
      );

      const fri = await rpc(
        "mkt_sales_by_item",
        { p_from: "2025-09-01", p_to: "2025-09-30", p_filters: { weekday: 5 } },
        admin.token
      );
      const friBurger = (fri.json?.data ?? []).find((r) => r.menu_item_id === itemA.id);
      check(
        "el «viernes del plato A» da exacto: 12 unidades en 4 pedidos",
        fri.json?.ok === true &&
          friBurger?.units === 12 &&
          friBurger?.orders === 4 &&
          fri.json?.sample?.orders === 4,
        JSON.stringify(friBurger)
      );

      const heat = await rpc(
        "mkt_sales_heatmap",
        {
          p_from: "2025-09-01",
          p_to: "2025-09-30",
          p_filters: { menu_item_id: itemA.id },
        },
        admin.token
      );
      const peak = (heat.json?.data ?? []).sort((a, b) => b.units - a.units)[0];
      check(
        "la hora pico es el viernes a las 19:00 (zona de Ecuador)",
        peak?.weekday === 5 && peak?.hour === 19 && peak?.units === 12,
        JSON.stringify(peak)
      );

      const pat = await rpc(
        "mkt_weekday_patterns",
        {
          p_from: "2025-09-01",
          p_to: "2025-09-30",
          p_filters: { menu_item_id: itemA.id },
        },
        admin.token
      );
      const friPat = (pat.json?.data ?? []).find((r) => r.weekday === 5);
      // 16 unidades en 30 días = 0,533 al día; los viernes, 3 al día → +462,5 %.
      check(
        "el patrón del viernes se calcula contra el promedio del rango (+462,5 %)",
        pat.json?.ok === true &&
          friPat?.weeks === 4 &&
          Math.abs(friPat?.pct_above - 462.5) < 0.1,
        JSON.stringify(friPat)
      );

      const aff = await rpc(
        "mkt_item_affinity",
        { p_from: "2025-09-01", p_to: "2025-09-30", p_filters: {} },
        admin.token
      );
      check(
        "los platos A y B salen juntos en los 8 pedidos",
        aff.json?.data?.[0]?.orders === 8,
        JSON.stringify(aff.json?.data?.[0])
      );

      const prep = await rpc(
        "mkt_prep_suggestion",
        { p_date: "2025-10-03" },
        admin.token
      );
      const prepBurger = (prep.json?.data ?? []).find((r) => r.menu_item_id === itemA.id);
      check(
        "la sugerencia para un viernes usa 8 semanas y el percentil 75: prepara 3 del plato A",
        prep.json?.window_weeks === 8 &&
          prep.json?.percentile === 75 &&
          prepBurger?.suggested_units === 3,
        JSON.stringify(prepBurger)
      );

      // H12 · el explorador da lo mismo que las RPC de H11 y rechaza lo que
      // no está en la lista blanca (inyección incluida) antes de armar SQL.
      const expl = await rpc(
        "mkt_explore",
        {
          p_from: "2025-09-01",
          p_to: "2025-09-30",
          p_dimensions: ["item", "weekday"],
          p_metrics: ["units", "orders"],
          p_filters: { weekday: 5 },
        },
        admin.token
      );
      const explRow = (expl.json?.data ?? []).find((r) => r.item === itemA.name);
      check(
        "mkt_explore coincide con mkt_sales_by_item: plato A los viernes = 12 unidades, 4 pedidos",
        expl.json?.ok === true &&
          explRow?.units === 12 &&
          explRow?.orders === 4 &&
          explRow?.weekday === 5,
        JSON.stringify(explRow)
      );
      const explBad = await Promise.all(
        [
          ["persona"],
          ["sector"],
          ["billing_id"],
          ["day; drop table orders"],
          ["day", "day"],
        ].map((dims) =>
          rpc(
            "mkt_explore",
            {
              p_from: "2025-09-01",
              p_to: "2025-09-30",
              p_dimensions: dims,
              p_metrics: ["orders"],
              p_filters: {},
            },
            admin.token
          )
        )
      );
      const explBadMetric = await rpc(
        "mkt_explore",
        {
          p_from: "2025-09-01",
          p_to: "2025-09-30",
          p_dimensions: ["day"],
          p_metrics: ["orders) from orders; --"],
          p_filters: {},
        },
        admin.token
      );
      check(
        "mkt_explore rechaza persona, sector, billing_id, inyección y repetidos (invalid_input)",
        explBad.every((r) => r.json?.error === "invalid_input") &&
          explBadMetric.json?.error === "invalid_input",
        explBad.map((r) => r.json?.error).join(",")
      );
      // H19 · el análisis por persona solo cuenta a quien dio el consentimiento
      // de cliente frecuente, y solo sus pedidos posteriores a darlo; al
      // retirarlo desaparece al instante; con el programa apagado no responde.
      {
        const ecuadorDay = (d) =>
          new Intl.DateTimeFormat("en-CA", {
            timeZone: "America/Guayaquil",
            year: "numeric",
            month: "2-digit",
            day: "2-digit",
          }).format(d);
        const hoy = ecuadorDay(new Date());
        const ayer = ecuadorDay(new Date(Date.now() - 86_400_000));
        const antier = ecuadorDay(new Date(Date.now() - 2 * 86_400_000));
        const h19Filters = { p_from: antier, p_to: hoy, p_filters: {} };
        const wasClientes =
          (await rpc("get_module_switches", {}, admin.token)).json?.data
            ?.module_clientes === true;
        await rpc(
          "set_module_switch",
          { p_key: "module_clientes", p_enabled: true },
          admin.token
        );
        // Un pedido del cliente ANTES de dar el consentimiento (ayer).
        const clientOrder = async (createdAt) => {
          const r = await rpc(
            "create_order",
            {
              p_order: {
                consent_version: CONSENT,
                customer_name: TAG,
                order_type: "restaurante",
                payment_method: "efectivo",
              },
              p_items: [{ menu_item_id: itemA.id, quantity: 2 }],
            },
            client.token
          );
          if (!r.json?.ok) return null;
          seeded.push(r.json.order_id);
          // 3.3: se cobra por la RPC; la fecha, aparte y desde D51 con
          // service_role (por la API solo cambia el estado).
          await charge(r.json.order_id, admin.token);
          if (createdAt)
            await rest("PATCH", `orders?id=eq.${r.json.order_id}`, {
              token: mintServiceRole(),
              body: { created_at: createdAt },
            });
          return r.json.order_id;
        };
        const before = await clientOrder(`${ayer}T12:00:00-05:00`);
        const granted = await rpc(
          "set_my_consent",
          { p_purpose: "cliente_frecuente", p_granted: true },
          client.token
        );
        const after1 = await clientOrder(null);
        const after2 = await clientOrder(null);
        check(
          "H19: el cliente dio el consentimiento y tiene un pedido anterior y dos posteriores",
          granted.json?.ok === true && Boolean(before && after1 && after2),
          JSON.stringify(granted.json)
        );
        const insights = await rpc("mkt_customer_insights", h19Filters, admin.token);
        const me = (insights.json?.data ?? []).find(
          (r) => r.person === `p:${client.uid}`
        );
        check(
          "H19: solo cuentan los pedidos posteriores al consentimiento (2 de 3) y su plato",
          insights.json?.ok === true &&
            me?.orders === 2 &&
            me?.kind === "web" &&
            me?.top_items?.[0]?.item === itemA.name &&
            me?.top_items?.[0]?.units === 4,
          JSON.stringify(me)
        );
        const regular = await rpc(
          "mkt_customer_weekday_regularity",
          h19Filters,
          admin.token
        );
        const meReg = (regular.json?.data ?? []).find(
          (r) => r.person === `p:${client.uid}`
        );
        check(
          "H19: la regularidad por día cuenta los mismos 2 pedidos (hoy, 100 %)",
          regular.json?.ok === true && meReg?.orders === 2 && meReg?.share === 100,
          JSON.stringify(meReg)
        );
        const buyers = await rpc(
          "mkt_top_customers_by_item",
          { ...h19Filters, p_filters: { menu_item_id: itemA.id } },
          admin.token
        );
        const buyer = buyers.json?.data?.[0]?.top?.find(
          (b) => b.person === `p:${client.uid}`
        );
        check(
          "H19: quien más compra el plato A entre los que consintieron: 4 unidades en 2 pedidos",
          buyers.json?.ok === true && buyer?.units === 4 && buyer?.orders === 2,
          JSON.stringify(buyers.json?.data?.[0])
        );
        const explPerson = await rpc(
          "mkt_explore",
          {
            p_from: antier,
            p_to: hoy,
            p_dimensions: ["person"],
            p_metrics: ["orders", "units"],
            p_filters: { person: `p:${client.uid}` },
          },
          admin.token
        );
        check(
          "H19: el Explorador cruza por persona (con consentimiento): 2 pedidos, 4 unidades",
          explPerson.json?.ok === true &&
            explPerson.json?.data?.length === 1 &&
            explPerson.json?.data?.[0]?.orders === 2 &&
            explPerson.json?.data?.[0]?.units === 4 &&
            explPerson.json?.sample?.orders === 2,
          JSON.stringify(explPerson.json?.data)
        );
        const asClient = await rpc("mkt_customer_insights", h19Filters, client.token);
        check(
          "H19: un cliente no ve el análisis (forbidden)",
          asClient.json?.error === "forbidden",
          JSON.stringify(asClient.json)
        );
        await rpc(
          "set_my_consent",
          { p_purpose: "cliente_frecuente", p_granted: false },
          client.token
        );
        const withdrawn = await rpc("mkt_customer_insights", h19Filters, admin.token);
        check(
          "H19: al retirar el consentimiento la persona desaparece al instante",
          withdrawn.json?.ok === true &&
            !(withdrawn.json?.data ?? []).some((r) => r.person === `p:${client.uid}`),
          JSON.stringify(withdrawn.json?.sample)
        );
        await rpc(
          "set_module_switch",
          { p_key: "module_clientes", p_enabled: false },
          admin.token
        );
        const off = await rpc("mkt_customer_insights", h19Filters, admin.token);
        const explOff = await rpc(
          "mkt_explore",
          {
            p_from: antier,
            p_to: hoy,
            p_dimensions: ["person"],
            p_metrics: ["orders"],
            p_filters: {},
          },
          admin.token
        );
        check(
          "H19: con el programa apagado, el análisis y la dimensión «persona» responden module_disabled",
          off.json?.error === "module_disabled" &&
            explOff.json?.error === "module_disabled",
          `${off.json?.error},${explOff.json?.error}`
        );
        await rpc(
          "set_module_switch",
          { p_key: "module_clientes", p_enabled: wasClientes },
          admin.token
        );
      }
      // H20 · el mapa de sectores: un sector con menos de k pedidos no muestra
      // cifras; la vista materializada y las RPC no las lee nadie fuera del
      // administrador; el Explorador cruza por sector con la misma regla.
      {
        const mapaWas =
          (await rpc("get_module_switches", {}, admin.token)).json?.data?.module_mapa ===
          true;
        await rpc(
          "set_module_switch",
          { p_key: "module_mapa", p_enabled: true },
          admin.token
        );
        // Dos puntos de Quito en parroquias distintas (delivery_zone_for da el nombre).
        const points = [
          [-0.1855, -78.4853],
          [-0.2201, -78.5123],
          [-0.0963, -78.4728],
          [-0.3059, -78.5518],
          [-0.125, -78.501],
        ];
        const zones = [];
        for (const [lat, lng] of points) {
          const z = (await rpc("delivery_zone_for", { p_lat: lat, p_lng: lng })).json;
          if (z?.ok && z.zone && !zones.some((x) => x.name === z.zone)) {
            zones.push({ name: z.zone, lat, lng, id: null });
          }
          if (zones.length === 2) break;
        }
        const zoneOrder = async (z) => {
          const r = await rpc("create_order", {
            p_order: {
              customer_name: `${TAG} sector`,
              // Un cliente distinto por pedido: la regla k cuenta personas.
              customer_phone: `09${String(Math.floor(Math.random() * 1e8)).padStart(8, "0")}`,
              order_type: "domicilio",
              ...(await transfer()),
              address: "Av. de prueba 790",
              consent_version: CONSENT,
              location: { lat: z.lat, lng: z.lng, source: "pin" },
            },
            p_items: [{ menu_item_id: itemA.id, quantity: 1 }],
          });
          if (!r.json?.order_id) return null;
          seeded.push(r.json.order_id);
          await charge(r.json.order_id, admin.token);
          if (!z.id) {
            const row = await rest(
              "GET",
              `order_delivery?order_id=eq.${r.json.order_id}&select=zone_id`,
              { token: admin.token }
            );
            z.id = row.json?.[0]?.zone_id ?? null;
          }
          return r.json.order_id;
        };
        const [zoneA, zoneB] = zones;
        const seededZones =
          zones.length === 2 &&
          Boolean(await zoneOrder(zoneA)) &&
          Boolean(await zoneOrder(zoneA)) &&
          Boolean(await zoneOrder(zoneA)) &&
          Boolean(await zoneOrder(zoneB)) &&
          Boolean(await zoneOrder(zoneB)) &&
          Boolean(zoneA.id && zoneB.id && zoneA.id !== zoneB.id);
        check(
          "H20: tres pedidos en un sector y dos en otro, con ubicación",
          seededZones,
          `sectores=${zones.map((z) => z.name).join(",")}`
        );
        const hoyEc = new Intl.DateTimeFormat("en-CA", {
          timeZone: "America/Guayaquil",
          year: "numeric",
          month: "2-digit",
          day: "2-digit",
        }).format(new Date());
        const zoneFilters = { p_from: hoyEc, p_to: hoyEc, p_filters: {} };
        const byZone = await rpc("mkt_sales_by_zone", zoneFilters, admin.token);
        const feats = byZone.json?.data?.features ?? [];
        const featA = feats.find((f) => f.properties?.zone_id === zoneA?.id);
        const featB = feats.find((f) => f.properties?.zone_id === zoneB?.id);
        check(
          "H20: el sector con 3 pedidos de 3 clientes muestra cifras y el de 2 queda sin cifras (k ≥ 3); los polígonos vienen simplificados",
          byZone.json?.ok === true &&
            featA?.properties?.shown === true &&
            featA?.properties?.orders >= 3 &&
            featB?.properties?.shown === false &&
            featB?.properties?.orders === null &&
            byZone.json?.hidden >= 1 &&
            typeof featA?.geometry?.type === "string",
          `A=${JSON.stringify(featA?.properties?.orders)} B=${JSON.stringify(featB?.properties?.orders)}`
        );
        const matviewAnon = await rest("GET", "zone_daily_stats?select=day&limit=1");
        const matviewClient = await rest("GET", "zone_daily_stats?select=day&limit=1", {
          token: client.token,
        });
        const byZoneClient = await rpc("mkt_sales_by_zone", zoneFilters, client.token);
        check(
          "H20: anon y un cliente no leen zone_daily_stats ni mkt_sales_by_zone",
          matviewAnon.status >= 400 &&
            matviewClient.status >= 400 &&
            byZoneClient.json?.error === "forbidden",
          `${matviewAnon.status}/${matviewClient.status}/${byZoneClient.json?.error}`
        );
        const refreshed = await rpc("mkt_refresh_zone_stats", {}, admin.token);
        const stats = await rpc(
          "mkt_zone_stats",
          { p_from: hoyEc, p_to: hoyEc },
          admin.token
        );
        const rowA = (stats.json?.data ?? []).find((r) => r.zone_id === zoneA?.id);
        const rowB = (stats.json?.data ?? []).find((r) => r.zone_id === zoneB?.id);
        check(
          "H20: la comparativa (vista materializada refrescada a pedido) trae el sector con 3 pedidos de 3 clientes y no el de 2",
          refreshed.json?.ok === true &&
            stats.json?.ok === true &&
            rowA?.orders >= 3 &&
            !rowB,
          JSON.stringify(rowA)
        );
        const explZone = await rpc(
          "mkt_explore",
          {
            p_from: hoyEc,
            p_to: hoyEc,
            p_dimensions: ["zone"],
            p_metrics: ["orders"],
            p_filters: {},
          },
          admin.token
        );
        const explA = (explZone.json?.data ?? []).find((r) => r.zone === zoneA?.name);
        const explB = (explZone.json?.data ?? []).find((r) => r.zone === zoneB?.name);
        check(
          "H20: el Explorador cruza por sector con la misma regla k (el de 2 pedidos no sale)",
          explZone.json?.ok === true && explA?.orders >= 3 && !explB,
          JSON.stringify(explZone.json?.data)
        );
        await rpc(
          "set_module_switch",
          { p_key: "module_mapa", p_enabled: mapaWas },
          admin.token
        );
      }
      // Mapa por sectores (2026-10-15): la regla k sobre personas (un sector
      // con 3 pedidos de un solo cliente no da cifras, tampoco en la
      // comparativa ni en el Explorador), los totales solo de los sectores con
      // cifras, delivery_orders exacto, el mapa sin persona ni sector, cada
      // filtro de la barra cambia el mapa, ningún dato personal en la
      // respuesta, los clientes del programa (solo con consentimiento, cada
      // grupo en 0 o en k o más), que las funciones de la semilla R37 ya no
      // existen (F-18) y cada punto base de la demostración dentro de su
      // parroquia. Una ventana al azar de 2023-2024: lo que deje una corrida
      // caída no se cruza con esta.
      {
        const DAY_MS = 86_400_000;
        const WINDOW_DAYS = 9;
        const WINDOW_SPREAD_DAYS = 600;
        const startMs =
          Date.UTC(2023, 0, 2) + Math.floor(Math.random() * WINDOW_SPREAD_DAYS) * DAY_MS;
        const dayKey = (i) => new Date(startMs + i * DAY_MS).toISOString().slice(0, 10);
        const range = { p_from: dayKey(0), p_to: dayKey(WINDOW_DAYS - 1) };
        const phone = () =>
          `09${String(Math.floor(Math.random() * 1e8)).padStart(8, "0")}`;
        const [p1, p2, p3, p4] = [phone(), phone(), phone(), phone()];
        const ADDRESS = "Av. de prueba 1100";
        const switches = (await rpc("get_module_switches", {}, admin.token)).json?.data;
        const mapaWas = switches?.module_mapa === true;
        const clientesWas = switches?.module_clientes === true;
        const setModule = (key, enabled) =>
          rpc("set_module_switch", { p_key: key, p_enabled: enabled }, admin.token);
        await setModule("module_mapa", true);
        // Un punto de cada parroquia, de los barrios de la demostración.
        const [carcelen, ponceano] = DEMO_BARRIOS.map((b) => b.points[0]);
        const zoneOf = async ([lat, lng]) =>
          (await rpc("delivery_zone_for", { p_lat: lat, p_lng: lng }, admin.token)).json
            ?.zone;
        const sectorOrder = async (ph, point, day, extra = {}, token = admin.token) => {
          const r = await rpc(
            "create_order",
            {
              p_order: {
                customer_name: `${TAG} mapa`,
                customer_phone: ph,
                order_type: "domicilio",
                payment_method: "efectivo",
                address: ADDRESS,
                ...(point
                  ? { location: { lat: point[0], lng: point[1], source: "pin" } }
                  : {}),
                ...extra,
              },
              p_items: [{ menu_item_id: itemA.id, quantity: 1 }],
            },
            token
          );
          if (!r.json?.order_id) return null;
          seeded.push(r.json.order_id);
          if (day) {
            // D51: la fecha, con service_role (por la API solo cambia el estado).
            await rest("PATCH", `orders?id=eq.${r.json.order_id}`, {
              token: mintServiceRole(),
              body: { created_at: `${day}T19:00:00-05:00` },
            });
          }
          return r.json.order_id;
        };
        // Carcelén: p1 tres veces, p2 y p3 una (5 pedidos de 3 clientes);
        // Ponceano: p4 tres veces (3 pedidos de un solo cliente); p2 otra vez
        // sin ubicación, y un pedido para llevar (no es domicilio).
        const ids = [
          await sectorOrder(p1, carcelen, dayKey(0)),
          await sectorOrder(p1, carcelen, dayKey(1)),
          await sectorOrder(p1, carcelen, dayKey(2)),
          await sectorOrder(p2, carcelen, dayKey(3)),
          await sectorOrder(p3, carcelen, dayKey(4)),
          await sectorOrder(p4, ponceano, dayKey(5)),
          await sectorOrder(p4, ponceano, dayKey(6)),
          await sectorOrder(p4, ponceano, dayKey(7)),
          await sectorOrder(p2, null, dayKey(8)),
          await sectorOrder(phone(), null, dayKey(4), {
            order_type: "para_llevar",
            address: undefined,
          }),
        ];
        const [zoneC, zoneP] = [await zoneOf(carcelen), await zoneOf(ponceano)];
        check(
          "Mapa por sectores: nueve domicilios de prueba, ocho con ubicación en dos parroquias, y uno para llevar",
          ids.every(Boolean) && zoneC === "Carcelén" && zoneP === "Ponceano",
          `${ids.filter(Boolean).length} pedidos; ${zoneC}/${zoneP}`
        );
        const byZoneMap = async (filters = {}, window = range) =>
          (await rpc("mkt_sales_by_zone", { ...window, p_filters: filters }, admin.token))
            .json;
        const props = (r, name) =>
          (r?.data?.features ?? []).find((f) => f.properties?.name === name)?.properties;
        const all = await byZoneMap();
        const c = props(all, "Carcelén");
        const p = props(all, "Ponceano");
        check(
          "Mapa por sectores: delivery_orders cuenta exacto los domicilios, con y sin ubicación (el para llevar no)",
          all?.ok === true && all?.delivery_orders === 9,
          `delivery_orders=${all?.delivery_orders}`
        );
        check(
          "Mapa por sectores: regla k sobre personas, Carcelén (5 pedidos de 3 clientes) da cifras y Ponceano (3 pedidos de 1 cliente) ninguna",
          c?.shown === true &&
            c?.orders === 5 &&
            c?.top_items?.[0]?.item === itemA.name &&
            p?.shown === false &&
            p?.orders === null &&
            p?.revenue === null &&
            p?.peak_hour === null &&
            (p?.top_items ?? []).length === 0,
          `C=${JSON.stringify([c?.shown, c?.orders])} P=${JSON.stringify([p?.shown, p?.orders, p?.revenue])}`
        );
        check(
          "Mapa por sectores: los totales y la muestra solo suman los sectores con cifras (lo de Ponceano no se cuela)",
          all?.totals?.orders === 5 &&
            all?.sample?.orders === 5 &&
            all?.totals?.zones_shown === 1 &&
            all?.hidden === 1,
          JSON.stringify({
            totals: all?.totals,
            sample: all?.sample,
            hidden: all?.hidden,
          })
        );
        const personMap = await byZoneMap({ person: `p:${ZERO}` });
        const zoneMap = await byZoneMap({ zone: p?.zone_id ?? ZERO });
        check(
          "Mapa por sectores: el mapa no se filtra por persona ni por sector (invalid_input): ni dónde vive alguien ni la cifra de un sector con menos de k",
          personMap?.error === "invalid_input" &&
            zoneMap?.error === "invalid_input" &&
            zoneMap?.totals === undefined,
          `${personMap?.error} / ${zoneMap?.error}`
        );
        const text = JSON.stringify(all);
        const shown = JSON.stringify(
          (all?.data?.features ?? []).map((f) => f.properties)
        );
        check(
          "Mapa por sectores: la respuesta no trae teléfonos, nombres, direcciones, claves de cliente ni coordenadas de un pedido",
          [p1, p2, p3, p4, `${TAG} mapa`, ADDRESS, "t:", "persons"].every(
            (s) => !text.includes(s)
          ) && !/"(lat|lng|cell_id|customer_|phone|address|person)/.test(shown),
          "sin datos personales"
        );
        // La comparativa y el Explorador, con la misma regla.
        await rpc("mkt_refresh_zone_stats", {}, admin.token);
        const stats = await rpc("mkt_zone_stats", range, admin.token);
        const statNames = (stats.json?.data ?? []).map((r) => r.name);
        const explore = (dims, filters = {}) =>
          rpc(
            "mkt_explore",
            { ...range, p_dimensions: dims, p_metrics: ["orders"], p_filters: filters },
            admin.token
          );
        const explZone = await explore(["zone"]);
        const explNames = (explZone.json?.data ?? []).map((r) => r.zone);
        check(
          "Mapa por sectores: la comparativa y el Explorador piden k pedidos de k clientes por sector (Carcelén sí, Ponceano no)",
          stats.json?.ok === true &&
            statNames.includes("Carcelén") &&
            !statNames.includes("Ponceano") &&
            stats.json?.hidden === 1 &&
            explZone.json?.ok === true &&
            explNames.includes("Carcelén") &&
            !explNames.includes("Ponceano"),
          `${JSON.stringify(statNames)} / ${JSON.stringify(explNames)}`
        );
        const explDayInC = await explore(["day"], { zone: c?.zone_id ?? ZERO });
        const explZoneInC = await explore(["zone"], { zone: c?.zone_id ?? ZERO });
        check(
          "Mapa por sectores: con el filtro de sector, cada fila del Explorador también pide k pedidos de k clientes (un día de Carcelén tiene uno solo)",
          explDayInC.json?.ok === true &&
            explDayInC.json?.data?.length === 0 &&
            explZoneInC.json?.data?.length === 1 &&
            explZoneInC.json?.data?.[0]?.orders === 5,
          `${JSON.stringify(explDayInC.json?.data)} / ${JSON.stringify(explZoneInC.json?.data)}`
        );
        const crosses = [
          await explore(["person", "zone"]),
          await explore(["zone"], { person: `p:${ZERO}` }),
          await explore(["person"], { zone: c?.zone_id ?? ZERO }),
        ];
        check(
          "Mapa por sectores: el Explorador no cruza persona con sector, ni como dimensión ni como filtro (invalid_input)",
          crosses.every((r) => r.json?.error === "invalid_input"),
          crosses.map((r) => r.json?.error).join(",")
        );
        // Cada filtro de la barra llega al mapa: con él, Carcelén baja de k o desaparece.
        const { json: itemRow } = await rest(
          "GET",
          `menu_items?select=category&id=eq.${itemA.id}`,
          { token: admin.token }
        );
        const category = itemRow?.[0]?.category;
        const filtered = {
          weekday: { weekday: new Date(startMs).getUTCDay() },
          horas: { hour_from: 20, hour_to: 23 },
          tipo: { order_type: "para_llevar" },
          canal: { channel: "web" },
          plato: { menu_item_id: itemB.id },
          categoria: { category: category === "bebidas" ? "parrilla" : "bebidas" },
        };
        const shownWith = {};
        for (const [name, f] of Object.entries(filtered))
          shownWith[name] = props(await byZoneMap(f), "Carcelén")?.shown;
        const keep = await byZoneMap({
          menu_item_id: itemA.id,
          channel: "local",
          category,
        });
        check(
          "Mapa por sectores: el día, las horas, el tipo, el canal, el plato y la categoría cambian el mapa",
          Object.values(shownWith).every((v) => v === false) &&
            props(keep, "Carcelén")?.orders === 5,
          JSON.stringify(shownWith)
        );

        // Los clientes del programa: un invitado nunca cuenta (p1 pidió 3 veces).
        await setModule("module_clientes", true);
        const progOn = await byZoneMap();
        const personOn = await byZoneMap({ person: `p:${ZERO}` });
        await setModule("module_clientes", false);
        const progOff = await byZoneMap();
        const [cOn, cOff] = [props(progOn, "Carcelén"), props(progOff, "Carcelén")];
        check(
          "Mapa por sectores: un invitado sin consentimiento no cuenta como cliente del programa (ni frecuente ni ocasional), encendido o apagado",
          progOn?.program_on === true &&
            cOn?.shown === true &&
            cOn?.customers_frequent === null &&
            cOn?.customers_occasional === null &&
            progOff?.program_on === false &&
            cOff?.customers_frequent === null &&
            cOff?.customers_occasional === null,
          JSON.stringify([cOn?.customers_frequent, cOn?.customers_occasional])
        );
        check(
          "Mapa por sectores: con el programa encendido, el mapa tampoco se filtra por persona (invalid_input)",
          personOn?.error === "invalid_input",
          JSON.stringify(personOn)
        );
        // Tres miembros del local con su consentimiento y un invitado que pide
        // tres veces, hoy (solo cuentan los pedidos posteriores a dar el
        // consentimiento) y en un sector lejano al azar, donde nadie más pide.
        const REMOTE = [
          ["Puéllaro", [0.0706, -78.3858]],
          ["Perucho", [0.1158, -78.4277]],
          ["Chavezpamba", [0.1258, -78.4071]],
          ["San José de Minas", [0.1829, -78.4327]],
        ];
        const [remoteName, remotePoint] =
          REMOTE[Math.floor(Math.random() * REMOTE.length)];
        const today = new Intl.DateTimeFormat("en-CA", {
          timeZone: "America/Guayaquil",
          year: "numeric",
          month: "2-digit",
          day: "2-digit",
        }).format(new Date());
        const todayRange = { p_from: today, p_to: today };
        const members = [];
        const counts = new Map();
        await setModule("module_clientes", true);
        try {
          for (let i = 0; i < 3; i++) {
            const reg = await rpc(
              "register_loyalty_member",
              {
                p_name: `${TAG} mapa ${i}`,
                p_cedula: syntheticCedula(),
                p_promotions: false,
                p_form_signed: true,
              },
              admin.token
            );
            if (reg.json?.member?.id) members.push(reg.json.member.id);
          }
          const memberOrders = async (memberId, n) => {
            for (let i = 0; i < n; i++)
              if (
                await sectorOrder(phone(), remotePoint, null, {
                  loyalty_member_id: memberId,
                })
              )
                counts.set(memberId, (counts.get(memberId) ?? 0) + 1);
          };
          const guest = phone();
          for (let i = 0; i < 3; i++) await sectorOrder(guest, remotePoint, null);
          for (const id of members) await memberOrders(id, 1);
          // Lo que debería decir la base con estos pedidos por miembro.
          const expected = (min, k) => {
            const n = [...counts.values()];
            const frequent = n.filter((x) => x >= min).length;
            const occasional = n.length - frequent;
            const safe = (x) => x === 0 || x >= k;
            return frequent + occasional >= k && safe(frequent) && safe(occasional)
              ? [frequent, occasional]
              : [null, null];
          };
          const remote = async () => {
            const r = await byZoneMap({}, todayRange);
            const z = props(r, remoteName);
            return {
              shown: z?.shown,
              min: r?.frequent_min,
              got: [z?.customers_frequent, z?.customers_occasional],
              want: expected(r?.frequent_min, r?.k),
            };
          };
          const same = (s) => JSON.stringify(s.got) === JSON.stringify(s.want);
          // Los tres con un pedido: 0 frecuentes y 3 ocasionales. Después, uno
          // llega a «frecuente» (1 y 2: no se separan) y luego los tres (3 y 0).
          const step1 = await remote();
          const toFrequent = Math.max((step1.min ?? 0) - 1, 1);
          await memberOrders(members[0], toFrequent);
          const step2 = await remote();
          await memberOrders(members[1], toFrequent);
          await memberOrders(members[2], toFrequent);
          const step3 = await remote();
          check(
            `Mapa por sectores: los clientes del programa (${remoteName}) se separan solo con cada grupo en 0 o en k o más, y el invitado que pidió 3 veces no cuenta`,
            members.length === 3 &&
              step1.shown === true &&
              same(step1) &&
              step1.want[1] === 3 &&
              same(step2) &&
              step2.want[0] === null &&
              same(step3) &&
              step3.want[0] === 3,
            JSON.stringify({ step1, step2, step3 })
          );
          await rpc(
            "withdraw_member_consent",
            { p_member_id: members[2], p_purpose: "cliente_frecuente" },
            admin.token
          );
          counts.delete(members[2]);
          const withdrawn = await remote();
          await setModule("module_clientes", false);
          const off = await byZoneMap({}, todayRange);
          const offZone = props(off, remoteName);
          check(
            "Mapa por sectores: al retirar el consentimiento deja de contar al instante, y con el programa apagado no se separa a nadie",
            same(withdrawn) &&
              withdrawn.want[0] === null &&
              off?.program_on === false &&
              offZone?.shown === true &&
              offZone?.customers_frequent === null,
            JSON.stringify({ withdrawn, off: offZone?.customers_frequent })
          );
        } finally {
          for (const id of members)
            await rpc(
              "withdraw_member_consent",
              { p_member_id: id, p_purpose: "cliente_frecuente" },
              admin.token
            );
          await setModule("module_clientes", clientesWas);
        }

        // F-18 (docs/41): «quitar de la base la exención de la semilla R37 y
        // retirar su sembrador». Las ubicaciones de demostración
        // (demo_set_delivery_locations y demo_clear_delivery_locations) e
        // is_demo_order se borraron: por la API ya no existen (404, PGRST202
        // o 42883 si la caché de PostgREST aún no se recargó), tampoco para el
        // admin.
        const seedGone = [];
        for (const [name, args] of [
          ["demo_set_delivery_locations", { p_rows: [] }],
          ["demo_clear_delivery_locations", { p_order_ids: [] }],
          ["is_demo_order", { p_client_ref: ZERO }],
        ]) {
          const r = await rpc(name, args, admin.token);
          if (r.status !== 404)
            seedGone.push(`${name}: ${r.status} ${r.json?.code ?? ""}`);
        }
        check(
          "F-18: las funciones de la semilla R37 ya no están en la base (404, también para el admin)",
          seedGone.length === 0,
          seedGone.join("; ")
        );
        // Cada punto base de la demostración, y las cuatro esquinas de su
        // desvío, caen en su parroquia (contra los polígonos de la base).
        const misplaced = [];
        for (const b of DEMO_BARRIOS) {
          for (const [bLat, bLng] of b.points) {
            for (const [dLat, dLng] of [
              [0, 0],
              [1, 1],
              [1, -1],
              [-1, 1],
              [-1, -1],
            ]) {
              const point = [
                bLat + dLat * DEMO_JITTER_DEG,
                bLng + dLng * DEMO_JITTER_DEG,
              ];
              const zone = await zoneOf(point);
              if (zone !== b.name)
                misplaced.push(`${b.name} ${point.join(",")} → ${zone}`);
            }
          }
        }
        check(
          "Ubicaciones de demostración: cada punto base y su desvío caen en su parroquia",
          misplaced.length === 0,
          misplaced.slice(0, 3).join("; ")
        );
        await setModule("module_mapa", mapaWas);
      }
      const saved = await rpc(
        "mkt_save_query",
        {
          p_name: `${TAG} explorador`,
          p_from: "2025-09-01",
          p_to: "2025-09-30",
          p_dimensions: ["weekday"],
          p_metrics: ["orders"],
          p_filters: { channel: "local" },
        },
        admin.token
      );
      const savedDup = await rpc(
        "mkt_save_query",
        {
          p_name: `${TAG} EXPLORADOR`,
          p_from: null,
          p_to: null,
          p_dimensions: ["weekday"],
          p_metrics: ["orders"],
          p_filters: {},
        },
        admin.token
      );
      const savedBad = await rpc(
        "mkt_save_query",
        {
          p_name: `${TAG} mala`,
          p_from: null,
          p_to: null,
          p_dimensions: ["persona"],
          p_metrics: ["orders"],
          p_filters: {},
        },
        admin.token
      );
      const directInsert = await rest("POST", "mkt_saved_queries", {
        token: admin.token,
        body: { name: `${TAG} directo`, dimensions: ["day"], metrics: ["orders"] },
      });
      const savedList = await rest(
        "GET",
        `mkt_saved_queries?select=id,name&name=eq.${encodeURIComponent(`${TAG} explorador`)}`,
        { token: admin.token }
      );
      check(
        "mkt_save_query guarda, rechaza el nombre repetido y la dimensión inválida; el INSERT directo no pasa",
        saved.json?.ok === true &&
          savedDup.json?.error === "duplicate_name" &&
          savedBad.json?.error === "invalid_input" &&
          directInsert.status >= 400 &&
          savedList.json?.length === 1,
        `${saved.json?.error ?? "ok"} / ${savedDup.json?.error} / ${savedBad.json?.error} / POST ${directInsert.status}`
      );
      if (saved.json?.id) {
        // R6b-2: una consulta no se borra por la API; se archiva y se restaura.
        const delSaved = await rest(
          "DELETE",
          `mkt_saved_queries?id=eq.${saved.json.id}`,
          { token: admin.token }
        );
        const archived = await rpc(
          "mkt_archive_query",
          { p_id: saved.json.id, p_archived: true },
          admin.token
        );
        const restored = await rpc(
          "mkt_archive_query",
          { p_id: saved.json.id, p_archived: false },
          admin.token
        );
        check(
          "el admin no borra su consulta por REST; la archiva y la restaura (R6b-2)",
          delSaved.status >= 400 &&
            archived.json?.ok === true &&
            restored.json?.ok === true,
          `DELETE ${delSaved.status} · ${archived.json?.ok}/${restored.json?.ok}`
        );
        await rest("DELETE", `mkt_saved_queries?id=eq.${saved.json.id}`, {
          token: mintServiceRole(),
        });
      }
      const asAnonExplore = await rpc("mkt_explore", {
        p_from: "2025-09-01",
        p_to: "2025-09-30",
        p_dimensions: ["day"],
        p_metrics: ["orders"],
        p_filters: {},
      });
      check(
        "anon no puede ejecutar mkt_explore",
        asAnonExplore.status === 401 || asAnonExplore.status === 404,
        `HTTP ${asAnonExplore.status}`
      );

      const badFilter = await rpc(
        "mkt_sales_by_item",
        { p_from: "2025-09-01", p_to: "2025-09-30", p_filters: { weekday: 9 } },
        admin.token
      );
      const badRange = await rpc(
        "mkt_sales_by_item",
        { p_from: "2024-01-01", p_to: "2025-09-30", p_filters: {} },
        admin.token
      );
      check(
        "filtros y rangos inválidos se rechazan antes de castear (invalid_input)",
        badFilter.json?.error === "invalid_input" &&
          badRange.json?.error === "invalid_input",
        `${badFilter.json?.error} / ${badRange.json?.error}`
      );
      const asAnon = await rpc("mkt_sales_by_item", {
        p_from: "2025-09-01",
        p_to: "2025-09-30",
        p_filters: {},
      });
      check(
        "anon no puede ejecutar mkt_sales_by_item",
        asAnon.status === 401 || asAnon.status === 404,
        `HTTP ${asAnon.status}`
      );
    } finally {
      for (const id of seeded)
        await rest("DELETE", `orders?id=eq.${id}`, { token: mintServiceRole() });
    }
  }

  section("8j. Bitácora (G01): solo agregar, solo el admin la lee");
  {
    const anonRead = await rest("GET", "audit_log?select=id&limit=1");
    const anonInsert = await rest("POST", "audit_log", {
      body: { action: "x.y" },
    });
    const adminInsert = await rest("POST", "audit_log", {
      token: admin.token,
      body: { action: "x.y" },
    });
    const adminPatch = await rest("PATCH", "audit_log?id=gt.0", {
      token: admin.token,
      body: { action: "x.y" },
    });
    const adminDelete = await rest("DELETE", "audit_log?id=gt.0", { token: admin.token });
    const still = await rpc("audit_log_list", { p: {} }, admin.token);
    check(
      "anon no lee la bitácora y nadie la escribe, la edita ni la borra por la API (ni el admin)",
      noRows(anonRead) &&
        anonInsert.status >= 400 &&
        adminInsert.status >= 400 &&
        (adminPatch.status >= 400 || (adminPatch.json ?? []).length === 0) &&
        (adminDelete.status >= 400 || (adminDelete.json ?? []).length === 0) &&
        still.json?.ok === true,
      `anon ${anonRead.status}/${anonInsert.status} · admin POST ${adminInsert.status} PATCH ${adminPatch.status} DELETE ${adminDelete.status}`
    );
    if (CAN_TOUCH_SHARED) {
      const switches = await rpc("get_module_switches", {});
      await rpc(
        "set_module_switch",
        { p_key: "module_mapa", p_enabled: !(switches.json?.data?.module_mapa === true) },
        admin.token
      );
      await rpc(
        "set_module_switch",
        { p_key: "module_mapa", p_enabled: switches.json?.data?.module_mapa === true },
        admin.token
      );
      const listed = await rpc(
        "audit_log_list",
        { p: { action: "config.module_switched", actor: admin.uid } },
        admin.token
      );
      const rows = listed.json?.rows ?? [];
      check(
        "mover un interruptor deja dos filas en la bitácora, con el admin como autor y sin datos de más",
        rows.length >= 2 &&
          rows[0].actor === admin.uid &&
          rows[0].target_id === "module_mapa" &&
          typeof rows[0].detail?.enabled === "boolean" &&
          Object.keys(rows[0].detail).length === 1,
        JSON.stringify(rows[0] ?? null).slice(0, 160)
      );
    }
    const bad = await rpc("audit_log_list", { p: { from: "ayer" } }, admin.token);
    const cursor = await rpc("audit_log_list", { p: { before: "1;drop" } }, admin.token);
    check(
      "audit_log_list valida los filtros (invalid_input)",
      bad.json?.error === "invalid_input" && cursor.json?.error === "invalid_input",
      `${bad.json?.error} / ${cursor.json?.error}`
    );
  }

  section("8k. Sucursales y cajas (G02): sucursal y canal en cada pedido");
  {
    const tables = [
      "legal_entities",
      "org_unit_kinds",
      "org_units",
      "branches",
      "cash_registers",
      "branch_permits",
    ];
    const anonReads = await Promise.all(
      tables.map((t) => rest("GET", `${t}?select=id&limit=1`))
    );
    const adminWrite = await rest("POST", "branch_permits", {
      token: admin.token,
      body: { kind: "luae" },
    });
    check(
      "anon no lee las tablas de sucursales y el admin no escribe por REST",
      anonReads.every(noRows) && adminWrite.status >= 400,
      `${anonReads.map((r) => r.status).join(",")} / POST ${adminWrite.status}`
    );
    const branches =
      (
        await rest("GET", "branches?select=id,is_default,status,org_unit_id", {
          token: admin.token,
        })
      ).json ?? [];
    const main = branches.find((b) => b.is_default);
    const mainUnit = main?.org_unit_id ?? null;
    const registers =
      (
        await rest(
          "GET",
          `cash_registers?select=id,kind,name,active&branch_id=eq.${main?.id}`,
          { token: admin.token }
        )
      ).json ?? [];
    const orphans = await rest("GET", "orders?select=id&branch_id=is.null&limit=1", {
      token: admin.token,
    });
    const noChannel = await rest("GET", "orders?select=id&channel=is.null&limit=1", {
      token: admin.token,
    });
    check(
      "hay una sucursal principal con su caja web y ningún pedido sin sucursal ni canal",
      !!main &&
        registers.some((r) => r.kind === "web") &&
        (orphans.json ?? []).length === 0 &&
        (noChannel.json ?? []).length === 0,
      `principal=${!!main} cajas=${registers.map((r) => r.kind).join(",")} sin sucursal=${orphans.json?.length} sin canal=${noChannel.json?.length}`
    );
    const switches = await rpc("get_module_switches", {});
    const multiBefore = switches.json?.data?.module_sucursales === true;
    const closeMain = await rpc(
      "save_branch",
      { p: { id: main?.id, name: "Matriz", status: "closed" } },
      admin.token
    );
    const createdOrders = [];
    const webOrder = await rpc("create_order", {
      p_order: {
        customer_name: `${TAG} canal web`,
        customer_phone: "0988880201",
        order_type: "para_llevar",
        ...(await transfer()),
        consent_version: CONSENT,
      },
      p_items: [normal],
    });
    const panelOrder = await rpc(
      "create_order",
      {
        p_order: {
          customer_name: `${TAG} canal local`,
          order_type: "para_llevar",
          payment_method: "efectivo",
        },
        p_items: [normal],
      },
      admin.token
    );
    const badBranch = await rpc(
      "create_order",
      {
        p_order: {
          customer_name: `${TAG} sucursal mala`,
          order_type: "para_llevar",
          payment_method: "efectivo",
          branch_id: "00000000-0000-0000-0000-000000000000",
        },
        p_items: [normal],
      },
      admin.token
    );
    for (const r of [webOrder, panelOrder])
      if (r.json?.order_id) createdOrders.push(r.json.order_id);
    const rows =
      createdOrders.length > 0
        ? ((
            await rest(
              "GET",
              `orders?select=id,branch_id,channel&id=in.(${createdOrders.join(",")})`,
              { token: admin.token }
            )
          ).json ?? [])
        : [];
    const byId = Object.fromEntries(rows.map((r) => [r.id, r]));
    check(
      "create_order pone la sucursal principal y el canal (web o el del tipo), y rechaza una sucursal que no existe",
      byId[webOrder.json?.order_id]?.channel === "web" &&
        byId[webOrder.json?.order_id]?.branch_id === main?.id &&
        byId[panelOrder.json?.order_id]?.channel === "takeaway" &&
        badBranch.json?.error === "invalid_input" &&
        closeMain.json?.error === "invalid_state",
      `${JSON.stringify(rows)} / ${badBranch.json?.error} / cerrar principal: ${closeMain.json?.error}`
    );
    const newBranch = multiBefore
      ? null
      : await rpc("save_branch", { p: { name: `${TAG} Norte` } }, admin.token);
    if (newBranch) {
      check(
        "sin module_sucursales no se abre otra sucursal",
        newBranch.json?.error === "module_disabled",
        newBranch.json?.error
      );
    }
    if (CAN_TOUCH_SHARED) {
      // Cajas (G02b). La guarda de la única caja activa se prueba ANTES de
      // crear otra: con dos activas no salta y la principal quedaría
      // desactivada de verdad. El finally la restaura si llegó a cambiar.
      const activePos = registers.filter((r) => r.kind === "pos" && r.active);
      const onlyPos = activePos.length === 1 ? activePos[0] : null;
      const webReg = registers.find((r) => r.kind === "web");
      let newReg = null;
      try {
        if (onlyPos) {
          const keepOn = await rpc(
            "save_cash_register",
            { p: { id: onlyPos.id, name: onlyPos.name, active: false } },
            admin.token
          );
          check(
            "la única caja activa de la sucursal principal no se desactiva",
            keepOn.json?.error === "invalid_state",
            keepOn.json?.error ?? "ok"
          );
        } else {
          console.log(
            `  (omitido: la principal tiene ${activePos.length} cajas activas)`
          );
        }
        const created = await rpc(
          "save_cash_register",
          { p: { branch_id: main?.id, name: `${TAG} caja`, active: true } },
          admin.token
        );
        newReg = created.json?.id ?? null;
        const webDelete = await rpc(
          "delete_cash_register",
          { p_id: webReg?.id ?? "00000000-0000-0000-0000-000000000000" },
          admin.token
        );
        const newDelete = await rpc(
          "delete_cash_register",
          { p_id: newReg },
          admin.token
        );
        if (newDelete.json?.ok === true) newReg = null;
        const left = await rest("GET", `cash_registers?select=id&name=eq.${TAG} caja`, {
          token: admin.token,
        });
        const log = await rpc(
          "audit_log_list",
          { p: { action: "branch.cash_register_deleted" } },
          admin.token
        );
        const row = log.json?.rows?.[0];
        check(
          "una caja nueva se crea y se borra (la web no), y la bitácora dice cuál",
          created.json?.ok === true &&
            webDelete.json?.error === "invalid_state" &&
            newDelete.json?.ok === true &&
            (left.json ?? []).length === 0 &&
            row?.detail?.name === `${TAG} caja`,
          `crear ${created.json?.error ?? "ok"} / web ${webDelete.json?.error} / borrar ${newDelete.json?.error ?? "ok"} / quedan ${left.json?.length} / bitácora ${JSON.stringify(row?.detail ?? null)}`
        );
      } finally {
        // Primero la principal: si la guarda no saltó quedó desactivada y la
        // caja nueva sería la única activa (borrarla fallaría por eso mismo).
        if (onlyPos) {
          const now = await rest(
            "GET",
            `cash_registers?select=active&id=eq.${onlyPos.id}`,
            {
              token: admin.token,
            }
          );
          if (now.json?.[0]?.active === false) {
            await rpc(
              "save_cash_register",
              { p: { id: onlyPos.id, name: onlyPos.name, active: true } },
              admin.token
            );
          }
        }
        if (newReg) {
          const gone = await rpc("delete_cash_register", { p_id: newReg }, admin.token);
          // Si aun así no se borra, al menos no cuenta como «pos» activa en
          // la próxima corrida (si no, la comprobación se omitiría siempre).
          if (gone.json?.ok !== true) {
            await rpc(
              "save_cash_register",
              { p: { id: newReg, name: `${TAG} caja`, active: false } },
              admin.token
            );
          }
        }
      }

      const kinds =
        (await rest("GET", "org_unit_kinds?select=id&limit=1", { token: admin.token }))
          .json ?? [];
      await rpc(
        "set_module_switch",
        { p_key: "module_sucursales", p_enabled: true },
        admin.token
      );
      const units = [];
      try {
        const a = await rpc(
          "save_org_unit",
          { p: { name: `${TAG} País`, kind_id: kinds[0]?.id } },
          admin.token
        );
        if (a.json?.id) units.push(a.json.id);
        const b = await rpc(
          "save_org_unit",
          { p: { name: `${TAG} Ciudad`, kind_id: kinds[0]?.id, parent_id: a.json?.id } },
          admin.token
        );
        if (b.json?.id) units.unshift(b.json.id);
        const cycle = await rpc(
          "save_org_unit",
          {
            p: {
              id: a.json?.id,
              name: `${TAG} País`,
              kind_id: kinds[0]?.id,
              parent_id: b.json?.id,
            },
          },
          admin.token
        );
        const busyDelete = await rpc(
          "delete_org_unit",
          { p_id: a.json?.id },
          admin.token
        );
        check(
          "el árbol no admite ciclos ni borrar un nivel con niveles debajo",
          a.json?.ok === true &&
            b.json?.ok === true &&
            cycle.json?.error === "invalid_input" &&
            busyDelete.json?.error === "invalid_state",
          `${a.json?.error ?? "ok"} / ${b.json?.error ?? "ok"} / ciclo ${cycle.json?.error} / borrar ${busyDelete.json?.error}`
        );
        // Mover (G02b): el ciclo, subir arriba de todo (repetido: unchanged),
        // colgar la principal de un nivel y devolverla, y borrar el nivel vacío.
        const cycleMove = await rpc(
          "move_org_unit",
          { p: { id: a.json?.id, parent_id: b.json?.id } },
          admin.token
        );
        const up = await rpc(
          "move_org_unit",
          { p: { id: b.json?.id, parent_id: null } },
          admin.token
        );
        const again = await rpc(
          "move_org_unit",
          { p: { id: b.json?.id, parent_id: null } },
          admin.token
        );
        const hang = await rpc(
          "move_branch",
          { p: { id: main?.id, org_unit_id: a.json?.id } },
          admin.token
        );
        const back = await rpc(
          "move_branch",
          { p: { id: main?.id, org_unit_id: mainUnit } },
          admin.token
        );
        const freeDelete = await rpc(
          "delete_org_unit",
          { p_id: a.json?.id },
          admin.token
        );
        if (freeDelete.json?.ok === true) units.splice(units.indexOf(a.json?.id), 1);
        check(
          "mover un nivel rechaza el ciclo y lo sube arriba de todo (repetido: unchanged); la principal cuelga de un nivel y vuelve; el nivel vacío se borra",
          cycleMove.json?.error === "invalid_input" &&
            up.json?.ok === true &&
            up.json?.unchanged !== true &&
            again.json?.ok === true &&
            again.json?.unchanged === true &&
            hang.json?.ok === true &&
            back.json?.ok === true &&
            freeDelete.json?.ok === true,
          `ciclo ${cycleMove.json?.error} / subir ${up.json?.error ?? "ok"} / repetido ${again.json?.unchanged} / colgar ${hang.json?.error ?? "ok"} / volver ${back.json?.error ?? "ok"} / borrar ${freeDelete.json?.error ?? "ok"}`
        );
      } finally {
        // La principal vuelve a su nivel de antes (si no cambió, unchanged y sin bitácora).
        await rpc(
          "move_branch",
          { p: { id: main?.id, org_unit_id: mainUnit } },
          admin.token
        );
        for (const id of units) await rpc("delete_org_unit", { p_id: id }, admin.token);
        await rpc(
          "set_module_switch",
          { p_key: "module_sucursales", p_enabled: multiBefore },
          admin.token
        );
      }
    }
    for (const id of createdOrders)
      await rest("DELETE", `orders?id=eq.${id}`, { token: mintServiceRole() });
  }

  section("8l. Roles y permisos (G03): cada rol hace solo lo suyo (solo local)");
  if (!IS_LOCAL) {
    console.log("  (omitido: crea cuentas del personal; solo contra el Supabase local)");
  } else {
    const staffTokens = [];
    const created = [];
    const newStaff = async (label) => {
      const email = `staff-${label}-${Math.random().toString(16).slice(2, 8)}@ci.test`;
      const password = "Prueba-Personal-2026!";
      const r = await api("POST", "/auth/v1/signup", {
        body: {
          email,
          password,
          data: { full_name: `${TAG} ${label}`, consent_version: CONSENT },
        },
      });
      const session = {
        token: r.json?.access_token,
        uid: r.json?.user?.id,
        email,
        password,
      };
      if (session.token) staffTokens.push(session.token);
      return session;
    };
    const roles =
      (await rest("GET", "roles?select=id,system_key", { token: admin.token })).json ??
      [];
    const roleOf = (k) => roles.find((r) => r.system_key === k)?.id;
    const main = ((
      await rest("GET", "branches?select=id&is_default=eq.true", { token: admin.token })
    ).json ?? [])[0];
    const cashier = await newStaff("caja");
    const employee = await newStaff("empleado");
    try {
      const assignC = await rpc(
        "assign_staff_role",
        { p: { user_id: cashier.uid, role_id: roleOf("cashier"), branch_id: main?.id } },
        admin.token
      );
      const assignE = await rpc(
        "assign_staff_role",
        {
          p: { user_id: employee.uid, role_id: roleOf("employee"), branch_id: main?.id },
        },
        admin.token
      );
      const permsC = await rpc("my_permissions", {}, cashier.token);
      const permsE = await rpc("my_permissions", {}, employee.token);
      check(
        "el dueño asigna roles y cada persona ve solo sus permisos",
        assignC.json?.ok === true &&
          assignE.json?.ok === true &&
          permsC.json?.permissions?.includes("payments.confirm") &&
          JSON.stringify(permsE.json?.permissions) === JSON.stringify(["orders.view"]),
        `${assignC.json?.error ?? "ok"} / ${assignE.json?.error ?? "ok"} / ${JSON.stringify(permsE.json?.permissions)}`
      );

      // G03b: la señal de acceso en vivo.
      const signalC = await rest("GET", "panel_access_signals?select=user_id,version", {
        token: cashier.token,
      });
      const signalE = await rest("GET", "panel_access_signals?select=user_id,version", {
        token: employee.token,
      });
      const bumpDenied = await rpc(
        "bump_panel_access",
        { p_user: cashier.uid },
        cashier.token
      );
      check(
        "G03b: al asignar un rol sube la señal de esa persona, cada una ve solo su fila y nadie sube la señal por la API",
        signalC.json?.length === 1 &&
          signalC.json?.[0]?.user_id === cashier.uid &&
          signalC.json?.[0]?.version >= 1 &&
          signalE.json?.length === 1 &&
          signalE.json?.[0]?.user_id === employee.uid &&
          bumpDenied.status >= 400 &&
          "next_change_at" in (permsE.json ?? {}),
        `${JSON.stringify(signalC.json)} / ${JSON.stringify(signalE.json)} / bump ${bumpDenied.status}`
      );
      const signalE1 = signalE.json?.[0]?.version ?? 0;

      const readE = await rest("GET", "orders?select=id&limit=1", {
        token: employee.token,
      });
      const sale = await rpc(
        "create_order",
        {
          p_order: {
            customer_name: `${TAG} venta de caja`,
            order_type: "para_llevar",
            payment_method: "efectivo",
            status: "entregado",
            payment_status: "pagada",
          },
          p_items: [normal],
        },
        cashier.token
      );
      if (sale.json?.order_id) created.push(sale.json.order_id);
      const saleRow = (
        await rest(
          "GET",
          `orders?id=eq.${sale.json?.order_id}&select=created_by,paid_by,channel,payment_status,customer_id`,
          { token: admin.token }
        )
      ).json?.[0];
      check(
        "el empleado ve los pedidos; el encargado de caja vende y cobra, y queda quién lo hizo",
        (readE.json ?? []).length === 1 &&
          sale.json?.ok === true &&
          saleRow?.created_by === cashier.uid &&
          saleRow?.paid_by === cashier.uid &&
          saleRow?.channel === "takeaway" &&
          saleRow?.payment_status === "pagada" &&
          saleRow?.customer_id === null,
        `${readE.json?.length} / ${sale.json?.error ?? "ok"} / ${JSON.stringify(saleRow)}`
      );

      const target = created[0];
      // 1.7: la regla de formas de pago es solo del público; el personal con
      // orders.create registra un domicilio en efectivo (pedido por teléfono)
      // aunque la web no lo ofrezca.
      const phoneSale = await rpc(
        "create_order",
        {
          p_order: {
            customer_name: `${TAG} domicilio por teléfono`,
            order_type: "domicilio",
            address: "Av. de prueba 1.7",
            payment_method: "efectivo",
          },
          p_items: [normal],
        },
        cashier.token
      );
      if (phoneSale.json?.order_id) created.push(phoneSale.json.order_id);
      // Una reserva «pendiente» no la tiene el público con ningún interruptor:
      // prueba la excepción del personal aunque el efectivo contra entrega
      // esté encendido en esta base (revisión pr-5).
      const phoneReservation = await rpc(
        "create_order",
        {
          p_order: {
            customer_name: `${TAG} reserva por teléfono`,
            order_type: "reserva",
            people_count: 6,
            reservation_at: new Date(Date.now() + 3 * 86_400_000).toISOString(),
            payment_method: "pendiente",
          },
          p_items: [normal],
        },
        cashier.token
      );
      if (phoneReservation.json?.order_id) created.push(phoneReservation.json.order_id);
      check(
        "1.7: el encargado de caja registra un domicilio en efectivo y una reserva pendiente, sin comprobante (la regla de pago es del público)",
        phoneSale.json?.ok === true && phoneReservation.json?.ok === true,
        `${JSON.stringify(phoneSale.json)} / ${JSON.stringify(phoneReservation.json)}`
      );
      // 3.3 y 3.4: el cobro y su reversión solo por RPC. El encargado cobra con
      // confirm_payment (queda quién); revertir pide payments.refund, que no
      // tiene; y el PATCH del cobro da 403 a todos, también al dueño.
      const toCharge = await rpc(
        "create_order",
        {
          p_order: {
            customer_name: `${TAG} cobro con la RPC`,
            order_type: "para_llevar",
            payment_method: "efectivo",
          },
          p_items: [normal],
        },
        cashier.token
      );
      if (toCharge.json?.order_id) created.push(toCharge.json.order_id);
      const patchCharge = await rest("PATCH", `orders?id=eq.${toCharge.json?.order_id}`, {
        prefer: "return=representation",
        token: cashier.token,
        body: { payment_status: "pagada" },
      });
      const rpcCharge = await charge(toCharge.json?.order_id, cashier.token);
      const cashierRevert = await revertCharge(toCharge.json?.order_id, cashier);
      const cashierPatchRevert = await rest("PATCH", `orders?id=eq.${target}`, {
        prefer: "return=representation",
        token: cashier.token,
        body: { payment_status: "pendiente" },
      });
      const ownerPatchRevert = await rest("PATCH", `orders?id=eq.${target}`, {
        prefer: "return=representation",
        token: admin.token,
        body: { payment_status: "pendiente" },
      });
      const chargedByCashier =
        (
          await rest(
            "GET",
            `orders?id=in.(${toCharge.json?.order_id},${target})&select=id,payment_status,paid_by`,
            { token: admin.token }
          )
        ).json ?? [];
      const rowOf = (id) => chargedByCashier.find((o) => o.id === id);
      check(
        "3.3/3.4: el encargado cobra con confirm_payment y queda quién; su revert_payment es forbidden y el PATCH del cobro da 403, también al dueño",
        patchCharge.status === 403 &&
          rpcCharge.json?.ok === true &&
          rowOf(toCharge.json?.order_id)?.payment_status === "pagada" &&
          rowOf(toCharge.json?.order_id)?.paid_by === cashier.uid &&
          cashierRevert.json?.error === "forbidden" &&
          cashierPatchRevert.status === 403 &&
          ownerPatchRevert.status === 403 &&
          rowOf(target)?.payment_status === "pagada",
        `PATCH ${patchCharge.status} · RPC ${rpcCharge.json?.error ?? "ok"} · revertir ${cashierRevert.json?.error ?? "ok"} · PATCH ${cashierPatchRevert.status}/${ownerPatchRevert.status}`
      );

      // F-46 (B6.6): un pedido entregado vuelve a la cocina solo con
      // reopen_order y su motivo, así que el cambio de estado se prueba con un
      // pedido nuevo de caja y no con la venta ya entregada.
      const kitchen = await rpc(
        "create_order",
        {
          p_order: {
            customer_name: `${TAG} pedido para la cocina`,
            order_type: "para_llevar",
            payment_method: "efectivo",
          },
          p_items: [normal],
        },
        cashier.token
      );
      if (kitchen.json?.order_id) created.push(kitchen.json.order_id);
      const kitchenTarget = kitchen.json?.order_id;
      const empStatus = await rest("PATCH", `orders?id=eq.${kitchenTarget}`, {
        prefer: "return=representation",
        token: employee.token,
        body: { status: "preparando" },
      });
      const cashNotes = await rest("PATCH", `orders?id=eq.${kitchenTarget}`, {
        prefer: "return=representation",
        token: cashier.token,
        body: { notes: "cambio que no le toca" },
      });
      const cashStatus = await rest("PATCH", `orders?id=eq.${kitchenTarget}`, {
        prefer: "return=representation",
        token: cashier.token,
        body: { status: "preparando" },
      });
      const afterStatus = (
        await rest("GET", `orders?id=eq.${kitchenTarget}&select=status,notes`, {
          token: admin.token,
        })
      ).json?.[0];
      check(
        "el empleado no cambia pedidos; el encargado cambia el estado pero no otras columnas",
        (empStatus.status >= 400 || (empStatus.json ?? []).length === 0) &&
          cashNotes.status >= 400 &&
          cashStatus.status < 300 &&
          afterStatus?.status === "preparando" &&
          afterStatus?.notes === null,
        `empleado ${empStatus.status} · notas ${cashNotes.status} · estado ${cashStatus.status} → ${JSON.stringify(afterStatus)}`
      );

      const selfGrant = await rpc(
        "assign_staff_role",
        { p: { user_id: employee.uid, role_id: roleOf("hr") } },
        cashier.token
      );
      const noStaffGrant = await rpc(
        "grant_temporary_permission",
        {
          p: {
            user_id: employee.uid,
            permission_key: "payments.confirm",
            branch_id: main?.id,
            starts_at: new Date(Date.now() - 60_000).toISOString(),
            ends_at: new Date(Date.now() + 3_600_000).toISOString(),
            reason: "prueba",
          },
        },
        cashier.token
      );
      check(
        "quien no tiene staff.manage ni cash.grant_temporary no asigna roles ni da permisos",
        selfGrant.json?.error === "forbidden" && noStaffGrant.json?.error === "forbidden",
        `${selfGrant.json?.error} / ${noStaffGrant.json?.error}`
      );

      const temp = await rpc(
        "grant_temporary_permission",
        {
          p: {
            user_id: employee.uid,
            permission_key: "payments.confirm",
            branch_id: main?.id,
            starts_at: new Date(Date.now() - 60_000).toISOString(),
            ends_at: new Date(Date.now() + 3_600_000).toISOString(),
            reason: `${TAG} el encargado faltó`,
          },
        },
        admin.token
      );
      const permsTemp = await rpc("my_permissions", {}, employee.token);
      // 3.3: con el permiso temporal el empleado cobra por la RPC (el domicilio
      // por teléfono, todavía pendiente).
      const paidWithTemp = await charge(phoneSale.json?.order_id, employee.token);
      await rpc("revoke_temporary_permission", { p_id: temp.json?.id }, admin.token);
      const signalE2 = (
        await rest("GET", "panel_access_signals?select=version", {
          token: employee.token,
        })
      ).json?.[0]?.version;
      const nextAt = Date.parse(permsTemp.json?.next_change_at ?? "");
      check(
        "G03b: dar y quitar un permiso temporal sube la señal dos veces y next_change_at es su fin",
        signalE2 === signalE1 + 2 && Math.abs(nextAt - (Date.now() + 3_600_000)) < 10_000,
        `${signalE1} → ${signalE2} / ${permsTemp.json?.next_change_at}`
      );
      const paidAfter = await charge(phoneReservation.json?.order_id, employee.token, {
        payment_method: "transferencia",
      });
      const payNow = Object.fromEntries(
        (
          (
            await rest(
              "GET",
              `orders?id=in.(${phoneSale.json?.order_id},${phoneReservation.json?.order_id})&select=id,payment_status,paid_by`,
              { token: admin.token }
            )
          ).json ?? []
        ).map((o) => [o.id, o])
      );
      check(
        "con permiso temporal vigente el empleado cobra (confirm_payment); vencido, ya no",
        temp.json?.ok === true &&
          paidWithTemp.json?.ok === true &&
          payNow[phoneSale.json?.order_id]?.payment_status === "pagada" &&
          payNow[phoneSale.json?.order_id]?.paid_by === employee.uid &&
          paidAfter.json?.error === "forbidden" &&
          payNow[phoneReservation.json?.order_id]?.payment_status === "pendiente",
        `${temp.json?.error ?? "ok"} / con permiso ${paidWithTemp.json?.error ?? "ok"} / vencido ${paidAfter.json?.error ?? "ok"}`
      );

      // D56 (20261029180000): encenderla no pide la reautenticación, apagarla
      // sí, y la sesión de la suite no la tiene: se apaga con service_role. Sin
      // él no se enciende (quedaría encendida para el resto de la corrida).
      if (!mintServiceRole()) {
        console.log(
          "  (sin SUPABASE_JWT_SECRET: la exigencia del personal no se prueba)"
        );
      } else {
        const staffOn = await rpc(
          "set_app_setting",
          { p_key: "staff_mfa_required", p_value: true },
          admin.token
        );
        const withoutAal2 = await rest("GET", "orders?select=id&limit=1", {
          token: employee.token,
        });
        const staffOff = await switchOffAsService("staff_mfa_required");
        check(
          "con staff_mfa_required encendido y sin aal2, el personal no ve nada",
          staffOn.json?.ok === true &&
            noRows(withoutAal2) &&
            staffOff !== null &&
            staffOff.status >= 200 &&
            staffOff.status < 300,
          `${JSON.stringify(staffOn.json)} · HTTP ${withoutAal2.status}, ${withoutAal2.json?.length} filas · apagar ${staffOff?.status}`
        );
      }
    } finally {
      await switchOffAsService("staff_mfa_required");
      for (const id of created)
        await rest("DELETE", `orders?id=eq.${id}`, { token: mintServiceRole() });
      for (const token of staffTokens) await deleteTestAccount(token);
    }
  }

  section("8m. Cuentas del personal (G04): la Edge Function y la ficha (solo local)");
  const staffFn = (action, payload, token) =>
    api("POST", "/functions/v1/staff-accounts", { token, body: { action, payload } });
  const fnUp = IS_LOCAL
    ? (await api("OPTIONS", "/functions/v1/staff-accounts")).status
    : 0;
  if (!IS_LOCAL) {
    console.log("  (omitido: crea cuentas; solo contra el Supabase local)");
  } else if (fnUp !== 200 && !process.env.CI) {
    console.log(
      "  (omitido: la Edge Function no está corriendo; `supabase functions serve`)"
    );
  } else {
    const tokens = [];
    const roles =
      (await rest("GET", "roles?select=id,system_key", { token: admin.token })).json ??
      [];
    const employeeRole = roles.find((r) => r.system_key === "employee")?.id;
    const stamp = Math.random().toString(16).slice(2, 8);
    // Cédulas válidas al azar (módulo 10): la ficha es única por cédula y se
    // conserva como registro laboral, así que cada corrida usa otras.
    const randomCedula = () => {
      const province = String(1 + Math.floor(Math.random() * 24)).padStart(2, "0");
      const body =
        province +
        String(Math.floor(Math.random() * 6)) +
        String(Math.floor(Math.random() * 1e6)).padStart(6, "0");
      const sum = [...body].reduce((acc, c, i) => {
        const v = Number(c) * (i % 2 === 0 ? 2 : 1);
        return acc + (v > 9 ? v - 9 : v);
      }, 0);
      return body + String((10 - (sum % 10)) % 10);
    };
    try {
      // Una cuenta de cliente cualquiera: no puede crear cuentas del personal.
      const outsider = await api("POST", "/auth/v1/signup", {
        body: {
          email: `staff-ajeno-${stamp}@ci.test`,
          password: "Prueba-Ajeno-2026!",
          data: { full_name: `${TAG} ajeno`, consent_version: CONSENT },
        },
      });
      if (outsider.json?.access_token) tokens.push(outsider.json.access_token);
      const denied = await staffFn(
        "create",
        { full_name: `${TAG} no`, email: `no-${stamp}@ci.test` },
        outsider.json?.access_token
      );
      const anonymous = await staffFn("create", {}, undefined);
      check(
        "la función niega a quien no tiene staff.manage y a quien no inició sesión",
        fnUp === 200 && denied.json?.error === "forbidden" && anonymous.status >= 400,
        `función ${fnUp} · cliente ${denied.json?.error} · anónimo HTTP ${anonymous.status}`
      );

      const make = (label) =>
        staffFn(
          "create",
          {
            full_name: `${TAG} ${label}`,
            cedula: randomCedula(),
            email: `staff-${label}-${stamp}@ci.test`,
            role_id: employeeRole,
          },
          admin.token
        );
      const a = await make("uno");
      const b = await make("dos");
      const temp = a.json?.temporary_password ?? "";
      const second = await login(
        `staff-dos-${stamp}@ci.test`,
        b.json?.temporary_password ?? ""
      );
      if (second?.token) tokens.push(second.token);
      const rows = await rest("GET", "staff_members?select=*", { token: admin.token });
      const log = await rpc("audit_log_list", { p: { action: "staff." } }, admin.token);
      check(
        "el dueño da de alta y la contraseña temporal no queda en la ficha ni en la bitácora",
        a.json?.ok === true &&
          b.json?.ok === true &&
          /^[A-Za-z2-9]{4}(-[A-Za-z2-9]{4}){3}$/.test(temp) &&
          !rows.text.includes(temp) &&
          !log.text.includes(temp) &&
          (log.json?.rows ?? []).some((r) => r.action === "staff.account_created"),
        `${a.json?.error ?? "ok"} / ${b.json?.error ?? "ok"} / filas ${rows.json?.length}`
      );

      const first = await login(`staff-uno-${stamp}@ci.test`, temp);
      if (first?.token) tokens.push(first.token);
      const before = await rpc("my_permissions", {}, first?.token);
      const ordersBefore = await rest("GET", "orders?select=id&limit=1", {
        token: first?.token,
      });
      const changed = await staffFn(
        "first_password",
        { password: "Clave-Propia-2026" },
        first?.token
      );
      const after = await rpc("my_permissions", {}, first?.token);
      const own = await rest("GET", "staff_members?select=email", {
        token: first?.token,
      });
      check(
        "con la contraseña temporal no hay permisos; al cambiarla sí, y solo ve su propia ficha",
        JSON.stringify(before.json?.permissions) === "[]" &&
          noRows(ordersBefore) &&
          changed.json?.ok === true &&
          JSON.stringify(after.json?.permissions) === '["orders.view"]' &&
          own.json?.length === 1 &&
          own.json[0].email === `staff-uno-${stamp}@ci.test`,
        `${JSON.stringify(before.json?.permissions)} → ${JSON.stringify(after.json?.permissions)} · fichas visibles ${own.json?.length}`
      );

      const memberA = a.json?.member_id;
      const notSelf = await staffFn("suspend", { member_id: memberA }, first?.token);
      const suspended = await staffFn("suspend", { member_id: memberA }, admin.token);
      const cut = await rpc("my_permissions", {}, first?.token);
      const relogin = await login(`staff-uno-${stamp}@ci.test`, "Clave-Propia-2026");
      const terminated = await staffFn("terminate", { member_id: memberA }, admin.token);
      const roleEnded = await rest(
        "GET",
        `staff_roles?select=ends_on&user_id=eq.${first?.uid}`,
        { token: admin.token }
      );
      check(
        "suspender corta el acceso en la base y en Auth al instante; la baja termina sus roles",
        notSelf.json?.error === "forbidden" &&
          suspended.json?.ok === true &&
          JSON.stringify(cut.json?.permissions) === "[]" &&
          relogin === null &&
          terminated.json?.ok === true &&
          (roleEnded.json ?? []).every((r) => r.ends_on !== null),
        `${notSelf.json?.error} / ${suspended.json?.error ?? "ok"} / relogin ${relogin ? "entró" : "no"} / ${terminated.json?.error ?? "ok"}`
      );
    } finally {
      // Las fichas quedan como registro laboral (no se borran); las cuentas sí.
      for (const token of tokens) await deleteTestAccount(token);
    }
  }

  section("8n. Turnos de caja (G05): conteo ciego, autorización y revisión (solo local)");
  if (!IS_LOCAL) {
    console.log(
      "  (omitido: enciende module_caja y crea cuentas; solo contra el Supabase local)"
    );
  } else {
    const tokens = [];
    const orders = [];
    /** F-80: las cuentas de esta sección; al final se borran su turno y sus alertas. */
    const people = [];
    const switches = (await rpc("get_module_switches", {}, admin.token)).json?.data ?? {};
    const wasOn = switches.module_caja === true;
    const stamp = Math.random().toString(16).slice(2, 8);
    const signup = async (label) => {
      const r = await api("POST", "/auth/v1/signup", {
        body: {
          email: `caja-${label}-${stamp}@ci.test`,
          password: "Prueba-Caja-2026!",
          data: { full_name: `${TAG} ${label}`, consent_version: CONSENT },
        },
      });
      if (r.json?.access_token) tokens.push(r.json.access_token);
      if (r.json?.user?.id) people.push(r.json.user.id);
      return { token: r.json?.access_token, email: `caja-${label}-${stamp}@ci.test` };
    };
    try {
      await rpc(
        "set_module_switch",
        { p_key: "module_caja", p_enabled: true },
        admin.token
      );
      const roles =
        (await rest("GET", "roles?select=id,system_key", { token: admin.token })).json ??
        [];
      const roleOf = (k) => roles.find((r) => r.system_key === k)?.id;
      const cashier = await signup("cajero");
      const employee = await signup("empleado");
      await rpc(
        "assign_staff_role",
        { p: { email: cashier.email, role_id: roleOf("cashier") } },
        admin.token
      );
      await rpc(
        "assign_staff_role",
        { p: { email: employee.email, role_id: roleOf("employee") } },
        admin.token
      );

      const ctxE = await rpc("my_cash_context", {}, employee.token);
      const ctxC = await rpc("my_cash_context", {}, cashier.token);
      const register = (ctxC.json?.registers ?? [])[0];
      const denied = await rpc(
        "open_cash_session",
        { p: { register_id: register?.id, opening_float: 200 } },
        employee.token
      );
      const opened = await rpc(
        "open_cash_session",
        { p: { register_id: register?.id, opening_float: 200 } },
        cashier.token
      );
      const twice = await rpc(
        "open_cash_session",
        { p: { register_id: register?.id, opening_float: 10 } },
        admin.token
      );
      check(
        "el empleado no abre turno; el encargado sí, y una caja no tiene dos turnos abiertos",
        (ctxE.json?.registers ?? []).length === 0 &&
          denied.json?.error === "forbidden" &&
          opened.json?.ok === true &&
          twice.json?.error === "invalid_state",
        `${denied.json?.error} / ${opened.json?.error ?? "ok"} / ${twice.json?.error}`
      );

      const sale = await rpc(
        "create_order",
        {
          p_order: {
            customer_name: `${TAG} venta en caja`,
            order_type: "para_llevar",
            payment_method: "efectivo",
            status: "entregado",
            payment_status: "pagada",
          },
          p_items: [normal],
        },
        cashier.token
      );
      if (sale.json?.order_id) orders.push(sale.json.order_id);
      const saleRow = (
        await rest(
          "GET",
          `orders?id=eq.${sale.json?.order_id}&select=total,cash_session_id`,
          {
            token: admin.token,
          }
        )
      ).json?.[0];
      // Como la tarjeta del pedido: desde 3.3 el cobro va por confirm_payment y el
      // turno lo anota el disparador (después del guardián, migración
      // 20261015090000); desde 3.4 revertir lo autoriza el dueño con su
      // contraseña (revert_payment) y el PATCH del cobro da 403.
      const pending = await rpc(
        "create_order",
        {
          p_order: {
            customer_name: `${TAG} cobro desde la tarjeta`,
            order_type: "para_llevar",
            payment_method: "efectivo",
            status: "nueva",
            payment_status: "pendiente",
          },
          p_items: [normal],
        },
        // Lo registra el dueño, como un pedido de la web: uno del encargado que
        // quedara sin cobrar contaría en el cierre de su turno más abajo (hasta
        // D93 se lo impedía; desde D93 pasa al turno siguiente).
        admin.token
      );
      if (pending.json?.order_id) orders.push(pending.json.order_id);
      const charged0 = await charge(pending.json?.order_id, cashier.token);
      const charged = (
        await rest(
          "GET",
          `orders?id=eq.${pending.json?.order_id}&select=payment_status,cash_session_id`,
          { token: admin.token }
        )
      ).json?.[0];
      const patchRevert = await rest(
        "PATCH",
        `orders?id=eq.${pending.json?.order_id}&payment_status=eq.pagada`,
        { token: cashier.token, body: { payment_status: "pendiente" } }
      );
      const revert = await revertCharge(pending.json?.order_id);
      const reverted = (
        await rest(
          "GET",
          `orders?id=eq.${pending.json?.order_id}&select=payment_status,cash_session_id`,
          { token: admin.token }
        )
      ).json?.[0];
      const forged = await rest("PATCH", `orders?id=eq.${pending.json?.order_id}`, {
        token: cashier.token,
        body: { cash_session_id: opened.json?.id },
      });
      check(
        "el encargado cobra en efectivo (confirm_payment) y el turno se anota solo; el dueño revierte con su contraseña y sale del turno; el PATCH del cobro y escribir el turno a mano, no",
        charged0.json?.ok === true &&
          charged?.payment_status === "pagada" &&
          charged?.cash_session_id === opened.json?.id &&
          patchRevert.status === 403 &&
          revert.json?.ok === true &&
          reverted?.payment_status === "pendiente" &&
          reverted?.cash_session_id === null &&
          forged.status >= 400,
        `cobro ${charged0.json?.error ?? "ok"} (${charged?.cash_session_id === opened.json?.id}) · PATCH ${patchRevert.status} · revertir ${revert.json?.error ?? "ok"} (${reverted?.cash_session_id}) · a mano ${forged.status}`
      );
      const inMove = await rpc(
        "register_cash_movement",
        { p: { kind: "in", amount: 10, reason: `${TAG} cambio` } },
        cashier.token
      );
      const bigOut = await rpc(
        "register_cash_movement",
        { p: { kind: "withdrawal", amount: 100, reason: `${TAG} retiro` } },
        cashier.token
      );
      const blocked = await rpc(
        "submit_cash_count",
        { p: { counted: 1 } },
        cashier.token
      );
      const selfApprove = await rpc(
        "decide_cash_movement",
        { p: { id: bigOut.json?.id, approve: true } },
        cashier.token
      );
      const approved = await rpc(
        "decide_cash_movement",
        { p: { id: bigOut.json?.id, approve: true } },
        admin.token
      );
      check(
        "el cobro en efectivo entra al turno; un retiro grande espera a otra persona",
        saleRow?.cash_session_id === opened.json?.id &&
          inMove.json?.needs_approval === false &&
          bigOut.json?.needs_approval === true &&
          blocked.json?.error === "invalid_state" &&
          selfApprove.json?.error === "forbidden" &&
          approved.json?.ok === true,
        `turno ${saleRow?.cash_session_id === opened.json?.id} · pendiente ${bigOut.json?.needs_approval} · ${blocked.json?.error} · ${selfApprove.json?.error}`
      );

      // G05b: con la alerta en 1 caso, cada anulación del cajero la abre o la suma.
      const alertCountWas = (
        await rest("GET", "app_settings?key=eq.cash_alert_count&select=value", {
          token: admin.token,
        })
      ).json?.[0]?.value;
      await rpc(
        "set_app_setting",
        { p_key: "cash_alert_count", p_value: 1 },
        admin.token
      );
      const pendingCash = async (label, token) => {
        const r = await rpc(
          "create_order",
          {
            p_order: {
              customer_name: `${TAG} ${label}`,
              order_type: "para_llevar",
              payment_method: "efectivo",
            },
            p_items: [normal],
          },
          token
        );
        if (r.json?.order_id) orders.push(r.json.order_id);
        return r.json?.order_id;
      };
      // 3.5 (P4): se cancela con motivo y la contraseña de quien cancela.
      const cancelAs = (id, token) =>
        rpc(
          "cancel_order",
          { p: { order_id: id, reason_code: "customer_request" } },
          token
        );
      const voidA = await pendingCash("anulado A", cashier.token);
      await cancelAs(voidA, cashier.token);
      // D51 (migración 20261029110000): la forma de pago ya no cambia por PATCH.
      // El «cambio de pago» (el evento `metodo` de efectivo a otra forma) sale
      // de «Cobrar», como en la pantalla: el cajero cobra con tarjeta un pedido
      // registrado en efectivo (confirm_payment → order_mark_paid). Cobrado con
      // tarjeta, no entra en lo esperado del turno ni lo deja sin cobrar.
      const voidB = await pendingCash("cambio de pago B", cashier.token);
      await charge(voidB, cashier.token, { payment_method: "tarjeta" });
      const voidC = await pendingCash("anulado C", cashier.token);
      await cancelAs(voidC, cashier.token);
      // P4b (M1 de la revisión): una devolución ya no se registra a mano; sale
      // de un pedido, en dos pasos.
      const manualRefund = await rpc(
        "register_cash_movement",
        { p: { kind: "refund", amount: 5, reason: `${TAG} devolución` } },
        cashier.token
      );
      const ownerVoid = await pendingCash("anulado por el dueño", admin.token);
      await cancelAs(ownerVoid, admin.token);

      const expected = 200 + Number(saleRow?.total ?? 0) + 10 - 100;
      const ctxOpen = await rpc("my_cash_context", {}, cashier.token);
      const first = await rpc(
        "submit_cash_count",
        { p: { counted: expected + 3 } },
        cashier.token
      );
      const second = await rpc(
        "submit_cash_count",
        { p: { counted: expected - 7 } },
        cashier.token
      );
      check(
        "conteo ciego: el esperado no sale antes, el cajero no ve el umbral de revisión y al cerrar no ve la diferencia",
        !ctxOpen.text.includes("expected") &&
          ctxOpen.json?.difference_threshold === null &&
          typeof ctxC.json?.approval_threshold === "number" &&
          first.json?.closed === false &&
          first.json?.attempts_left === 1 &&
          !("difference" in (first.json ?? {})) &&
          second.json?.closed === true &&
          !("difference" in (second.json ?? {})) &&
          !("needs_review" in (second.json ?? {})),
        `umbral ${ctxOpen.json?.difference_threshold} · ${JSON.stringify(first.json)} → ${JSON.stringify(second.json)}`
      );

      // G05b: las anulaciones en efectivo y las alertas, para quien ve las finanzas.
      const reportC = await rpc("cash_voids_report", { p: { days: 30 } }, cashier.token);
      const alertsC = await rest("GET", "cash_alerts?select=id", {
        token: cashier.token,
      });
      const reportA = await rpc("cash_voids_report", { p: { days: 30 } }, admin.token);
      const cashierLabel = `${TAG} cajero`;
      const mine = (reportA.json?.events ?? []).filter((e) => e.person === cashierLabel);
      const kinds = new Set(mine.map((e) => e.kind));
      const alerts = (reportA.json?.alerts ?? []).filter(
        (a) => a.person === cashierLabel
      );
      const voidAlert = alerts.find((a) => a.kind === "voids" && !a.reviewed_at);
      const shortAlert = alerts.find((a) => a.kind === "shortages" && !a.reviewed_at);
      const ownerAlerts = (
        await rest("GET", `cash_alerts?person_id=eq.${admin.uid}&select=id`, {
          token: admin.token,
        })
      ).json;
      const reviewByCashier = await rpc(
        "review_cash_alert",
        { p: { alert_id: voidAlert?.id, note: "revisado" } },
        cashier.token
      );
      const reviewByOwner = await rpc(
        "review_cash_alert",
        { p: { alert_id: voidAlert?.id, note: `${TAG} conversado con el cajero` } },
        admin.token
      );
      check(
        "anulaciones en efectivo: cancelar y cambiar la forma de pago abren la alerta del cajero; una devolución a mano ya no se registra (P4b); el faltante también alerta; las del dueño no; solo finanzas lo ve y lo revisa",
        manualRefund.json?.error === "invalid_input" &&
          reportC.json?.error === "forbidden" &&
          noRows(alertsC) &&
          reportA.json?.ok === true &&
          kinds.has("cancelado") &&
          kinds.has("cambio_de_pago") &&
          voidAlert?.events >= 3 &&
          shortAlert?.events === 1 &&
          Number(shortAlert?.amount) === 7 &&
          (ownerAlerts ?? []).length === 0 &&
          reviewByCashier.json?.error === "forbidden" &&
          reviewByOwner.json?.ok === true,
        `${reportC.json?.error} · tipos ${[...kinds].join(",")} · alerta ${voidAlert?.events} · faltante ${shortAlert?.events}/${shortAlert?.amount} · dueño ${(ownerAlerts ?? []).length} · revisión ${reviewByCashier.json?.error}/${reviewByOwner.json?.error ?? "ok"}`
      );
      await rpc(
        "set_app_setting",
        { p_key: "cash_alert_count", p_value: alertCountWas ?? 3 },
        admin.token
      );

      const noShift = await rpc(
        "create_order",
        {
          p_order: {
            customer_name: `${TAG} sin turno`,
            order_type: "para_llevar",
            payment_method: "efectivo",
            status: "entregado",
            payment_status: "pagada",
          },
          p_items: [normal],
        },
        cashier.token
      );
      if (noShift.json?.order_id) orders.push(noShift.json.order_id);
      const reviewC = await rpc(
        "review_cash_session",
        { p: { session_id: opened.json?.id, note: "revisado" } },
        cashier.token
      );
      const reviewA = await rpc(
        "review_cash_session",
        { p: { session_id: opened.json?.id, note: `${TAG} faltante conversado` } },
        admin.token
      );
      const overview = await rpc("cash_sessions_overview", {}, admin.token);
      const row = (overview.json?.sessions ?? []).find((s) => s.id === opened.json?.id);
      check(
        "sin turno no se cobra en efectivo; la diferencia la revisa quien ve las finanzas",
        noShift.json?.error === "cash_session_required" &&
          /turno de caja/.test(noShift.json?.message ?? "") &&
          reviewC.json?.error === "forbidden" &&
          reviewA.json?.ok === true &&
          Number(row?.difference) === -7 &&
          row?.reviewed_at !== null,
        `sin turno ${noShift.json?.error} · ${reviewC.json?.error} · ${reviewA.json?.error ?? "ok"} · ${row?.difference}`
      );
    } finally {
      await rpc(
        "set_module_switch",
        { p_key: "module_caja", p_enabled: wasOn },
        admin.token
      );
      for (const id of orders)
        await rest("DELETE", `orders?id=eq.${id}`, { token: mintServiceRole() });
      // F-80: el turno de estas cuentas (sus movimientos y conteos se borran con
      // él, en cascada; no si Contabilidad ya lo tomó, deleteSuiteShifts) y sus
      // alertas; antes quedaban en la Caja de una base que dura y descuadraban
      // los libros de su mes. Después de los pedidos, que apuntan al turno, y
      // antes de borrar las cuentas.
      if (people.length) {
        const ids = `in.(${people.join(",")})`;
        const own = await rest("GET", `cash_sessions?opened_by=${ids}&select=id`, {
          token: mintServiceRole(),
        });
        await deleteSuiteShifts(Array.isArray(own.json) ? own.json.map((s) => s.id) : []);
        await rest("DELETE", `cash_alerts?person_id=${ids}`, {
          token: mintServiceRole(),
        });
      }
      for (const token of tokens) await deleteTestAccount(token);
    }
  }

  section("8o. Facturación (H25): numeración, tope, tarifa y conservación (solo local)");
  if (!IS_LOCAL || !profileRow) {
    console.log(
      "  (omitido: cambia la ficha del negocio y prepara facturas; solo en local)"
    );
  } else {
    const invoices = [];
    let decreeId = null;
    const orders = [];
    const tokens = [];
    // 2.5: el decreto y el catastro de la prueba se siembran y se limpian con
    // service_role (la reautenticación con la app del dueño no se fabrica por la API).
    const service = mintServiceRole();
    const mainEntity = (
      await rest("GET", "legal_entities?select=id&is_default=eq.true", {
        token: admin.token,
      })
    ).json?.[0]?.id;
    // D113 (B13): el emisor y el establecimiento 001 como estaban, para la limpieza.
    if (service && mainEntity && !origIssuer) {
      origIssuer =
        (
          await rest(
            "GET",
            `sri_issuer_settings?legal_entity_id=eq.${mainEntity}&select=legal_entity_id,${ISSUER_RESTORE_FIELDS.join(",")}`,
            { token: service }
          )
        ).json?.[0] ?? null;
      const mainBranch = (
        await rest("GET", "branches?select=id&is_default=eq.true", { token: service })
      ).json?.[0]?.id;
      origEstablishment = mainBranch
        ? ((
            await rest(
              "GET",
              `sri_establishments?select=id,address&branch_id=eq.${mainBranch}&code=eq.001`,
              { token: service }
            )
          ).json?.[0] ?? null)
        : null;
    }
    const setTourism = (on) =>
      rest("PATCH", `sri_issuer_settings?legal_entity_id=eq.${mainEntity}`, {
        token: service,
        body: { tourism_registry: on, luaf_until: null },
      });
    // B9.1 (S15): el tope de consumidor final y el recargo de servicio también
    // piden la app del dueño: la prueba los cambia con service_role.
    const setIssuerMoney = (cap, pct = 0) =>
      rest("PATCH", `sri_issuer_settings?legal_entity_id=eq.${mainEntity}`, {
        token: service,
        body: { final_consumer_cap: cap, service_charge_pct: pct },
      });
    // F-164 (S15): lo que sale en cada factura (la matriz, el nombre comercial,
    // contribuyente especial, agente de retención y el código de la tarjeta)
    // pide la app del dueño: la prueba lo deja como lo manda ella.
    const setIssuerDoc = () =>
      rest("PATCH", `sri_issuer_settings?legal_entity_id=eq.${mainEntity}`, {
        token: service,
        body: {
          head_office_address: `${TAG} matriz`,
          trade_name: null,
          special_taxpayer: null,
          withholding_agent: null,
          card_payment_code: "19",
        },
      });
    const billingWasOn =
      (await rpc("get_module_switches", {})).json?.data?.module_facturacion === true;
    const base = businessPayload(profileRow, hoursRows);
    const paidSale = async () => {
      const r = await rpc(
        "create_order",
        {
          p_order: {
            customer_name: `${TAG} factura`,
            order_type: "para_llevar",
            payment_method: "efectivo",
            status: "entregado",
            payment_status: "pagada",
          },
          p_items: [normal],
        },
        admin.token
      );
      if (r.json?.order_id) orders.push(r.json.order_id);
      return r.json?.order_id;
    };
    const prepare = async (orderId) => {
      const r = await rpc("prepare_invoice", { p_order: orderId }, admin.token);
      if (r.json?.invoice_id) invoices.push(r.json.invoice_id);
      return r;
    };
    // 3.1: toda venta cobrada se factura sola al confirmar el cobro. La
    // factura de un pedido, con la forma de la respuesta de prepare_invoice.
    const invoiceOf = async (orderId) => {
      const row = (
        await rest(
          "GET",
          `electronic_invoices?order_id=eq.${orderId}&doc_type=eq.01&select=id,status,access_key,buyer_id_type,establishment_code,emission_point_code,sequential`,
          { token: admin.token }
        )
      ).json?.[0];
      if (row?.id && !invoices.includes(row.id)) invoices.push(row.id);
      return {
        row,
        json: {
          ok: !!row?.id,
          invoice_id: row?.id,
          access_key: row?.access_key,
          number: row
            ? `${row.establishment_code}-${row.emission_point_code}-${String(row.sequential).padStart(9, "0")}`
            : undefined,
        },
      };
    };
    // La «venta cobrada sin comprobante» de un pedido (3.1), o undefined.
    const uninvoiced = async (orderId, token = admin.token) =>
      (
        await rest(
          "GET",
          `uninvoiced_sales?order_id=eq.${orderId}&select=error,message,attempts,resolved_at,resolution`,
          { token }
        )
      ).json?.[0];
    // Un pedido del local sin cobrar, y cobrarlo después (3.3: confirm_payment
    // del dueño). `extra` suma campos al pedido (la marca de la semilla, por ejemplo).
    const unpaidSale = async (extra = {}) => {
      const r = await rpc(
        "create_order",
        {
          p_order: {
            customer_name: `${TAG} factura por cobrar`,
            order_type: "para_llevar",
            payment_method: "efectivo",
            status: "nueva",
            payment_status: "pendiente",
            ...extra,
          },
          p_items: [normal],
        },
        admin.token
      );
      if (r.json?.order_id) orders.push(r.json.order_id);
      return r.json?.order_id;
    };
    // 3.3: «Cobrar» del panel es confirm_payment (el PATCH del cobro da 403).
    const pay = (orderId) =>
      charge(orderId, admin.token, { billing: { type: "consumidor_final" } });
    // El PATCH con el que la semilla R37 cobraba sus pedidos: el cobro y la
    // fecha real en el mismo cambio. Desde F-18 el guardián de 3.3 lo rechaza
    // como a cualquiera (403).
    const seedPay = (orderId, createdAt) =>
      rest("PATCH", `orders?id=eq.${orderId}`, {
        token: admin.token,
        body: { payment_status: "pagada", created_at: createdAt },
      });
    // La marca de la semilla R37 (de300000-d3a0-4000-8000-…), con un final al
    // azar.
    const demoRef = () =>
      `de300000-d3a0-4000-8000-${crypto.randomUUID().replace(/-/g, "").slice(0, 12)}`;
    // 3.1: las cuentas y los roles de la prueba de permisos (se borran al final).
    const roleIds = [];
    const staffSignup = async (label) => {
      const email = `sri-${label}-${Math.random().toString(16).slice(2, 8)}@ci.test`;
      const r = await api("POST", "/auth/v1/signup", {
        body: {
          email,
          password: "Prueba-Facturas-2026!",
          data: { full_name: `${TAG} ${label}`, consent_version: CONSENT },
        },
      });
      if (r.json?.access_token) tokens.push(r.json.access_token);
      return { token: r.json?.access_token, uid: r.json?.user?.id, email };
    };
    let cashierSri = null;
    let viewerSri = null;
    try {
      // Precondición (2.5): sin catastro, como lo deja la suite; si una
      // corrida anterior cayó con el catastro puesto, save_sri_issuer pediría
      // la reautenticación fuerte en cada llamada de abajo. B9.1 (S15): lo
      // mismo con el tope y el recargo de fábrica.
      if (service && mainEntity) {
        await setTourism(false);
        await setIssuerMoney(50);
        await setIssuerDoc();
      }
      await rpc(
        "set_module_switch",
        { p_key: "module_facturacion", p_enabled: true },
        admin.token
      );
      // 3.1 · caso 3: sin RUC, cobrar no falla y la venta queda «cobrada sin
      // comprobante» con el mensaje de la base. Desde F-164 quitar el RUC pide la
      // app del dueño: la prueba lo quita con service_role.
      const noRucProfile = await setBusinessIdentity("", base.legal_name);
      const noRucSale = await paidSale();
      const noRucRow = await uninvoiced(noRucSale);
      const noRucInv = await invoiceOf(noRucSale);
      check(
        "3.1 · sin RUC configurado, cobrar no falla: la venta queda «cobrada sin comprobante» con el mensaje de la base",
        (noRucProfile?.status ?? 500) < 300 &&
          !!noRucSale &&
          noRucRow?.error === "not_configured" &&
          /RUC/.test(noRucRow?.message ?? "") &&
          noRucRow?.resolved_at === null &&
          !noRucInv.json.ok,
        `perfil HTTP ${noRucProfile?.status} · ${JSON.stringify(noRucRow)} · factura ${noRucInv.json.ok}`
      );
      // 3.1 (revisión, P1-02): cobrar, cancelar y reactivar. Cancelada, la
      // venta sin comprobante queda resuelta; reactivada, se reabre con otro
      // intento (antes quedaba cobrada, activa y sin nada a la vista). Desde la
      // revisión de P2 la venta sin comprobante sale de la configuración
      // incompleta: el tope ya no la deja pasar (P2-06, más abajo).
      const reOrder = await unpaidSale();
      await pay(reOrder);
      // Desde P4 cancelar un pedido cobrado lo devuelve y no se reactiva: el
      // estado de antes de P4 (cancelado y cobrado) se siembra con service_role.
      const asService = (orderId, status) =>
        rest("PATCH", `orders?id=eq.${orderId}`, { token: service, body: { status } });
      const reCancel = await asService(reOrder, "cancelada");
      const reCancelled = await uninvoiced(reOrder);
      const reActive = await asService(reOrder, "nueva");
      const reOpened = await uninvoiced(reOrder);
      check(
        "3.1 · cobrar, cancelar y reactivar: la venta sin comprobante se resuelve al cancelar y se reabre al reactivar",
        reCancel.status < 300 &&
          reCancelled?.resolution === "cancelada" &&
          reActive.status < 300 &&
          reOpened?.resolved_at === null &&
          reOpened?.resolution === null &&
          Number(reOpened?.attempts) === 2,
        `${JSON.stringify(reCancelled)} → ${JSON.stringify(reOpened)}`
      );
      // 3.2 (P3): la venta sin comprobante sale en Gerencia → Facturación en
      // rojo con el mensaje de la base; emitirla con la configuración
      // incompleta la deja pendiente con otro intento; sin motivo no se descarta.
      const p3Sale = await paidSale();
      const p3Early = await rpc(
        "prepare_uninvoiced",
        { p: { order_ids: [p3Sale] } },
        admin.token
      );
      const p3EarlyRow = await uninvoiced(p3Sale);
      const p3NoNote = await rpc(
        "dismiss_uninvoiced_sale",
        { p: { order_id: p3Sale, note: "  " } },
        admin.token
      );
      const p3List = await rpc(
        "invoices_list",
        { p: { group: "sin_comprobante" } },
        admin.token
      );
      const p3Listed = (p3List.json?.rows ?? []).find((r) => r.order_id === p3Sale);
      check(
        "3.2 · una venta sin comprobante sale en Gerencia → Facturación en rojo con el mensaje de la base; emitirla sin la configuración completa la deja pendiente con otro intento; descartarla sin motivo → invalid_input",
        p3Early.json?.ok === true &&
          p3Early.json?.issued === 0 &&
          p3Early.json?.results?.[0]?.error === "not_configured" &&
          Number(p3EarlyRow?.attempts) === 2 &&
          p3EarlyRow?.resolved_at === null &&
          p3NoNote.json?.error === "invalid_input" &&
          p3Listed?.urgency?.level === "danger" &&
          /RUC/.test(p3Listed?.message ?? "") &&
          Number(p3List.json?.counts?.sin_comprobante) >= 3,
        `${JSON.stringify(p3Early.json?.results?.[0])} · intentos ${p3EarlyRow?.attempts} · sin motivo ${p3NoNote.json?.error} · ${p3Listed?.urgency?.level} · ${p3List.json?.counts?.sin_comprobante}`
      );
      const ruc = await rpc(
        "update_business_profile",
        {
          p: {
            ...base,
            ruc: "1790000000001",
            legal_name: base.legal_name || `${TAG} S.A.`,
          },
        },
        admin.token
      );
      const issuer = await rpc(
        "save_sri_issuer",
        { p: { head_office_address: `${TAG} matriz`, final_consumer_cap: 50 } },
        admin.token
      );
      const main = (
        await rest("GET", "branches?select=id&is_default=eq.true", { token: admin.token })
      ).json?.[0];
      const regs =
        (
          await rest("GET", `cash_registers?select=id,kind&branch_id=eq.${main?.id}`, {
            token: admin.token,
          })
        ).json ?? [];
      const pos = regs.find((r) => r.kind === "pos");
      const web = regs.find((r) => r.kind === "web");
      const point = (
        await rest(
          "GET",
          `sri_emission_points?select=next_sequential&cash_register_id=eq.${pos?.id}&environment=eq.1&doc_type=eq.01`,
          { token: admin.token }
        )
      ).json?.[0];
      const estab = await rpc(
        "save_sri_establishment",
        { p: { branch_id: main?.id, code: "001", address: `${TAG} local` } },
        admin.token
      );
      const ep = await rpc(
        "save_sri_emission_point",
        {
          p: {
            cash_register_id: pos?.id,
            code: "002",
            next_sequential: point?.next_sequential ?? 1,
          },
        },
        admin.token
      );
      // La web tiene su propio punto de emisión (docs/22 §4.1).
      const webPoint = (
        await rest(
          "GET",
          `sri_emission_points?select=next_sequential&cash_register_id=eq.${web?.id}&environment=eq.1&doc_type=eq.01`,
          { token: admin.token }
        )
      ).json?.[0];
      await rpc(
        "save_sri_emission_point",
        {
          p: {
            cash_register_id: web?.id,
            code: "100",
            next_sequential: webPoint?.next_sequential ?? 1,
          },
        },
        admin.token
      );
      check(
        "el dueño configura el emisor, el establecimiento y el punto de emisión de la caja",
        ruc.json?.ok === true &&
          issuer.json?.ok === true &&
          estab.json?.ok === true &&
          ep.json?.ok === true,
        `${ruc.json?.error ?? "ok"} / ${issuer.json?.error ?? "ok"} / ${estab.json?.error ?? "ok"} / ${ep.json?.error ?? "ok"}`
      );
      // 3.1 · con la configuración completa, la venta que quedó sin comprobante
      // (caso 3) se factura a mano y la fila se resuelve sola.
      const noRucFixed = await prepare(noRucSale);
      const noRucAfter = await uninvoiced(noRucSale);
      check(
        "3.1 · con la configuración completa, prepare_invoice emite la factura de la venta sin comprobante y la fila queda resuelta («facturada»)",
        noRucFixed.json?.ok === true &&
          noRucAfter?.resolution === "facturada" &&
          !!noRucAfter?.resolved_at,
        `${noRucFixed.json?.error ?? "ok"} ${noRucFixed.json?.message ?? ""} / ${JSON.stringify(noRucAfter)}`
      );
      // 3.2 (P3): con la configuración completa, «Emitir comprobante» factura la
      // venta y la fila queda resuelta; «Descartar» con motivo la cierra con
      // quién y por qué, y no se descarta dos veces.
      const p3Issued = await rpc(
        "prepare_uninvoiced",
        { p: { order_ids: [reOrder] } },
        admin.token
      );
      const p3IssuedRow = await uninvoiced(reOrder);
      const p3Inv = await invoiceOf(reOrder);
      const p3Dismissed = await rpc(
        "dismiss_uninvoiced_sale",
        { p: { order_id: p3Sale, note: "Factura 001-001-000000123 hecha a mano" } },
        admin.token
      );
      const p3DismissedRow = (
        await rest(
          "GET",
          `uninvoiced_sales?order_id=eq.${p3Sale}&select=resolution,note,resolved_by`,
          { token: admin.token }
        )
      ).json?.[0];
      const p3Again = await rpc(
        "dismiss_uninvoiced_sale",
        { p: { order_id: p3Sale, note: "Otra vez" } },
        admin.token
      );
      check(
        "3.2 · «Emitir comprobante» (prepare_uninvoiced) factura la venta y la fila queda «facturada»; «Descartar» con motivo la deja «descartada» con quién y por qué, y no se descarta dos veces",
        p3Issued.json?.ok === true &&
          p3Issued.json?.issued === 1 &&
          p3Issued.json?.results?.[0]?.ok === true &&
          p3IssuedRow?.resolution === "facturada" &&
          p3Inv.json.ok &&
          p3Dismissed.json?.ok === true &&
          p3DismissedRow?.resolution === "descartada" &&
          /a mano/.test(p3DismissedRow?.note ?? "") &&
          !!p3DismissedRow?.resolved_by &&
          p3Again.json?.error === "not_found",
        `${JSON.stringify(p3Issued.json?.results?.[0])} / ${p3IssuedRow?.resolution} · ${p3Dismissed.json?.error ?? "ok"} ${JSON.stringify(p3DismissedRow)} · otra vez ${p3Again.json?.error}`
      );

      // Cuatro cobros a la vez en el mismo punto de emisión: desde 3.1 cada uno
      // se factura solo al confirmarse, y los números salen sin huecos.
      const sales = await Promise.all([0, 1, 2, 3].map(() => paidSale()));
      const batch = await Promise.all(sales.map((id) => invoiceOf(id)));
      const seqs = batch
        .map((r) => Number(String(r.json?.number ?? "").split("-")[2]))
        .sort((a, b) => a - b);
      const keysOk = batch.every((r) => /^[0-9]{49}$/.test(r.json?.access_key ?? ""));
      const again = await prepare(sales[0]);
      const lockSeq = await rpc(
        "save_sri_emission_point",
        { p: { cash_register_id: pos?.id, code: "002", next_sequential: 1 } },
        admin.token
      );
      check(
        "cuatro cobros simultáneos se facturan solos con números seguidos, sin huecos ni repetidos; el secuencial ya no cambia",
        batch.every((r) => r.json?.ok === true) &&
          keysOk &&
          seqs.every((s, i) => i === 0 || s === seqs[i - 1] + 1) &&
          again.json?.error === "duplicate" &&
          (lockSeq.json?.error === "invalid_state" ||
            (point?.next_sequential ?? 1) === 1),
        `${seqs.join(",")} · otra vez ${again.json?.error} · secuencial ${lockSeq.json?.error ?? "ok"}`
      );

      // 3.1 · caso 1: toda venta cobrada se factura sola, también a
      // consumidor final (antes, solo con datos de factura): la 07 queda en la
      // cola sin «Facturar» y sin venta sin comprobante.
      const firstRow = batch[0].row;
      const queuedStates = ["pendiente", "firmada", "recibida", "autorizada"];
      check(
        "3.1 · toda venta cobrada se factura sola, también a consumidor final: su factura 07 queda en la cola y no hay venta sin comprobante",
        batch.every(
          (b) => b.row?.buyer_id_type === "07" && queuedStates.includes(b.row?.status)
        ) && (await uninvoiced(sales[0])) === undefined,
        `${firstRow?.buyer_id_type} ${firstRow?.status}`
      );

      // 3.1 (revisión, P1-01) y F-18 (docs/41: «quitar de la base la exención
      // de la semilla R37 y retirar su sembrador»): la marca de la semilla no
      // exime a nadie. «Cobrar» del panel (confirm_payment) sobre un pedido
      // con la marca lo factura, y el PATCH con el que la semilla se cobraba
      // (la fecha real en el mismo cambio) da 403: el pedido sigue pendiente,
      // sin factura ni venta sin comprobante.
      const markedSale = await unpaidSale({ client_ref: demoRef() });
      const markedPaid = await pay(markedSale);
      const markedInv = await invoiceOf(markedSale);
      const seedSale = await unpaidSale({ client_ref: demoRef() });
      const seedPaid = await seedPay(
        seedSale,
        new Date(Date.now() - 30 * 86_400_000).toISOString()
      );
      const seedInv = await invoiceOf(seedSale);
      const seedRow = (
        await rest("GET", `orders?id=eq.${seedSale}&select=payment_status`, {
          token: admin.token,
        })
      ).json?.[0];
      check(
        "3.1 · F-18: la marca de la semilla no exime: «Cobrar» de un pedido con la marca lo factura; el PATCH del cobro con la fecha nueva da 403 y el pedido sigue pendiente, sin factura ni venta sin comprobante",
        markedPaid.json?.ok === true &&
          markedInv.json.ok === true &&
          seedPaid.status === 403 &&
          seedRow?.payment_status === "pendiente" &&
          !seedInv.json.ok &&
          (await uninvoiced(seedSale)) === undefined,
        `cobrar ${markedPaid.json?.error ?? "ok"} → ${markedInv.json.ok ? "facturada" : "sin factura"} · semilla ${seedPaid.status} (${seedRow?.payment_status}) → ${seedInv.json.ok ? "facturada" : "sin factura"}`
      );

      // Tope de consumidor final (3.3): con el importe de la factura igual al
      // tope, el cobro a consumidor final pasa y se factura solo; un centavo por
      // encima, confirm_payment responde billing_required con el tope de la
      // configuración y el pedido sigue pendiente; una identificación de
      // consumidor final no vale como RUC (P2-05); con el RUC se cobra y la
      // factura sale con esos datos. Con factura, el cobro ya no se revierte.
      // Revisión de P2 (P2-06 y P2-07): el borde es el importe de la factura
      // que devuelve get_charge_rule (con el IVA por línea), no orders.total, y
      // el cuadro lee de ahí si pide los datos.
      const chargeRule = async (orderId) =>
        (await rpc("get_charge_rule", { p_order: orderId }, admin.token)).json;
      const capOrder = await unpaidSale();
      const amount = Number((await chargeRule(capOrder))?.invoice_amount);
      // B9.1 (S15): con la sesión de solo contraseña, cambiar el tope pide la
      // reautenticación y el tope no cambia; la prueba lo fija con service_role.
      const capWeak = await rpc(
        "save_sri_issuer",
        { p: { head_office_address: `${TAG} matriz`, final_consumer_cap: amount } },
        admin.token
      );
      const capStill = (
        await rest(
          "GET",
          `sri_issuer_settings?legal_entity_id=eq.${mainEntity}&select=final_consumer_cap`,
          { token: admin.token }
        )
      ).json?.[0]?.final_consumer_cap;
      check(
        "B9.1 (S15): cambiar el tope de consumidor final con la sesión de solo contraseña pide la reautenticación fuerte y no cambia nada",
        capWeak.json?.error === "reauth_required" && Number(capStill) === 50,
        `${capWeak.json?.error} · tope ${capStill}`
      );
      await setIssuerMoney(amount);
      const ruleAtCap = await chargeRule(capOrder);
      const paidAtCap = await pay(capOrder);
      const atCap = await invoiceOf(capOrder);
      const overOrder = await unpaidSale();
      const overCap = Math.round((amount - 0.01) * 100) / 100;
      await setIssuerMoney(overCap);
      const ruleOver = await chargeRule(overOrder);
      const paidOver = await pay(overOrder);
      const overState = (
        await rest("GET", `orders?id=eq.${overOrder}&select=payment_status`, {
          token: admin.token,
        })
      ).json?.[0]?.payment_status;
      const overNines = await charge(overOrder, admin.token, {
        billing: {
          type: "factura",
          id: "9999999999999",
          name: `${TAG} consumidor final`,
        },
      });
      const overWithData = await charge(overOrder, admin.token, {
        billing: {
          type: "factura",
          id: "1790000000001",
          name: `${TAG} empresa del tope`,
        },
      });
      const overInv = await invoiceOf(overOrder);
      const capText = Number.isInteger(overCap)
        ? String(overCap)
        : overCap.toFixed(2).replace(".", ",");
      check(
        "3.3 · consumidor final: con el importe de la factura igual al tope se cobra y se factura solo; un centavo por encima, billing_required con el tope de la configuración y sigue pendiente; 13 nueves no valen como RUC; con el RUC se cobra y la factura sale con esos datos (04)",
        amount > 0 &&
          ruleAtCap?.buyer_required === false &&
          paidAtCap.json?.ok === true &&
          atCap.json.ok === true &&
          paidAtCap.json?.number === atCap.json.number &&
          ruleOver?.buyer_required === true &&
          Number(ruleOver?.final_consumer_cap) === overCap &&
          paidOver.json?.error === "billing_required" &&
          (paidOver.json?.message ?? "").includes(`${capText} USD`) &&
          overState === "pendiente" &&
          overNines.json?.error === "invalid_billing_id" &&
          overWithData.json?.ok === true &&
          overWithData.json?.number === overInv.json.number &&
          overInv.row?.buyer_id_type === "04",
        `importe ${amount}: ${JSON.stringify(ruleAtCap)} ${paidAtCap.json?.error ?? paidAtCap.json?.number} / ${JSON.stringify(ruleOver)} ${paidOver.json?.error} ${paidOver.json?.message ?? ""} / nueves ${overNines.json?.error ?? "ok"} / ${overWithData.json?.error ?? overWithData.json?.number}`
      );
      const revertInvoiced = await revertCharge(capOrder);
      check(
        "3.4 · un pedido con factura no revierte su cobro (has_invoice, con el número de la factura)",
        revertInvoiced.json?.error === "has_invoice" &&
          (revertInvoiced.json?.message ?? "").includes(
            atCap.json.number ?? "sin número"
          ),
        JSON.stringify(revertInvoiced.json)
      );

      // F-136 (20261027450000 a 480000): el 10 % de servicio va en el pedido y
      // solo en el local (restaurante y reserva); la factura lo copia como
      // propina. Si el subtotal no pasa del tope pero el total con el servicio
      // sí, el cuadro (get_charge_rule) y confirm_payment piden los datos en el
      // acto, sin venta sin comprobante, y con el RUC la factura suma el total.
      // (Antes, P2-06, el servicio se sumaba al facturar y no estaba en el pedido.)
      await setIssuerMoney(50, 10);
      const tipOrder = await unpaidSale({ order_type: "restaurante", table_number: 4 });
      const tipOrderRow =
        (
          await rest(
            "GET",
            `orders?id=eq.${tipOrder}&select=subtotal,service_charge,total`,
            {
              token: admin.token,
            }
          )
        ).json?.[0] ?? {};
      const tipTotal = Number(tipOrderRow.total);
      await setIssuerMoney(Number(tipOrderRow.subtotal), 10);
      const tipRule = await chargeRule(tipOrder);
      const paidTip = await pay(tipOrder);
      const tipWithData = await charge(tipOrder, admin.token, {
        billing: {
          type: "factura",
          id: "1790000000001",
          name: `${TAG} empresa del servicio`,
        },
      });
      const tipInv = await rest(
        "GET",
        `electronic_invoices?order_id=eq.${tipOrder}&doc_type=eq.01&select=id,total,tip`,
        { token: admin.token }
      );
      const tipRow = tipInv.json?.[0];
      if (tipRow?.id && !invoices.includes(tipRow.id)) invoices.push(tipRow.id);
      // Sin el 10 % y con el tope de fábrica para lo que sigue.
      await setIssuerMoney(50);
      check(
        "3.3 · F-136: con el 10 % de servicio en el pedido del local, si el total pasa del tope aunque el subtotal no, get_charge_rule y confirm_payment piden los datos en el acto, sin venta sin comprobante; con el RUC la factura suma el total y lleva el servicio como propina",
        Number(tipOrderRow.service_charge) > 0 &&
          tipTotal > Number(tipOrderRow.subtotal) &&
          Number(tipRule?.invoice_amount) === tipTotal &&
          tipRule?.buyer_required === true &&
          paidTip.json?.error === "billing_required" &&
          (await uninvoiced(tipOrder)) === undefined &&
          tipWithData.json?.ok === true &&
          Number(tipRow?.total) === tipTotal &&
          Number(tipRow?.tip) > 0,
        `pedido ${JSON.stringify(tipOrderRow)} · ${JSON.stringify(tipRule)} · ${paidTip.json?.error ?? "ok"} · ${tipWithData.json?.error ?? tipWithData.json?.number} · ${JSON.stringify(tipRow)}`
      );

      // 3.1 · caso 6: los permisos «ver facturas» y «enviar facturas», y
      // quien cobra en caja no envía (separación de funciones en la base).
      const sysRoles =
        (await rest("GET", "roles?select=id,system_key", { token: admin.token })).json ??
        [];
      const sysRole = (k) => sysRoles.find((r) => r.system_key === k)?.id;
      const mainBranch = (
        await rest("GET", "branches?select=id&is_default=eq.true", { token: admin.token })
      ).json?.[0]?.id;
      const stamp = Math.random().toString(16).slice(2, 8);
      const newRole = async (name, permissions) => {
        const r = await rpc(
          "save_role",
          { p: { name: `${TAG} ${name} ${stamp}`, permissions } },
          admin.token
        );
        if (r.json?.id) roleIds.push(r.json.id);
        return r;
      };
      const mixedRole = await newRole("cobra y envía", [
        "invoices.send",
        "payments.confirm",
      ]);
      const sendRole = await newRole("envía facturas", ["invoices.send"]);
      const viewRole = await newRole("ve facturas", ["invoices.view"]);
      cashierSri = await staffSignup("caja");
      viewerSri = await staffSignup("ver");
      const workerSri = await staffSignup("empleado");
      const assign = (who, roleId, branchId) =>
        rpc(
          "assign_staff_role",
          {
            p: {
              user_id: who.uid,
              role_id: roleId,
              ...(branchId ? { branch_id: branchId } : {}),
            },
          },
          admin.token
        );
      const assigned = [
        await assign(cashierSri, sysRole("cashier"), mainBranch),
        await assign(cashierSri, sendRole.json?.id),
        await assign(viewerSri, viewRole.json?.id),
        await assign(workerSri, sysRole("employee"), mainBranch),
      ];
      const anyInvoice = batch[0].json.invoice_id;
      const cashierSend = await rpc(
        "sri_send_authorize",
        { p_invoice: anyInvoice },
        cashierSri.token
      );
      const cashierQueue = await rpc("sri_queue_authorize", {}, cashierSri.token);
      const cashierPrepare = await rpc(
        "prepare_invoice",
        { p_order: capOrder },
        cashierSri.token
      );
      const viewerSend = await rpc(
        "sri_send_authorize",
        { p_invoice: anyInvoice },
        viewerSri.token
      );
      const viewerInvoices = await rest("GET", "electronic_invoices?select=id&limit=1", {
        token: viewerSri.token,
      });
      const viewerUnbilled = await rest(
        "GET",
        "uninvoiced_sales?select=order_id&limit=1",
        {
          token: viewerSri.token,
        }
      );
      const viewerAttempts = await rest(
        "GET",
        "electronic_invoice_attempts?select=id&limit=1",
        { token: viewerSri.token }
      );
      const workerInvoices = await rest("GET", "electronic_invoices?select=id&limit=1", {
        token: workerSri.token,
      });
      const workerUnbilled = await rest(
        "GET",
        "uninvoiced_sales?select=order_id&limit=1",
        {
          token: workerSri.token,
        }
      );
      check(
        "3.1 · un rol no junta «enviar facturas» con cobrar; el encargado de caja con «enviar facturas» por otro rol no envía ni prepara (forbidden, con el porqué); «ver facturas» lee facturas y ventas sin comprobante y no envía; el empleado no lee ninguna",
        mixedRole.json?.error === "invalid_input" &&
          sendRole.json?.ok === true &&
          viewRole.json?.ok === true &&
          assigned.every((a) => a.json?.ok === true) &&
          cashierSend.json?.error === "forbidden" &&
          /cobra/.test(cashierSend.json?.message ?? "") &&
          cashierQueue.json?.error === "forbidden" &&
          cashierPrepare.json?.error === "forbidden" &&
          viewerSend.json?.error === "forbidden" &&
          (viewerInvoices.json ?? []).length === 1 &&
          (viewerUnbilled.json ?? []).length === 1 &&
          viewerAttempts.status < 300 &&
          noRows(workerInvoices) &&
          noRows(workerUnbilled),
        `mixto ${mixedRole.json?.error} · roles ${assigned.map((a) => a.json?.error ?? "ok").join("/")} · caja ${cashierSend.json?.error}/${cashierQueue.json?.error}/${cashierPrepare.json?.error} · ver ${viewerSend.json?.error} lee ${viewerInvoices.json?.length}/${viewerUnbilled.json?.length} · empleado ${workerInvoices.json?.length}/${workerUnbilled.json?.length}`
      );

      // 3.2 (P3): Gerencia → Facturación la ven el dueño, «ver facturas» y quien
      // envía al SRI; el empleado y la caja no (forbidden). La búsqueda por
      // número encuentra la factura en su grupo y el filtro de ambiente la
      // saca. La etiqueta del pedido la ve el empleado que ve el pedido, con
      // número y estado y sin datos del comprador.
      const known = batch[0].json;
      const knownStatus = (
        await rest("GET", `electronic_invoices?id=eq.${known.invoice_id}&select=status`, {
          token: admin.token,
        })
      ).json?.[0]?.status;
      const groupOf = {
        pendiente: "por_enviar",
        firmada: "por_enviar",
        recibida: "enviadas",
        autorizada: "autorizadas",
        anulada: "autorizadas",
        devuelta: "rechazadas",
        no_autorizada: "rechazadas",
      };
      const knownGroup = groupOf[knownStatus] ?? "por_enviar";
      const byNumber = await rpc(
        "invoices_list",
        { p: { group: knownGroup, q: known.number } },
        viewerSri.token
      );
      const byProd = await rpc(
        "invoices_list",
        { p: { group: knownGroup, q: known.number, environment: 2 } },
        admin.token
      );
      const badFilter = await rpc(
        "invoices_list",
        { p: { group: "autorizadas", from: "2026-13-45" } },
        admin.token
      );
      const listWorker = await rpc("invoices_list", { p: {} }, workerSri.token);
      const listCashier = await rpc("invoices_list", { p: {} }, cashierSri.token);
      const badgeRow = (
        await rest(
          "GET",
          `orders?id=eq.${sales[0]}&select=id,invoice_badge:order_invoice_badge`,
          { token: workerSri.token }
        )
      ).json?.[0];
      const badge = badgeRow?.invoice_badge;
      const found = (byNumber.json?.rows ?? []).filter((r) => r.number === known.number);
      check(
        "3.2 · Gerencia → Facturación: «ver facturas» busca por número y la encuentra en su grupo con su urgencia e intentos; el ambiente la filtra; un filtro inválido → invalid_input; el empleado y la caja → forbidden; la etiqueta del pedido la ve el empleado, sin datos del comprador",
        byNumber.json?.ok === true &&
          found.length === 1 &&
          typeof found[0]?.urgency?.level === "string" &&
          Array.isArray(found[0]?.attempts) &&
          byProd.json?.ok === true &&
          (byProd.json?.rows ?? []).length === 0 &&
          badFilter.json?.error === "invalid_input" &&
          listWorker.json?.error === "forbidden" &&
          listCashier.json?.error === "forbidden" &&
          badge?.number === known.number &&
          Object.keys(badge ?? {})
            .sort()
            .join(",") === "doc,number,status",
        `${knownStatus}→${knownGroup} · encontradas ${found.length} · prod ${(byProd.json?.rows ?? []).length} · filtro ${badFilter.json?.error} · empleado ${listWorker.json?.error} · caja ${listCashier.json?.error} · etiqueta ${JSON.stringify(badge)}`
      );

      // 3.1 · caso 7: tras 8 cortes, el siguiente intento espera como máximo
      // 15 minutos (antes, hasta 6 horas). El SRI simulado solo falla el
      // primer intento de «SRI CAIDO», así que los cortes se anotan como los
      // anota el firmador, con service_role.
      if (!service) {
        console.log(
          "  (tope de 15 minutos omitido: hace falta SUPABASE_JWT_SECRET para hablar como el firmador)"
        );
      } else {
        const cutInvoice = batch[3].json.invoice_id;
        let cut = null;
        for (let i = 0; i < 8; i++) {
          cut = await rpc(
            "record_invoice_result",
            {
              p_invoice: cutInvoice,
              p: {
                service: "recepcion",
                outcome: "corte simulado",
                transient: true,
                origin: "reloj",
              },
            },
            service
          );
        }
        const cutRow = (
          await rest(
            "GET",
            `electronic_invoices?id=eq.${cutInvoice}&select=attempts,next_attempt_at,claimed_until`,
            { token: admin.token }
          )
        ).json?.[0];
        const waitMin = (Date.parse(cutRow?.next_attempt_at ?? "") - Date.now()) / 60_000;
        check(
          "3.1 · tras 8 cortes el próximo intento espera como máximo 15 minutos y la factura queda libre (sin reserva)",
          cut?.json?.ok === true &&
            Number(cutRow?.attempts) >= 8 &&
            waitMin > 13 &&
            waitMin <= 15.5 &&
            cutRow?.claimed_until === null,
          `${cutRow?.attempts} intentos · espera ${waitMin.toFixed(1)} min`
        );
      }

      // Un decreto del 8 % hoy: con catastro, 8 % (código 8); sin catastro, 15 % (código 4).
      // Desde 2.5 la tarifa es un valor legal: pide la reautenticación fuerte
      // de los últimos 5 minutos y un motivo (la sesión de contraseña sola no
      // basta), y lo mismo el catastro turístico y la categoría de IVA de un
      // plato (SA-2). Una sesión firmada en aal2 tampoco: no la subió la app
      // del dueño (mintSession). Por la API no se puede fabricar esa app, así
      // que el decreto y el catastro se siembran con service_role: aquí se
      // prueba la tarifa de la factura; la reautenticación que sí cumple, en
      // scripts/sql/verificar-automatizaciones.sql §6 y §8.
      const today = new Date().toLocaleDateString("en-CA", {
        timeZone: "America/Guayaquil",
      });
      const decreeBody = {
        p: {
          starts_on: today,
          ends_on: today,
          rate: 8,
          sri_code: "8",
          tourism_only: true,
          decree: `${TAG} feriado`,
          reason: `${TAG} decreto de prueba`,
        },
      };
      const decreeWeak = await rpc("save_tax_rate_period", decreeBody, admin.token);
      const strongTax = mintSession(admin.uid);
      const decreeMinted = strongTax
        ? await rpc("save_tax_rate_period", decreeBody, strongTax)
        : null;
      const tourismWeak = await rpc(
        "save_sri_issuer",
        {
          p: {
            head_office_address: `${TAG} matriz`,
            final_consumer_cap: 50,
            tourism_registry: true,
            reason: `${TAG} catastro de prueba`,
          },
        },
        admin.token
      );
      const dishBefore = (
        await rest("GET", `menu_items?id=eq.${oveja.id}&select=tax_category`, {
          token: admin.token,
        })
      ).json?.[0]?.tax_category;
      const dishTarget = dishBefore === "zero" ? "exempt" : "zero";
      const dishPatch = await rest("PATCH", `menu_items?id=eq.${oveja.id}`, {
        token: admin.token,
        body: { tax_category: dishTarget },
      });
      const dishWeak = await rpc(
        "save_menu_item_tax",
        {
          p: { id: oveja.id, tax_category: dishTarget, reason: `${TAG} plato de prueba` },
        },
        admin.token
      );
      const dishMinted = strongTax
        ? await rpc(
            "save_menu_item_tax",
            { p: { id: oveja.id, tax_category: dishTarget, reason: `${TAG} plato` } },
            strongTax
          )
        : null;
      const dishAfter = (
        await rest("GET", `menu_items?id=eq.${oveja.id}&select=tax_category`, {
          token: admin.token,
        })
      ).json?.[0]?.tax_category;
      check(
        "IVA (2.5): la tarifa, el catastro y la categoría de un plato no cambian con la sesión de solo contraseña ni con una firmada sin la app del dueño (reauth_required); el PATCH directo a la categoría lo frena la base",
        decreeWeak.json?.error === "reauth_required" &&
          (!decreeMinted || decreeMinted.json?.error === "reauth_required") &&
          tourismWeak.json?.error === "reauth_required" &&
          dishPatch.status === 403 &&
          dishWeak.json?.error === "reauth_required" &&
          (!dishMinted || dishMinted.json?.error === "reauth_required") &&
          !!dishBefore &&
          dishAfter === dishBefore,
        `tarifa ${decreeWeak.json?.error}/${decreeMinted?.json?.error ?? "-"} · catastro ${tourismWeak.json?.error} · plato PATCH ${dishPatch.status} RPC ${dishWeak.json?.error}/${dishMinted?.json?.error ?? "-"} · ${dishBefore} → ${dishAfter}`
      );
      // B9.1 (regla B12): el precio de la carta, mayor que 0 también en la base;
      // el mensaje es de negocio y el panel lo muestra tal cual.
      const zeroPrice = await rest("PATCH", `menu_items?id=eq.${oveja.id}`, {
        token: admin.token,
        body: { price: 0 },
      });
      check(
        "B9.1: el dueño no deja un plato a 0 ni por un PATCH directo (mensaje de la base)",
        zeroPrice.status === 400 &&
          zeroPrice.json?.message === "El precio del plato tiene que ser mayor que 0.",
        `${zeroPrice.status} ${zeroPrice.json?.message ?? ""}`
      );
      if (!service || !mainEntity) {
        console.log(
          "  (decreto del 8 % omitido: hace falta SUPABASE_JWT_SECRET para sembrarlo con service_role)"
        );
      } else {
        const decree = await rest("POST", "tax_rate_periods", {
          token: service,
          prefer: "return=representation",
          body: {
            starts_on: today,
            ends_on: today,
            rate: 8,
            sri_code: "8",
            tourism_only: true,
            decree: `${TAG} feriado`,
          },
        });
        decreeId = decree.json?.[0]?.id ?? null;
        // El tope de consumidor final vuelve a 50 (la prueba del tope lo dejó un
        // centavo por debajo de un pedido como estos); sin catastro no pide
        // reautenticación. Antes lo devolvía el save_sri_issuer del catastro.
        // B9.1 (S15): el tope lo devuelve service_role; el save ya no lo cambia.
        await setIssuerMoney(50);
        await rpc(
          "save_sri_issuer",
          { p: { head_office_address: `${TAG} matriz`, final_consumer_cap: 50 } },
          admin.token
        );
        // 3.1: cobrar ya factura; se lee la factura que salió sola.
        await setTourism(false);
        const plain = await invoiceOf(await paidSale());
        await setTourism(true);
        const tourism = await invoiceOf(await paidSale());
        // Vuelve sin catastro ya: los save_sri_issuer de abajo no lo tocan (no piden reautenticación).
        await setTourism(false);
        const lineOf = async (r) =>
          (
            await rest(
              "GET",
              `electronic_invoice_lines?invoice_id=eq.${r.json?.invoice_id}&select=rate,rate_code`,
              {
                token: admin.token,
              }
            )
          ).json?.[0];
        const plainLine = await lineOf(plain);
        const tourismLine = await lineOf(tourism);
        check(
          "en un día de decreto, el negocio en el catastro sale al 8 % (código 8) y sin catastro al 15 % (código 4)",
          !!decreeId &&
            Number(tourismLine?.rate) === 8 &&
            tourismLine?.rate_code === "8" &&
            Number(plainLine?.rate) === 15 &&
            plainLine?.rate_code === "4",
          `decreto ${decree.status} · ${JSON.stringify(plainLine)} / ${JSON.stringify(tourismLine)}`
        );
      }

      // H26: firma y envío con el SRI simulado de la pila local.
      const sendUp = (await api("OPTIONS", "/functions/v1/sri-invoices")).status === 200;
      if (!sendUp && !process.env.CI) {
        console.log(
          "  (H26 omitido: las Edge Functions no están corriendo; `supabase functions serve`)"
        );
      } else {
        const fn = (name, body, token) =>
          api("POST", `/functions/v1/${name}`, { token, body });
        // Una firma propia de prueba, hecha aquí y nunca guardada en el repo.
        const keys = forge.pki.rsa.generateKeyPair(2048);
        const cert = forge.pki.createCertificate();
        cert.publicKey = keys.publicKey;
        cert.serialNumber = "0b1c2d";
        cert.validity.notBefore = new Date();
        cert.validity.notAfter = new Date(Date.now() + 365 * 86_400_000);
        cert.setSubject([{ name: "commonName", value: `${TAG} firma` }]);
        cert.setIssuer([{ name: "commonName", value: `${TAG} firma` }]);
        cert.sign(keys.privateKey, forge.md.sha256.create());
        const p12 = forge.util.encode64(
          forge.asn1
            .toDer(
              forge.pkcs12.toPkcs12Asn1(keys.privateKey, [cert], "clave-h26", {
                algorithm: "3des",
              })
            )
            .getBytes()
        );
        const loaded = await fn(
          "sri-certificate",
          { p12_base64: p12, password: "clave-h26" },
          admin.token
        );

        // Pedidos con datos de factura que quedan cobrados: la factura sale sola.
        // H27: el comprador deja su correo; en local llega a Mailpit.
        const mailTo = `factura-${Math.random().toString(16).slice(2, 8)}@ci.test`;
        const billed = async (name) => {
          const r = await rpc(
            "create_order",
            {
              p_order: {
                customer_name: `${TAG} ${name}`,
                order_type: "para_llevar",
                payment_method: "transferencia",
                status: "entregado",
                payment_status: "pagada",
                billing_type: "factura",
                billing_id: "1790000000001",
                billing_name: name,
                billing_email: mailTo,
              },
              p_items: [normal],
            },
            admin.token
          );
          if (r.json?.order_id) orders.push(r.json.order_id);
          const inv = (
            await rest(
              "GET",
              `electronic_invoices?order_id=eq.${r.json?.order_id}&select=id,status,payment_code`,
              {
                token: admin.token,
              }
            )
          ).json?.[0];
          if (inv?.id) invoices.push(inv.id);
          return inv;
        };
        const normalInv = await billed("PRUEBA NORMAL");
        const downInv = await billed("PRUEBA SRI CAIDO");
        const returnedInv = await billed("PRUEBA SRI DEVUELVE");
        check(
          "con el módulo encendido, un pedido con datos de factura que queda cobrado se factura solo (transferencia = 20)",
          loaded.json?.ok === true &&
            normalInv?.status === "pendiente" &&
            normalInv?.payment_code === "20" &&
            !!downInv &&
            !!returnedInv,
          `firma ${loaded.json?.error ?? "ok"} · ${JSON.stringify(normalInv)}`
        );

        const statusOf = async (id) =>
          (
            await rest(
              "GET",
              `electronic_invoices?id=eq.${id}&select=status,attempts,next_attempt_at,xml_path,sri_messages`,
              {
                token: admin.token,
              }
            )
          ).json?.[0];
        // 3.1 · caso 6 en la Edge Function: el encargado de caja con «enviar
        // facturas» y quien solo ve facturas reciben forbidden de la base;
        // la factura no se toca.
        const cashierEdge = cashierSri?.token
          ? await fn(
              "sri-invoices",
              { action: "send", invoice_id: normalInv?.id },
              cashierSri.token
            )
          : null;
        const cashierPending = cashierSri?.token
          ? await fn("sri-invoices", { action: "send_pending" }, cashierSri.token)
          : null;
        const viewerEdge = viewerSri?.token
          ? await fn(
              "sri-invoices",
              { action: "send", invoice_id: normalInv?.id },
              viewerSri.token
            )
          : null;
        const untouched = await statusOf(normalInv?.id);
        check(
          "3.1 · en la Edge Function, quien cobra en caja (aunque tenga «enviar facturas») y quien solo ve facturas no envían: forbidden y la factura sigue igual",
          cashierEdge?.json?.error === "forbidden" &&
            cashierPending?.json?.error === "forbidden" &&
            viewerEdge?.json?.error === "forbidden" &&
            untouched?.status === "pendiente" &&
            Number(untouched?.attempts) === 0,
          `caja ${cashierEdge?.json?.error}/${cashierPending?.json?.error} · ver ${viewerEdge?.json?.error} · ${untouched?.status} (${untouched?.attempts})`
        );

        const sentOk = await fn(
          "sri-invoices",
          { action: "send", invoice_id: normalInv?.id },
          admin.token
        );
        const okRow = await statusOf(normalInv?.id);
        const signedXml = okRow?.xml_path
          ? await api("POST", `/storage/v1/object/sign/invoices/${okRow.xml_path}`, {
              token: admin.token,
              body: { expiresIn: 60 },
            })
          : null;
        check(
          "la factura se firma, se recibe y se autoriza; el XML autorizado queda en el bucket privado",
          sentOk.json?.result?.status === "autorizada" &&
            okRow?.status === "autorizada" &&
            !!signedXml?.json?.signedURL,
          `${JSON.stringify(sentOk.json?.result)} · ${okRow?.xml_path}`
        );

        // 3.1 · caso 5: la prueba del envío (sent_at, el origen «manual» y quién
        // lo pidió, sin reserva al terminar) y un intento tardío de «firmada»
        // sobre la autorizada no le cambia el estado (monotónica).
        const evidence = (
          await rest(
            "GET",
            `electronic_invoices?id=eq.${normalInv?.id}&select=sent_at,claimed_until`,
            { token: admin.token }
          )
        ).json?.[0];
        const sentAttempts =
          (
            await rest(
              "GET",
              `electronic_invoice_attempts?invoice_id=eq.${normalInv?.id}&select=service,origin,actor`,
              { token: admin.token }
            )
          ).json ?? [];
        const late = service
          ? await rpc(
              "record_invoice_result",
              {
                p_invoice: normalInv?.id,
                p: {
                  service: "firma",
                  outcome: "intento tardío",
                  status: "firmada",
                  origin: "reloj",
                },
              },
              service
            )
          : null;
        const afterLate = await statusOf(normalInv?.id);
        check(
          "3.1 · la factura enviada guarda cuándo respondió el SRI, el origen «manual» y quién lo pidió, sin reserva; un intento tardío no la saca de «autorizada»",
          !!evidence?.sent_at &&
            evidence?.claimed_until === null &&
            sentAttempts.some(
              (a) =>
                a.service === "recepcion" &&
                a.origin === "manual" &&
                a.actor === admin.uid
            ) &&
            (!late || (late.json?.ok === true && late.json?.ignored === true)) &&
            afterLate?.status === "autorizada",
          `${JSON.stringify(evidence)} · intentos ${sentAttempts.map((a) => `${a.service}:${a.origin}`).join(",")} · tardío ${late?.json?.ignored ?? "-"} → ${afterLate?.status}`
        );

        // H27: el RIDE quedó en el bucket y el correo llegó con el XML y el PDF.
        const rideRow = (
          await rest(
            "GET",
            `electronic_invoices?id=eq.${normalInv?.id}&select=ride_path,emailed_at`,
            {
              token: admin.token,
            }
          )
        ).json?.[0];
        let mail = null;
        try {
          const found = await fetch(
            `${U.replace(/:\d+$/, ":54324")}/api/v1/search?query=${encodeURIComponent(`to:"${mailTo}"`)}`
          );
          mail = (await found.json())?.messages?.[0] ?? null;
        } catch {
          mail = null;
        }
        const resent = await fn(
          "sri-invoices",
          { action: "resend", invoice_id: normalInv?.id },
          admin.token
        );
        check(
          "autorizada, la factura tiene su RIDE y el correo con el XML y el RIDE llega al comprador (Mailpit); se puede reenviar",
          /\.pdf$/.test(rideRow?.ride_path ?? "") &&
            rideRow?.emailed_at !== null &&
            (mail === null ? !process.env.CI : Number(mail.Attachments) === 2) &&
            resent.json?.result?.status === "autorizada",
          `${rideRow?.ride_path} · correo ${mail ? `${mail.Attachments} adjuntos` : "sin Mailpit"} · reenvío ${resent.json?.result?.status}`
        );

        // H27: cancelar el pedido facturado deja su solicitud; el dueño emite la
        // nota de crédito, se autoriza en pruebas y llega con su RIDE.
        const ncOrder = (
          await rest(
            "GET",
            `electronic_invoices?id=eq.${normalInv?.id}&select=order_id`,
            {
              token: admin.token,
            }
          )
        ).json?.[0]?.order_id;
        // Entregado y cobrado: desde P4 no se cancela ni se anula por el panel
        // (P6 trae «Quitar con devolución»); la solicitud de H27 se prueba con
        // el pedido cancelado como antes, con service_role.
        await rest("PATCH", `orders?id=eq.${ncOrder}`, {
          token: service,
          body: { status: "cancelada" },
        });
        const ncRequest = (
          await rest(
            "GET",
            `credit_note_requests?invoice_id=eq.${normalInv?.id}&select=id,status,cause`,
            { token: admin.token }
          )
        ).json?.[0];
        const ncArgs = (reason) => ({ p: { invoice_id: normalInv?.id, reason } });
        const ncShort = await rpc("issue_credit_note", ncArgs("x"), admin.token);
        const ncIssued = await rpc(
          "issue_credit_note",
          ncArgs("Anulación de la venta: pedido cancelado"),
          admin.token
        );
        if (ncIssued.json?.invoice_id) invoices.push(ncIssued.json.invoice_id);
        const ncAgain = await rpc("issue_credit_note", ncArgs("Otra vez"), admin.token);
        const ncFinal = await rpc(
          "issue_credit_note",
          { p: { invoice_id: batch[1].json?.invoice_id, reason: "Pedido cancelado" } },
          admin.token
        );
        const ncSent = await fn(
          "sri-invoices",
          { action: "send", invoice_id: ncIssued.json?.invoice_id },
          admin.token
        );
        const ncRow = (
          await rest(
            "GET",
            `electronic_invoices?id=eq.${ncIssued.json?.invoice_id}&select=doc_type,status,access_key,ride_path,modified_number,tip`,
            { token: admin.token }
          )
        ).json?.[0];
        const ncClosed = (
          await rest(
            "GET",
            `credit_note_requests?id=eq.${ncRequest?.id}&select=status,credit_note_id`,
            { token: admin.token }
          )
        ).json?.[0];
        let ncMail = null;
        try {
          const found = await fetch(
            `${U.replace(/:\d+$/, ":54324")}/api/v1/search?query=${encodeURIComponent(`to:"${mailTo}" subject:"Nota de crédito"`)}`
          );
          ncMail = (await found.json())?.messages?.[0] ?? null;
        } catch {
          ncMail = null;
        }
        check(
          "cancelar un pedido facturado deja su solicitud; el dueño emite la nota de crédito (con motivo, sin pasar la factura, nunca a consumidor final) y se autoriza con su RIDE y su correo",
          ncRequest?.status === "pendiente" &&
            ncRequest?.cause === "cancelada" &&
            ncShort.json?.error === "invalid_input" &&
            ncIssued.json?.ok === true &&
            // P6b: varias notas por factura, pero ya acreditada entera no hay más.
            ncAgain.json?.error === "invalid_state" &&
            ncFinal.json?.error === "invalid_state" &&
            /consumidor final/.test(ncFinal.json?.message ?? "") &&
            ncSent.json?.result?.status === "autorizada" &&
            ncRow?.doc_type === "04" &&
            ncRow?.access_key?.slice(8, 10) === "04" &&
            Number(ncRow?.tip) === 0 &&
            /\.pdf$/.test(ncRow?.ride_path ?? "") &&
            ncClosed?.status === "emitida" &&
            ncClosed?.credit_note_id === ncIssued.json?.invoice_id &&
            (ncMail === null ? !process.env.CI : Number(ncMail.Attachments) === 2),
          `solicitud ${ncRequest?.status} · ${ncIssued.json?.error ?? ncIssued.json?.number} · otra ${ncAgain.json?.error} · CF ${ncFinal.json?.error} · envío ${ncSent.json?.result?.status} ${ncSent.json?.result?.message ?? ""} · ${JSON.stringify(ncRow)} · correo ${ncMail ? ncMail.Attachments : "-"}`
        );

        // P6b: la nota de crédito de un plato quitado acredita solo esa unidad y
        // se autoriza en el simulado; al cancelar, la de lo que queda completa
        // la factura. La solicitud la deja «Quitar un plato» (order_remove_item,
        // verificar-nota-parcial.sql); aquí se siembra igual con service_role.
        {
          const two = await rpc(
            "create_order",
            {
              p_order: {
                customer_name: `${TAG} PRUEBA PARCIAL`,
                order_type: "para_llevar",
                payment_method: "transferencia",
                status: "entregado",
                payment_status: "pagada",
                billing_type: "factura",
                billing_id: "1790000000001",
                billing_name: "PRUEBA PARCIAL",
                billing_email: mailTo,
              },
              p_items: [{ ...normal, quantity: 2 }],
            },
            admin.token
          );
          if (two.json?.order_id) orders.push(two.json.order_id);
          const inv2 = (
            await rest(
              "GET",
              `electronic_invoices?order_id=eq.${two.json?.order_id}&select=id,tenant_id,subtotal,tax_total`,
              { token: admin.token }
            )
          ).json?.[0];
          if (inv2?.id) invoices.push(inv2.id);
          const sent2 = await fn(
            "sri-invoices",
            { action: "send", invoice_id: inv2?.id },
            admin.token
          );
          const line2 = (
            await rest(
              "GET",
              `electronic_invoice_lines?invoice_id=eq.${inv2?.id}&select=order_item_id,quantity&order=line_no`,
              { token: admin.token }
            )
          ).json?.[0];
          const seeded = await rest("POST", "credit_note_requests", {
            token: service,
            body: {
              tenant_id: inv2?.tenant_id,
              invoice_id: inv2?.id,
              order_id: two.json?.order_id,
              cause: "item_removed",
              status: "pendiente",
              note: "Quitado 1× plato de prueba",
              lines: [{ order_item_id: line2?.order_item_id, quantity: 1 }],
            },
            prefer: "return=representation",
          });
          const part = await rpc(
            "issue_credit_note",
            {
              p: {
                request_id: seeded.json?.[0]?.id,
                reason: "Devolución de un plato quitado del pedido",
              },
            },
            admin.token
          );
          if (part.json?.invoice_id) invoices.push(part.json.invoice_id);
          const partSent = await fn(
            "sri-invoices",
            { action: "send", invoice_id: part.json?.invoice_id },
            admin.token
          );
          await rest("PATCH", `orders?id=eq.${two.json?.order_id}`, {
            token: service,
            body: { status: "cancelada" },
          });
          const left = (
            await rest(
              "GET",
              `credit_note_requests?invoice_id=eq.${inv2?.id}&status=eq.pendiente&select=id,cause`,
              { token: admin.token }
            )
          ).json?.[0];
          const fin = await rpc(
            "issue_credit_note",
            {
              p: {
                request_id: left?.id,
                reason: "Anulación de la venta: pedido cancelado",
              },
            },
            admin.token
          );
          if (fin.json?.invoice_id) invoices.push(fin.json.invoice_id);
          const more = await rpc(
            "issue_credit_note",
            { p: { invoice_id: inv2?.id, reason: "Otra vez" } },
            admin.token
          );
          const billedTotal = Number(inv2?.subtotal) + Number(inv2?.tax_total);
          check(
            "P6b: la nota de un plato quitado acredita solo esa unidad y se autoriza en el simulado; al cancelar, la de lo que queda completa la factura y no se acredita más",
            sent2.json?.result?.status === "autorizada" &&
              line2?.quantity === 2 &&
              part.json?.ok === true &&
              Math.abs(Number(part.json?.total) - billedTotal / 2) <= 0.01 &&
              partSent.json?.result?.status === "autorizada" &&
              left?.cause === "cancelada" &&
              fin.json?.ok === true &&
              Math.abs(
                Number(part.json?.total) + Number(fin.json?.total) - billedTotal
              ) <= 0.005 &&
              more.json?.error === "invalid_state",
            `factura ${sent2.json?.result?.status} ${billedTotal} · parcial ${part.json?.total ?? part.json?.error} ${partSent.json?.result?.status ?? ""} · resto ${left?.cause} ${fin.json?.total ?? fin.json?.error} · otra ${more.json?.error}`
          );
        }

        // Integraciones: con el correo propio configurado (SMTP; en local, Mailpit
        // por el puerto 1025), el reenvío sale por ahí y desde ese remitente.
        const smtpSender = `facturas-${Math.random().toString(16).slice(2, 8)}@ci.test`;
        const smtpOn = await fn(
          "integrations",
          {
            action: "save",
            provider: "email",
            value: "clave-de-prueba-smtp",
            config: { mode: "smtp", sender: smtpSender, host: "inbucket", port: 1025 },
          },
          admin.token
        );
        const viaSmtp = await fn(
          "sri-invoices",
          { action: "resend", invoice_id: ncIssued.json?.invoice_id },
          admin.token
        );
        let smtpMail = null;
        try {
          const found = await fetch(
            `${U.replace(/:\d+$/, ":54324")}/api/v1/search?query=${encodeURIComponent(`from:"${smtpSender}"`)}`
          );
          smtpMail = (await found.json())?.messages?.[0] ?? null;
        } catch {
          smtpMail = null;
        }
        await rpc("remove_integration_secret", { p_provider: "email" }, admin.token);
        check(
          "con el correo propio en Integraciones (SMTP), la conexión se prueba al guardar y la nota de crédito sale por ahí con sus 2 adjuntos",
          smtpOn.json?.connected === true &&
            viaSmtp.json?.result?.status === "autorizada" &&
            (smtpMail === null ? !process.env.CI : Number(smtpMail.Attachments) === 2),
          `${JSON.stringify(smtpOn.json)} · reenvío ${viaSmtp.json?.result?.status} ${viaSmtp.json?.result?.message ?? ""} · correo ${smtpMail ? smtpMail.Attachments : "-"}`
        );

        // H27: datos de factura de un pedido del local, y producción solo con la lista completa.
        // 3.1: la mesa todavía sin cobrar; cobrada ya se habría facturado sola.
        const local = await rpc(
          "create_order",
          {
            p_order: {
              customer_name: `${TAG} mesa`,
              order_type: "restaurante",
              payment_method: "efectivo",
              status: "entregado",
              payment_status: "pendiente",
            },
            p_items: [normal],
          },
          admin.token
        );
        if (local.json?.order_id) orders.push(local.json.order_id);
        const badBilling = await rpc(
          "add_billing_to_order",
          {
            p: {
              order_id: local.json?.order_id,
              billing_type: "factura",
              billing_id: "12-34",
              billing_name: "X",
            },
          },
          admin.token
        );
        const goodBilling = await rpc(
          "add_billing_to_order",
          {
            p: {
              order_id: local.json?.order_id,
              billing_type: "factura",
              billing_id: "1790000000001",
              billing_name: `${TAG} empresa de la mesa`,
            },
          },
          admin.token
        );
        const lateBilling = await rpc(
          "add_billing_to_order",
          {
            p: {
              order_id: normalInv ? sales[0] : null,
              billing_type: "consumidor_final",
            },
          },
          admin.token
        );
        const halfChecklist = await rpc(
          "enable_sri_production",
          {
            p: {
              checklist: { accountant: true },
              accountant_name: "Contador",
              confirm: "PRODUCCION",
            },
          },
          admin.token
        );
        const fullNoConfirm = await rpc(
          "enable_sri_production",
          {
            p: {
              checklist: Object.fromEntries(
                [
                  "accountant",
                  "issuer_authorized",
                  "web_point",
                  "signature",
                  "test_invoices",
                  "email",
                  "backup_plan",
                  "terms_v3",
                  "first_supervised",
                ].map((k) => [k, true])
              ),
              accountant_name: "Contador",
              confirm: "si",
            },
          },
          admin.token
        );
        check(
          "datos de factura de un pedido del local (validados, y no sobre uno ya facturado); producción solo con la lista completa y PRODUCCION",
          badBilling.json?.error === "invalid_billing_id" &&
            goodBilling.json?.ok === true &&
            lateBilling.json?.error === "invalid_state" &&
            halfChecklist.json?.error === "invalid_state" &&
            fullNoConfirm.json?.error === "invalid_input",
          `${badBilling.json?.error} / ${goodBilling.json?.error ?? "ok"} / ${lateBilling.json?.error} / ${halfChecklist.json?.error} / ${fullNoConfirm.json?.error}`
        );

        const firstTry = await fn(
          "sri-invoices",
          { action: "send", invoice_id: downInv?.id },
          admin.token
        );
        const queued = await statusOf(downInv?.id);
        const retry = await fn(
          "sri-invoices",
          { action: "send", invoice_id: downInv?.id },
          admin.token
        );
        const recovered = await statusOf(downInv?.id);
        check(
          "con el SRI caído la factura queda en la cola con su próximo intento, y se autoriza cuando vuelve",
          queued?.status === "firmada" &&
            queued?.next_attempt_at !== null &&
            retry.json?.result?.status === "autorizada" &&
            recovered?.status === "autorizada",
          `${firstTry.json?.result?.status} (${queued?.next_attempt_at}) → ${recovered?.status}`
        );

        const back = await fn(
          "sri-invoices",
          { action: "send", invoice_id: returnedInv?.id },
          admin.token
        );
        const backRow = await statusOf(returnedInv?.id);
        const attempts =
          (
            await rest(
              "GET",
              `electronic_invoice_attempts?invoice_id=eq.${returnedInv?.id}&select=service,outcome`,
              {
                token: admin.token,
              }
            )
          ).json ?? [];
        const anonQueue = await fn(
          "sri-invoices",
          { action: "process_queue" },
          undefined
        );
        const fakeToken = await api("POST", "/functions/v1/sri-invoices", {
          body: { action: "process_queue" },
          extraHeaders: { "x-dispatch-token": "x".repeat(40) },
        });
        check(
          "una factura devuelta guarda los mensajes del SRI y sus intentos; la cola no se abre sin sesión ni con un token falso",
          back.json?.result?.status === "devuelta" &&
            backRow?.sri_messages?.[0]?.identificador === "35" &&
            attempts.some((a) => a.service === "recepcion" && a.outcome === "DEVUELTA") &&
            anonQueue.status === 401 &&
            fakeToken.status === 401,
          `${backRow?.status} · ${JSON.stringify(backRow?.sri_messages?.[0])} · anónimo ${anonQueue.status} · token ${fakeToken.status}`
        );
        const cleanAnon = await api("POST", "/functions/v1/receipt-cleanup", {
          body: {},
        });
        const cleanAdmin = await fn("receipt-cleanup", {}, admin.token);
        check(
          "la limpieza programada de comprobantes (pendiente de H08) la corren solo el despertador o el dueño",
          cleanAnon.status === 401 && cleanAdmin.json?.ok === true,
          `anónimo ${cleanAnon.status} · dueño ${JSON.stringify(cleanAdmin.json)}`
        );

        // 3.1 · caso 4: dos corridas de la cola a la vez nunca toman la misma
        // factura (sri_claim_invoices con for update skip locked): cada una
        // tiene un solo intento de recepción.
        // Revisión del 20-oct: antes se vacía lo que dejaron las secciones
        // anteriores. Con esa cola, las dos tandas y el envío inmediato firmaban
        // unas 15 facturas a la vez en el mismo worker, y el runtime local las
        // cortaba por su tope de CPU (503 a las dos; docs/22 §3.8).
        const DRAIN_ROUNDS = 8;
        for (let i = 0; i < DRAIN_ROUNDS; i++) {
          const drain = await fn("sri-invoices", { action: "send_pending" }, admin.token);
          if (
            drain.json?.ok !== true ||
            drain.json.stalled ||
            !(drain.json.remaining > 0)
          )
            break;
        }
        const queueA = await billed("PRUEBA COLA UNO");
        const queueB = await billed("PRUEBA COLA DOS");
        const pendingBefore =
          (
            await rest(
              "GET",
              "electronic_invoices?status=in.(pendiente,firmada,recibida)&select=id",
              { token: admin.token }
            )
          ).json ?? [];
        const [runA, runB] = await Promise.all([
          fn("sri-invoices", { action: "process_queue" }, admin.token),
          fn("sri-invoices", { action: "process_queue" }, admin.token),
        ]);
        const idsA = (runA.json?.results ?? []).map((r) => r.id);
        const idsB = (runB.json?.results ?? []).map((r) => r.id);
        const receptionsOf = async (id) =>
          (
            await rest(
              "GET",
              `electronic_invoice_attempts?invoice_id=eq.${id}&service=eq.recepcion&select=origin`,
              { token: admin.token }
            )
          ).json ?? [];
        // El cobro ya despertó el envío inmediato (pg_net, después del commit), que compite
        // con las dos tandas: gana cualquiera, pero cada factura se recibe una sola vez.
        const SETTLE_TRIES = 20;
        const SETTLE_MS = 500;
        const settled = async (id) => {
          for (let i = 0; i < SETTLE_TRIES; i++) {
            const rows = await receptionsOf(id);
            if (rows.length > 0) return rows;
            await sleep(SETTLE_MS);
          }
          return receptionsOf(id);
        };
        const recA = await settled(queueA?.id);
        const recB = await settled(queueB?.id);
        // Con más de dos tandas pendientes, puede que ninguna haya tocado aún estas dos.
        const EDGE_QUEUE_BATCH = 5; // QUEUE_BATCH de supabase/functions/sri-invoices/queue.ts
        const bothFit = pendingBefore.length <= 2 * EDGE_QUEUE_BATCH;
        const origins = (rows) => rows.map((r) => r.origin).join("+") || "-";
        check(
          "3.1 · el envío inmediato y dos colas a la vez no mandan dos veces la misma factura: ninguna factura en las dos tandas y una sola recepción por factura",
          runA.json?.ok === true &&
            runB.json?.ok === true &&
            !idsA.some((id) => idsB.includes(id)) &&
            (bothFit
              ? recA.length === 1 && recB.length === 1
              : recA.length <= 1 && recB.length <= 1),
          `tandas ${idsA.length}+${idsB.length} (pendientes ${pendingBefore.length}) · recepciones ${recA.length}/${recB.length} (${origins(recA)}/${origins(recB)}) · respuestas ${runA.status} ${(runA.text ?? "").slice(0, 160)} / ${runB.status} ${(runB.text ?? "").slice(0, 160)}`
        );

        // «Enviar todo lo pendiente» (3.1): con el JWT del dueño responde
        // cuántas procesó y cuántas siguen; las que no se pudieron autorizar
        // siguen en la cuenta.
        // Revisión de 3.1 (P1-06): remaining cuenta solo lo que se puede
        // enviar ahora y stalled dice si se paró por un corte; una segunda
        // vuelta no repite lo que ya salió.
        const lastInv = await billed("PRUEBA PENDIENTE");
        const pending = await fn("sri-invoices", { action: "send_pending" }, admin.token);
        const lastRow = await statusOf(lastInv?.id);
        const again = await fn("sri-invoices", { action: "send_pending" }, admin.token);
        const reached =
          lastRow?.status === "autorizada" ||
          Number(pending.json?.remaining) > 0 ||
          pending.json?.stalled === true;
        check(
          "3.1 · «enviar todo lo pendiente» responde cuántas procesó, cuántas se pueden enviar ahora (remaining) y si se paró por un corte (stalled); la nueva sale autorizada y la segunda vuelta no la repite",
          pending.json?.ok === true &&
            Number.isInteger(pending.json?.processed) &&
            Number.isInteger(pending.json?.remaining) &&
            typeof pending.json?.stalled === "boolean" &&
            reached &&
            again.json?.ok === true &&
            (lastRow?.status !== "autorizada" ||
              !(again.json?.results ?? []).some((r) => r.id === lastInv?.id)),
          JSON.stringify({
            processed: pending.json?.processed,
            remaining: pending.json?.remaining,
            stalled: pending.json?.stalled,
            last: lastRow?.status,
            again: again.json?.processed,
            error: pending.json?.error,
          })
        );
      }

      // Una cliente con factura: la ve, la exporta y al borrar su cuenta se conserva.
      const signup = await api("POST", "/auth/v1/signup", {
        body: {
          email: `factura-${Math.random().toString(16).slice(2, 8)}@ci.test`,
          password: "Prueba-Factura-2026!",
          data: { full_name: `${TAG} cliente con factura`, consent_version: CONSENT },
        },
      });
      const clientToken = signup.json?.access_token;
      if (clientToken) tokens.push(clientToken);
      const own = await rpc(
        "create_order",
        {
          p_order: {
            customer_name: `${TAG} cliente con factura`,
            customer_phone: "0991234567",
            order_type: "para_llevar",
            ...(await transfer()),
            billing_type: "factura",
            billing_id: "1790000000001",
            billing_name: `${TAG} Empresa`,
            billing_email: "factura@ci.test",
            consent_version: CONSENT,
          },
          p_items: [normal],
        },
        clientToken
      );
      if (own.json?.order_id) orders.push(own.json.order_id);
      // 3.3: se cobra con los datos de factura que ya trae el pedido.
      await charge(own.json?.order_id, admin.token);
      await rpc(
        "save_sri_issuer",
        { p: { head_office_address: `${TAG} matriz`, final_consumer_cap: 50 } },
        admin.token
      );
      // Con datos de factura y cobrado, la factura ya salió sola (H26); si no, se prepara.
      let ownInv = await prepare(own.json?.order_id);
      if (ownInv.json?.error === "duplicate") {
        const auto = (
          await rest(
            "GET",
            `electronic_invoices?order_id=eq.${own.json?.order_id}&select=id`,
            {
              token: admin.token,
            }
          )
        ).json?.[0];
        if (auto?.id) invoices.push(auto.id);
        ownInv = { json: { ok: !!auto?.id, invoice_id: auto?.id } };
      }
      // H27: enviada, la clienta abre su propio RIDE con un enlace firmado.
      if (sendUp) {
        await api("POST", "/functions/v1/sri-invoices", {
          token: admin.token,
          body: { action: "send", invoice_id: ownInv.json?.invoice_id },
        });
      }
      const ownRide = (
        await rest(
          "GET",
          `electronic_invoices?id=eq.${ownInv.json?.invoice_id}&select=ride_path`,
          {
            token: clientToken,
          }
        )
      ).json?.[0]?.ride_path;
      const ownUrl = ownRide
        ? await api("POST", `/storage/v1/object/sign/invoices/${ownRide}`, {
            token: clientToken,
            body: { expiresIn: 60 },
          })
        : null;
      const seen = await rest("GET", "electronic_invoices?select=id,buyer_id_type", {
        token: clientToken,
      });
      const anonSees = await rest("GET", "electronic_invoices?select=id");
      const exported = await rpc("export_my_data", {}, clientToken);
      const removed = await rpc("delete_my_account", {}, clientToken);
      tokens.pop();
      const kept = (
        await rest(
          "GET",
          `electronic_invoices?id=eq.${ownInv.json?.invoice_id}&select=customer_id,buyer_id_type`,
          {
            token: admin.token,
          }
        )
      ).json?.[0];
      check(
        "la clienta ve solo su factura (RUC, 04) y la exporta; al borrar su cuenta la factura se conserva sin vínculo y con aviso",
        ownInv.json?.ok === true &&
          (!sendUp || !!ownUrl?.json?.signedURL) &&
          (seen.json ?? []).length === 1 &&
          seen.json[0].buyer_id_type === "04" &&
          noRows(anonSees) &&
          (exported.json?.invoices ?? []).length === 1 &&
          removed.json?.invoices_kept === 1 &&
          /7 años/.test(removed.json?.invoices_notice ?? "") &&
          kept?.customer_id === null,
        `${ownInv.json?.error ?? "ok"} · RIDE ${ownRide ?? "sin"} · enlace ${ownUrl?.status ?? "-"} · ve ${seen.json?.length} · exporta ${exported.json?.invoices?.length} · ${JSON.stringify(kept)}`
      );
      // La firma de prueba se quita recién aquí: la factura de la clienta la necesitó.
      if (sendUp) {
        await rpc(
          "remove_signing_certificate",
          {
            p_legal_entity: (
              await rpc(
                "sri_certificate_authorize",
                { p_legal_entity: null },
                admin.token
              )
            ).json?.legal_entity_id,
          },
          admin.token
        );
      }

      // Borrar el pedido no borra su factura.
      // La factura de ese pedido (el lote se resolvió en cualquier orden).
      const victim = batch[0].json?.invoice_id;
      const victimOrder = sales[0];
      await rest("DELETE", `orders?id=eq.${victimOrder}`, { token: mintServiceRole() });
      orders.splice(orders.indexOf(victimOrder), 1);
      const orphan = (
        await rest("GET", `electronic_invoices?id=eq.${victim}&select=order_id`, {
          token: admin.token,
        })
      ).json?.[0];
      check(
        "borrar el pedido no borra su factura (queda sin pedido)",
        orphan !== undefined && orphan.order_id === null,
        JSON.stringify(orphan)
      );
    } finally {
      for (const id of invoices)
        await rpc("delete_test_invoice", { p_id: id }, admin.token);
      for (const id of orders)
        await rest("DELETE", `orders?id=eq.${id}`, { token: mintServiceRole() });
      for (const token of tokens) await deleteTestAccount(token);
      // 3.1: los roles de la prueba de permisos, ya sin nadie asignado.
      for (const id of roleIds) await rpc("delete_role", { p_id: id }, admin.token);
      // 2.5: sin catastro antes de guardar el emisor (si la prueba cayó con el
      // catastro puesto, save_sri_issuer pediría la reautenticación), y el
      // decreto se borra como se sembró, con service_role.
      if (service && mainEntity) {
        await setTourism(false);
        // B9.1 (S15): el tope y el recargo de fábrica, también con service_role.
        await setIssuerMoney(50);
      }
      await rpc(
        "save_sri_issuer",
        {
          p: {
            head_office_address: `${TAG} matriz`,
            final_consumer_cap: 50,
            tourism_registry: false,
          },
        },
        admin.token
      );
      if (decreeId && service)
        await rest("DELETE", `tax_rate_periods?id=eq.${decreeId}`, { token: service });
      // F-164: el RUC y la razón social vuelven con service_role; el resto, por la RPC.
      await setBusinessIdentity(base.ruc, base.legal_name);
      await rpc("update_business_profile", { p: base }, admin.token);
      await rpc(
        "set_module_switch",
        { p_key: "module_facturacion", p_enabled: billingWasOn },
        admin.token
      );
    }
  }

  section(
    "8r. Ficha del empleado (G09): niveles, confidencialidad y autoservicio (solo local)"
  );
  if (!IS_LOCAL) {
    console.log(
      "  (omitido: enciende module_rrhh y crea cuentas; solo contra el Supabase local)"
    );
  } else {
    const tokens = [];
    // Los avisos legales que la prueba confirma; al final vuelven a quedar sin confirmar.
    const confirmedNotices = [];
    // F-331: los roles «gerente» y «fichas» de esta corrida; se borran en el finally.
    const rrhhRoleIds = [];
    const switches = (await rpc("get_module_switches", {}, admin.token)).json?.data ?? {};
    const rrhhWas = switches.module_rrhh === true;
    const declaracionesWas = switches.module_declaraciones === true;
    // ¿El negocio ya llevaba el calendario de G14a? (si no, se limpia al final)
    const complianceWas =
      (
        (
          await rest("GET", "compliance_settings?select=tenant_id", {
            token: admin.token,
          })
        ).json ?? []
      ).length > 0;
    const stamp = Math.random().toString(16).slice(2, 8);
    const signup = async (label) => {
      const email = `rrhh-${label}-${stamp}@ci.test`;
      const cedula = syntheticCedula();
      const r = await api("POST", "/auth/v1/signup", {
        body: {
          email,
          password: "Prueba-Rrhh-2026!",
          data: {
            full_name: `${TAG} ${label}`,
            consent_version: CONSENT,
            cedula,
          },
        },
      });
      if (r.json?.access_token) tokens.push(r.json.access_token);
      return { token: r.json?.access_token, uid: r.json?.user?.id, email, cedula, label };
    };
    // Sin una cédula conocida, quien mueve pagos no cambia fichas (D35, falla
    // cerrada, docs/09). Desde F-157 (20261027320000) la cédula conocida es la
    // de la cuenta del personal, no la del perfil (que la persona cambia): el
    // dueño la registra en Personal; aquí se pone con service_role.
    const staffAccount = async (u) => {
      if (!u.uid) return;
      await rest("POST", "staff_members", {
        token: mintServiceRole(),
        body: {
          user_id: u.uid,
          full_name: `${TAG} ${u.label}`,
          email: u.email,
          cedula: u.cedula,
          status: "active",
          must_change_password: false,
        },
      });
    };
    const main = (
      await rest("GET", "branches?is_default=eq.true&select=id,labor_region", {
        token: admin.token,
      })
    ).json?.[0];
    try {
      await rpc(
        "set_module_switch",
        { p_key: "module_rrhh", p_enabled: true },
        admin.token
      );
      const roles =
        (await rest("GET", "roles?select=id,system_key,name", { token: admin.token }))
          .json ?? [];
      const roleOf = (k) => roles.find((r) => r.system_key === k)?.id;
      const hr = await signup("rrhh");
      const acc = await signup("contabilidad");
      const cashier = await signup("caja");
      const manager = await signup("gerente");
      const worker = await signup("mesero");
      const clocker = await signup("marca");
      await rpc(
        "assign_staff_role",
        { p: { email: hr.email, role_id: roleOf("hr") } },
        admin.token
      );
      await rpc(
        "assign_staff_role",
        { p: { email: acc.email, role_id: roleOf("accounting") } },
        admin.token
      );
      await rpc(
        "assign_staff_role",
        { p: { email: cashier.email, role_id: roleOf("cashier") } },
        admin.token
      );
      await rpc(
        "assign_staff_role",
        { p: { email: worker.email, role_id: roleOf("employee") } },
        admin.token
      );
      await rpc(
        "assign_staff_role",
        { p: { email: clocker.email, role_id: roleOf("employee") } },
        admin.token
      );
      for (const u of [hr, acc, cashier, manager]) await staffAccount(u);
      // Un rol propio de «gerente de sucursal»: ve el personal, no los sueldos.
      const managerRole = await rpc(
        "save_role",
        { p: { name: `${TAG} gerente ${stamp}`, permissions: ["hr.view"] } },
        admin.token
      );
      if (managerRole.json?.id) rrhhRoleIds.push(managerRole.json.id);
      await rpc(
        "assign_staff_role",
        { p: { email: manager.email, role_id: managerRole.json?.id } },
        admin.token
      );

      const employee = (extra) => ({
        p: {
          branch_id: main?.id,
          first_names: `${TAG} Ana`,
          last_names: `Prueba ${stamp}`,
          id_type: "cedula",
          id_number: syntheticCedula(),
          birth_date: "1995-05-10",
          hired_on: "2024-07-01",
          // Por encima del SBU: un SBU nuevo no rompe la suite.
          base_salary: 600,
          ...extra,
        },
      });
      const noAgreement = await rpc("save_employee", employee({}), hr.token);
      await rpc("accept_confidentiality", {}, hr.token);
      const badCedula = await rpc(
        "save_employee",
        employee({ id_number: "1700000000" }),
        hr.token
      );
      const lowSalary = await rpc(
        "save_employee",
        employee({ hired_on: "2025-03-01", base_salary: 470 }),
        hr.token
      );
      const accumulatedNoDate = await rpc(
        "save_employee",
        employee({ d13_mode: "accumulated" }),
        hr.token
      );
      const child = await rpc(
        "save_employee",
        employee({ birth_date: "2012-01-01", hired_on: "2026-01-05" }),
        hr.token
      );
      const saved = await rpc(
        "save_employee",
        employee({ user_id: worker.uid, bank_account: "2200123456" }),
        hr.token
      );
      const empId = saved.json?.id;
      const deps = await rpc(
        "save_employee_dependents",
        {
          p: {
            employee_id: empId,
            dependents: [
              { relationship: "conyuge" },
              { relationship: "hijo", birth_date: "2020-03-01" },
              { relationship: "hijo", birth_date: "2006-01-01" },
              { relationship: "madre" },
            ],
          },
        },
        hr.token
      );
      const savedTrace = (
        await rest(
          "GET",
          `audit_log?action=eq.hr.employee_saved&target_id=eq.${empId}&select=detail`,
          { token: admin.token }
        )
      ).json;
      check(
        "ficha del empleado: sin el acuerdo de confidencialidad no se escribe; la cédula, el SBU que rige hoy, la edad y el pedido de los décimos acumulados se validan en la base; ligar la cuenta queda en la bitácora; las cargas salen con las dos definiciones",
        noAgreement.json?.error === "confidentiality_required" &&
          badCedula.json?.error === "invalid_input" &&
          lowSalary.json?.error === "invalid_input" &&
          accumulatedNoDate.json?.error === "invalid_input" &&
          child.json?.error === "invalid_input" &&
          saved.json?.ok === true &&
          (savedTrace ?? []).some((t) => t.detail?.user_to === worker.uid) &&
          deps.json?.profit_share === 2 &&
          deps.json?.sri === 4,
        `${noAgreement.json?.error} · ${badCedula.json?.error} · ${lowSalary.json?.error} · acumulados ${accumulatedNoDate.json?.error} · ${child.json?.error} · ${saved.json?.error ?? "ok"} · bitácora ${(savedTrace ?? []).length} · cargas ${deps.json?.profit_share}/${deps.json?.sri}`
      );

      await rpc("accept_confidentiality", {}, acc.token);
      await rpc("accept_confidentiality", {}, manager.token);
      const ovManager = await rpc("employees_overview", {}, manager.token);
      const ovAcc = await rpc("employees_overview", {}, acc.token);
      const ovCashier = await rpc("employees_overview", {}, cashier.token);
      const tableCashier = await rest("GET", `employees?id=eq.${empId}&select=id`, {
        token: cashier.token,
      });
      const payManager = await rest(
        "GET",
        `employee_payroll?employee_id=eq.${empId}&select=base_salary`,
        { token: manager.token }
      );
      const sensitiveRest = await rest(
        "GET",
        `employee_sensitive?employee_id=eq.${empId}&select=bank_account`,
        { token: hr.token }
      );
      const sensitiveAcc = await rpc(
        "read_employee_sensitive",
        { p: { employee_id: empId, reason: "revisar la cuenta" } },
        acc.token
      );
      const sensitiveHr = await rpc(
        "read_employee_sensitive",
        { p: { employee_id: empId, reason: "pago de la nómina" } },
        hr.token
      );
      const trace = (
        await rest(
          "GET",
          `audit_log?action=eq.hr.sensitive_read&target_id=eq.${empId}&select=actor`,
          { token: admin.token }
        )
      ).json;
      const mine = await rpc("my_employee_record", {}, worker.token);
      const asked = await rpc(
        "request_employee_correction",
        { p: { detail: "Mi dirección cambió" } },
        worker.token
      );
      const managerRow = (ovManager.json?.employees ?? []).find((e) => e.id === empId);
      const accRow = (ovAcc.json?.employees ?? []).find((e) => e.id === empId);
      check(
        "niveles de la ficha: el gerente ve la persona sin su sueldo; contabilidad ve el sueldo; la caja no ve nada; la salud y la cuenta solo con hr.sensitive y con huella; cada quien ve lo suyo",
        managerRow &&
          managerRow.payroll === null &&
          noRows(payManager) &&
          Number(accRow?.payroll?.base_salary) === 600 &&
          // F-156: contabilidad ve la nómina, no los datos personales.
          accRow?.birth_date === null &&
          accRow?.address === null &&
          ovCashier.json?.error === "forbidden" &&
          noRows(tableCashier) &&
          noRows(sensitiveRest) &&
          sensitiveAcc.json?.error === "forbidden" &&
          sensitiveHr.json?.data?.bank_account === "2200123456" &&
          (trace ?? []).length >= 1 &&
          mine.json?.employee?.id === empId &&
          asked.json?.ok === true,
        `gerente ${managerRow ? "ve" : "no ve"} · sueldo ${accRow?.payroll?.base_salary} · caja ${ovCashier.json?.error} · salud ${sensitiveAcc.json?.error}/${sensitiveHr.json?.error ?? "ok"} · huellas ${(trace ?? []).length} · propio ${mine.json?.employee?.id === empId}`
      );

      // La región laboral de la sucursal cambia el calendario del décimo cuarto.
      const sierra = (ovAcc.json?.employees ?? []).find(
        (e) => e.id === empId
      )?.d14_start_month;
      await rpc(
        "set_branch_labor_region",
        { p: { branch_id: main?.id, region: "insular" } },
        hr.token
      );
      const insular = (
        (await rpc("employees_overview", {}, acc.token)).json?.employees ?? []
      ).find((e) => e.id === empId)?.d14_start_month;
      check(
        "la región de la sucursal decide el décimo cuarto: Sierra desde agosto, Galápagos desde marzo",
        Number(sierra) === 8 && Number(insular) === 3,
        `Sierra ${sierra} · Galápagos ${insular}`
      );

      // G11: marcaciones, turnos y novedades. Quien marca desde el panel
      // tiene su propia ficha, sin datos de fechas fijas: una marcación de
      // hoy no cambia las cuentas de Ana.
      const clockEmp = await rpc(
        "save_employee",
        employee({ first_names: `${TAG} Marca`, user_id: clocker.uid }),
        hr.token
      );
      const clockIn = await rpc("clock_in_out", {}, clocker.token);
      const openStatus = await rpc("my_clock_status", {}, clocker.token);
      const clockOut = await rpc("clock_in_out", {}, clocker.token);
      const closedStatus = await rpc("my_clock_status", {}, clocker.token);
      const noNote = await rpc(
        "save_time_entry",
        {
          p: {
            employee_id: empId,
            clock_in: "2026-03-11T14:00:00-05:00",
            clock_out: "2026-03-12T02:00:00-05:00",
          },
        },
        hr.token
      );
      const manual = await rpc(
        "save_time_entry",
        {
          p: {
            employee_id: empId,
            clock_in: "2026-03-11T14:00:00-05:00",
            clock_out: "2026-03-12T02:00:00-05:00",
            note: "olvidó marcar",
          },
        },
        hr.token
      );
      const paternity = await rpc(
        "save_employee_leave",
        {
          p: {
            employee_id: empId,
            kind: "paternidad",
            starts_on: "2026-03-16",
            ends_on: "2026-03-25",
          },
        },
        hr.token
      );
      // Descanso lunes y martes: el sábado trabajado es ordinario (horario especial, con aviso).
      const restDays = await rpc(
        "save_employee_rest_days",
        { p: { employee_id: empId, rest_days: [1, 2] } },
        hr.token
      );
      const saturday = await rpc(
        "save_time_entry",
        {
          p: {
            employee_id: empId,
            clock_in: "2026-03-14T08:00:00-05:00",
            clock_out: "2026-03-14T16:00:00-05:00",
            note: "sábado de quien descansa lunes y martes",
          },
        },
        hr.token
      );
      const badRest = await rpc(
        "save_employee_rest_days",
        { p: { employee_id: empId, rest_days: [1, 2, 3] } },
        hr.token
      );
      await rpc(
        "save_employee_rest_days",
        { p: { employee_id: empId, rest_days: [6, 7] } },
        hr.token
      );
      check(
        "días de descanso: con lunes y martes el sábado es ordinario y avisa el horario especial; tres días no se aceptan",
        (restDays.json?.warnings ?? []).length === 1 &&
          Number(saturday.json?.hours?.ordinary) === 8 &&
          Number(saturday.json?.hours?.extraordinary) === 0 &&
          badRest.json?.error === "invalid_input",
        `avisos ${(restDays.json?.warnings ?? []).length} · sábado ${JSON.stringify(saturday.json?.hours)} · tres días ${badRest.json?.error}`
      );
      let lastShift = null;
      for (let d = 1; d <= 6; d++) {
        lastShift = await rpc(
          "save_work_shift",
          {
            p: {
              employee_id: empId,
              starts_at: `2026-11-0${d}T08:00:00-05:00`,
              ends_at: `2026-11-0${d}T16:00:00-05:00`,
            },
          },
          hr.token
        );
      }
      const ownMonth = await rpc(
        "employee_schedule_overview",
        { p: { employee_id: empId, month: "2026-03-01" } },
        worker.token
      );
      const cashierMonth = await rpc(
        "employee_schedule_overview",
        { p: { employee_id: empId, month: "2026-03-01" } },
        cashier.token
      );
      check(
        "horarios: la persona marca entrada y salida; RRHH corrige con motivo; las 12 h desde las 14:00 se clasifican; avisos de paternidad y de más de 5 días seguidos; la caja no ve los horarios",
        clockEmp.json?.ok === true &&
          clockIn.json?.state === "in" &&
          !!openStatus.json?.open_since &&
          clockOut.json?.state === "out" &&
          closedStatus.json?.enabled === true &&
          !closedStatus.json?.open_since &&
          noNote.json?.error === "invalid_input" &&
          Number(manual.json?.hours?.supplementary) === 2 &&
          Number(manual.json?.hours?.late_supplementary) === 2 &&
          (paternity.json?.warnings ?? []).length === 1 &&
          (lastShift?.json?.warnings ?? []).length === 1 &&
          ownMonth.json?.ok === true &&
          Number(ownMonth.json?.totals?.ordinary) >= 8 &&
          cashierMonth.json?.error === "forbidden",
        `${clockIn.json?.state}/${clockOut.json?.state} (abierta ${!!openStatus.json?.open_since}) · ${noNote.json?.error} · ${JSON.stringify(manual.json?.hours)} · paternidad ${(paternity.json?.warnings ?? []).length} · turnos ${(lastShift?.json?.warnings ?? []).length} · propio ${ownMonth.json?.ok} · caja ${cashierMonth.json?.error}`
      );

      // G12: nómina, hasta «aprobada»: la suite no deja nóminas cerradas
      // (no se pueden borrar). Cerrar, lo que ve cada persona con la nómina
      // cerrada y que una cerrada no cambie se prueban en verificar-rrhh.sql
      // §4e, con usuarios simulados y todo deshecho.
      const usedMonths = new Set(
        (
          (await rest("GET", "payroll_runs?select=period", { token: hr.token })).json ??
          []
        ).map((r) => String(r.period).slice(0, 7))
      );
      let period = null;
      for (let m = 9; m >= 1 && !period; m--) {
        const key = `2026-${String(m).padStart(2, "0")}`;
        if (!usedMonths.has(key)) period = key;
      }
      const other = await rpc(
        "save_employee",
        employee({ first_names: `${TAG} Otro`, hired_on: "2025-02-03" }),
        hr.token
      );
      // Nadie se liga su propia cuenta a una ficha (vería roles ajenos).
      const selfLink = await rpc(
        "save_employee",
        employee({ first_names: `${TAG} Ligada`, user_id: hr.uid }),
        hr.token
      );
      // Cambiar la cuenta ligada a una ficha es de quien administra el
      // personal: con un rol de fichas sin staff.manage, no.
      const fichasRole = await rpc(
        "save_role",
        { p: { name: `${TAG} fichas ${stamp}`, permissions: ["hr.view", "hr.manage"] } },
        admin.token
      );
      if (fichasRole.json?.id) rrhhRoleIds.push(fichasRole.json.id);
      await rpc(
        "assign_staff_role",
        { p: { email: manager.email, role_id: fichasRole.json?.id } },
        admin.token
      );
      const relink = await rpc(
        "save_employee",
        employee({ id: empId, user_id: clocker.uid }),
        manager.token
      );
      const workerList = await rpc("payroll_runs_overview", {}, worker.token);
      const run = await rpc("create_payroll_run", { p: { period } }, hr.token);
      const runId = run.json?.id;
      const slipOf = async (token) =>
        (
          (await rpc("payroll_run_detail", { p: { run_id: runId } }, token)).json
            ?.slips ?? []
        ).find((s) => s.employee_id === empId);
      const before = await slipOf(hr.token);
      const bonus = await rpc(
        "save_payroll_adjustment",
        {
          p: {
            run_id: runId,
            employee_id: empId,
            kind: "bonus",
            amount: 50,
            note: "bono de prueba",
          },
        },
        hr.token
      );
      const after = await slipOf(hr.token);
      const reviewed = await rpc(
        "advance_payroll_run",
        { p: { run_id: runId, action: "review" } },
        hr.token
      );
      const hrApproves = await rpc(
        "advance_payroll_run",
        { p: { run_id: runId, action: "approve" } },
        hr.token
      );
      // Con el mes revisado, la fecha de ingreso no se mueve a ese mes.
      const movedHire = await rpc(
        "save_employee",
        employee({ id: empId, user_id: worker.uid, hired_on: `${period}-10` }),
        hr.token
      );
      // El dueño tiene los dos permisos: si revisa, no puede aprobar.
      await rpc(
        "advance_payroll_run",
        { p: { run_id: runId, action: "return", reason: "lo revisa el dueño" } },
        acc.token
      );
      await rpc("accept_confidentiality", {}, admin.token);
      await rpc(
        "advance_payroll_run",
        { p: { run_id: runId, action: "review" } },
        admin.token
      );
      const selfApprove = await rpc(
        "advance_payroll_run",
        { p: { run_id: runId, action: "approve" } },
        admin.token
      );
      // G07: un valor legal nuevo del mes lo confirman RRHH y contabilidad antes
      // de aprobar (payroll_pending_notices). Desde F-199 (20261027610000) la
      // tabla del IR de 2026 trae su aviso, que en una base nueva nadie confirmó.
      const notices =
        (
          await rest(
            "GET",
            "legal_param_notices?select=id,hr_confirmed_at,accounting_confirmed_at",
            { token: mintServiceRole() }
          )
        ).json ?? [];
      for (const n of notices.filter(
        (x) => !x.hr_confirmed_at || !x.accounting_confirmed_at
      )) {
        confirmedNotices.push(n);
        if (!n.hr_confirmed_at)
          await rpc(
            "confirm_legal_notice",
            { p: { notice_id: n.id, as: "hr" } },
            hr.token
          );
        if (!n.accounting_confirmed_at)
          await rpc(
            "confirm_legal_notice",
            { p: { notice_id: n.id, as: "accounting" } },
            acc.token
          );
      }
      const approved = await rpc(
        "advance_payroll_run",
        { p: { run_id: runId, action: "approve" } },
        acc.token
      );
      // Aprobada: la persona todavía no ve su rol, ni por la RPC ni por REST.
      const draftOwn = (
        (await rpc("my_payslips", {}, worker.token)).json?.payslips ?? []
      ).some((s) => String(s.period).startsWith(period));
      const draftDetail = await rpc(
        "payslip_detail",
        { p: { slip_id: (await slipOf(hr.token))?.id } },
        worker.token
      );
      const draftRest =
        (await rest("GET", "payroll_slips?select=id", { token: worker.token })).json ??
        [];
      const cashierRest =
        (await rest("GET", "payroll_slips?select=id", { token: cashier.token })).json ??
        [];
      // Limpieza: se devuelve y se borra (la suite no deja nóminas).
      const returned = await rpc(
        "advance_payroll_run",
        { p: { run_id: runId, action: "return", reason: "limpieza de la suite" } },
        acc.token
      );
      const deleted = await rpc("delete_payroll_run", { p_id: runId }, hr.token);
      check(
        "nómina: RRHH calcula y revisa, un bono recalcula, quien revisó no aprueba, contabilidad aprueba; antes de cerrar la persona no ve su rol; nadie se liga su propia cuenta ni cambia una ligada sin staff.manage; la fecha de ingreso no entra a un mes revisado; la caja no ve roles; se devuelve y se borra",
        !!period &&
          workerList.json?.error === "forbidden" &&
          run.json?.ok === true &&
          other.json?.ok === true &&
          selfLink.json?.error === "forbidden" &&
          relink.json?.error === "forbidden" &&
          movedHire.json?.error === "invalid_state" &&
          Number(after?.gross) === Number(before?.gross) + 50 &&
          bonus.json?.ok === true &&
          reviewed.json?.ok === true &&
          hrApproves.json?.error === "forbidden" &&
          selfApprove.json?.error === "forbidden" &&
          approved.json?.ok === true &&
          !draftOwn &&
          draftDetail.json?.error === "forbidden" &&
          draftRest.length === 0 &&
          cashierRest.length === 0 &&
          returned.json?.ok === true &&
          deleted.json?.ok === true,
        `${period} · lista ${workerList.json?.error} · crear ${run.json?.error ?? "ok"} · ligarse ${selfLink.json?.error} · religar ${relink.json?.error} · ingreso ${movedHire.json?.error} · base ${before?.gross}→${after?.gross} · revisar ${reviewed.json?.error ?? "ok"} · aprueba RRHH ${hrApproves.json?.error} · el mismo ${selfApprove.json?.error} · aprobar ${approved.json?.error ?? approved.json?.message ?? "ok"} · antes de cerrar ${draftOwn}/${draftDetail.json?.error}/${draftRest.length} · caja ${cashierRest.length} · limpieza ${returned.json?.error ?? "ok"}/${deleted.json?.error ?? "ok"}`
      );

      // G10: documentos del empleado (necesita la Edge Function employee-documents).
      const docsUp =
        (await api("OPTIONS", "/functions/v1/employee-documents")).status === 200;
      if (!docsUp && !process.env.CI) {
        console.log("  (G10 omitido: las Edge Functions no están corriendo)");
      } else {
        const fnDoc = (body, token) =>
          api("POST", "/functions/v1/employee-documents", { token, body });
        const types =
          (
            await rest("GET", "employee_document_types?select=id,code", {
              token: hr.token,
            })
          ).json ?? [];
        const typeOf = (code) => types.find((t) => t.code === code)?.id;
        const upload = async (token, mime, content, type = "contrato", extra = {}) => {
          const bytes = Buffer.from(content);
          const prep = await fnDoc(
            {
              action: "prepare",
              employee_id: empId,
              type_id: typeOf(type),
              file_name: mime === "application/pdf" ? "contrato.pdf" : "foto.jpg",
              mime,
              size: bytes.length,
              ...extra,
            },
            token
          );
          if (!prep.json?.ok) return { prep };
          const put = await fetch(
            `${U}/storage/v1/object/upload/sign/employee-documents/${prep.json.path}?token=${prep.json.token}`,
            {
              method: "PUT",
              headers: { "Content-Type": mime, apikey: K },
              body: bytes,
            }
          );
          const fin = await fnDoc({ action: "finalize", id: prep.json.id }, token);
          return { prep, put: put.status, fin, id: prep.json.id, path: prep.json.path };
        };
        const pdf = await upload(
          hr.token,
          "application/pdf",
          "%PDF-1.4\n% contrato de prueba\n"
        );
        const fake = await upload(hr.token, "application/pdf", "esto no es un pdf");
        const healthNoDates = await upload(
          hr.token,
          "application/pdf",
          "%PDF-1.4\n",
          "certificado_medico"
        );
        const healthAcc = await upload(
          acc.token,
          "application/pdf",
          "%PDF-1.4\n",
          "certificado_medico",
          {
            medical_from: "2026-10-01",
            medical_days: 3,
          }
        );
        const openEarly = await fnDoc(
          { action: "open", id: pdf.id, reason: "revisar el contrato" },
          hr.token
        );
        const releaseHr = await rpc(
          "employee_document_release",
          { p: { id: pdf.id, note: "revisado a mano" } },
          hr.token
        );
        const releaseOwner = await rpc(
          "employee_document_release",
          { p: { id: pdf.id, note: `${TAG} revisado a mano` } },
          admin.token
        );
        const opened = await fnDoc(
          { action: "open", id: pdf.id, reason: "revisar el contrato" },
          hr.token
        );
        const content = opened.json?.signed_path
          ? await (await fetch(`${U}${opened.json.signed_path}`)).text()
          : "";
        const cashierOpen = await fnDoc(
          { action: "open", id: pdf.id, reason: "quiero verlo" },
          cashier.token
        );
        const listHr = await api("POST", "/storage/v1/object/list/employee-documents", {
          token: hr.token,
          body: { prefix: "", limit: 10 },
        });
        const direct = await api(
          "GET",
          `/storage/v1/object/authenticated/employee-documents/${pdf.path}`,
          { token: hr.token }
        );
        const openTrace = (
          await rest(
            "GET",
            `audit_log?action=eq.hr.document_opened&target_id=eq.${pdf.id}&select=detail`,
            { token: admin.token }
          )
        ).json;
        const held = await rpc(
          "employee_document_hold",
          { p: { id: pdf.id, hold: true, reason: "inspección del ministerio" } },
          hr.token
        );
        const discardHeld = await rpc(
          "employee_document_discard",
          { p: { id: pdf.id, reason: "subido por error" } },
          hr.token
        );
        check(
          "documentos del empleado: se suben por la función, un archivo falso se rechaza, quedan en revisión hasta que el dueño los libera, se abren con motivo y huella por 60 s, nadie lista el bucket y la retención legal frena el borrado",
          pdf.put === 200 &&
            pdf.fin?.json?.status === "pending_scan" &&
            fake.fin?.json?.error === "invalid_file" &&
            healthNoDates.prep?.json?.error === "invalid_input" &&
            healthAcc.prep?.json?.error === "forbidden" &&
            openEarly.json?.error === "invalid_state" &&
            releaseHr.json?.error === "forbidden" &&
            releaseOwner.json?.ok === true &&
            opened.json?.expires_in === 60 &&
            content.startsWith("%PDF-") &&
            cashierOpen.json?.error === "forbidden" &&
            (listHr.status >= 400 || (listHr.json ?? []).length === 0) &&
            direct.status >= 400 &&
            (openTrace ?? []).some((t) => t.detail?.reason === "revisar el contrato") &&
            held.json?.ok === true &&
            discardHeld.json?.error === "invalid_state",
          `subida ${pdf.put}/${pdf.fin?.json?.status ?? pdf.prep?.json?.error} · falso ${fake.fin?.json?.error} · salud ${healthNoDates.prep?.json?.error}/${healthAcc.prep?.json?.error} · antes ${openEarly.json?.error} · liberar ${releaseHr.json?.error}/${releaseOwner.json?.error ?? "ok"} · abrir ${opened.json?.expires_in} · caja ${cashierOpen.json?.error} · lista ${listHr.status} · directo ${direct.status} · retención ${discardHeld.json?.error}`
        );
      }

      // G14a: el calendario y un comprobante por la Edge Function
      // compliance-files (el mismo camino de G10, otro bucket y otras RPC).
      const filesUp =
        (await api("OPTIONS", "/functions/v1/compliance-files")).status === 200;
      if (!filesUp && !process.env.CI) {
        console.log("  (G14a omitido: las Edge Functions no están corriendo)");
      } else {
        const fnFile = (body, token) =>
          api("POST", "/functions/v1/compliance-files", { token, body });
        await rpc(
          "set_module_switch",
          { p_key: "module_declaraciones", p_enabled: true },
          admin.token
        );
        // El año de hoy en Quito (UTC−5).
        const year = Number(
          new Date(Date.now() - 5 * 3600 * 1000).toISOString().slice(0, 4)
        );
        // Sin RUC no hay obligaciones: uno de prueba, como en §8o (se
        // devuelve la ficha del negocio al final).
        if (profileRow)
          await rpc(
            "update_business_profile",
            {
              p: {
                ...businessPayload(profileRow, hoursRows),
                ruc: "1790000000001",
                legal_name: profileRow.legal_name || `${TAG} S.A.`,
              },
            },
            admin.token
          );
        const noSettingsHr = await rpc(
          "save_compliance_settings",
          { p: { start_on: `${year}-01-01` } },
          hr.token
        );
        const settings = await rpc(
          "save_compliance_settings",
          { p: { start_on: `${year}-01-01`, email_reminders: false } },
          acc.token
        );
        const calendar = await rpc("compliance_calendar", { p: { year } }, hr.token);
        const target = (calendar.json?.items ?? []).find(
          (o) => o.status === "pending" && !o.employee_id
        );
        const sendFile = async (token, content) => {
          const bytes = Buffer.from(content);
          const prep = await fnFile(
            {
              action: "prepare",
              obligation_id: target?.id,
              file_name: "comprobante.pdf",
              mime: "application/pdf",
              size: bytes.length,
            },
            token
          );
          if (!prep.json?.ok) return { prep };
          const put = await fetch(
            `${U}/storage/v1/object/upload/sign/compliance-receipts/${prep.json.path}?token=${prep.json.token}`,
            {
              method: "PUT",
              headers: { "Content-Type": "application/pdf", apikey: K },
              body: bytes,
            }
          );
          const fin = await fnFile({ action: "finalize", id: prep.json.id }, token);
          return { prep, put: put.status, fin, id: prep.json.id, path: prep.json.path };
        };
        const receipt = await sendFile(hr.token, "%PDF-1.4\n% planilla de prueba\n");
        const fakeReceipt = await sendFile(hr.token, "esto tampoco es un pdf");
        const cashierPrep = await fnFile(
          {
            action: "prepare",
            obligation_id: target?.id,
            file_name: "x.pdf",
            mime: "application/pdf",
            size: 10,
          },
          cashier.token
        );
        const early = await fnFile(
          { action: "open", id: receipt.id, reason: "revisar el pago" },
          acc.token
        );
        const releaseAcc = await rpc(
          "compliance_receipt_release",
          { p: { id: receipt.id, note: "revisado a mano" } },
          acc.token
        );
        const releaseOwner = await rpc(
          "compliance_receipt_release",
          { p: { id: receipt.id, note: `${TAG} revisado a mano` } },
          admin.token
        );
        const openedReceipt = await fnFile(
          { action: "open", id: receipt.id, reason: "revisar el pago" },
          acc.token
        );
        // Sin motivo no se abre (la huella sin motivo no sirve).
        const noReason = await fnFile(
          { action: "open", id: receipt.id, reason: "" },
          acc.token
        );
        const receiptBody = openedReceipt.json?.signed_path
          ? await (await fetch(`${U}${openedReceipt.json.signed_path}`)).text()
          : "";
        const cashierOpenReceipt = await fnFile(
          { action: "open", id: receipt.id, reason: "quiero verlo" },
          cashier.token
        );
        const listReceipts = await api(
          "POST",
          "/storage/v1/object/list/compliance-receipts",
          { token: acc.token, body: { prefix: "", limit: 10 } }
        );
        const directReceipt = await api(
          "GET",
          `/storage/v1/object/authenticated/compliance-receipts/${receipt.path}`,
          { token: acc.token }
        );
        // Descartado, lo borra la limpieza diaria (el dueño la puede llamar).
        const discardNoReason = await rpc(
          "compliance_receipt_discard",
          { p: { id: receipt.id } },
          hr.token
        );
        const discarded = await rpc(
          "compliance_receipt_discard",
          { p: { id: receipt.id, reason: "subido por error en la prueba" } },
          hr.token
        );
        const cleanup = await api("POST", "/functions/v1/receipt-cleanup", {
          token: admin.token,
          body: {},
        });
        check(
          "declaraciones (G14a): contabilidad fija el inicio (RRHH no), el calendario sale con sus obligaciones, un comprobante sube por la función, el falso se rechaza, se abre solo liberado por el dueño, con motivo y por 60 s, la caja no entra, nadie lista el bucket y el descartado se borra",
          noSettingsHr.json?.error === "forbidden" &&
            settings.json?.ok === true &&
            !!target &&
            receipt.put === 200 &&
            receipt.fin?.json?.status === "pending_scan" &&
            fakeReceipt.fin?.json?.error === "invalid_file" &&
            cashierPrep.json?.error === "forbidden" &&
            early.json?.error === "invalid_state" &&
            releaseAcc.json?.error === "forbidden" &&
            releaseOwner.json?.ok === true &&
            openedReceipt.json?.expires_in === 60 &&
            noReason.json?.error === "invalid_input" &&
            receiptBody.startsWith("%PDF-") &&
            cashierOpenReceipt.json?.error === "forbidden" &&
            (listReceipts.status >= 400 || (listReceipts.json ?? []).length === 0) &&
            directReceipt.status >= 400 &&
            discardNoReason.json?.error === "invalid_input" &&
            discarded.json?.ok === true &&
            Number(cleanup.json?.receipts ?? 0) >= 1,
          `inicio ${noSettingsHr.json?.error}/${settings.json?.error ?? "ok"} · obligación ${target?.kind ?? "ninguna"} · subida ${receipt.put}/${receipt.fin?.json?.status ?? receipt.prep?.json?.error} · falso ${fakeReceipt.fin?.json?.error} · caja ${cashierPrep.json?.error}/${cashierOpenReceipt.json?.error} · antes ${early.json?.error} · liberar ${releaseAcc.json?.error}/${releaseOwner.json?.error ?? "ok"} · abrir ${openedReceipt.json?.expires_in}/${noReason.json?.error} · lista ${listReceipts.status} · directo ${directReceipt.status} · descartar ${discardNoReason.json?.error}/${discarded.json?.error ?? "ok"} · limpieza ${cleanup.json?.receipts}`
        );
      }
    } finally {
      const secret = env("SUPABASE_JWT_SECRET");
      if (secret) {
        const b64 = (o) => Buffer.from(JSON.stringify(o)).toString("base64url");
        const now = Math.floor(Date.now() / 1000);
        const head = b64({ alg: "HS256", typ: "JWT" });
        const body = b64({
          role: "service_role",
          iss: "supabase-demo",
          iat: now,
          exp: now + 300,
        });
        const service = `${head}.${body}.${createHmac("sha256", secret).update(`${head}.${body}`).digest("base64url")}`;
        // Las fichas de la suite se borran por id (B13), con sus documentos y
        // sus archivos: terminarlas con un PATCH las dejaba sin retention_until
        // (lo fija solo la RPC de salida) y la conservación de RRHH nunca las
        // alcanzaba (F-331, lote 2b). §8r no les registra salidas; si una
        // nómina que la prueba no alcanzó a borrar las retiene, quedan
        // terminadas como antes, para que no entren en las nóminas que siguen.
        const mine =
          (
            await rest(
              "GET",
              `employees?last_names=eq.Prueba%20${stamp}&select=id,hired_on`,
              {
                token: service,
              }
            )
          ).json ?? [];
        if (mine.length) {
          const list = `in.(${mine.map((e) => e.id).join(",")})`;
          const docs =
            (
              await rest(
                "GET",
                `employee_documents?employee_id=${list}&select=file_path,file_removed_at`,
                { token: service }
              )
            ).json ?? [];
          const files = docs
            .filter((d) => d.file_path && !d.file_removed_at)
            .map((d) => d.file_path);
          if (files.length)
            await fetch(`${U}/storage/v1/object/employee-documents`, {
              method: "DELETE",
              headers: headers(service),
              body: JSON.stringify({ prefixes: files }),
            }).catch(() => null);
          await rest("DELETE", `employee_documents?employee_id=${list}`, {
            token: service,
          });
          const gone = await rest("DELETE", `employees?id=${list}`, { token: service });
          if (gone.status >= 300)
            for (const e of mine)
              await rest("PATCH", `employees?id=eq.${e.id}`, {
                token: service,
                body: { status: "terminated", terminated_on: e.hired_on },
              });
        }
        // G14a: sin calendario antes de la prueba, no queda ninguno.
        if (!complianceWas) {
          for (const t of [
            "compliance_receipts",
            "compliance_obligations",
            "compliance_settings",
          ])
            await rest("DELETE", `${t}?tenant_id=not.is.null`, { token: service });
        }
      }
      await rpc(
        "set_module_switch",
        { p_key: "module_declaraciones", p_enabled: declaracionesWas },
        admin.token
      );
      if (profileRow)
        await rpc(
          "update_business_profile",
          { p: businessPayload(profileRow, hoursRows) },
          admin.token
        );
      if (main)
        await rpc(
          "set_branch_labor_region",
          { p: { branch_id: main.id, region: main.labor_region ?? "sierra" } },
          admin.token
        );
      await rpc(
        "set_module_switch",
        { p_key: "module_rrhh", p_enabled: rrhhWas },
        admin.token
      );
      for (const token of tokens) await deleteTestAccount(token);
      // F-331: los roles «gerente» y «fichas» de esta corrida no quedan en una
      // base que dura; ya sin nadie asignado (sus staff_roles se fueron con las
      // cuentas, arriba).
      for (const id of rrhhRoleIds) await rpc("delete_role", { p_id: id }, admin.token);
      // Las cuentas del personal de la prueba (su user_id quedó en null).
      await rest("DELETE", `staff_members?email=like.rrhh-*-${stamp}@ci.test`, {
        token: mintServiceRole(),
      });
      // Los avisos legales, como estaban antes de la prueba.
      for (const n of confirmedNotices)
        await rest("PATCH", `legal_param_notices?id=eq.${n.id}`, {
          token: mintServiceRole(),
          body: {
            ...(n.hr_confirmed_at
              ? {}
              : { hr_confirmed_at: null, hr_confirmed_by: null }),
            ...(n.accounting_confirmed_at
              ? {}
              : { accounting_confirmed_at: null, accounting_confirmed_by: null }),
          },
        });
    }
  }

  section("8q. Parámetros legales (G07): consola solo del desarrollador (solo local)");
  const jwtSecretG07 = env("SUPABASE_JWT_SECRET");
  if (!IS_LOCAL || !jwtSecretG07) {
    console.log("  (omitido: hace falta SUPABASE_JWT_SECRET y el Supabase local)");
  } else {
    // Un token de service_role firmado con el secreto local: solo para dar y
    // quitar el rol de plataforma en la prueba (nunca existe fuera de aquí).
    const b64 = (o) => Buffer.from(JSON.stringify(o)).toString("base64url");
    const now = Math.floor(Date.now() / 1000);
    const head = b64({ alg: "HS256", typ: "JWT" });
    const body = b64({
      role: "service_role",
      iss: "supabase-demo",
      iat: now,
      exp: now + 600,
    });
    const service = `${head}.${body}.${createHmac("sha256", jwtSecretG07).update(`${head}.${body}`).digest("base64url")}`;
    const before = await rpc("platform_params_overview", {}, admin.token);
    await rest("POST", "platform_admins", {
      token: service,
      body: { user_id: admin.uid },
    });
    let draftId = null;
    let prevId = null;
    let prevTo;
    try {
      const overview = await rpc("platform_params_overview", {}, admin.token);
      const ipceg = (overview.json?.parameters ?? []).find(
        (p) => p.key === "ipceg_index"
      );
      const prev = (ipceg?.versions ?? []).find(
        (v) => v.current && v.scope === "EC-insular"
      );
      prevId = prev?.id ?? null;
      prevTo = prev?.applies_to ?? null;
      const noEvidence = await rpc(
        "platform_param_draft",
        {
          p: {
            key: "ipceg_index",
            scope: "EC-insular",
            value: 1.9,
            applies_from: "2099-01-01",
            legal_basis: `${TAG} índice de prueba`,
            evidence_excerpt: "texto sin el número",
          },
        },
        admin.token
      );
      const drafted = await rpc(
        "platform_param_draft",
        {
          p: {
            key: "ipceg_index",
            scope: "EC-insular",
            value: 1.9,
            applies_from: "2099-01-01",
            legal_basis: `${TAG} índice de prueba`,
            evidence_excerpt: "El IPCEG queda en 1,9 para el año",
          },
        },
        admin.token
      );
      draftId = drafted.json?.id;
      const notYet = await rpc(
        "legal_num",
        { p_key: "ipceg_index", p_on: "2099-06-01", p_scope: "EC-insular" },
        admin.token
      );
      // 2.5: decidir un valor legal pide la reautenticación fuerte de los
      // últimos 5 minutos con la app del dueño: la sesión de solo contraseña y
      // una firmada en aal2 sin esa app reciben reauth_required, y el borrador
      // sigue sin regir. Aprobar de verdad (cerrar la versión anterior, avisar
      // a cada negocio y confirmar el aviso) lo prueban
      // scripts/sql/verificar-rrhh.sql (G07) y verificar-automatizaciones.sql
      // §7 con la sesión y la app sembradas: por la API no se fabrica una app
      // de más de 24 horas (SA-1).
      const approvedWeak = await rpc(
        "platform_param_decide",
        { p: { id: draftId, approve: true } },
        admin.token
      );
      const minted = mintSession(admin.uid);
      const approvedMinted = minted
        ? await rpc(
            "platform_param_decide",
            { p: { id: draftId, approve: true } },
            minted
          )
        : null;
      const after = await rpc(
        "legal_num",
        { p_key: "ipceg_index", p_on: "2099-06-01", p_scope: "EC-insular" },
        admin.token
      );
      const stillDraft = (
        await rest("GET", `legal_parameter_versions?id=eq.${draftId}&select=status`, {
          token: service,
        })
      ).json?.[0]?.status;
      check(
        "parámetros legales: el admin del negocio no entra a la consola; el desarrollador teclea con evidencia; aprobar sin la reautenticación fuerte de 2.5 (o con una sesión firmada sin la app del dueño) no hace regir el valor",
        before.json?.error === "forbidden" &&
          (overview.json?.parameters ?? []).length >= 40 &&
          noEvidence.json?.error === "evidence_required" &&
          !!draftId &&
          Number(notYet.json) !== 1.9 &&
          approvedWeak.json?.error === "reauth_required" &&
          (!approvedMinted || approvedMinted.json?.error === "reauth_required") &&
          stillDraft === "draft" &&
          Number(after.json) !== 1.9,
        `${before.json?.error} · ${noEvidence.json?.error} · antes ${notYet.json} · sin reautenticación ${approvedWeak.json?.error} · firmada ${approvedMinted?.json?.error ?? "-"} · ${stillDraft} · después ${after.json}`
      );
    } finally {
      if (draftId)
        await rest("DELETE", `legal_parameter_versions?id=eq.${draftId}`, {
          token: service,
        });
      // Si algo la cerró (una aprobación que no debió pasar), vuelve a su vigencia.
      const prevNow = prevId
        ? (
            await rest(
              "GET",
              `legal_parameter_versions?id=eq.${prevId}&select=applies_to`,
              {
                token: service,
              }
            )
          ).json?.[0]
        : null;
      if (prevNow && prevNow.applies_to !== prevTo)
        await rest("PATCH", `legal_parameter_versions?id=eq.${prevId}`, {
          token: service,
          body: { applies_to: prevTo },
        });
      await rest("DELETE", `platform_admins?user_id=eq.${admin.uid}`, { token: service });
    }
  }

  section(
    "8u. Automatizaciones (2.5): solo el dueño y con reautenticación fuerte (solo local)"
  );
  // Sesiones simuladas como en §7f: `amr` con la contraseña y el código de
  // ahora, de hace 10 minutos (vieja) o solo con la contraseña. Desde la
  // revisión adversaria (SA-1) la base exige además que el código haya salido
  // de la app TOTP más vieja del dueño, registrada hace más de 24 horas, y
  // eso no se fabrica por la API: aquí TODA sesión (también la firmada en
  // aal2 con todo fresco) recibe reauth_required y la tarea no cambia. El
  // cambio real (horario, pausa, reanudar, bitácora con antes, después y
  // motivo) y los rechazos de forma (legal, horario libre, sin motivo) los
  // prueba scripts/sql/verificar-automatizaciones.sql §5, con la sesión y la
  // app sembradas en auth.sessions y auth.mfa_factors.
  const strongAdmin = mintSession(admin.uid);
  if (!strongAdmin) {
    console.log("  (omitido: hace falta SUPABASE_JWT_SECRET y el Supabase local)");
  } else {
    const JOB = "zone-stats-daily";
    const LEGAL_JOBS = [
      "audit-log-monthly",
      // D64 (docs/09, F-274): el contacto vencido cada día, legal y sin pausa.
      "contact-retention-daily",
      "delivery-coords-daily",
      "delivery-drivers-daily",
      "legal-watch-purge-monthly",
      "loyalty-unlink-daily",
      "payphone-reverse",
      "receipt-cleanup-daily",
      "retention-monthly",
      "sri-dispatch",
    ];
    const listed = await rpc("list_automations", {}, admin.token);
    const rows = listed.json?.data ?? [];
    const original = rows.find((r) => r.jobname === JOB) ?? null;
    const notPausable = rows
      .filter((r) => r.category !== "other" && r.pausable === false)
      .map((r) => r.jobname)
      .sort();
    check(
      "automatizaciones: el dueño ve las 21 tareas con su tipo, horario, estado y última corrida; las legales (y solo ellas) no se pausan",
      // 15 hasta 4.2 (unpaid-expiry); después translation-dispatch (B7.1),
      // refund-expiry (F-35), cron-history-weekly (B9.1), payphone-reverse
      // (F-140, legal: devuelve dinero), reservations-closeout-daily (B11.5)
      // y, por D64 (docs/09, F-274), contact-retention-daily (legal).
      listed.json?.ok === true &&
        rows.filter((r) => r.category !== "other").length === 21 &&
        rows.every((r) => "last_run" in r && typeof r.active === "boolean") &&
        JSON.stringify(notPausable) === JSON.stringify(LEGAL_JOBS) &&
        original?.exists === true &&
        typeof original?.schedule === "string",
      `${listed.json?.error ?? "ok"} · ${rows.length} filas · sin pausa: ${notPausable.join(", ")}`
    );
    const reason = `${TAG} prueba de la suite`;
    const target = original?.schedule === "7 10 * * *" ? "8 10 * * *" : "7 10 * * *";
    const pause = { p: { jobname: JOB, action: "pause", reason } };
    const noReauth = await rpc("set_automation", pause, admin.token);
    const stale = await rpc(
      "set_automation",
      pause,
      mintSession(admin.uid, { ageS: 600 })
    );
    const passwordOnly = await rpc(
      "set_automation",
      pause,
      mintSession(admin.uid, { methods: ["password"] })
    );
    const signed = await rpc("set_automation", pause, strongAdmin);
    const signedMove = await rpc(
      "set_automation",
      { p: { jobname: JOB, action: "schedule", schedule: target, reason } },
      strongAdmin
    );
    const after = (await rpc("list_automations", {}, admin.token)).json?.data?.find(
      (r) => r.jobname === JOB
    );
    check(
      "automatizaciones: sin reautenticación, con una de hace 10 minutos, solo con la contraseña o firmada en aal2 sin la app del dueño → reauth_required, y la tarea sigue igual",
      noReauth.json?.error === "reauth_required" &&
        stale.json?.error === "reauth_required" &&
        passwordOnly.json?.error === "reauth_required" &&
        signed.json?.error === "reauth_required" &&
        signedMove.json?.error === "reauth_required" &&
        /24 horas/.test(signed.json?.message ?? "") &&
        after?.schedule === original?.schedule &&
        after?.active === original?.active,
      `${noReauth.json?.error} · ${stale.json?.error} · ${passwordOnly.json?.error} · firmada ${signed.json?.error}/${signedMove.json?.error} · ${after?.schedule}/${after?.active} frente a ${original?.schedule}/${original?.active}`
    );
  }

  section(
    "8u2. Revertir un cobro (3.4, R35): motivo de la lista y la contraseña de quien autoriza de hace menos de 5 minutos (solo local)"
  );
  if (!IS_LOCAL) {
    console.log("  (omitido: cobra y revierte pedidos; solo contra el Supabase local)");
  } else {
    const revertOrders = [];
    const paidOrder = async (label, extra = {}) => {
      const r = await rpc(
        "create_order",
        {
          p_order: {
            customer_name: `${TAG} 3.4 ${label}`,
            order_type: "para_llevar",
            payment_method: "efectivo",
            status: "entregado",
            payment_status: "pagada",
            ...extra,
          },
          p_items: [normal],
        },
        admin.token
      );
      if (r.json?.order_id) revertOrders.push(r.json.order_id);
      return r.json?.order_id ?? null;
    };
    // P4c (F-30): revertir va en dos pasos. El dueño pide con su sesión de
    // la suite y la sesión que se prueba decide; si no pasa, la solicitud se
    // retira con una sesión nueva para dejar el pedido como estaba.
    const revertWith = async (id, token, extra = {}) => {
      const asked = await rpc(
        "request_revert",
        { p: { order_id: id, reason_code: "transfer_not_received", ...extra } },
        admin.token
      );
      if (!asked.json?.ok) return asked;
      const decided = await rpc(
        "decide_refund",
        { p: { request_id: asked.json.request_id, approve: true } },
        token
      );
      if (!decided.json?.ok) {
        const again = await login(ADMIN.email, ADMIN.password);
        await rpc(
          "decide_refund",
          {
            p: {
              request_id: asked.json.request_id,
              approve: false,
              note: "verify:schema: se retira",
            },
          },
          again?.token
        );
      }
      return decided;
    };
    try {
      const target = await paidOrder("por revertir");
      // Sin contraseña reciente: una sesión firmada (su session_id no existe en
      // auth.sessions) con la contraseña de hace 6 minutos, y la de ahora.
      const minted6 = mintSession(admin.uid, {
        aal: "aal1",
        methods: ["password"],
        ageS: 360,
      });
      const mintedNow = mintSession(admin.uid, { aal: "aal1", methods: ["password"] });
      const old6 = minted6 ? await revertWith(target, minted6) : null;
      const signedNow = mintedNow ? await revertWith(target, mintedNow) : null;
      // Una sesión cerrada: el JWT sigue firmado y sin vencer, pero su fila ya no está.
      const closed = await login(ADMIN.email, ADMIN.password);
      await api("POST", "/auth/v1/logout?scope=local", { token: closed?.token });
      const afterLogout = await revertWith(target, closed?.token);
      // Con la contraseña de ahora: motivo fuera de la lista y «Otro» sin nota no.
      const fresh = await login(ADMIN.email, ADMIN.password);
      const badReason = await revertWith(target, fresh?.token, {
        reason_code: "no_existe",
      });
      const otherNoNote = await revertWith(target, fresh?.token, {
        reason_code: "other",
      });
      const stillPaid = (
        await rest("GET", `orders?id=eq.${target}&select=payment_status`, {
          token: admin.token,
        })
      ).json?.[0]?.payment_status;
      check(
        "3.4: sin contraseña reciente (6 minutos), con una sesión firmada que no existe o con una sesión cerrada → password_required; motivo fuera de la lista u «Otro» sin nota → invalid_input; el cobro sigue",
        (old6 === null || old6.json?.error === "password_required") &&
          (signedNow === null || signedNow.json?.error === "password_required") &&
          afterLogout.json?.error === "password_required" &&
          badReason.json?.error === "invalid_input" &&
          otherNoNote.json?.error === "invalid_input" &&
          stillPaid === "pagada",
        `${old6?.json?.error ?? "-"} · ${signedNow?.json?.error ?? "-"} · cerrada ${afterLogout.json?.error} · ${badReason.json?.error}/${otherNoNote.json?.error} · ${stillPaid}`
      );
      const ok = await revertWith(target, fresh?.token, {
        note: `${TAG} no llegó al banco`,
        requested_by: admin.uid,
      });
      const event = (
        await rest(
          "GET",
          `order_events?order_id=eq.${target}&event=eq.pago&select=to_payment,reason_code,note,actor&order=id.desc&limit=1`,
          { token: admin.token }
        )
      ).json?.[0];
      const audit = (
        await rest(
          "GET",
          `audit_log?action=eq.orders.payment_reverted&target_id=eq.${target}&select=detail`,
          { token: admin.token }
        )
      ).json?.[0]?.detail;
      const twice = await revertWith(target, fresh?.token);
      check(
        "3.4: con la contraseña de ahora el dueño revierte: el pedido queda pendiente, el evento «pago» guarda el motivo y la nota, la bitácora orders.payment_reverted; otra vez → invalid_state",
        ok.json?.ok === true &&
          event?.to_payment === "pendiente" &&
          event?.reason_code === "transfer_not_received" &&
          event?.note === `${TAG} no llegó al banco` &&
          event?.actor === admin.uid &&
          audit?.reason_code === "transfer_not_received" &&
          audit?.requested_by === admin.uid &&
          twice.json?.error === "invalid_state",
        `${ok.json?.error ?? "ok"} · ${JSON.stringify(event)} · ${JSON.stringify(audit)} · ${twice.json?.error}`
      );

      // La semilla de demostración: fijaba estado, cobro y fecha real de sus
      // pedidos en el mismo PATCH. Desde F-18 (docs/41: «quitar de la base la
      // exención de la semilla R37 y retirar su sembrador») el dueño no cobra
      // por PATCH un pedido con la marca, ni sola ni con la fecha nueva: 403,
      // como un pedido normal, y el pedido sigue pendiente.
      const demoRef = `de300000-d3a0-4000-8000-${crypto.randomUUID().replace(/-/g, "").slice(0, 12)}`;
      const demo = await rpc(
        "create_order",
        {
          p_order: {
            customer_name: `${TAG} 3.4 semilla`,
            order_type: "para_llevar",
            payment_method: "efectivo",
            client_ref: demoRef,
          },
          p_items: [normal],
        },
        admin.token
      );
      if (demo.json?.order_id) revertOrders.push(demo.json.order_id);
      const markOnly = await rest("PATCH", `orders?id=eq.${demo.json?.order_id}`, {
        token: admin.token,
        body: { status: "entregado", payment_status: "pagada" },
        prefer: "return=representation",
      });
      const demoPatch = await rest("PATCH", `orders?id=eq.${demo.json?.order_id}`, {
        token: admin.token,
        body: {
          status: "entregado",
          payment_status: "pagada",
          created_at: new Date(Date.now() - 7 * 86_400_000).toISOString(),
        },
        prefer: "return=representation",
      });
      const normalPatch = await rest("PATCH", `orders?id=eq.${target}`, {
        token: admin.token,
        body: { payment_status: "pagada" },
        prefer: "return=representation",
      });
      // F-46 (B6.6): `target` está entregado y vuelve a la cocina solo con
      // reopen_order y su motivo; la cocina por PATCH se prueba con uno nuevo.
      const kitchenOrder = (
        await rpc(
          "create_order",
          {
            p_order: {
              customer_name: `${TAG} 3.4 cocina`,
              order_type: "para_llevar",
              payment_method: "efectivo",
            },
            p_items: [normal],
          },
          admin.token
        )
      ).json?.order_id;
      if (kitchenOrder) revertOrders.push(kitchenOrder);
      const kitchenPatch = await rest("PATCH", `orders?id=eq.${kitchenOrder}`, {
        token: admin.token,
        body: { status: "preparando" },
        prefer: "return=representation",
      });
      const demoAfter = (
        await rest("GET", `orders?id=eq.${demo.json?.order_id}&select=payment_status`, {
          token: admin.token,
        })
      ).json?.[0];
      check(
        "3.3 · F-18: el dueño no cobra por PATCH un pedido con la marca de la semilla, ni sola ni con la fecha nueva en el mismo cambio, ni uno normal (403; sigue pendiente); la cocina por PATCH sigue",
        markOnly.status === 403 &&
          demoPatch.status === 403 &&
          demoAfter?.payment_status === "pendiente" &&
          normalPatch.status === 403 &&
          kitchenPatch.status < 300 &&
          kitchenPatch.json?.[0]?.status === "preparando",
        `marca sola ${markOnly.status} · con la fecha ${demoPatch.status} (${demoAfter?.payment_status}) · normal ${normalPatch.status} · cocina ${kitchenPatch.status}`
      );

      // Revisión de P2 (P2-01 y P2-02): la marca de la semilla solo la pone
      // create_order; por PATCH no se le pone a un pedido real ni se le quita
      // o cambia a uno de la semilla (403): client_ref es la clave de
      // idempotencia (DR42) y, hasta F-18, protegía la exención de la semilla.
      // Y nadie inserta pedidos ni platos por la API, tampoco el dueño: un
      // pedido cobrado por REST se saltaría create_order y confirm_payment.
      const otherRef = `de300000-d3a0-4000-8000-${crypto.randomUUID().replace(/-/g, "").slice(0, 12)}`;
      const refOnReal = await rest("PATCH", `orders?id=eq.${target}`, {
        token: admin.token,
        body: { client_ref: otherRef },
      });
      const refOnDemo = await rest("PATCH", `orders?id=eq.${demo.json?.order_id}`, {
        token: admin.token,
        body: { client_ref: null },
      });
      const directOrder = await rest("POST", "orders", {
        token: admin.token,
        body: {
          customer_name: `${TAG} 3.3 insert directo`,
          order_type: "para_llevar",
          status: "entregado",
          payment_status: "pagada",
          payment_method: "efectivo",
          total: 500,
          client_ref: otherRef,
        },
        prefer: "return=representation",
      });
      if (directOrder.json?.[0]?.id) revertOrders.push(directOrder.json[0].id);
      const directItem = await rest("POST", "order_items", {
        token: admin.token,
        body: { order_id: target, name: `${TAG} plato directo`, quantity: 1 },
      });
      check(
        "3.3 (revisión de P2): por PATCH nadie pone, quita ni cambia la marca de la semilla (client_ref, 403), y el dueño no inserta pedidos ni platos por la API (403)",
        refOnReal.status === 403 &&
          refOnDemo.status === 403 &&
          directOrder.status === 403 &&
          directItem.status === 403,
        `marca en un real ${refOnReal.status} · quitar la marca ${refOnDemo.status} · pedido ${directOrder.status} · plato ${directItem.status}`
      );
    } finally {
      for (const id of revertOrders)
        await rest("DELETE", `orders?id=eq.${id}`, { token: mintServiceRole() });
    }
  }

  section(
    "8x. Vigilante normativo (G08): la bandeja solo del desarrollador y la puerta del vigilante (solo local)"
  );
  // La función se detecta con un POST sin token (responde 401 «Falta el
  // token.»): Kong contesta el OPTIONS aunque la función no esté.
  const watchProbe = IS_LOCAL
    ? await api("POST", "/functions/v1/legal-watch", { body: { action: "sources" } })
    : null;
  const watchUp = watchProbe?.status === 401 && watchProbe.json?.error === "forbidden";
  const jwtSecretG08 = env("SUPABASE_JWT_SECRET");
  if (!watchUp || !jwtSecretG08) {
    console.log(
      "  (omitido: hace falta la Edge Function legal-watch, SUPABASE_JWT_SECRET y el Supabase local)"
    );
    // En la CI (Supabase local con la función servida) omitirlo es un error:
    // la puerta del vigilante no se probaría en silencio.
    if (process.env.CI && IS_LOCAL)
      check(
        "vigilante: la Edge Function legal-watch responde en la CI",
        false,
        `estado ${watchProbe?.status ?? "—"} · secreto JWT ${jwtSecretG08 ? "sí" : "no"}`
      );
  } else {
    // Un token de service_role firmado con el secreto local (como en §8q):
    // solo para dar y quitar el rol de plataforma y limpiar.
    const b64 = (o) => Buffer.from(JSON.stringify(o)).toString("base64url");
    const now = Math.floor(Date.now() / 1000);
    const head = b64({ alg: "HS256", typ: "JWT" });
    const body = b64({
      role: "service_role",
      iss: "supabase-demo",
      iat: now,
      exp: now + 600,
    });
    const service = `${head}.${body}.${createHmac("sha256", jwtSecretG08).update(`${head}.${body}`).digest("base64url")}`;
    const watch = (payload, { token, watchToken } = {}) =>
      api("POST", "/functions/v1/legal-watch", {
        token,
        body: payload,
        extraHeaders: watchToken ? { "x-watch-token": watchToken } : undefined,
      });
    const watchToken = env("LEGAL_WATCH_TOKEN");
    const anonTry = await watch({ action: "sources" });
    const fakeTry = await watch({ action: "sources" }, { watchToken: "x".repeat(40) });
    const goodTry = watchToken
      ? await watch({ action: "sources" }, { watchToken })
      : null;
    const adminRest = await rest("GET", "legal_change_detections?select=id", {
      token: admin.token,
    });
    const adminSources = await rest("GET", "legal_sources?select=id", {
      token: admin.token,
    });
    const adminOverview = await rpc("platform_watch_overview", {}, admin.token);
    const adminOpen = await watch(
      { action: "open_evidence", detection_id: "00000000-0000-0000-0000-000000000000" },
      { token: admin.token }
    );
    const adminDraftAsRunner = await rpc(
      "platform_param_draft",
      { p: { key: "sbu", value: 999, applies_from: "2099-01-01", legal_basis: "x" } },
      service
    );
    // El vigilante solo baja de los hosts oficiales que la base acepta como
    // enlaces de sus detecciones (legal_watch_url_ok): las dos listas, al día.
    const { isAllowedUrl } = await import("../lib/legal-watch-sources-pure.ts");
    const hostRows =
      (await rest("GET", "legal_sources?select=url,doc_hosts", { token: service }))
        .json ?? [];
    const dbHosts = hostRows.flatMap((r) => [
      new URL(r.url).hostname,
      ...(r.doc_hosts ?? []),
    ]);
    const missingHosts = dbHosts.filter((h) => !isAllowedUrl(`https://${h}/`));
    check(
      "vigilante: el vigilante puede bajar de cada host oficial que la base acepta como enlace",
      dbHosts.length > 0 && missingHosts.length === 0,
      `hosts ${dbHosts.length} · faltan en ALLOWED_HOSTS: ${missingHosts.join(", ") || "—"}`
    );
    check(
      "vigilante: sin token o con uno falso, 401; con el de Vault, entra; el admin del negocio no lee la bandeja (REST ni RPC) ni abre copias; la clave del servidor no aprueba ni teclea valores",
      anonTry.status === 401 &&
        fakeTry.status === 401 &&
        (!watchToken || goodTry?.json?.ok === true) &&
        Array.isArray(adminRest.json) &&
        adminRest.json.length === 0 &&
        Array.isArray(adminSources.json) &&
        adminSources.json.length === 0 &&
        adminOverview.json?.error === "forbidden" &&
        adminOpen.status === 403 &&
        adminDraftAsRunner.json?.error === "forbidden",
      `anon ${anonTry.status} · falso ${fakeTry.status} · bueno ${goodTry?.status ?? "sin token"} · REST ${adminRest.json?.length}/${adminSources.json?.length} · bandeja ${adminOverview.json?.error} · copia ${adminOpen.status} · borrador ${adminDraftAsRunner.json?.error}`
    );
    await rest("POST", "platform_admins", {
      token: service,
      body: { user_id: admin.uid },
    });
    let detectionId = null;
    try {
      if (watchToken) {
        const rec = await watch(
          {
            action: "record",
            run_id: "1",
            items: [
              {
                kind: "new_norm",
                severity: "info",
                topic: "ciberseguridad",
                title: `${TAG} detección de prueba`,
                norm_number: "DE-9999",
                rule_id: "ciberseguridad",
              },
            ],
          },
          { watchToken }
        );
        detectionId = rec.json?.results?.[0]?.id ?? null;
      }
      const overview = await rpc("platform_watch_overview", {}, admin.token);
      const noNote = detectionId
        ? await rpc(
            "platform_detection_decide",
            { p: { id: detectionId, action: "dismiss" } },
            admin.token
          )
        : null;
      const withNote = detectionId
        ? await rpc(
            "platform_detection_decide",
            { p: { id: detectionId, action: "dismiss", note: "prueba de la suite" } },
            admin.token
          )
        : null;
      check(
        "vigilante: el desarrollador ve la bandeja y la salud de las fuentes; descartar pide una nota",
        overview.json?.ok === true &&
          (overview.json?.sources ?? []).length >= 10 &&
          (!detectionId ||
            ((overview.json?.detections ?? []).some((d) => d.id === detectionId) &&
              noNote?.json?.error === "invalid_input" &&
              withNote?.json?.ok === true)),
        `fuentes ${(overview.json?.sources ?? []).length} · detección ${detectionId ? "sí" : "sin token"} · sin nota ${noNote?.json?.error ?? "—"} · con nota ${withNote?.json?.ok ?? "—"}`
      );
    } finally {
      if (detectionId)
        await rest("DELETE", `legal_change_detections?id=eq.${detectionId}`, {
          token: service,
        });
      await rest("DELETE", `platform_admins?user_id=eq.${admin.uid}`, { token: service });
    }
  }

  section("8w. Cancelar con motivo y anular con autorización (P4, 3.5; solo local)");
  if (!IS_LOCAL || !oveja) {
    console.log("  (omitido: crea pedidos y mueve inventario; solo en local)");
  } else {
    const p4Orders = [];
    // Un pedido del local con un plato de la Oveja Negra (su receta de la §7
    // descuenta un insumo), sin cobrar o cobrado por transferencia.
    const p4Order = async (label, extra = {}) => {
      const r = await rpc(
        "create_order",
        {
          p_order: {
            customer_name: `${TAG} P4 ${label}`,
            order_type: "para_llevar",
            payment_method: "transferencia",
            ...extra,
          },
          p_items: [normal],
        },
        admin.token
      );
      if (r.json?.order_id) p4Orders.push(r.json.order_id);
      return r.json?.order_id;
    };
    const orderRow = async (id) =>
      (
        await rest(
          "GET",
          `orders?id=eq.${id}&select=status,payment_status,cancel_kind,cancel_reason_code,cancelled_by,stock_restored_at`,
          { token: admin.token }
        )
      ).json?.[0];
    const cancel = (id, reason = "customer_request", note) =>
      rpc(
        "cancel_order",
        { p: { order_id: id, reason_code: reason, note } },
        admin.token
      );
    const voidIt = (id, extra = {}) =>
      rpc(
        "void_order",
        { p: { order_id: id, reason_code: "restaurant_error", ...extra } },
        admin.token
      );
    const patchStatus = (id, status) =>
      rest("PATCH", `orders?id=eq.${id}`, { token: admin.token, body: { status } });
    // La receta de la Oveja Negra para estas pruebas. En una base nueva no
    // tiene: antes dependía de lo que quedaba en la base de la laptop (F-27
    // de docs/41). Un insumo por plato, con stock de sobra; la limpieza
    // devuelve la receta (aquí, en el finally) y el stock del Rack (§9).
    const ovejaRecipe =
      (
        await rest(
          "GET",
          `recipes?menu_item_id=eq.${oveja.id}&select=inventory_item_id,quantity_needed`,
          { token: admin.token }
        )
      ).json ?? [];
    const ovejaBatch =
      (
        await rest("GET", `menu_items?id=eq.${oveja.id}&select=target_batch`, {
          token: admin.token,
        })
      ).json?.[0]?.target_batch ?? 0;
    if (ovejaRecipe.length === 0 && inv) {
      await rpc(
        "set_recipe",
        {
          p_menu_item_id: oveja.id,
          p_target_batch: ovejaBatch,
          p_rows: [{ inventory_item_id: inv.id, quantity_needed: 1 }],
        },
        admin.token
      );
      await rpc(
        "adjust_stock",
        { p: { id: inv.id, quantity: P4_STOCK, reason: "verify:schema §8w" } },
        admin.token
      );
    }
    const ingredient = (
      await rest("GET", `recipes?menu_item_id=eq.${oveja.id}&select=inventory_item_id`, {
        token: admin.token,
      })
    ).json?.[0]?.inventory_item_id;
    const stockOf = async () =>
      Number(
        (
          await rest("GET", `inventory_items?id=eq.${ingredient}&select=quantity`, {
            token: admin.token,
          })
        ).json?.[0]?.quantity
      );
    const adminUid = JSON.parse(
      Buffer.from(admin.token.split(".")[1], "base64url").toString()
    ).sub;
    try {
      // Sin cobrar y en «nueva»: el motivo es obligatorio; con él, cancela y
      // el stock vuelve exacto.
      const before = await stockOf();
      const fresh = await p4Order("nueva");
      const noNote = await cancel(fresh, "other");
      const ok = await cancel(fresh);
      const freshRow = await orderRow(fresh);
      const event = (
        await rest(
          "GET",
          `order_events?order_id=eq.${fresh}&event=eq.estado&select=to_status,reason_code`,
          { token: admin.token }
        )
      ).json?.find((e) => e.to_status === "cancelada");
      check(
        "P4 · «Cancelar» en «nueva»: sin motivo (o «Otro» sin nota) → invalid_input; con motivo cancela, devuelve el stock exacto y deja el motivo en el evento",
        noNote.json?.error === "invalid_input" &&
          ok.json?.ok === true &&
          ok.json?.refunded === false &&
          freshRow?.status === "cancelada" &&
          freshRow?.cancel_kind === "cancel" &&
          freshRow?.cancel_reason_code === "customer_request" &&
          freshRow?.cancelled_by === adminUid &&
          (await stockOf()) === before &&
          event?.reason_code === "customer_request",
        `${noNote.json?.error} · ${ok.json?.error ?? "ok"} · ${JSON.stringify(freshRow)} · stock ${before}→${await stockOf()} · evento ${event?.reason_code}`
      );

      // P4b (R2, R3): cobrado y en «nueva», «Cancelar» de un paso no va; la
      // caja pide la devolución, el pedido queda en pausa (la tarjeta lo ve) y
      // el dueño la autoriza: queda «reembolsada» con su devolución completa.
      const paid = await p4Order("cobrado", { payment_status: "pagada" });
      const paidCancel = await cancel(paid, "duplicate");
      const asked = await rpc(
        "request_refund",
        { p: { order_id: paid, reason_code: "duplicate" } },
        admin.token
      );
      const badge = (
        await rest(
          "GET",
          `orders?id=eq.${paid}&select=refund_request:order_refund_request`,
          { token: admin.token }
        )
      ).json?.[0]?.refund_request;
      const onHold = await patchStatus(paid, "preparando");
      const noDecision = await rpc(
        "decide_refund",
        { p: { request_id: asked.json?.request_id } },
        admin.token
      );
      const decided = await rpc(
        "decide_refund",
        { p: { request_id: asked.json?.request_id, approve: true } },
        admin.token
      );
      const paidRow = await orderRow(paid);
      const refunds =
        (
          await rest(
            "GET",
            `order_refunds?order_id=eq.${paid}&select=kind,amount,method,authorized_by,requested_by,reason_code,cash_movement_id`,
            { token: admin.token }
          )
        ).json ?? [];
      const reactivatePaid = await patchStatus(paid, "nueva");
      const clientRefunds = client
        ? await rest("GET", "order_refunds?select=id&limit=1", { token: client.token })
        : { status: 200, json: [] };
      const clientRequests = client
        ? await rest("GET", "refund_requests?select=id&limit=1", { token: client.token })
        : { status: 200, json: [] };
      check(
        "P4b · un pedido cobrado se devuelve en dos pasos: «Cancelar» → refund_request_required; pedida, la tarjeta la ve y el pedido no avanza; sin decisión → invalid_input; autorizada, queda «reembolsada» con su devolución (quién pidió y quién autorizó), no se reactiva (403) y el cliente no lee devoluciones ni solicitudes",
        paidCancel.json?.error === "refund_request_required" &&
          asked.json?.ok === true &&
          asked.json?.kind === "cancel" &&
          badge?.kind === "cancel" &&
          badge?.reason_code === "duplicate" &&
          onHold.status === 400 &&
          /devolución pedida/.test(onHold.json?.message ?? "") &&
          noDecision.json?.error === "invalid_input" &&
          decided.json?.ok === true &&
          decided.json?.refunded === true &&
          paidRow?.payment_status === "reembolsada" &&
          paidRow?.cancel_kind === "cancel" &&
          refunds.length === 1 &&
          refunds[0].kind === "full" &&
          refunds[0].method === "transferencia" &&
          refunds[0].authorized_by === adminUid &&
          refunds[0].requested_by === adminUid &&
          refunds[0].reason_code === "duplicate" &&
          refunds[0].cash_movement_id === null &&
          reactivatePaid.status === 403 &&
          noRows(clientRefunds) &&
          noRows(clientRequests),
        `${paidCancel.json?.error} · pedir ${asked.json?.error ?? "ok"} · marca ${JSON.stringify(badge)} · pausa ${onHold.status} · ${noDecision.json?.error} · decidir ${decided.json?.error ?? "ok"} · ${paidRow?.payment_status} · ${JSON.stringify(refunds)} · reactivar ${reactivatePaid.status} · cliente ${clientRefunds.json?.length ?? clientRefunds.status}/${clientRequests.json?.length ?? clientRequests.status}`
      );

      // En preparación: «Cancelar» manda a «Anular»; anular sin cobro deja la
      // merma por insumo (el saldo del inventario no cambia) y no se reactiva.
      const cooking = await p4Order("en preparación");
      await patchStatus(cooking, "preparando");
      const lateCancel = await cancel(cooking);
      const stockBefore = await stockOf();
      const voided = await voidIt(cooking);
      const cookingRow = await orderRow(cooking);
      const moves =
        (
          await rest(
            "GET",
            `inventory_movements?order_id=eq.${cooking}&select=kind,quantity`,
            { token: admin.token }
          )
        ).json ?? [];
      const reactivateVoid = await patchStatus(cooking, "preparando");
      check(
        "P4 · en preparación «Cancelar» → invalid_state; «Anular» lo cancela con merma por insumo (devolución + merma, el saldo igual), cancel_kind void, y no se reactiva (403)",
        lateCancel.json?.error === "invalid_state" &&
          /Anular/.test(lateCancel.json?.message ?? "") &&
          voided.json?.ok === true &&
          voided.json?.waste === true &&
          cookingRow?.status === "cancelada" &&
          cookingRow?.cancel_kind === "void" &&
          !!cookingRow?.stock_restored_at &&
          (await stockOf()) === stockBefore &&
          moves.some((m) => m.kind === "devolucion" && Number(m.quantity) > 0) &&
          moves.some((m) => m.kind === "merma" && Number(m.quantity) < 0) &&
          reactivateVoid.status === 403,
        `${lateCancel.json?.error} · ${voided.json?.error ?? "ok"} · ${JSON.stringify(cookingRow)} · stock ${stockBefore}→${await stockOf()} · ${JSON.stringify(moves)} · reactivar ${reactivateVoid.status}`
      );

      // P4b (R1): cobrado en preparación, si el cliente se va no se devuelve;
      // si la falla es nuestra, se pide y se autoriza: anulado, devuelto y con
      // merma por insumo. Entregado y cobrado, no.
      const paidCooking = await p4Order("cobrado en preparación", {
        payment_status: "pagada",
      });
      await patchStatus(paidCooking, "preparando");
      const customerLeft = await voidIt(paidCooking, { reason_code: "customer_left" });
      const ourFault = await voidIt(paidCooking);
      const askVoid = await rpc(
        "request_refund",
        { p: { order_id: paidCooking, reason_code: "restaurant_error" } },
        admin.token
      );
      const decideVoid = await rpc(
        "decide_refund",
        { p: { request_id: askVoid.json?.request_id, approve: true } },
        admin.token
      );
      const paidCookingRow = await orderRow(paidCooking);
      const voidMoves =
        (
          await rest(
            "GET",
            `inventory_movements?order_id=eq.${paidCooking}&select=kind,quantity`,
            { token: admin.token }
          )
        ).json ?? [];
      const delivered = await p4Order("entregado y cobrado", {
        payment_status: "pagada",
        status: "entregado",
      });
      const askDelivered = await rpc(
        "request_refund",
        { p: { order_id: delivered, reason_code: "restaurant_error" } },
        admin.token
      );
      check(
        "P4b · R1: un cobrado en preparación no se anula si el cliente se va (invalid_state); con la falla nuestra va en dos pasos y queda anulado, «reembolsada» y con merma; entregado y cobrado → invalid_state",
        customerLeft.json?.error === "invalid_state" &&
          /no se devuelve el dinero/.test(customerLeft.json?.message ?? "") &&
          ourFault.json?.error === "refund_request_required" &&
          askVoid.json?.kind === "void" &&
          decideVoid.json?.ok === true &&
          decideVoid.json?.waste === true &&
          paidCookingRow?.payment_status === "reembolsada" &&
          paidCookingRow?.cancel_kind === "void" &&
          voidMoves.some((m) => m.kind === "merma" && Number(m.quantity) < 0) &&
          askDelivered.json?.error === "invalid_state",
        `${customerLeft.json?.error} · ${ourFault.json?.error} · pedir ${askVoid.json?.error ?? askVoid.json?.kind} · decidir ${decideVoid.json?.error ?? "ok"} · ${JSON.stringify(paidCookingRow)} · ${JSON.stringify(voidMoves)} · entregado ${askDelivered.json?.error}`
      );

      // Revisión adversaria de P4 (migración 20261016046000): por la API no se
      // regresa a «nueva» ni se toca el stock del pedido; «Cancelar» mira el
      // historial (si la cocina empezó alguna vez, no) y «Anular» no devuelve un
      // cobrado que se entregó alguna vez, aunque lo hayan regresado (aquí, con
      // service_role, como lo dejaba un PATCH antes del arreglo).
      const service = mintServiceRole();
      const asService = (id, body) =>
        rest("PATCH", `orders?id=eq.${id}`, { token: service, body });
      const backward = await p4Order("regresado");
      await patchStatus(backward, "preparando");
      const toNew = await patchStatus(backward, "nueva");
      const stockPatch = await rest("PATCH", `orders?id=eq.${backward}`, {
        token: admin.token,
        body: { stock_restored_at: null },
      });
      await asService(backward, { status: "nueva" });
      const sneakyCancel = await cancel(backward);
      const servedPaid = await p4Order("entregado y regresado", {
        payment_status: "pagada",
        status: "entregado",
      });
      await asService(servedPaid, { status: "preparando" });
      const sneakyVoid = await voidIt(servedPaid, { refund: true });
      const freePaid = await p4Order("cobrado en cero", { payment_status: "pagada" });
      await asService(freePaid, { total: 0, subtotal: 0 });
      const freeCancel = await cancel(freePaid);
      const avgOf = async () =>
        Number(
          (
            await rest("GET", `inventory_items?id=eq.${ingredient}&select=avg_cost`, {
              token: admin.token,
            })
          ).json?.[0]?.avg_cost
        );
      const wasted = await p4Order("merma al promedio");
      await patchStatus(wasted, "preparando");
      const avgBefore = await avgOf();
      await voidIt(wasted);
      const avgAfter = await avgOf();
      check(
        "P4 (revisión) · por la API no se regresa a «nueva» ni se toca el stock (403, también el dueño); «Cancelar» de uno que la cocina empezó → invalid_state; «Anular» un cobrado que se entregó → invalid_state; un cobrado en 0 se cancela sin devolución; la merma no mueve el costo promedio",
        toNew.status === 403 &&
          stockPatch.status === 403 &&
          sneakyCancel.json?.error === "invalid_state" &&
          sneakyVoid.json?.error === "invalid_state" &&
          freeCancel.json?.ok === true &&
          freeCancel.json?.refunded === false &&
          avgAfter === avgBefore,
        `a nueva ${toNew.status} · stock ${stockPatch.status} · cancelar ${sneakyCancel.json?.error} · anular ${sneakyVoid.json?.error} · en cero ${freeCancel.json?.error ?? "ok"}/${freeCancel.json?.refunded} · promedio ${avgBefore}→${avgAfter}`
      );
    } finally {
      for (const id of p4Orders) {
        await rest("DELETE", `orders?id=eq.${id}`, { token: mintServiceRole() });
      }
      if (ovejaRecipe.length === 0 && inv) {
        await rpc(
          "set_recipe",
          { p_menu_item_id: oveja.id, p_target_batch: ovejaBatch, p_rows: [] },
          admin.token
        );
      }
    }
  }

  section("8p. Integraciones: claves en Vault con prueba de conexión (solo local)");
  const integrationsUp =
    IS_LOCAL && (await api("OPTIONS", "/functions/v1/integrations")).status === 200;
  if (!integrationsUp) {
    console.log("  (omitido: la Edge Function integrations no está corriendo)");
  } else {
    const call = (body, token) =>
      api("POST", "/functions/v1/integrations", { token, body });
    const anonTry = await call({ action: "check", provider: "email" });
    const clientTry = client?.token
      ? await call({ action: "check", provider: "email" }, client.token)
      : null;
    const badFormat = await call(
      { action: "save", provider: "anthropic", value: "no-es-una-clave" },
      admin.token
    );
    const badSender = await call(
      {
        action: "save",
        provider: "email",
        value: "clave-de-prueba-smtp",
        config: { mode: "smtp", sender: "sin-arroba", host: "inbucket", port: 1025 },
      },
      admin.token
    );
    const saved = await call(
      {
        action: "save",
        provider: "email",
        value: "clave-de-prueba-smtp",
        config: { mode: "smtp", sender: "pruebas@ci.test", host: "inbucket", port: 1025 },
      },
      admin.token
    );
    const row = (
      await rest("GET", "integration_secrets?provider=eq.email&select=*", {
        token: admin.token,
      })
    ).json?.[0];
    const clientRows = client?.token
      ? await rest("GET", "integration_secrets?select=provider", { token: client.token })
      : null;
    const rechecked = await call({ action: "check", provider: "email" }, admin.token);
    const removed = await rpc(
      "remove_integration_secret",
      { p_provider: "email" },
      admin.token
    );
    const clientRemove = client?.token
      ? await rpc("remove_integration_secret", { p_provider: "email" }, client.token)
      : null;
    check(
      "Integraciones: solo el dueño guarda una clave; se valida el formato, se prueba la conexión y el panel nunca ve el valor",
      anonTry.status === 401 &&
        (clientTry === null || clientTry.status === 403) &&
        badFormat.json?.error === "invalid_input" &&
        badSender.json?.error === "invalid_input" &&
        saved.json?.connected === true &&
        row?.last4 === "smtp" &&
        row?.check_ok === true &&
        !("value" in (row ?? {})) &&
        !JSON.stringify(row ?? {}).includes("clave-de-prueba") &&
        (clientRows === null || noRows(clientRows)) &&
        rechecked.json?.connected === true &&
        removed.json?.ok === true &&
        (clientRemove === null || clientRemove.json?.error === "forbidden"),
      `anónimo ${anonTry.status} · cliente ${clientTry?.status ?? "-"} · ${badFormat.json?.error} · ${badSender.json?.error} · ${JSON.stringify(saved.json)} · ${JSON.stringify(row)}`
    );
  }

  section(
    "8p-bis. Tarjeta en línea (3b): PayPhone simulado de punta a punta (solo local)"
  );
  const payphoneUp =
    IS_LOCAL && (await api("OPTIONS", "/functions/v1/payphone")).status === 200;
  // Con las demás funciones servidas, que payphone no arranque es una falla, no un «omitido».
  if (integrationsUp)
    check(
      "3b: la Edge Function payphone está servida (responde el preflight)",
      payphoneUp
    );
  if (!payphoneUp || !integrationsUp) {
    console.log(
      "  (omitido: las Edge Functions payphone o integrations no están corriendo)"
    );
  } else {
    const integration = (body) =>
      api("POST", "/functions/v1/integrations", { token: admin.token, body });
    const payphone = (body) =>
      api("POST", "/functions/v1/payphone", {
        body,
        extraHeaders: { Origin: "http://localhost:3000" },
      });
    const hadAccount =
      (await rest("GET", "payment_settings?id=eq.1&select=id", { token: admin.token }))
        .json?.length === 1;
    let onlineOrder = null;
    try {
      // Con la cuenta guardada, «not_configured» es por las claves de PayPhone.
      // D97 (docs/09): la primera cuenta pide la reautenticación fuerte, que la
      // suite no tiene: se siembra con service_role, como la CI.
      if (!hadAccount) await insertTestAccountAsService();
      const offSwitch = await rpc(
        "update_payment_options",
        { p: { card_online: true } },
        admin.token
      );
      const badToken = await integration({
        action: "save",
        provider: "payphone",
        value: "corto",
        config: { store_id: "tienda-de-prueba" },
      });
      const saved = await integration({
        action: "save",
        provider: "payphone",
        value: "t".repeat(60),
        config: { store_id: "tienda-de-prueba" },
      });
      const onSwitch = await rpc(
        "update_payment_options",
        { p: { card_online: true } },
        admin.token
      );
      check(
        "3b: la tarjeta en línea se prende solo con las claves de PayPhone, que se prueban con PayPhone",
        offSwitch.json?.error === "not_configured" &&
          badToken.json?.error === "invalid_input" &&
          saved.json?.connected === true &&
          onSwitch.json?.ok === true &&
          onSwitch.json?.card_online === true,
        `${JSON.stringify(offSwitch.json)} · ${JSON.stringify(badToken.json)} · ${JSON.stringify(saved.json)} · ${JSON.stringify(onSwitch.json)}`
      );
      const clientRef = crypto.randomUUID();
      const order = (type, ref) =>
        rpc("create_order", {
          p_order: {
            consent_version: CONSENT,
            customer_name: `${TAG} tarjeta en línea`,
            order_type: type,
            payment_method: "tarjeta",
            online_payment: true,
            client_ref: ref,
          },
          p_items: [{ menu_item_id: rack.id, quantity: 1 }],
        });
      const atTable = await order("restaurante", crypto.randomUUID());
      const created = await order("para_llevar", clientRef);
      onlineOrder = created.json?.order_id ?? null;
      check(
        "3b: el público paga en línea para llevar (no en la mesa) y el pedido nace en línea y pendiente",
        atTable.json?.error === "payment_not_allowed" && created.json?.ok === true,
        `${JSON.stringify(atTable.json)} · ${JSON.stringify(created.json)}`
      );
      const stranger = await payphone({
        action: "prepare",
        order_id: onlineOrder,
        client_ref: crypto.randomUUID(),
      });
      const prepared = await payphone({
        action: "prepare",
        order_id: onlineOrder,
        client_ref: clientRef,
      });
      const back = prepared.json?.url ? new URL(prepared.json.url) : null;
      check(
        "3b: preparar pide el client_ref del pedido y devuelve el formulario de PayPhone, que vuelve a /pago/payphone",
        stranger.json?.error === "not_found" &&
          back?.pathname === "/pago/payphone" &&
          Boolean(back?.searchParams.get("id")) &&
          /^oda-[0-9a-f]{32}$/.test(back?.searchParams.get("clientTransactionId") ?? ""),
        `${JSON.stringify(stranger.json)} · ${prepared.json?.url ?? JSON.stringify(prepared.json)}`
      );
      const confirmBody = {
        action: "confirm",
        id: Number(back?.searchParams.get("id")),
        client_tx_id: back?.searchParams.get("clientTransactionId"),
      };
      const confirmed = await payphone(confirmBody);
      const again = await payphone(confirmBody);
      const tracked = (await rpc("track_orders_v2", { p_ids: [onlineOrder] })).json
        ?.orders?.[0];
      const attempt = (
        await rest(
          "GET",
          `online_payments?order_id=eq.${onlineOrder}&status=eq.aprobado&select=authorization_code,last_digits,card_brand`,
          { token: admin.token }
        )
      ).json?.[0];
      check(
        "3b: confirmar con PayPhone deja el pedido cobrado con tarjeta (una vez), el seguimiento lo ve y el panel lee el intento",
        confirmed.json?.ok === true &&
          again.json?.repeated === true &&
          tracked?.payment_status === "pagada" &&
          tracked?.payment_method === "tarjeta" &&
          tracked?.online_status === "aprobado" &&
          attempt?.last_digits === "4242" &&
          Boolean(attempt?.authorization_code),
        `${JSON.stringify(confirmed.json)} · ${JSON.stringify(again.json)} · ${JSON.stringify(tracked)} · ${JSON.stringify(attempt)}`
      );
    } finally {
      await rpc("update_payment_options", { p: { card_online: false } }, admin.token);
      await rpc("remove_integration_secret", { p_provider: "payphone" }, admin.token);
      if (onlineOrder)
        await rest("DELETE", `orders?id=eq.${onlineOrder}`, { token: mintServiceRole() });
      if (!hadAccount)
        await rest("DELETE", "payment_settings?id=eq.1", { token: mintServiceRole() });
    }
  }

  section(
    "8p-ter. Avisos con el teléfono bloqueado (6.9): push simulado de punta a punta (solo local)"
  );
  const pushUp =
    IS_LOCAL && (await api("OPTIONS", "/functions/v1/push-order")).status === 200;
  if (integrationsUp)
    check(
      "6.9: la Edge Function push-order está servida (responde el preflight)",
      pushUp
    );
  const pushRole = mintServiceRole();
  if (!pushUp || !pushRole) {
    console.log("  (omitido: push-order no está corriendo o falta SUPABASE_JWT_SECRET)");
  } else {
    const subtle = globalThis.crypto.subtle;
    const b64u = (bytes) => Buffer.from(bytes).toString("base64url");
    const sha = async (text) =>
      b64u(
        new Uint8Array(await subtle.digest("SHA-256", new TextEncoder().encode(text)))
      );
    // Un «navegador» de prueba: su par ECDH y su secreto, como una suscripción.
    const browserKeys = async () => {
      const pair = await subtle.generateKey({ name: "ECDH", namedCurve: "P-256" }, true, [
        "deriveBits",
      ]);
      return {
        d: (await subtle.exportKey("jwk", pair.privateKey)).d,
        p256dh: b64u(new Uint8Array(await subtle.exportKey("raw", pair.publicKey))),
        auth: b64u(crypto.getRandomValues(new Uint8Array(16))),
      };
    };
    // El servicio simulado descifra con las claves de la dirección y compara el texto.
    const simulated = (keys, text) =>
      `http://kong:8000/functions/v1/push-simulado/${keys.d}.${keys.p256dh}.${keys.auth}?b=${text}`;
    const pushFn = (body, token) =>
      api("POST", "/functions/v1/push-order", { token, body });
    const subscriptions = async (orderId) =>
      (
        await rest(
          "GET",
          `push_subscriptions?order_id=eq.${orderId}&select=sent_count,failures,ended_at,end_reason,endpoint&order=created_at`,
          { token: pushRole }
        )
      ).json ?? [];
    const contact = (
      await rest("GET", "business_profile?select=tenant_id,privacy_email&limit=1", {
        token: pushRole,
      })
    ).json?.[0];
    let pushOrder = null;
    try {
      if (!contact?.privacy_email)
        await rest("PATCH", `business_profile?tenant_id=eq.${contact?.tenant_id}`, {
          token: pushRole,
          body: { privacy_email: "privacidad@ci.test" },
        });
      const before = (await rpc("get_push_status", {}, admin.token)).json;
      const stranger = client ? await pushFn({ action: "setup" }, client.token) : null;
      const setup = await pushFn({ action: "setup" }, admin.token);
      const after = (await rpc("get_push_status", {}, admin.token)).json;
      const on = await rpc(
        "set_app_setting",
        { p_key: "push_notifications", p_value: { enabled: true } },
        admin.token
      );
      const config = (await rpc("get_push_config", {})).json;
      check(
        "6.9: solo el dueño prepara las claves (una vez) y, encendido, la web recibe la clave pública",
        (stranger === null || stranger.json?.error === "forbidden") &&
          setup.json?.ok === true &&
          setup.json?.created === !before?.keys &&
          after?.keys === true &&
          on.json?.ok === true &&
          config?.enabled === true &&
          /^B[\w-]{86}$/.test(config?.public_key ?? ""),
        `${JSON.stringify(stranger?.json ?? null)} · ${JSON.stringify(setup.json)} · ${JSON.stringify(on.json)} · ${JSON.stringify(config)}`
      );
      const created = await rpc("create_order", {
        p_order: {
          consent_version: CONSENT,
          customer_name: `${TAG} avisos`,
          order_type: "para_llevar",
          ...(await transfer()),
        },
        p_items: [{ menu_item_id: rack.id, quantity: 1 }],
      });
      pushOrder = created.json?.order_id ?? null;
      const preparing = "Tu pedido: En preparación";
      const phone = await browserKeys();
      const other = await browserKeys();
      const subscribe = (keys, expected) =>
        rpc("save_push_subscription", {
          p: {
            order_id: pushOrder,
            endpoint: simulated(keys, expected),
            p256dh: keys.p256dh,
            auth: keys.auth,
            texts: { preparing, delivered: "Tu pedido: Entregado" },
          },
        });
      const good = await subscribe(phone, await sha(preparing));
      const wrong = await subscribe(other, await sha("otro texto"));
      const change = {
        action: "notify",
        order_id: pushOrder,
        status: "preparando",
        previous_status: "nueva",
        payment_status: "pendiente",
        previous_payment_status: "pendiente",
      };
      const nobody = await pushFn(change, undefined);
      const notified = await pushFn(change, pushRole);
      const subs = await subscriptions(pushOrder);
      check(
        "6.9: push-order cifra y firma el aviso; el servicio simulado lo descifra y verifica la firma y el texto (el texto equivocado cuenta como falla); nadie más la despierta",
        good.json?.ok === true &&
          wrong.json?.ok === true &&
          nobody.status === 401 &&
          notified.json?.event === "preparing" &&
          notified.json?.tried === 2 &&
          notified.json?.sent === 1 &&
          subs[0]?.sent_count === 1 &&
          subs[0]?.failures === 0 &&
          subs[1]?.sent_count === 0 &&
          subs[1]?.failures === 1,
        `${JSON.stringify(good.json)} · ${JSON.stringify(wrong.json)} · ${nobody.status} · ${JSON.stringify(notified.json)} · ${JSON.stringify(subs.map(({ endpoint: _endpoint, ...s }) => s))}`
      );
      const delivered = await pushFn(
        {
          ...change,
          status: "entregado",
          previous_status: "preparando",
          payment_status: "pagada",
        },
        pushRole
      );
      const ended = await subscriptions(pushOrder);
      check(
        "6.9: tras «entregado» no queda ninguna suscripción viva ni su endpoint",
        delivered.json?.final === true &&
          ended.length === 2 &&
          ended.every(
            (s) => s.ended_at && s.endpoint === null && s.end_reason === "cerrado"
          ),
        `${JSON.stringify(delivered.json)} · ${JSON.stringify(ended)}`
      );
    } finally {
      await rpc(
        "set_app_setting",
        { p_key: "push_notifications", p_value: { enabled: false } },
        admin.token
      );
      if (pushOrder)
        await rest("DELETE", `orders?id=eq.${pushOrder}`, { token: pushRole });
      if (!contact?.privacy_email)
        await rest("PATCH", `business_profile?tenant_id=eq.${contact?.tenant_id}`, {
          token: pushRole,
          body: { privacy_email: null },
        });
    }
  }

  section(
    "8r. Clientes y requerimientos de autoridad (G06): ficha con huella, exportación limitada y con MFA (solo local)"
  );
  if (!IS_LOCAL || !client) {
    console.log("  (omitido: necesita el Supabase local y TEST_CLIENT_*)");
  } else {
    // Un pedido del cliente en enero de 2020 y otro de hoy: el oficio pide
    // solo enero de 2020, así que la exportación trae uno y no el otro.
    const g06Day = "2020-01-15";
    const g06Item = ((
      await rest(
        "GET",
        "menu_items?select=id,name,price&is_active=eq.true&price=not.is.null&limit=1",
        { token: admin.token }
      )
    ).json ?? [])[0];
    const g06Order = async (createdAt) => {
      const r = await rpc(
        "create_order",
        {
          p_order: {
            consent_version: CONSENT,
            customer_name: `${TAG} g06`,
            order_type: "restaurante",
            payment_method: "efectivo",
          },
          p_items: [{ menu_item_id: g06Item?.id, quantity: 1 }],
        },
        client.token
      );
      if (!r.json?.order_id) return null;
      // 3.3: se cobra por la RPC; la fecha, aparte y desde D51 con
      // service_role (por la API solo cambia el estado).
      await charge(r.json.order_id, admin.token);
      if (createdAt)
        await rest("PATCH", `orders?id=eq.${r.json.order_id}`, {
          token: mintServiceRole(),
          body: { created_at: createdAt },
        });
      return r.json.order_id;
    };
    const oldOrder = await g06Order(`${g06Day}T12:00:00-05:00`);
    const newOrder = await g06Order(null);
    g06OrderIds = [oldOrder, newOrder].filter(Boolean);
    check(
      "G06: el cliente tiene un pedido de enero de 2020 y otro de hoy",
      Boolean(oldOrder && newOrder),
      `${oldOrder}/${newOrder}`
    );

    // Un empleado sin customers.view no busca ni lee requerimientos.
    const g06Staff = await api("POST", "/auth/v1/signup", {
      body: {
        email: `staff-g06-${Math.random().toString(16).slice(2, 8)}@ci.test`,
        password: "Prueba-Personal-2026!",
        data: { full_name: `${TAG} g06 empleado`, consent_version: CONSENT },
      },
    });
    const g06StaffToken = g06Staff.json?.access_token;
    if (g06StaffToken) signupTokens.push(g06StaffToken);
    const g06Roles =
      (await rest("GET", "roles?select=id,system_key", { token: admin.token })).json ??
      [];
    const g06Main = ((
      await rest("GET", "branches?select=id&is_default=eq.true", { token: admin.token })
    ).json ?? [])[0];
    await rpc(
      "assign_staff_role",
      {
        p: {
          user_id: g06Staff.json?.user?.id,
          role_id: g06Roles.find((r) => r.system_key === "employee")?.id,
          branch_id: g06Main?.id,
        },
      },
      admin.token
    );
    const staffSearch = await rpc("customers_search", { p: { q: "ci" } }, g06StaffToken);
    const staffList = await rpc("authority_requests_list", {}, g06StaffToken);
    const clientSearch = await rpc("customers_search", { p: { q: "ci" } }, client.token);
    check(
      "G06: un empleado sin customers.view y un cliente no buscan clientes ni ven requerimientos",
      staffSearch.json?.error === "forbidden" &&
        staffList.json?.error === "forbidden" &&
        clientSearch.json?.error === "forbidden",
      `${staffSearch.json?.error}/${staffList.json?.error}/${clientSearch.json?.error}`
    );

    // La búsqueda y la ficha (admin), con su huella en la bitácora.
    const found = await rpc("customers_search", { p: { q: CLIENT.email } }, admin.token);
    const record = await rpc(
      "customer_record",
      { p: { id: client.uid, reason: `${TAG} prueba de la ficha` } },
      admin.token
    );
    const opened = (
      await rest(
        "GET",
        `audit_log?action=eq.customers.record_opened&target_id=eq.${client.uid}&select=actor,detail&order=id.desc&limit=1`,
        { token: admin.token }
      )
    ).json?.[0];
    check(
      "G06: el admin encuentra al cliente, abre su ficha (pedidos y montos) y queda la huella con el motivo",
      found.json?.ok === true &&
        (found.json.data ?? []).some((h) => h.id === client.uid) &&
        record.json?.ok === true &&
        record.json.customer?.id === client.uid &&
        record.json.stats?.orders >= 2 &&
        Array.isArray(record.json.recent) &&
        opened?.actor === admin.uid &&
        opened?.detail?.reason === `${TAG} prueba de la ficha`,
      `found=${found.json?.data?.length} orders=${record.json?.stats?.orders} huella=${JSON.stringify(opened)}`
    );

    // El oficio: registrar no exige MFA; decidir, exportar y entregar sí.
    const saved = await rpc(
      "authority_request_save",
      {
        p: {
          authority: `${TAG} Fiscalía`,
          reference: `OF-${Date.now()}`,
          legal_basis: "COIP art. 476 (prueba)",
          requested_on: "2026-10-01",
          due_on: "2026-10-20",
          scope: "Pedidos del titular en enero de 2020",
          subjects: [
            { kind: "email", value: CLIENT.email },
            { kind: "email", value: "nadie-g06@ci.test" },
          ],
          period_from: "2020-01-01",
          period_to: "2020-01-31",
        },
      },
      admin.token
    );
    const reqId = saved.json?.id;
    const badSubjects = await rpc(
      "authority_request_save",
      {
        p: {
          authority: `${TAG} Fiscalía`,
          reference: "X",
          legal_basis: "COIP art. 476",
          requested_on: "2026-10-01",
          scope: "Pedidos",
          subjects: [{ kind: "cedula", value: "123" }],
        },
      },
      admin.token
    );
    const decideAal1 = await rpc(
      "authority_request_decide",
      { p: { id: reqId, approve: true } },
      admin.token
    );
    check(
      "G06: el oficio se registra sin MFA, una cédula de 3 dígitos se rechaza y aprobar con aal1 pide el segundo factor",
      saved.json?.ok === true &&
        badSubjects.json?.error === "invalid_input" &&
        decideAal1.json?.error === "mfa_required",
      `${saved.json?.error ?? "ok"}/${badSubjects.json?.error}/${decideAal1.json?.error}`
    );
    if (!mintAal2) {
      console.log("  (sin SUPABASE_JWT_SECRET: la parte con MFA se omite)");
    } else {
      const exportBefore = await rpc(
        "authority_request_export",
        { p: { id: reqId } },
        mintAal2
      );
      const decided = await rpc(
        "authority_request_decide",
        { p: { id: reqId, approve: true, note: "visto el oficio" } },
        mintAal2
      );
      const exportAal1 = await rpc(
        "authority_request_export",
        { p: { id: reqId } },
        admin.token
      );
      const exported = await rpc(
        "authority_request_export",
        { p: { id: reqId } },
        mintAal2
      );
      const content = exported.json?.content;
      const file = typeof content === "string" ? JSON.parse(content) : null;
      const me = (file?.subjects ?? []).find((s) => s.subject?.value === CLIENT.email);
      const nobody = (file?.subjects ?? []).find(
        (s) => s.subject?.value === "nadie-g06@ci.test"
      );
      const hash =
        typeof content === "string"
          ? createHash("sha256").update(content, "utf8").digest("hex")
          : null;
      check(
        "G06: exportar antes de aprobar o con aal1 no sale; aprobado y con aal2 trae solo el pedido de enero de 2020 del titular hallado",
        exportBefore.json?.error === "invalid_state" &&
          decided.json?.ok === true &&
          decided.json.status === "approved" &&
          exportAal1.json?.error === "mfa_required" &&
          exported.json?.ok === true &&
          exported.json.found === 1 &&
          exported.json.orders === 1 &&
          me?.found === true &&
          me?.orders?.length === 1 &&
          me.orders[0].id === oldOrder &&
          nobody?.found === false,
        `${exportBefore.json?.error}/${decided.json?.error ?? decided.json?.status}/${exportAal1.json?.error}/found=${exported.json?.found} orders=${exported.json?.orders} ids=${JSON.stringify(me?.orders?.map((o) => o.id))}`
      );
      const order0 = me?.orders?.[0] ?? {};
      check(
        "G06: la huella coincide con el texto exportado y el archivo no trae lo interno del negocio",
        hash !== null &&
          hash === exported.json?.sha256 &&
          !("stock_consumed" in order0) &&
          !("created_by" in order0) &&
          !("paid_by" in order0) &&
          order0.customer_name === `${TAG} g06` &&
          Array.isArray(order0.items) &&
          order0.items.length === 1 &&
          !(order0.delivery && "driver_cost" in order0.delivery),
        `hash=${hash?.slice(0, 12)} vs ${exported.json?.sha256?.slice(0, 12)} keys=${Object.keys(order0).join(",")}`
      );
      const wrongHash = await rpc(
        "authority_request_deliver",
        {
          p: {
            id: reqId,
            recipient: "Fiscalía",
            channel: "correo",
            sha256: "0".repeat(64),
          },
        },
        mintAal2
      );
      const delivered = await rpc(
        "authority_request_deliver",
        {
          p: {
            id: reqId,
            recipient: `${TAG} Fiscalía`,
            channel: "correo",
            sha256: exported.json?.sha256,
          },
        },
        mintAal2
      );
      const listed = await rpc("authority_requests_list", {}, admin.token);
      const listedRow = (listed.json?.data ?? []).find((r) => r.id === reqId);
      const disclosureId = delivered.json?.id;
      const patchDisclosure = await rest(
        "PATCH",
        `data_disclosures?id=eq.${disclosureId}`,
        {
          token: admin.token,
          body: { recipient: "otro" },
        }
      );
      const deleteDisclosure = await rest(
        "DELETE",
        `data_disclosures?id=eq.${disclosureId}`,
        {
          token: admin.token,
        }
      );
      const editDecided = await rpc(
        "authority_request_save",
        {
          p: {
            id: reqId,
            authority: "Otra",
            reference: "X",
            legal_basis: "abc",
            requested_on: "2026-10-01",
            scope: "abc",
            subjects: [{ kind: "email", value: "a@b.ec" }],
          },
        },
        admin.token
      );
      check(
        "G06: la entrega exige la huella del último archivo; queda en el registro de comunicaciones, que nadie edita ni borra; un oficio decidido ya no se edita",
        wrongHash.json?.error === "invalid_input" &&
          delivered.json?.ok === true &&
          listedRow?.status === "delivered" &&
          listedRow?.disclosures?.length === 1 &&
          listedRow.disclosures[0].export_sha256 === exported.json?.sha256 &&
          listedRow.disclosures[0].orders_count === 1 &&
          patchDisclosure.status >= 400 &&
          deleteDisclosure.status >= 400 &&
          editDecided.json?.error === "invalid_state",
        `${wrongHash.json?.error}/${delivered.json?.error ?? "ok"}/${listedRow?.status}/${listedRow?.disclosures?.length}/${patchDisclosure.status}/${deleteDisclosure.status}/${editDecided.json?.error}`
      );
      const exportedActions = (
        await rest("GET", `audit_log?target_id=eq.${reqId}&select=action&order=id`, {
          token: admin.token,
        })
      ).json?.map((r) => r.action);
      check(
        "G06: la bitácora tiene el registro, la aprobación, la exportación y la entrega del oficio",
        [
          "authority.request_registered",
          "authority.request_approved",
          "authority.exported",
          "authority.delivered",
        ].every((a) => (exportedActions ?? []).includes(a)),
        JSON.stringify(exportedActions)
      );
    }
    // El PDF del oficio: preparar y autorizar (la Edge Function hace el resto).
    const prepared = await rpc(
      "authority_file_prepare",
      { p: { id: reqId, file_name: "oficio.pdf", mime: "application/pdf", size: 1234 } },
      admin.token
    );
    const authorized = await rpc(
      "authority_file_finalize_authorize",
      { p: { id: reqId } },
      admin.token
    );
    const openEarly = await rpc(
      "authority_file_open",
      { p: { id: reqId, reason: "revisar el oficio" } },
      admin.token
    );
    const badMime = await rpc(
      "authority_file_prepare",
      {
        p: { id: reqId, file_name: "x.exe", mime: "application/octet-stream", size: 10 },
      },
      admin.token
    );
    check(
      "G06: el oficio se prepara en el bucket privado (ruta por negocio y requerimiento), no se abre antes de liberarlo y solo admite PDF, JPEG o PNG",
      prepared.json?.ok === true &&
        String(prepared.json.path).includes(`/${reqId}/oficio/`) &&
        authorized.json?.ok === true &&
        authorized.json.mime === "application/pdf" &&
        openEarly.json?.error === "invalid_state" &&
        badMime.json?.error === "invalid_input",
      `${prepared.json?.error ?? "ok"}/${authorized.json?.error ?? "ok"}/${openEarly.json?.error}/${badMime.json?.error}`
    );
  }

  section(
    "8s. Movimientos de inventario (H34): el stock cambia solo por movimientos, con su costo (solo local)"
  );
  if (!IS_LOCAL || !CAN_TOUCH_SHARED || !inv) {
    console.log("  (omitido: toca el stock real; usa el Supabase local)");
  } else {
    const movesOf = async (token, extra = "") =>
      await rest(
        "GET",
        `inventory_movements?inventory_item_id=eq.${inv.id}&select=id,kind,quantity,unit_cost,balance_after${extra}&order=id.desc`,
        token ? { token } : {}
      );
    const anonMoves = await movesOf(undefined);
    const clientMoves = client ? await movesOf(client.token) : null;
    const clientAdjust = client
      ? await rpc(
          "adjust_stock",
          { p: { id: inv.id, quantity: 1, reason: "x" } },
          client.token
        )
      : null;
    check(
      "H34: anon no lee los movimientos; un cliente no ve ninguno ni ajusta el stock",
      anonMoves.status >= 400 &&
        (!client ||
          ((clientMoves.json ?? []).length === 0 &&
            clientAdjust.json?.error === "forbidden")),
      `${anonMoves.status}/${clientMoves?.json?.length}/${clientAdjust?.json?.error}`
    );
    const directPatch = await rest("PATCH", `inventory_items?id=eq.${inv.id}`, {
      token: admin.token,
      body: { quantity: 123 },
    });
    const before = Number(
      (
        await rest("GET", `inventory_items?id=eq.${inv.id}&select=quantity`, {
          token: admin.token,
        })
      ).json?.[0]?.quantity
    );
    const adjusted = await rpc(
      "adjust_stock",
      { p: { id: inv.id, quantity: before + 2, reason: `${TAG} conteo` } },
      admin.token
    );
    const waste = await rpc(
      "adjust_stock",
      { p: { id: inv.id, kind: "merma", quantity: 1, reason: `${TAG} se dañó` } },
      admin.token
    );
    const wasteNoReason = await rpc(
      "adjust_stock",
      { p: { id: inv.id, kind: "merma", quantity: 1 } },
      admin.token
    );
    const latest = (await movesOf(admin.token)).json ?? [];
    check(
      "H34: el UPDATE directo de la cantidad se rechaza; el ajuste y la merma (con motivo) quedan como movimientos",
      directPatch.status >= 400 &&
        adjusted.json?.ok === true &&
        waste.json?.ok === true &&
        wasteNoReason.json?.error === "invalid_input" &&
        latest[0]?.kind === "merma" &&
        Number(latest[0]?.quantity) === -1 &&
        latest[1]?.kind === "ajuste" &&
        Number(latest[1]?.quantity) === 2,
      `${directPatch.status}/${adjusted.json?.error ?? "ok"}/${waste.json?.error ?? "ok"}/${wasteNoReason.json?.error}/${JSON.stringify(latest.slice(0, 2))}`
    );
    const sum = (latest ?? []).reduce((s, m) => s + Number(m.quantity), 0);
    // PostgREST devuelve como mucho max_rows filas (supabase/config.toml): en una
    // base que dura, los artículos de prueba juntan miles de movimientos y la suma
    // de una página no es el saldo. Entonces vale el saldo que dejó el último
    // movimiento (balance_after, lo calcula la base al anotarlo).
    const fullList = (latest ?? []).length < POSTGREST_MAX_ROWS;
    const now = Number(
      (
        await rest("GET", `inventory_items?id=eq.${inv.id}&select=quantity`, {
          token: admin.token,
        })
      ).json?.[0]?.quantity
    );
    const listed = await rpc(
      "inventory_movements_list",
      { p: { item: inv.id, kind: "merma" } },
      admin.token
    );
    const valuation = await rpc("inventory_valuation", {}, admin.token);
    check(
      "H34: el saldo es la suma de los movimientos; la lista filtra por tipo y el inventario valorado responde",
      (fullList ? Math.abs(sum - now) < 0.0005 : true) &&
        Math.abs(Number(latest[0]?.balance_after) - now) < 0.0005 &&
        listed.json?.ok === true &&
        (listed.json.data ?? []).every((m) => m.kind === "merma") &&
        (listed.json.data ?? []).some((m) => m.reason === `${TAG} se dañó`) &&
        valuation.json?.ok === true &&
        typeof valuation.json.total === "number",
      `saldo=${now} suma=${fullList ? sum : "(lista parcial)"} último=${latest[0]?.balance_after} lista=${listed.json?.data?.length} valor=${valuation.json?.total}`
    );
    const sales = (latest ?? []).filter((m) => m.kind === "venta");
    check(
      "H34: los pedidos de la sección 6 dejaron sus ventas como movimientos (al costo promedio)",
      sales.length >= 1 && sales.every((m) => Number(m.quantity) < 0),
      `ventas=${sales.length}`
    );
    await rpc(
      "adjust_stock",
      { p: { id: inv.id, quantity: before, reason: `${TAG} vuelve` } },
      admin.token
    );
  }

  section("8t. Finanzas avanzadas (H35): quién lee qué y el presupuesto del mes");
  {
    const hoyFin = new Intl.DateTimeFormat("en-CA", {
      timeZone: "America/Guayaquil",
      year: "numeric",
      month: "2-digit",
      day: "2-digit",
    }).format(new Date());
    const mesFin = `${hoyFin.slice(0, 7)}-01`;
    const budgetsAnon = await rest("GET", "finance_budgets?select=id&limit=1");
    const budgetsClient = client
      ? await rest("GET", "finance_budgets?select=id&limit=1", { token: client.token })
      : null;
    const pnlClient = client
      ? await rpc("finance_pnl", { p_from: mesFin, p_to: hoyFin }, client.token)
      : null;
    check(
      "H35: anon no lee los presupuestos; un cliente no ve ninguno ni lee el estado de resultados",
      budgetsAnon.status >= 400 &&
        (!client ||
          ((budgetsClient.json ?? []).length === 0 &&
            pnlClient.json?.error === "forbidden")),
      `${budgetsAnon.status}/${budgetsClient?.json?.length}/${pnlClient?.json?.error}`
    );
    // D113 (B13): el presupuesto de ventas del mes es del dueño en una base que
    // dura (quedaba el «VERIF … prueba» en vez del suyo): el de antes vuelve.
    // Solo con service_role (local): contra otra base, como antes.
    const budgetService = mintServiceRole();
    const budgetBefore = budgetService
      ? ((
          await rest(
            "GET",
            `finance_budgets?select=id,amount,notes&month=eq.${mesFin}&kind=eq.sales`,
            { token: budgetService }
          )
        ).json?.[0] ?? null)
      : null;
    const saved = await rpc(
      "save_budget",
      { p: { month: mesFin, kind: "sales", amount: 1234.5, notes: `${TAG} prueba` } },
      admin.token
    );
    const report = await rpc("finance_budget_report", { p_month: mesFin }, admin.token);
    const salesLine = (report.json?.lines ?? []).find((l) => l.kind === "sales");
    const pnl = await rpc("finance_pnl", { p_from: mesFin, p_to: hoyFin }, admin.token);
    const month = pnl.json?.months?.[0];
    check(
      "H35: el dueño guarda el presupuesto de ventas del mes y el informe lo compara con lo real del estado de resultados",
      saved.json?.ok === true &&
        report.json?.ok === true &&
        Number(salesLine?.budget) === 1234.5 &&
        pnl.json?.ok === true &&
        Number(salesLine?.actual) === Number(month?.net_sales) &&
        Number(month?.net_sales) === Number((month?.gross_sales - month?.vat).toFixed(2)),
      `${saved.json?.error ?? "ok"}/${report.json?.error ?? "ok"}/${JSON.stringify(salesLine)}`
    );
    if (budgetService) {
      const budgetBack = budgetBefore
        ? await rest("PATCH", `finance_budgets?id=eq.${budgetBefore.id}`, {
            token: budgetService,
            body: { amount: budgetBefore.amount, notes: budgetBefore.notes },
          })
        : await rest(
            "DELETE",
            `finance_budgets?month=eq.${mesFin}&kind=eq.sales&notes=eq.${encodeURIComponent(`${TAG} prueba`)}`,
            { token: budgetService }
          );
      check(
        "D113: el presupuesto de ventas del mes queda como estaba",
        budgetBack.status >= 200 && budgetBack.status < 300,
        `HTTP ${budgetBack.status}`
      );
    }
    const dishes = await rpc(
      "finance_dish_margin",
      { p_from: mesFin, p_to: hoyFin },
      admin.token
    );
    const cash = await rpc(
      "finance_cashflow",
      { p_from: mesFin, p_to: hoyFin },
      admin.token
    );
    const proj = await rpc("finance_projection", { p_month: mesFin }, admin.token);
    const home = await rpc(
      "finance_household",
      { p_from: mesFin, p_to: hoyFin },
      admin.token
    );
    check(
      "H35: margen por plato, flujo de caja, proyección y hogar responden para el dueño con la forma esperada",
      dishes.json?.ok === true &&
        Array.isArray(dishes.json.data) &&
        cash.json?.ok === true &&
        Array.isArray(cash.json.data) &&
        typeof cash.json.projected_30 === "number" &&
        proj.json?.ok === true &&
        typeof proj.json.projected === "number" &&
        home.json?.ok === true &&
        Array.isArray(home.json.months),
      `${dishes.json?.error ?? "ok"}/${cash.json?.error ?? "ok"}/${proj.json?.error ?? "ok"}/${home.json?.error ?? "ok"}`
    );
    const tooLong = await rpc(
      "finance_pnl",
      { p_from: "2024-01-01", p_to: "2026-12-31" },
      admin.token
    );
    check(
      "H35: el estado de resultados rechaza más de 13 meses",
      tooLong.json?.error === "invalid_input",
      JSON.stringify(tooLong.json)
    );
  }

  section(
    "8u. Personalización por ingredientes (H28): la carta pública lee los ingredientes; los cambios solo con el módulo"
  );
  {
    const compsAnon = await rest("GET", "menu_item_components?select=id&limit=1");
    const compsWrite = await rest("POST", "menu_item_components", {
      body: { menu_item_id: rack.id, name: "Intruso" },
    });
    const modsAnon = await rest("GET", "order_item_modifiers?select=id&limit=1");
    check(
      "H28: anon lee los ingredientes de la carta pero no los escribe ni lee los cambios de los pedidos",
      compsAnon.status === 200 && compsWrite.status >= 400 && modsAnon.status >= 400,
      `${compsAnon.status}/${compsWrite.status}/${modsAnon.status}`
    );
    const switchesH28 =
      (await rpc("get_module_switches", {}, admin.token)).json?.data ?? {};
    const customWas = switchesH28.module_personalizacion === true;
    await rpc(
      "set_module_switch",
      { p_key: "module_personalizacion", p_enabled: false },
      admin.token
    );
    const withMods = await rpc("create_order", {
      p_order: {
        consent_version: CONSENT,
        customer_name: `${TAG} personalizado`,
        order_type: "para_llevar",
      },
      p_items: [
        {
          menu_item_id: rack.id,
          quantity: 1,
          modifiers: [{ component_id: ZERO, action: "remove" }],
        },
      ],
    });
    await rpc(
      "set_module_switch",
      { p_key: "module_personalizacion", p_enabled: customWas },
      admin.token
    );
    check(
      "H28: con el módulo apagado un pedido con cambios de ingredientes se rechaza (invalid_modifier)",
      withMods.json?.ok === false && withMods.json?.error === "invalid_modifier",
      JSON.stringify(withMods.json)
    );
  }

  section(
    "8u-bis. Traducción al guardar (fila 2.4): el plato queda pendiente y las traducciones de los ingredientes no se borran (solo local)"
  );
  if (!IS_LOCAL) {
    console.log("  (fuera del Supabase local se omite: crea un plato de prueba)");
  } else {
    // Un plato oculto con TAG, borrado en el finally por su id (B13).
    let trDish = null;
    try {
      const created = await rest(
        "POST",
        "menu_items?select=id,translation_pending,translations_auto",
        {
          token: admin.token,
          prefer: "return=representation",
          body: {
            name: `${TAG} traducción`,
            category: "especialidades",
            price: 1,
            description: "Cordero con piña",
            is_active: false,
            sort_order: 999,
          },
        }
      );
      trDish = created.json?.[0]?.id ?? null;
      check(
        "2.4: un plato nuevo con descripción nace «traducción pendiente» (lo marca la base) y sin marcas del traductor",
        created.status === 201 &&
          created.json?.[0]?.translation_pending === true &&
          JSON.stringify(created.json?.[0]?.translations_auto) === "{}",
        `HTTP ${created.status} ${JSON.stringify(created.json)}`
      );
      if (trDish) {
        const patch = (body) =>
          rest("PATCH", `menu_items?id=eq.${trDish}&select=translation_pending`, {
            token: admin.token,
            prefer: "return=representation",
            body,
          });
        // Como el traductor del panel: traducciones y marcas, sin tocar el español.
        const cleared = await patch({
          translations: { en: { description: "Lamb with pineapple" } },
          translations_auto: { en: { description: "0a1b2c3d" } },
          translation_pending: false,
        });
        const changed = await patch({
          description: "Cordero asado con piña",
          translation_pending: false,
        });
        const badMarks = await patch({ translations_auto: { en: "x" } });
        check(
          "2.4: desmarcar sin tocar el español queda; un español nuevo lo vuelve a marcar aunque el cliente mande false; translations_auto con forma mala se rechaza",
          cleared.json?.[0]?.translation_pending === false &&
            changed.json?.[0]?.translation_pending === true &&
            badMarks.status >= 400,
          `${cleared.status}/${JSON.stringify(cleared.json)} · ${changed.status}/${JSON.stringify(changed.json)} · ${badMarks.status}`
        );
        // Revisión TR-12: la condición de versión con el updated_at tal como lo
        // devuelve la API (formato y zona). Si no sirviera de filtro, todo
        // guardado del traductor sería «conflict» y nadie lo notaría.
        const read = await rest("GET", `menu_items?id=eq.${trDish}&select=updated_at`, {
          token: admin.token,
        });
        const seen = read.json?.[0]?.updated_at ?? "";
        const guarded = () =>
          rest(
            "PATCH",
            `menu_items?id=eq.${trDish}&updated_at=eq.${encodeURIComponent(seen)}&select=id`,
            {
              token: admin.token,
              prefer: "return=representation",
              body: { translations: { en: { description: "Roast lamb" } } },
            }
          );
        const withSeen = await guarded();
        const withOld = await guarded();
        check(
          "2.4 (TR-12): guardar con el updated_at que devolvió la API escribe una fila; con esa misma versión ya vieja, ninguna",
          !!seen &&
            withSeen.status === 200 &&
            withSeen.json?.length === 1 &&
            withOld.status === 200 &&
            withOld.json?.length === 0,
          `${seen} · ${withSeen.status}/${JSON.stringify(withSeen.json)} · ${withOld.status}/${JSON.stringify(withOld.json)}`
        );
        const first = await rpc(
          "save_menu_item_components",
          {
            p: {
              menu_item_id: trDish,
              components: [
                { name: "Lechuga", translations: { en: { name: "Lettuce" } } },
                {
                  name: "Huevo",
                  default_included: false,
                  addable: true,
                  translations: { en: { name: "Egg" } },
                },
              ],
            },
          },
          admin.token
        );
        const ids = first.json?.ids ?? [];
        // Como el editor del plato: con ids y sin traducciones; el huevo cambia de nombre.
        const second = await rpc(
          "save_menu_item_components",
          {
            p: {
              menu_item_id: trDish,
              components: [
                { id: ids[0], name: "Lechuga", extra_price: 0.25 },
                {
                  id: ids[1],
                  name: "Huevo frito",
                  default_included: false,
                  addable: true,
                },
              ],
            },
          },
          admin.token
        );
        const comps = await rest(
          "GET",
          `menu_item_components?menu_item_id=eq.${trDish}&select=name,translations&order=sort_order`,
          { token: admin.token }
        );
        const byName = Object.fromEntries(
          (comps.json ?? []).map((c) => [c.name, c.translations])
        );
        check(
          "2.4: guardar los ingredientes sin traducciones conserva las de los que no cambiaron (Lechuga → Lettuce) y quita las del que cambió de nombre",
          first.json?.ok === true &&
            second.json?.ok === true &&
            byName["Lechuga"]?.en?.name === "Lettuce" &&
            JSON.stringify(byName["Huevo frito"]) === "{}",
          `${first.json?.error ?? "ok"}/${second.json?.error ?? "ok"} · ${JSON.stringify(byName)}`
        );
        const badFlag = await rpc(
          "save_menu_item_components",
          {
            p: {
              menu_item_id: trDish,
              components: [{ id: ids[0], name: "Lechuga", removable: "x" }],
            },
          },
          admin.token
        );
        check(
          "2.4: una casilla que no es booleana se rechaza con invalid_input antes del ::boolean (no un error 500)",
          badFlag.status === 200 && badFlag.json?.error === "invalid_input",
          `HTTP ${badFlag.status} ${JSON.stringify(badFlag.json)}`
        );
      }
    } finally {
      if (trDish)
        await rest("DELETE", `menu_items?id=eq.${trDish}`, { token: mintServiceRole() });
    }
  }

  section(
    "8u-bis2. La cola de traducción (B7.1): crear un plato por REST lo encola, translation_apply lo traduce y lo desmarca (solo local)"
  );
  const queueSvc = mintServiceRole();
  if (!IS_LOCAL || !queueSvc) {
    console.log(
      "  (fuera del Supabase local o sin SUPABASE_JWT_SECRET se omite: enciende la IA y crea un plato)"
    );
  } else {
    // La cola no se lee por la API; la prueba la mira con service_role, como
    // la Edge Function translate. Lo que se encole (también lo del resto de
    // la carta al encender la IA) se borra en el finally, con el plato, y el
    // motor vuelve a como estaba.
    const since = new Date(Date.now() - 5000).toISOString();
    const engineBefore = await rest(
      "GET",
      "app_settings?key=eq.translation_engine&select=value",
      {
        token: admin.token,
      }
    );
    let qDish = null;
    try {
      const anonRead = await rest("GET", "translation_jobs?select=id&limit=1", {});
      const on = await rpc(
        "set_app_setting",
        { p_key: "translation_engine", p_value: "ai" },
        admin.token
      );
      await rest("PATCH", "translation_jobs?status=eq.pending", {
        token: queueSvc,
        body: { status: "skipped" },
      });
      const created = await rest("POST", "menu_items?select=id,translation_pending", {
        token: admin.token,
        prefer: "return=representation",
        body: {
          name: `${TAG} cola`,
          category: "especialidades",
          price: 1,
          description: "Seco de chivo",
          is_active: false,
          sort_order: 999,
        },
      });
      qDish = created.json?.[0]?.id ?? null;
      const jobs = qDish
        ? await rest(
            "GET",
            `translation_jobs?entity_id=eq.${qDish}&select=id,field,status,source_text`,
            { token: queueSvc }
          )
        : { json: [] };
      check(
        "B7.1: la cola no se lee sin service_role; con la IA encendida un plato nuevo por REST deja un trabajo por su descripción y queda pendiente",
        anonRead.status >= 400 &&
          on.json?.ok === true &&
          created.json?.[0]?.translation_pending === true &&
          jobs.json?.length === 1 &&
          jobs.json[0].field === "description" &&
          jobs.json[0].status === "pending",
        `anon ${anonRead.status} · ${JSON.stringify(on.json)} · ${JSON.stringify(created.json)} · ${JSON.stringify(jobs.json)}`
      );
      const claimed = await rpc("translation_jobs_claim", { p_limit: 40 }, queueSvc);
      const mine = (claimed.json?.jobs ?? []).find((j) => j.id === jobs.json?.[0]?.id);
      const applied = mine
        ? await rpc(
            "translation_apply",
            {
              p: {
                items: [
                  {
                    job_id: mine.id,
                    source_lang: "es",
                    translations: {
                      en: "Goat stew",
                      fr: "Ragoût de chèvre",
                      it: "Stufato di capra",
                      de: "Ziegeneintopf",
                      pt: "Ensopado de cabrito",
                      zh: "炖山羊肉",
                    },
                  },
                ],
              },
            },
            queueSvc
          )
        : { json: null };
      const after = qDish
        ? await rest(
            "GET",
            `menu_items?id=eq.${qDish}&select=translation_pending,translations,translations_auto`,
            { token: admin.token }
          )
        : { json: [] };
      const row = after.json?.[0];
      check(
        "B7.1: translation_apply (service_role) escribe los seis idiomas con la huella del español del panel y deja el plato sin pendiente",
        mine?.dish === `${TAG} cola` &&
          applied.json?.done === 1 &&
          row?.translation_pending === false &&
          row?.translations?.en?.description === "Goat stew" &&
          row?.translations?.zh?.description === "炖山羊肉" &&
          row?.translations_auto?.fr?.description === sourceFingerprint("Seco de chivo"),
        `${JSON.stringify(mine)} · ${JSON.stringify(applied.json)} · ${JSON.stringify(row)}`
      );
      const ownerClaim = await rpc("translation_jobs_claim", { p_limit: 1 }, admin.token);
      check(
        "B7.1: ni el dueño toma trabajos de la cola por la API (solo service_role)",
        ownerClaim.status >= 400,
        `HTTP ${ownerClaim.status} ${JSON.stringify(ownerClaim.json)}`
      );
    } finally {
      await rpc(
        "set_app_setting",
        { p_key: "translation_engine", p_value: "browser_free" },
        admin.token
      );
      await rest(
        "DELETE",
        `translation_jobs?created_at=gte.${encodeURIComponent(since)}`,
        {
          token: queueSvc,
        }
      );
      if (qDish) await rest("DELETE", `menu_items?id=eq.${qDish}`, { token: queueSvc });
      const previous = engineBefore.json?.[0]?.value;
      if (previous === "ai")
        await rpc(
          "set_app_setting",
          { p_key: "translation_engine", p_value: "ai" },
          admin.token
        );
      // D55: app_settings no se escribe por la API, tampoco el dueño.
      else if (previous === undefined)
        await rest("DELETE", "app_settings?key=eq.translation_engine", {
          token: queueSvc,
        });
    }
  }

  section(
    "8u-ter. Alérgenos de un plato (F-54): solo con su función, de una vez y con su registro (solo local)"
  );
  if (!IS_LOCAL) {
    console.log("  (fuera del Supabase local se omite: crea un plato de prueba)");
  } else {
    // Un plato oculto con TAG, borrado en el finally por su id (B13).
    let algDish = null;
    try {
      const created = await rest("POST", "menu_items?select=id", {
        token: admin.token,
        prefer: "return=representation",
        body: {
          name: `${TAG} alérgenos`,
          category: "especialidades",
          price: 1,
          is_active: false,
          sort_order: 999,
        },
      });
      algDish = created.json?.[0]?.id ?? null;
      check(
        "F-54: el plato de prueba se crea",
        Boolean(algDish),
        `HTTP ${created.status} ${JSON.stringify(created.json)}`
      );
      if (algDish) {
        const direct = await rest("POST", "menu_item_allergens", {
          token: admin.token,
          body: { menu_item_id: algDish, allergen: "gluten" },
        });
        check(
          "F-54: ni el dueño escribe los alérgenos directo por REST (solo con save_menu_item_allergens)",
          direct.status === 401 || direct.status === 403,
          `HTTP ${direct.status} ${JSON.stringify(direct.json)}`
        );
        const saved = await rpc(
          "save_menu_item_allergens",
          { p_menu_item_id: algDish, p_allergens: ["huevo", "gluten", "huevo"] },
          admin.token
        );
        const bad = await rpc(
          "save_menu_item_allergens",
          { p_menu_item_id: algDish, p_allergens: ["gluten", "kriptonita"] },
          admin.token
        );
        const read = await rest(
          "GET",
          `menu_item_allergens?menu_item_id=eq.${algDish}&select=allergen&order=allergen`
        );
        check(
          "F-54: la función guarda los alérgenos de una vez y sin repetir; uno que no existe se rechaza sin borrar los de antes; la carta los lee",
          saved.json?.ok === true &&
            saved.json?.count === 2 &&
            bad.json?.error === "invalid_input" &&
            JSON.stringify((read.json ?? []).map((r) => r.allergen)) ===
              JSON.stringify(["gluten", "huevo"]),
          `${JSON.stringify(saved.json)} ${JSON.stringify(bad.json)} ${JSON.stringify(read.json)}`
        );
        const log = await rest(
          "GET",
          `audit_log?action=eq.menu_items.allergens_saved&target_id=eq.${algDish}&select=detail`,
          { token: admin.token }
        );
        check(
          "F-54: la bitácora guarda el antes y el después de los alérgenos",
          log.json?.length === 1 &&
            JSON.stringify(log.json[0].detail?.before) === "[]" &&
            JSON.stringify(log.json[0].detail?.after) ===
              JSON.stringify(["gluten", "huevo"]),
          JSON.stringify(log.json)
        );
      }
    } finally {
      if (algDish)
        await rest("DELETE", `menu_items?id=eq.${algDish}`, { token: mintServiceRole() });
    }
  }

  section(
    "8u-quater. Platos de ciertos días (D126): por la API el público no pide uno fuera de su día (solo local)"
  );
  if (!IS_LOCAL) {
    console.log("  (fuera del Supabase local se omite: crea un plato de prueba)");
  } else {
    // Un plato con TAG que se vende todos los días menos hoy (en Quito),
    // borrado en el finally por su id (B13).
    let dayDish = null;
    try {
      const short = new Date().toLocaleDateString("en-US", {
        timeZone: "America/Guayaquil",
        weekday: "short",
      });
      const today = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"].indexOf(short);
      const others = [0, 1, 2, 3, 4, 5, 6].filter((d) => d !== today);
      const created = await rest("POST", "menu_items?select=id", {
        token: admin.token,
        prefer: "return=representation",
        body: {
          name: `${TAG} días`,
          category: "especialidades",
          price: 3,
          is_active: true,
          sort_order: 999,
          available_weekdays: others,
        },
      });
      dayDish = created.json?.[0]?.id ?? null;
      check(
        "D126: el plato de ciertos días se crea con sus días",
        Boolean(dayDish),
        `HTTP ${created.status} ${JSON.stringify(created.json)}`
      );
      if (dayDish) {
        const read = await rest(
          "GET",
          `menu_items?select=available_weekdays&id=eq.${dayDish}`
        );
        check(
          "D126: la web (anon) lee los días del plato",
          JSON.stringify(read.json?.[0]?.available_weekdays) === JSON.stringify(others),
          JSON.stringify(read.json)
        );
        const r = await rpc("create_order", {
          p_order: {
            consent_version: CONSENT,
            customer_name: TAG,
            order_type: "para_llevar",
            ...(await transfer()),
          },
          p_items: [{ menu_item_id: dayDish, quantity: 1 }],
        });
        check(
          "D126: por la API, el público no pide un plato fuera de su día (item_not_on_day)",
          r.json?.error === "item_not_on_day" &&
            /solo se vende/.test(r.json?.message ?? ""),
          JSON.stringify(r.json)
        );
        const bad = await rest("PATCH", `menu_items?id=eq.${dayDish}`, {
          token: admin.token,
          body: { available_weekdays: [7] },
        });
        check(
          "D126: un día que no existe (7) no se guarda",
          bad.status >= 400,
          `HTTP ${bad.status}`
        );
      }
    } finally {
      if (dayDish)
        await rest("DELETE", `menu_items?id=eq.${dayDish}`, { token: mintServiceRole() });
    }
  }

  section(
    "8v. Visor 3D (H29): la carta lee los modelos; solo el dueño los guarda, con la ruta del bucket"
  );
  {
    const modelsAnon = await rest("GET", "menu_item_models?select=id&limit=1");
    const modelsWrite = await rest("POST", "menu_item_models", {
      body: { menu_item_id: rack.id, path: "modelos/x.glb", size_kb: 1 },
    });
    const badPath = await rpc(
      "save_menu_item_model",
      { p: { menu_item_id: rack.id, path: "../otro.glb", size_kb: 10 } },
      admin.token
    );
    const tooBig = await rpc(
      "save_menu_item_model",
      { p: { menu_item_id: rack.id, path: `modelos/${ZERO}.glb`, size_kb: 9999 } },
      admin.token
    );
    const noModel = await rpc(
      "delete_menu_item_model",
      { p: { menu_item_id: rack.id } },
      admin.token
    );
    check(
      "H29: anon lee menu_item_models y no escribe; una ruta fuera de modelos/<uuid>.glb o más de 1,5 MB se rechaza; quitar sin modelo da not_found",
      modelsAnon.status === 200 &&
        modelsWrite.status >= 400 &&
        badPath.json?.error === "invalid_input" &&
        tooBig.json?.error === "invalid_input" &&
        noModel.json?.error === "not_found",
      `${modelsAnon.status}/${modelsWrite.status}/${badPath.json?.error}/${tooBig.json?.error}/${noModel.json?.error}`
    );
    const bucket = await rest("GET", "storage/v1/bucket/menu-models");
    check(
      "H29: el bucket menu-models es público, de 1,5 MB y solo GLB",
      bucket.status >= 400 || bucket.json?.public === true,
      `HTTP ${bucket.status}`
    );
  }

  section(
    "8w. IA semanal (H23b): el lote entra como service_role; cupo de variantes; correo de aviso validado"
  );
  {
    const monday = "2024-01-01";
    const weekAnon = await rpc("ai_week_input", { p_week_start: monday });
    const weekAdmin = await rpc("ai_week_input", { p_week_start: monday }, admin.token);
    const ctxAdmin = await rpc(
      "ai_proposal_context",
      { p_proposal_id: ZERO },
      admin.token
    );
    check(
      "H23b: ai_week_input y ai_proposal_context no son de anon ni del dueño por la API (solo service_role)",
      weekAnon.status >= 400 && weekAdmin.status >= 400 && ctxAdmin.status >= 400,
      `${weekAnon.status}/${weekAdmin.status}/${ctxAdmin.status}`
    );
    const badMail = await rpc(
      "set_app_setting",
      { p_key: "ai_notify_email", p_value: "nope" },
      admin.token
    );
    const goodMail = await rpc(
      "set_app_setting",
      { p_key: "ai_notify_email", p_value: "equipo@ejemplo.com" },
      admin.token
    );
    const clearMail = await rpc(
      "set_app_setting",
      { p_key: "ai_notify_email", p_value: "" },
      admin.token
    );
    check(
      "H23b: ai_notify_email acepta un correo válido o vacío y rechaza otra cosa",
      badMail.json?.ok === false &&
        goodMail.json?.ok === true &&
        clearMail.json?.ok === true,
      `${badMail.json?.error}/${goodMail.json?.ok}/${clearMail.json?.ok}`
    );
    const jwtSecretAi = env("SUPABASE_JWT_SECRET");
    if (!IS_LOCAL || !jwtSecretAi) {
      console.log(
        "  (service_role omitido: hace falta SUPABASE_JWT_SECRET y el Supabase local)"
      );
    } else {
      // Un token de service_role firmado con el secreto local (como en §8q):
      // es lo que usa la Edge Function ai-weekly.
      const b64 = (o) => Buffer.from(JSON.stringify(o)).toString("base64url");
      const now = Math.floor(Date.now() / 1000);
      const head = b64({ alg: "HS256", typ: "JWT" });
      const body = b64({
        role: "service_role",
        iss: "supabase-demo",
        iat: now,
        exp: now + 600,
      });
      const service = `${head}.${body}.${createHmac("sha256", jwtSecretAi).update(`${head}.${body}`).digest("base64url")}`;
      const input = await rpc("ai_week_input", { p_week_start: monday }, service);
      const saved = await rpc(
        "ai_save_week",
        {
          p: {
            week_start: monday,
            status: "fallido",
            summary_3_lines: "(prueba §8w)",
            evidence: [],
            proposals: [{ title: "Original §8w", effort: "bajo", rubric_score: 70 }],
            purchases: [],
          },
        },
        service
      );
      const briefId = saved.json?.brief_id;
      const original = await rest(
        "GET",
        `marketing_proposals?brief_id=eq.${briefId}&select=id`,
        {
          token: service,
        }
      );
      const originalId = original.json?.[0]?.id;
      const variants = [];
      for (let i = 0; i < 4; i++) {
        variants.push(
          await rpc(
            "ai_add_proposal",
            {
              p: {
                brief_id: briefId,
                variant_of: originalId,
                proposal: {
                  title: `Variante ${i} §8w`,
                  effort: "bajo",
                  rubric_score: 60,
                },
              },
            },
            service
          )
        );
      }
      const after = await rpc("ai_week_input", { p_week_start: monday }, service);
      check(
        "H23b: service_role lee la semana (tope, gasto, cupos) y guarda el lote; la cuarta variante choca con el cupo semanal",
        input.json?.ok === true &&
          input.json?.quotas?.variants_per_week === 3 &&
          saved.json?.ok === true &&
          variants.slice(0, 3).every((v) => v.json?.ok === true) &&
          variants[3].json?.error === "quota" &&
          after.json?.variants_used === 3 &&
          after.json?.existing?.status === "fallido",
        `${input.json?.ok}/${saved.json?.ok}/${variants.map((v) => v.json?.error ?? "ok").join(",")}/${after.json?.variants_used}`
      );
      const wrongDay = await rpc(
        "ai_week_input",
        { p_week_start: "2024-01-02" },
        service
      );
      check(
        "H23b: la semana tiene que empezar un lunes",
        wrongDay.json?.error === "invalid_input",
        String(wrongDay.json?.error)
      );
      // B8.2: el dueño edita por la API y la edición deja su versión (la 1 es
      // de la IA); las versiones las lee solo él y nadie las escribe por la API.
      const edited = await rpc(
        "ai_edit_proposal",
        { p_id: originalId, p: { title: "Original §8w editada", version: 1 } },
        admin.token
      );
      const versions = await rest(
        "GET",
        `proposal_versions?proposal_id=eq.${originalId}&kind=eq.proposal&select=version,author,content&order=version`,
        { token: admin.token }
      );
      const versionsAnon = await rest(
        "GET",
        `proposal_versions?proposal_id=eq.${originalId}&select=version`
      );
      const versionWrite = await rest("POST", "proposal_versions", {
        token: admin.token,
        body: {
          proposal_id: originalId,
          kind: "proposal",
          version: 9,
          content: {},
          author: "equipo",
        },
      });
      check(
        "B8.2: editar deja su versión (1 de la IA, 2 del equipo); anon no lee las versiones y ni el dueño las escribe por la API",
        edited.json?.ok === true &&
          edited.json?.version === 2 &&
          versions.json?.length === 2 &&
          versions.json?.[0]?.author === "ia" &&
          versions.json?.[1]?.author === "equipo" &&
          versions.json?.[1]?.content?.title === "Original §8w editada" &&
          versionsAnon.status >= 400 &&
          versionWrite.status >= 400,
        `${edited.json?.error ?? edited.json?.version}/${versions.json?.length}/${versionsAnon.status}/${versionWrite.status}`
      );
      // B8.6: una imagen se pide solo de una propuesta elegida (esta sigue
      // «propuesta»), y anon ni llega a la función.
      const mediaArgs = { p_proposal_id: originalId, p_kind: "imagen", p_scene_index: 0 };
      const mediaAsk = await rpc("ai_request_media", mediaArgs, admin.token);
      const mediaAnon = await rpc("ai_request_media", mediaArgs);
      check(
        "B8.6: pedir una imagen de una propuesta no elegida no entra; anon no la pide",
        mediaAsk.json?.error === "invalid_state" && mediaAnon.status >= 400,
        `${mediaAsk.json?.error}/${mediaAnon.status}`
      );
      // El ciclo del gasto por la API con la sesión del dueño (revisión del
      // 2026-10-15, PD-07): el estado, una reserva con un monto real de 8
      // decimales (el peor caso del respaldo con escritura de caché) y la
      // parte de su crítico (followup_usd), y su cierre con uno de 7 (lectura
      // de caché), todos hacia arriba a 4; al cerrar se suelta la parte del
      // crítico; una reserva se cierra una sola vez. Las filas de prueba se
      // borran después.
      const AI_STEP = "prueba_8w";
      const budgetBefore = await rpc("ai_budget_status", {}, admin.token);
      const spentBefore = Number(budgetBefore.json?.spent);
      const hold = await rpc(
        "ai_reserve",
        {
          p: {
            week_start: monday,
            step: AI_STEP,
            model: "claude-opus-5",
            usd: 0.2562625,
            followup_usd: 0.2300001,
          },
        },
        admin.token
      );
      const holdId = hold.json?.id;
      const closeWith = (p, token = admin.token) =>
        rpc("ai_log_run", { p: { week_start: monday, step: AI_STEP, ...p } }, token);
      // IA-TOPE-01 (fila 1.8): la reserva es de la sesión que la abrió; ni
      // service_role (la Edge Function) ni otra sesión del mismo dueño (npm
      // run ai:week u otra pestaña: el mismo usuario con otro session_id) la
      // cierran, y sigue a su peor caso.
      const zeroClose = {
        input_tokens: 0,
        output_tokens: 0,
        cost_usd: 0,
        reservation_id: holdId,
      };
      const foreignClose = holdId ? await closeWith(zeroClose, service) : { json: null };
      const otherSession = holdId ? await login(ADMIN.email, ADMIN.password) : null;
      const sameUserClose = otherSession
        ? await closeWith(zeroClose, otherSession.token)
        : { json: null };
      // La segunda sesión se cierra (solo esa: scope=local).
      if (otherSession)
        await api("POST", "/auth/v1/logout?scope=local", { token: otherSession.token });
      const stillOpen = holdId
        ? (
            await rest(
              "GET",
              `ai_runs?id=eq.${holdId}&select=status,cost_usd,reserved_by`,
              { token: admin.token }
            )
          ).json?.[0]
        : null;
      const closed = holdId
        ? await closeWith({
            model: "claude-opus-5",
            input_tokens: 5302,
            output_tokens: 2000,
            cost_usd: 0.0437204,
            status: "ok",
            duration_ms: 1000,
            reservation_id: holdId,
          })
        : { json: null };
      const twice = holdId
        ? await closeWith({
            input_tokens: 0,
            output_tokens: 0,
            cost_usd: 0,
            reservation_id: holdId,
          })
        : { json: null };
      const closedRow = holdId
        ? (
            await rest(
              "GET",
              `ai_runs?id=eq.${holdId}&select=cost_usd,followup_usd,status,reserved_by`,
              { token: admin.token }
            )
          ).json?.[0]
        : null;
      const near = (a, b) => Math.abs(Number(a) - b) < 1e-9;
      check(
        "Arreglo de la IA: por la API, el dueño reserva 0.2562625 más 0.2300001 del crítico (quedan 0.2563 y 0.2301) y la cierra con 0.0437204 (queda 0.0438, sin la parte del crítico), una sola vez",
        budgetBefore.json?.ok === true &&
          Number.isFinite(spentBefore) &&
          hold.json?.ok === true &&
          near(hold.json.week_spent, spentBefore + 0.2563 + 0.2301) &&
          closed.json?.ok === true &&
          near(closed.json.week_spent, spentBefore + 0.0438) &&
          near(closedRow?.cost_usd, 0.0438) &&
          near(closedRow?.followup_usd, 0) &&
          closedRow?.status === "ok" &&
          twice.json?.error === "not_found",
        `${JSON.stringify(budgetBefore.json)} / ${JSON.stringify(hold.json)} / ${JSON.stringify(closed.json)} / ${twice.json?.error}`
      );
      // El session_id del token de Supabase Auth (se conserva al refrescarlo).
      const sessionOf = (token) =>
        JSON.parse(Buffer.from(token.split(".")[1], "base64url").toString("utf8"))
          .session_id;
      const adminSession = sessionOf(admin.token);
      check(
        "IA-TOPE-01 (fila 1.8): por la API, ni service_role ni otra sesión del mismo dueño cierran la reserva del dueño (not_found, sigue «reserva» a su peor caso); la sesión que la abrió sí, y la reserva queda a esa sesión",
        foreignClose.json?.error === "not_found" &&
          sameUserClose.json?.error === "not_found" &&
          typeof adminSession === "string" &&
          !!otherSession &&
          sessionOf(otherSession.token) !== adminSession &&
          stillOpen?.status === "reserva" &&
          near(stillOpen?.cost_usd, 0.2563) &&
          stillOpen?.reserved_by === adminSession &&
          closedRow?.reserved_by === adminSession,
        `${JSON.stringify(foreignClose.json)} / ${JSON.stringify(sameUserClose.json)} / ${JSON.stringify(stillOpen)} / ${closedRow?.reserved_by}`
      );
      // Fila 1.8: el tope y lo gastado del mes, el tope mensual validado y la nota del freno.
      const monthCap = Number(budgetBefore.json?.month_cap);
      const MONTHLY_MAX_USD = 6;
      check(
        "Fila 1.8: ai_budget_status trae el tope del mes (de 0 a 6) y lo gastado en el mes",
        Number.isFinite(Number(budgetBefore.json?.month_spent)) &&
          Number(budgetBefore.json?.month_spent) >= 0 &&
          monthCap >= 0 &&
          monthCap <= MONTHLY_MAX_USD,
        JSON.stringify(budgetBefore.json)
      );
      const badMonthly = [];
      for (const value of [6.01, "6", -0.01])
        badMonthly.push(
          await rpc(
            "set_app_setting",
            { p_key: "ai_monthly_budget_usd", p_value: value },
            admin.token
          )
        );
      check(
        "Fila 1.8: el tope mensual se valida en la base: 6,01, un texto y un negativo no entran",
        badMonthly.every(
          (r) =>
            r.json?.error === "invalid_input" &&
            r.json?.message === "El tope mensual de la IA va de 0 a 6 dólares."
        ),
        badMonthly.map((r) => r.json?.error).join(",")
      );
      const braked = await closeWith({
        input_tokens: 0,
        output_tokens: 0,
        cost_usd: 0,
        status: "tope",
        note: "  Se pasaría el tope mensual (prueba §8w).  ",
      });
      const brakedRow = braked.json?.id
        ? (
            await rest("GET", `ai_runs?id=eq.${braked.json.id}&select=note,status`, {
              token: admin.token,
            })
          ).json?.[0]
        : null;
      const longNote = await closeWith({
        input_tokens: 0,
        output_tokens: 0,
        cost_usd: 0,
        status: "tope",
        note: "x".repeat(301),
      });
      check(
        "Fila 1.8: la nota del freno se guarda sin espacios a los lados y una de 301 caracteres no entra",
        braked.json?.ok === true &&
          brakedRow?.note === "Se pasaría el tope mensual (prueba §8w)." &&
          brakedRow?.status === "tope" &&
          Number.isFinite(Number(braked.json?.month_spent)) &&
          longNote.json?.error === "invalid_input",
        `${JSON.stringify(braked.json)} / ${JSON.stringify(brakedRow)} / ${longNote.json?.error}`
      );
      const aiGone = await rest("DELETE", `ai_runs?step=eq.${AI_STEP}`, {
        token: service,
      });
      check(
        "Arreglo de la IA: las corridas de prueba se borran",
        aiGone.status < 300,
        `HTTP ${aiGone.status}`
      );
      // Limpieza: la semana de prueba y sus propuestas (service_role salta RLS).
      const gone = await rest("DELETE", `weekly_briefs?week_start=eq.${monday}`, {
        token: service,
      });
      check(
        "H23b: la semana de prueba se borra",
        gone.status < 300,
        `HTTP ${gone.status}`
      );
    }
  }

  section(
    "8y. Fuentes oficiales (H24): el recolector entra como service_role; la misma URL se actualiza; youtube y meta en Integraciones"
  );
  {
    const targetsAnon = await rpc("collector_targets", { p_platform: "youtube" });
    const targetsAdmin = await rpc(
      "collector_targets",
      { p_platform: "youtube" },
      admin.token
    );
    const upsertAdmin = await rpc("collector_upsert_posts", { p: {} }, admin.token);
    check(
      "H24: collector_targets y collector_upsert_posts no son de anon ni del dueño por la API (solo service_role)",
      targetsAnon.status >= 400 &&
        targetsAdmin.status >= 400 &&
        upsertAdmin.status >= 400,
      `${targetsAnon.status}/${targetsAdmin.status}/${upsertAdmin.status}`
    );
    const jwtSecretSrc = env("SUPABASE_JWT_SECRET");
    if (!IS_LOCAL || !jwtSecretSrc) {
      console.log(
        "  (service_role omitido: hace falta SUPABASE_JWT_SECRET y el Supabase local)"
      );
    } else {
      const b64 = (o) => Buffer.from(JSON.stringify(o)).toString("base64url");
      const now = Math.floor(Date.now() / 1000);
      const head = b64({ alg: "HS256", typ: "JWT" });
      const body = b64({
        role: "service_role",
        iss: "supabase-demo",
        iat: now,
        exp: now + 600,
      });
      const service = `${head}.${body}.${createHmac("sha256", jwtSecretSrc).update(`${head}.${body}`).digest("base64url")}`;
      const handle = `h8x-${Date.now()}`;
      await rest("POST", "competitors", {
        token: admin.token,
        body: { name: "Fuente §8x", platform: "youtube", handle },
      });
      const found = await rest(
        "GET",
        `competitors?handle=eq.${handle}&select=id,source`,
        {
          token: admin.token,
        }
      );
      const compId = found.json?.[0]?.id;
      const targets = await rpc("collector_targets", { p_platform: "youtube" }, service);
      const badPlatform = await rpc(
        "collector_targets",
        { p_platform: "tiktok" },
        service
      );
      const url = `https://www.youtube.com/watch?v=v8x${Date.now()}`;
      const post = (likes) => ({
        competitor_id: compId,
        url,
        post_type: "video_corto",
        published_at: new Date().toISOString(),
        views: 10,
        likes,
        comments: 0,
      });
      const first = await rpc(
        "collector_upsert_posts",
        {
          p: {
            platform: "youtube",
            posts: [
              post(1),
              {
                competitor_id: compId,
                url: "http://inseguro",
                post_type: "foto",
                published_at: "2026-01-01",
              },
            ],
          },
        },
        service
      );
      const second = await rpc(
        "collector_upsert_posts",
        { p: { platform: "youtube", posts: [post(5)] } },
        service
      );
      const run = await rpc(
        "collector_record_run",
        {
          p: {
            platform: "youtube",
            status: "ok",
            competitors: 1,
            fetched: 1,
            inserted: 1,
            updated: 0,
            note: "(prueba §8x)",
          },
        },
        service
      );
      const after = await rest("GET", `competitors?id=eq.${compId}&select=source`, {
        token: admin.token,
      });
      const stored = await rest(
        "GET",
        `competitor_posts?url=eq.${encodeURIComponent(url)}&select=likes`,
        {
          token: admin.token,
        }
      );
      check(
        "H24: service_role lee las cuentas y la ventana, guarda publicaciones (la misma URL se actualiza, lo inválido se salta), anota la corrida y marca la cuenta como api",
        targets.json?.ok === true &&
          targets.json?.limit === 25 &&
          Array.isArray(targets.json?.accounts) &&
          badPlatform.json?.error === "invalid_input" &&
          first.json?.inserted === 1 &&
          first.json?.skipped === 1 &&
          second.json?.updated === 1 &&
          second.json?.inserted === 0 &&
          stored.json?.[0]?.likes === 5 &&
          run.json?.ok === true &&
          after.json?.[0]?.source === "api",
        `${targets.json?.ok}/${badPlatform.json?.error}/${first.json?.inserted}+${first.json?.skipped}/${second.json?.updated}/${stored.json?.[0]?.likes}/${run.json?.ok}/${after.json?.[0]?.source}`
      );
      const keyBad = await rpc(
        "store_integration_secret",
        {
          p_provider: "youtube",
          p_value: "mala",
          p_config: {},
          p_check: { ok: false, note: "" },
          p_actor: null,
        },
        service
      );
      const metaNoId = await rpc(
        "store_integration_secret",
        {
          p_provider: "meta",
          p_value: "b".repeat(40),
          p_config: {},
          p_check: { ok: false, note: "" },
          p_actor: null,
        },
        service
      );
      check(
        "H24: Integraciones valida la clave de YouTube y exige el ID de la cuenta de Instagram para Meta",
        keyBad.json?.error === "invalid_input" &&
          metaNoId.json?.error === "invalid_input",
        `${keyBad.json?.error}/${metaNoId.json?.error}`
      );
      const gone = await rest("DELETE", `competitors?id=eq.${compId}`, {
        token: service,
      });
      const runGone = await rest("DELETE", "source_runs?note=eq.(prueba%20%C2%A78x)", {
        token: service,
      });
      check(
        "H24: la cuenta y la corrida de prueba se borran",
        gone.status < 300 && runGone.status < 300,
        `HTTP ${gone.status}/${runGone.status}`
      );
    }
  }

  section(
    "8z. Órdenes de hoy e historial (2.3): la base hace cumplir orders.history (solo local)"
  );
  if (!IS_LOCAL) {
    console.log(
      "  (omitido: crea cuentas del personal y mueve fechas de pedidos; solo contra el Supabase local)"
    );
  } else {
    const staffTokens = [];
    const created = [];
    let customRole = null;
    let customAssignment = null;
    const newStaff = async (label) => {
      const email = `staff-${label}-${Math.random().toString(16).slice(2, 8)}@ci.test`;
      const r = await api("POST", "/auth/v1/signup", {
        body: {
          email,
          password: "Prueba-Historial-2026!",
          data: { full_name: `${TAG} ${label}`, consent_version: CONSENT },
        },
      });
      const session = { token: r.json?.access_token, uid: r.json?.user?.id };
      if (session.token) staffTokens.push(session.token);
      return session;
    };
    const roles =
      (await rest("GET", "roles?select=id,system_key", { token: admin.token })).json ??
      [];
    const roleOf = (k) => roles.find((r) => r.system_key === k)?.id;
    const mainBranch = ((
      await rest("GET", "branches?select=id&is_default=eq.true", { token: admin.token })
    ).json ?? [])[0];
    // El día de Quito (para Finanzas) y el inicio del día de Órdenes como lo
    // calcula la base (orders_day_start: las 00:00 de Quito, pero el día
    // cambia a las 06:00). Los bordes de abajo salen de ahí, así la prueba
    // pasa a cualquier hora; los de la función, con horas fijas, en
    // verificar-ordenes-historial.sql §1 y aquí abajo.
    const todayKey23 = new Intl.DateTimeFormat("en-CA", {
      timeZone: "America/Guayaquil",
      year: "numeric",
      month: "2-digit",
      day: "2-digit",
    }).format(new Date());
    const dayStartRes = await rpc(
      "orders_day_start",
      { p_at: new Date().toISOString() },
      admin.token
    );
    const todayStart = Date.parse(dayStartRes.json ?? "");
    const afterMidnight = await rpc(
      "orders_day_start",
      { p_at: "2026-10-15T05:10:00Z" },
      admin.token
    );
    check(
      "2.3: el día de Órdenes cambia a las 06:00 de Quito: a las 00:10 todavía empieza ayer (el turno de la noche corrige lo que cerró a las 23:59)",
      Number.isFinite(todayStart) &&
        Date.parse(afterMidnight.json ?? "") === Date.parse("2026-10-14T05:00:00Z"),
      `${dayStartRes.json} / 00:10 → ${afterMidnight.json}`
    );
    const HOUR_MS = 3_600_000;
    const yesterday = new Date(todayStart - 3 * HOUR_MS).toISOString();
    const employee = await newStaff("empleado-23");
    const cashier = await newStaff("caja-23");
    const accountant = await newStaff("conta-23");
    const financeOnly = await newStaff("finanzas-23");
    try {
      const assign = (who, roleId, branch = mainBranch?.id) =>
        rpc(
          "assign_staff_role",
          {
            p: {
              user_id: who.uid,
              role_id: roleId,
              ...(branch ? { branch_id: branch } : {}),
            },
          },
          admin.token
        );
      const assigned = [
        await assign(employee, roleOf("employee")),
        await assign(cashier, roleOf("cashier")),
        await assign(accountant, roleOf("accounting")),
      ];
      // Un rol propio con pedidos y finanzas pero sin historial, en todas las
      // sucursales (finance_pnl pide finance.view en todo el negocio).
      const role = await rpc(
        "save_role",
        {
          p: {
            name: `${TAG} pedidos y finanzas`,
            permissions: ["orders.view", "finance.view"],
          },
        },
        admin.token
      );
      customRole = role.json?.id ?? null;
      const financeAssign = await assign(financeOnly, customRole, null);
      customAssignment = financeAssign.json?.id ?? null;
      const permsE = await rpc("my_permissions", {}, employee.token);
      const permsC = await rpc("my_permissions", {}, cashier.token);
      const permsA = await rpc("my_permissions", {}, accountant.token);
      check(
        "2.3: el permiso orders.history está en el catálogo y lo tiene Contabilidad; Caja y Empleado no",
        assigned.every((r) => r.json?.ok === true) &&
          financeAssign.json?.ok === true &&
          JSON.stringify(permsE.json?.permissions) === JSON.stringify(["orders.view"]) &&
          !permsC.json?.permissions?.includes("orders.history") &&
          permsC.json?.permissions?.includes("payments.confirm") &&
          permsA.json?.permissions?.includes("orders.history"),
        `${assigned.map((r) => r.json?.error ?? "ok").join("/")} / ${JSON.stringify(permsE.json?.permissions)} / conta ${permsA.json?.permissions?.includes("orders.history")}`
      );

      // Los pedidos (el dueño los registra; los de «ayer» se mueven de fecha).
      const order = async (label, extra = {}, items = [normal]) => {
        const r = await rpc(
          "create_order",
          {
            p_order: {
              customer_name: `${TAG} 2.3 ${label}`,
              order_type: "para_llevar",
              payment_method: "transferencia",
              ...extra,
            },
            p_items: items,
          },
          admin.token
        );
        if (r.json?.order_id) created.push(r.json.order_id);
        return r.json?.order_id ?? null;
      };
      // D51 (migración 20261029110000): por la API a un pedido solo se le cambia
      // el estado, también al dueño. Las fechas de la prueba las mueve «a mano»,
      // fuera de la API: service_role con su sub (orders_state_changed_at le deja
      // fijar state_changed_at solo al dueño), como las suites SQL con sus claims.
      const ownerByHand = mintServiceRole(admin.uid);
      const patchAsOwner = (id, body) =>
        rest("PATCH", `orders?id=eq.${id}`, { token: ownerByHand, body });
      const closed = { status: "entregado", payment_status: "pagada" };
      const today = await order("hoy cerrado", closed);
      const openOld = await order("ayer abierto");
      const closedOld = await order("ayer cerrado", closed);
      const atMidnight = await order("hoy a las 00:00", closed);
      const toCharge = await order("ayer por cobrar", { status: "entregado" });
      const toDeliver = await order("ayer en cocina", {
        status: "preparando",
        payment_status: "pagada",
      });
      const toCancel = await order("ayer por cancelar");
      const reservation = await order(
        "reserva que viene",
        {
          order_type: "reserva",
          people_count: 2,
          payment_method: "pendiente",
          reservation_at: new Date(Date.now() + 3 * 24 * HOUR_MS).toISOString(),
        },
        []
      );
      for (const id of [openOld, toCharge, toDeliver, toCancel])
        await patchAsOwner(id, { created_at: yesterday });
      // Un segundo antes de que empiece el día de Órdenes: ayer; en punto: hoy.
      await patchAsOwner(closedOld, {
        created_at: new Date(todayStart - 1000).toISOString(),
      });
      await patchAsOwner(atMidnight, { created_at: new Date(todayStart).toISOString() });
      // La reserva, cancelada y de ayer: la ve solo por ser una reserva que viene.
      // Cancelarla la marca como cambiada hoy; el dueño corrige esa hora a mano
      // (fuera de la API: por la API, desde D51, su PATCH da 403).
      await rpc(
        "cancel_order",
        { p: { order_id: reservation, reason_code: "customer_request" } },
        admin.token
      );
      const ownerApiTime = await rest("PATCH", `orders?id=eq.${reservation}`, {
        token: admin.token,
        body: { state_changed_at: yesterday },
      });
      const ownerSetsTime = await patchAsOwner(reservation, {
        created_at: yesterday,
        state_changed_at: yesterday,
      });
      const ids = [
        today,
        openOld,
        closedOld,
        atMidnight,
        toCharge,
        toDeliver,
        toCancel,
        reservation,
      ];
      const idList = ids.join(",");
      const field =
        (
          await rest(
            "GET",
            `orders?id=in.(${idList})&select=id,order_visible_without_history,state_changed_at`,
            { token: admin.token }
          )
        ).json ?? [];
      const rule = Object.fromEntries(
        field.map((r) => [r.id, r.order_visible_without_history])
      );
      const reservationRow = field.find((r) => r.id === reservation);
      check(
        "2.3: la regla de la base (columna calculada): hoy desde que empieza el día de Órdenes, lo abierto de ayer y la reserva que viene sí; lo cerrado de ayer no",
        ids.every(Boolean) &&
          rule[today] === true &&
          rule[openOld] === true &&
          rule[atMidnight] === true &&
          rule[reservation] === true &&
          rule[toCharge] === true &&
          rule[closedOld] === false &&
          ownerApiTime.status === 403 &&
          ownerSetsTime.status < 300 &&
          Date.parse(reservationRow?.state_changed_at ?? "") === Date.parse(yesterday),
        `${JSON.stringify(rule)} · PATCH del dueño ${ownerApiTime.status} · a mano ${ownerSetsTime.status}`
      );

      const seenBy = async (token) =>
        new Set(
          (
            (await rest("GET", `orders?id=in.(${idList})&select=id`, { token })).json ??
            []
          ).map((r) => r.id)
        );
      const countOf = async (table, id, token) =>
        (
          (await rest("GET", `${table}?order_id=eq.${id}&select=order_id`, { token }))
            .json ?? []
        ).length;
      const seenE = await seenBy(employee.token);
      const itemsE = [
        await countOf("order_items", today, employee.token),
        await countOf("order_items", closedOld, employee.token),
      ];
      const eventsE = [
        await countOf("order_events", today, employee.token),
        await countOf("order_events", closedOld, employee.token),
      ];
      check(
        "2.3: el empleado (orders.view sin orders.history) ve lo de hoy, lo abierto de ayer y la reserva que viene; no ve lo cerrado de ayer ni sus platos ni sus eventos",
        seenE.has(today) &&
          seenE.has(openOld) &&
          seenE.has(atMidnight) &&
          seenE.has(reservation) &&
          seenE.has(toCharge) &&
          !seenE.has(closedOld) &&
          itemsE[0] === 1 &&
          itemsE[1] === 0 &&
          eventsE[0] >= 1 &&
          eventsE[1] === 0,
        `ve ${seenE.size} · platos ${itemsE.join("/")} · eventos ${eventsE.join("/")}`
      );
      const seenA = await seenBy(accountant.token);
      const seenO = await seenBy(admin.token);
      const itemsA = await countOf("order_items", closedOld, accountant.token);
      // B6.6 (Q-B6.7): lo viejo, Contabilidad lo lee solo por la vista del
      // historial, con los platos y sin el contacto (esa columna no existe).
      const historyA =
        (
          await rest("GET", `order_history?id=in.(${idList})&select=id,items`, {
            token: accountant.token,
          })
        ).json ?? [];
      const closedRowA = historyA.find((r) => r.id === closedOld);
      const contactA = await rest(
        "GET",
        `order_history?id=eq.${closedOld}&select=customer_phone`,
        { token: accountant.token }
      );
      check(
        "2.3 (B6.6): Contabilidad lee lo cerrado de ayer solo por la vista order_history (con sus platos, sin el contacto); de la tabla, lo de hoy; el dueño ve todo",
        !seenA.has(closedOld) &&
          itemsA === 0 &&
          historyA.length === ids.length &&
          (closedRowA?.items ?? []).length === 1 &&
          contactA.status >= 400 &&
          seenO.size === ids.length,
        `tabla ${seenA.size}/${ids.length} (${itemsA} plato del cerrado) · vista ${historyA.length}/${ids.length} · contacto HTTP ${contactA.status} · dueño ${seenO.size}`
      );

      // El turno sigue: cobrar, entregar y cancelar pedidos abiertos de ayer.
      // Postgres exige que la fila nueva siga visible para quien la cambia:
      // state_changed_at (hoy) la mantiene a la vista hasta que cambia el día.
      const asCashier = (id, body, prefer = "return=representation") =>
        rest("PATCH", `orders?id=eq.${id}`, { token: cashier.token, body, prefer });
      // 3.3: el cobro, por la RPC (el PATCH del cobro lo rechaza la base).
      const charged = await charge(toCharge, cashier.token);
      // D52 (F-263): un para llevar pasa por «Lista para retirar» antes de
      // «Entregado» (por la API la cocina avanza un paso a la vez).
      await asCashier(toDeliver, { status: "retirada" });
      const delivered = await asCashier(toDeliver, { status: "entregado" });
      // 3.5 (P4): cancelar es cancel_order, con motivo y la contraseña de la caja.
      const cancelled = await rpc(
        "cancel_order",
        { p: { order_id: toCancel, reason_code: "customer_request" } },
        cashier.token
      );
      const tamper = await asCashier(toCharge, { state_changed_at: yesterday });
      const after =
        (
          await rest(
            "GET",
            `orders?id=in.(${toCharge},${toDeliver},${toCancel})&select=id,status,payment_status,paid_by,state_changed_at`,
            { token: admin.token }
          )
        ).json ?? [];
      const byId = Object.fromEntries(after.map((r) => [r.id, r]));
      const changedToday = (id) =>
        Date.parse(byId[id]?.state_changed_at ?? "") >= todayStart;
      const seenE2 = await seenBy(employee.token);
      const seenC2 = await seenBy(cashier.token);
      check(
        "2.3: el encargado de caja sigue cobrando, entregando y cancelando pedidos abiertos de ayer, y siguen a la vista hoy",
        charged.json?.ok === true &&
          delivered.status < 300 &&
          (delivered.json ?? []).length === 1 &&
          cancelled.json?.ok === true &&
          byId[toCharge]?.payment_status === "pagada" &&
          byId[toCharge]?.paid_by === cashier.uid &&
          byId[toDeliver]?.status === "entregado" &&
          byId[toCancel]?.status === "cancelada" &&
          [toCharge, toDeliver, toCancel].every(changedToday) &&
          [toCharge, toDeliver, toCancel].every((id) => seenE2.has(id) && seenC2.has(id)),
        `cobro ${charged.json?.error ?? "ok"} · entrega ${delivered.status} · cancela ${cancelled.json?.error ?? "ok"} · ${JSON.stringify(after.map((r) => [r.status, r.payment_status, changedToday(r.id)]))}`
      );
      check(
        "2.3: el personal no escribe state_changed_at (desde D51 lo frena el privilegio por columna)",
        tamper.status >= 400 && changedToday(toCharge),
        `HTTP ${tamper.status}`
      );

      // Lo que suma pedidos no pasa por estas policies: Finanzas da lo mismo al
      // dueño que a quien tiene finanzas sin el historial.
      const monthStart = `${new Date(todayStart - 1000).toISOString().slice(0, 7)}-01`;
      const pnlOwner = await rpc(
        "finance_pnl",
        { p_from: monthStart, p_to: todayKey23 },
        admin.token
      );
      const pnlStaff = await rpc(
        "finance_pnl",
        { p_from: monthStart, p_to: todayKey23 },
        financeOnly.token
      );
      const seenF = await seenBy(financeOnly.token);
      check(
        "2.3: las cuentas de Finanzas (SECURITY DEFINER) no cambian: el mismo estado de resultados aunque las filas de ayer no se vean",
        pnlOwner.json?.ok === true &&
          JSON.stringify(pnlStaff.json) === JSON.stringify(pnlOwner.json) &&
          !seenF.has(closedOld) &&
          seenF.has(today),
        `${pnlOwner.json?.error ?? "ok"}/${pnlStaff.json?.error ?? "ok"} · iguales ${JSON.stringify(pnlStaff.json) === JSON.stringify(pnlOwner.json)}`
      );
    } finally {
      for (const id of created)
        await rest("DELETE", `orders?id=eq.${id}`, { token: mintServiceRole() });
      if (customAssignment)
        await rpc("revoke_staff_role", { p_id: customAssignment }, admin.token);
      if (customRole) await rpc("delete_role", { p_id: customRole }, admin.token);
      for (const token of staffTokens) await deleteTestAccount(token);
    }
  }

  section("8. Cliente autenticado (opcional)");
  if (!client) {
    console.log(
      "  (omitido: define TEST_CLIENT_EMAIL/TEST_CLIENT_PASSWORD con un cliente confirmado)"
    );
  } else {
    const esc = await rest("PATCH", `profiles?id=eq.${client.uid}`, {
      token: client.token,
      body: { role: "admin" },
    });
    const rol = (
      await rest("GET", `profiles?id=eq.${client.uid}&select=role`, {
        token: admin.token,
      })
    ).json?.[0]?.role;
    check(
      "cliente NO se asciende a admin",
      esc.status >= 400 && rol === "cliente",
      `HTTP ${esc.status}, rol=${rol}`
    );
    const mail = await rest("PATCH", `profiles?id=eq.${client.uid}`, {
      token: client.token,
      body: { email: ADMIN.email },
    });
    check(
      "cliente NO cambia su correo del perfil",
      mail.status >= 400,
      `HTTP ${mail.status}`
    );
    // D81 (F-339): el perfil tampoco guarda una versión de la política que no
    // se publicó (guard_profile; como postgres el trigger no corre, por eso va aquí).
    const consentOf = async () =>
      (
        await rest("GET", `profiles?id=eq.${client.uid}&select=consent_version`, {
          token: client.token,
        })
      ).json?.[0]?.consent_version ?? null;
    const consentBefore = await consentOf();
    const future = await rest("PATCH", `profiles?id=eq.${client.uid}`, {
      token: client.token,
      body: { consent_version: "2999-12-31" },
    });
    const consentAfter = await consentOf();
    if (consentAfter !== consentBefore)
      await rest("PATCH", `profiles?id=eq.${client.uid}`, {
        token: client.token,
        body: { consent_version: consentBefore },
      });
    check(
      "cliente NO guarda en su perfil una versión de la política que no existe (D81)",
      future.status >= 400 && consentAfter === consentBefore,
      `HTTP ${future.status}, versión ${consentAfter}`
    );
    // F-238 (migración 20261028016000): nadie crea perfiles por la API, ni
    // con un correo ajeno. Sin la migración responde 409 (su perfil ya
    // existe); con ella, 403 antes de mirar el correo.
    const crea = await rest("POST", "profiles", {
      token: client.token,
      body: { id: client.uid, email: `f238-rest-${Date.now()}@ci.test` },
    });
    check(
      "cliente NO crea perfiles por REST",
      crea.status === 401 || crea.status === 403,
      `HTTP ${crea.status}`
    );
    const otros = await rest("GET", "profiles?select=id", { token: client.token });
    check(
      "cliente solo ve su perfil",
      otros.status === 200 && otros.json.length === 1,
      `n=${otros.json?.length}`
    );
    for (const t of [
      "expenses",
      "inventory_items",
      "purchases",
      "recipes",
      "order_events",
    ]) {
      const r = await rest("GET", `${t}?select=*&limit=1`, { token: client.token });
      check(`cliente NO lee ${t}`, r.status === 200 && r.json.length === 0);
    }
    for (const t of INTERNAL_TABLES) {
      const r = await rest("GET", `${t}?select=*&limit=1`, { token: client.token });
      check(`cliente NO lee ${t}`, noRows(r), `HTTP ${r.status}`);
    }
    const cliPatch = await rest("PATCH", "app_settings?key=eq.privacy_version", {
      token: client.token,
      body: { value: "1999-01-01" },
      prefer: "return=representation",
    });
    const privacyAfter = await rest(
      "GET",
      "app_settings?key=eq.privacy_version&select=value",
      { token: admin.token }
    );
    check(
      "cliente NO cambia app_settings por REST y el valor sigue intacto",
      (cliPatch.status >= 400 ||
        !Array.isArray(cliPatch.json) ||
        cliPatch.json.length === 0) &&
        privacyAfter.json?.[0]?.value === CONSENT,
      `HTTP ${cliPatch.status}, value=${JSON.stringify(privacyAfter.json?.[0]?.value)}`
    );
    // D55 (20261029170000; F-333, F-335): el dueño tampoco escribe la
    // configuración por REST; la cambia por las RPC. El PATCH lleva el mismo
    // valor y el DELETE no alcanza ninguna fila: si la base volviera a
    // dejarlos pasar, la prueba falla sin cambiar nada.
    const deniedByPrivilege = (r) =>
      (r.status === 401 || r.status === 403) && r.json?.code === "42501";
    const ownerPatch = await rest("PATCH", "app_settings?key=eq.privacy_version", {
      token: admin.token,
      body: { value: CONSENT },
      prefer: "return=representation",
    });
    const ownerDelete = await rest("DELETE", "payment_settings?id=eq.-1", {
      token: admin.token,
    });
    const viaRpc = await rpc(
      "set_app_setting",
      { p_key: "privacy_version", p_value: CONSENT },
      admin.token
    );
    const privacyNow = await rest(
      "GET",
      "app_settings?key=eq.privacy_version&select=value",
      { token: admin.token }
    );
    check(
      "el dueño NO escribe app_settings ni payment_settings por REST (42501, D55) y set_app_setting sigue guardando",
      deniedByPrivilege(ownerPatch) &&
        deniedByPrivilege(ownerDelete) &&
        viaRpc.json?.ok === true &&
        privacyNow.json?.[0]?.value === CONSENT,
      `PATCH ${ownerPatch.status} ${ownerPatch.json?.code ?? ""} · DELETE ${ownerDelete.status} ${ownerDelete.json?.code ?? ""} · ${JSON.stringify(viaRpc.json)}`
    );
    // Pedido con TODOS los campos personales: la exportación y la supresión
    // se prueban columna por columna (pruebas-5 y -6; regla T8).
    const PERSONAL = {
      customer_phone: "0991234567",
      address: "Calle de prueba 123",
      delivery_reference: "Portón verde",
      notes: "Tocar el timbre",
      allergy_notes: "maní",
      billing_name: `${TAG} facturado`,
      billing_id: syntheticCedula(),
      billing_email: "cliente@example.com",
      billing_address: "Av. de prueba 456",
    };
    const oc = await rpc(
      "create_order",
      {
        p_order: {
          consent_version: CONSENT,
          customer_name: TAG + " cliente",
          order_type: "domicilio",
          // Con comprobante: la supresión también lo pone en null (columna payment_receipt_url).
          ...(await transfer()),
          billing_type: "factura",
          health_consent: true,
          ...PERSONAL,
        },
        p_items: [
          {
            menu_item_id: oveja.id,
            variant_label: "Normal",
            quantity: 1,
            notes: "sin cebolla",
          },
        ],
      },
      client.token
    );
    clientOrderId = oc.json?.order_id ?? null;
    check(
      "el cliente crea un pedido con todos sus datos personales",
      oc.json?.ok === true,
      JSON.stringify(oc.json)
    );
    const own = await rest(
      "GET",
      `orders?id=eq.${oc.json?.order_id}&select=customer_id,created_by`,
      { token: client.token }
    );
    check(
      "el pedido queda a nombre del cliente (customer_id = auth.uid()) y sin created_by (H11a)",
      own.json?.[0]?.customer_id === client.uid && own.json?.[0]?.created_by === null
    );
    const pay = await rest("PATCH", `orders?id=eq.${oc.json?.order_id}`, {
      token: client.token,
      body: { payment_status: "pagada" },
      prefer: "return=representation",
    });
    check(
      "cliente NO marca su pedido como pagado",
      !(pay.json?.[0]?.payment_status === "pagada"),
      `HTTP ${pay.status}`
    );
    const cliDel = await rpc(
      "void_purchase",
      {
        p_purchase_id: "00000000-0000-0000-0000-000000000000",
        p_reason: "verify:schema",
      },
      client.token
    );
    check(
      "un cliente NO puede anular compras",
      cliDel.json?.ok === false && cliDel.json?.error === "forbidden",
      JSON.stringify(cliDel.json)
    );

    // Derecho de acceso y portabilidad: columnas esperadas, versionadas aquí.
    const EXPORT_PROFILE_COLUMNS = [
      "id",
      "email",
      "full_name",
      "phone",
      "cedula",
      "created_at",
      "updated_at",
      "consent_version",
      "consent_at",
    ];
    const EXPORT_ORDER_COLUMNS = [
      "id",
      "created_at",
      "order_type",
      "status",
      "payment_status",
      "payment_method",
      "total",
      "consent_version",
      "consent_at",
      "health_consent_at",
      "client_ref",
      "items",
      ...Object.keys(PERSONAL),
    ];
    const exp = await rpc("export_my_data", {}, client.token);
    const profileKeys = Object.keys(exp.json?.profile ?? {}).sort();
    check(
      "export_my_data: el perfil trae exactamente sus columnas y nunca el rol",
      exp.status === 200 &&
        JSON.stringify(profileKeys) ===
          JSON.stringify([...EXPORT_PROFILE_COLUMNS].sort()),
      profileKeys.join(",")
    );
    const expOrder = (exp.json?.orders ?? []).find((o) => o.id === clientOrderId);
    const missingCols = EXPORT_ORDER_COLUMNS.filter((c) => !(c in (expOrder ?? {})));
    check(
      "export_my_data: el pedido trae cada dato personal con su valor, los ítems con sus notas, el evento «creado» y sin columnas internas",
      !!expOrder &&
        missingCols.length === 0 &&
        Object.entries(PERSONAL).every(([k, v]) => expOrder[k] === v) &&
        !("stock_consumed" in expOrder) &&
        !("stock_restored_at" in expOrder) &&
        expOrder.items?.length === 1 &&
        expOrder.items[0].notes === "sin cebolla" &&
        exp.json?.account?.email === CLIENT.email &&
        (exp.json?.events ?? []).some(
          (e) => e.order_id === clientOrderId && e.event === "creado"
        ),
      missingCols.length
        ? `faltan: ${missingCols.join(",")}`
        : JSON.stringify(expOrder).slice(0, 160)
    );
    const expAnon = await rpc("export_my_data", {});
    check(
      "anon NO ejecuta export_my_data",
      expAnon.status >= 400,
      `HTTP ${expAnon.status}`
    );

    // Derecho de supresión: las 12 columnas personales a null, una por una.
    const delAcc = await rpc("delete_my_account", {}, client.token);
    check(
      "delete_my_account elimina la cuenta y anonimiza",
      delAcc.json?.ok === true && delAcc.json.orders_anonymized >= 1,
      JSON.stringify(delAcc.json)
    );
    const NULLED = [
      "customer_phone",
      "notes",
      "allergy_notes",
      "health_consent_at",
      "address",
      "delivery_reference",
      "billing_name",
      "billing_id",
      "billing_email",
      "billing_address",
      "payment_receipt_url",
      "customer_id",
    ];
    const anonRow = (
      await rest(
        "GET",
        `orders?id=eq.${clientOrderId}&select=customer_name,anonymized_at,total,${NULLED.join(",")}`,
        { token: admin.token }
      )
    ).json?.[0];
    const notNulled = NULLED.filter((c) => anonRow?.[c] !== null);
    const anonItems =
      (
        await rest("GET", `order_items?order_id=eq.${clientOrderId}&select=notes`, {
          token: admin.token,
        })
      ).json ?? [];
    const profileLeft =
      (
        await rest("GET", `profiles?id=eq.${client.uid}&select=id`, {
          token: admin.token,
        })
      ).json ?? [];
    check(
      "el pedido quedó anonimizado columna por columna: 12 campos en null, nombre genérico, notas por ítem en null, monto conservado y perfil borrado",
      !!anonRow &&
        notNulled.length === 0 &&
        anonRow.customer_name === "Cliente eliminado" &&
        !!anonRow.anonymized_at &&
        Number(anonRow.total) === Number(oc.json?.total) &&
        anonItems.length === 1 &&
        anonItems[0].notes === null &&
        profileLeft.length === 0,
      notNulled.length
        ? `siguen con valor: ${notNulled.join(",")}`
        : `perfil=${profileLeft.length}`
    );
    check(
      "el cliente ya no puede iniciar sesión",
      !(await login(CLIENT.email, CLIENT.password))
    );
  }

  section("8b. Registro real: signup con metadatos → handle_new_user (solo local)");
  if (!IS_LOCAL) {
    console.log("  (omitido: crea cuentas de prueba; solo contra el Supabase local)");
  } else {
    // En el Supabase local no se confirma el correo (supabase/config.toml):
    // el signup devuelve la sesión y el trigger ya corrió (pruebas-8).
    const signup = async (data) => {
      const email = `verif-${Math.random().toString(16).slice(2, 10)}@ci.test`;
      const password = "Prueba-Registro-2026!";
      const r = await api("POST", "/auth/v1/signup", { body: { email, password, data } });
      const token = r.json?.access_token ?? null;
      if (token) signupTokens.push(token);
      return {
        email,
        password,
        token,
        uid: r.json?.user?.id,
        status: r.status,
        json: r.json,
      };
    };
    const cedula = syntheticCedula();
    const s1 = await signup({
      full_name: "Prueba Registro",
      phone: "0991234567",
      cedula,
      consent_version: CONSENT,
    });
    check(
      "signup con metadatos entra directo (sin confirmar correo en local)",
      !!s1.token && !!s1.uid,
      `HTTP ${s1.status} ${s1.json?.msg ?? s1.json?.error_description ?? ""}`
    );
    const prof1 = (
      await rest(
        "GET",
        `profiles?id=eq.${s1.uid}&select=role,full_name,phone,cedula,consent_version,consent_at`,
        { token: s1.token }
      )
    ).json?.[0];
    check(
      "handle_new_user crea el perfil cliente con nombre, teléfono, cédula válida y la versión aceptada",
      prof1?.role === "cliente" &&
        prof1?.full_name === "Prueba Registro" &&
        prof1?.phone === "0991234567" &&
        prof1?.cedula === cedula &&
        prof1?.consent_version === CONSENT &&
        !!prof1?.consent_at,
      JSON.stringify(prof1)
    );
    const me1 = await api("GET", "/auth/v1/user", { token: s1.token });
    const meta = me1.json?.user_metadata ?? {};
    check(
      "los metadatos de Auth ya no llevan teléfono ni cédula (minimización) pero sí el nombre",
      me1.status === 200 &&
        !("phone" in meta) &&
        !("cedula" in meta) &&
        meta.full_name === "Prueba Registro",
      JSON.stringify(meta)
    );
    const s2 = await signup({
      full_name: "Prueba Cédula Mala",
      // No pasa el módulo 10 (y el escáner de secretos no ve un número de 10 dígitos).
      cedula: ["12345", "67890"].join(""),
      consent_version: "no-es-fecha",
    });
    const prof2 = (
      await rest(
        "GET",
        `profiles?id=eq.${s2.uid}&select=cedula,consent_version,consent_at`,
        { token: s2.token }
      )
    ).json?.[0];
    check(
      "una cédula inválida y una versión mal formada no se guardan (cedula y consent en null)",
      !!s2.token &&
        !!prof2 &&
        prof2.cedula === null &&
        prof2.consent_version === null &&
        prof2.consent_at === null,
      JSON.stringify(prof2)
    );
    for (const u of [s1, s2]) {
      const d = await rpc("delete_my_account", {}, u.token);
      check(
        `la cuenta de prueba ${u.email.split("@")[0]} se elimina sola (delete_my_account)`,
        d.json?.ok === true && !(await login(u.email, u.password)),
        JSON.stringify(d.json)
      );
    }
    // Solo las dos que se borraron solas: vaciar la lista dejaba en la base la
    // cuenta del empleado de §8r (G06, «staff-g06-…@ci.test»), que el
    // personal no borra con delete_my_account (F-155) y que la limpieza del
    // final borra con la API de Auth (F-331, lote 2b).
    signupTokens = signupTokens.filter((t) => t !== s1.token && t !== s2.token);
  }
}

/**
 * F-80: borra con service_role los turnos de caja de la suite (sus movimientos
 * y conteos se van con el turno, en cascada), salvo los que Contabilidad ya
 * tomó: los que tienen asiento, en borrador o aprobado, por su cierre o por un
 * movimiento. acct_generate_core revierte un movimiento borrado, pero nunca el
 * cierre de un turno que ya no existe: su faltante quedaría en los libros sin
 * turno detrás. Devuelve los que no borró por eso, o null si una consulta
 * falla (entonces no borra ninguno).
 */
async function deleteSuiteShifts(shiftIds) {
  const ids = [...new Set(shiftIds)];
  const service = mintServiceRole();
  if (!service) return null;
  if (!ids.length) return [];
  const rows = async (q) => {
    const r = await rest("GET", q, { token: service });
    return r.status === 200 && Array.isArray(r.json) ? r.json : null;
  };
  const list = `in.(${ids.join(",")})`;
  const moves = await rows(`cash_movements?session_id=${list}&select=id,session_id`);
  const closes = await rows(
    `journal_source_postings?source_type=eq.cash_close&source_id=${list}&select=source_id`
  );
  const moved = moves?.length
    ? await rows(
        `journal_source_postings?source_type=eq.cash_movement&source_id=in.(${moves.map((m) => m.id).join(",")})&select=source_id`
      )
    : moves;
  if (!closes || !moved) return null;
  const postedMoves = new Set(moved.map((p) => p.source_id));
  const booked = new Set([
    ...closes.map((p) => p.source_id),
    ...moves.filter((m) => postedMoves.has(m.id)).map((m) => m.session_id),
  ]);
  const free = ids.filter((id) => !booked.has(id));
  if (free.length)
    await rest("DELETE", `cash_sessions?id=in.(${free.join(",")})`, { token: service });
  return ids.filter((id) => booked.has(id));
}

/** Limpieza: solo filas de la suite; restaura lo compartido que tocó (regla B13). */
async function cleanup() {
  if (!admin) return;
  section("9. Limpieza");
  // F-43: también lo que dejó una corrida anterior que falló a medias (su
  // marca es otra, pero empieza igual): si no, altera los conteos de la
  // siguiente (los sectores de H20).
  const delOrders = await rest(
    "DELETE",
    `orders?customer_name=like.${encodeURIComponent("VERIF %")}`,
    { token: mintServiceRole() }
  );
  if (clientOrderId) {
    await rest(
      "DELETE",
      `orders?customer_name=eq.Cliente%20eliminado&id=eq.${clientOrderId}`,
      {
        token: mintServiceRole(),
      }
    );
  }
  // §8r: si la supresión de §8 ya los anonimizó; si no, los borró la marca de arriba.
  for (const id of g06OrderIds) {
    await rest("DELETE", `orders?customer_name=eq.Cliente%20eliminado&id=eq.${id}`, {
      token: mintServiceRole(),
    });
  }
  const g06Left = g06OrderIds.length
    ? ((
        await rest("GET", `orders?id=in.(${g06OrderIds.join(",")})&select=id`, {
          token: admin.token,
        })
      ).json ?? [])
    : [];
  check(
    "los pedidos del cliente de prueba de §8r no quedan en la base",
    g06Left.length === 0,
    `quedan ${g06Left.length} de ${g06OrderIds.length}`
  );
  // F-80: los turnos de caja que dejaron corridas anteriores (§8n borra el suyo
  // en su finally), después de los pedidos que los apuntan. Los reconoce la
  // marca de la suite en un movimiento (solo lo registra quien abrió el turno,
  // una cuenta de prueba) o en su revisión, o su cuenta, que §8n firma «VERIF …»:
  // sigue viva si la corrida se cortó antes del finally, y su turno, quizá sin
  // ningún movimiento, deja la caja ocupada. Sus movimientos y conteos se borran
  // con el turno. Las alertas, de esas cuentas o con la marca en su revisión
  // (una alerta queda aunque su turno ya no esté). Un turno que Contabilidad ya
  // tomó no se borra: el chequeo falla y lo nombra (deleteSuiteShifts). Si una
  // consulta falla, no se borra nada.
  const service = mintServiceRole();
  if (service) {
    const marked = `like.${encodeURIComponent("VERIF %")}`;
    const rows = async (q) => {
      const r = await rest("GET", q, { token: service });
      return r.status === 200 && Array.isArray(r.json) ? r.json : null;
    };
    const moves = await rows(
      `cash_movements?reason=${marked}&select=session_id,created_by`
    );
    const reviewed = await rows(
      `cash_sessions?review_note=${marked}&select=id,opened_by`
    );
    const alerts = await rows(`cash_alerts?review_note=${marked}&select=person_id`);
    const signed = await rows(`profiles?full_name=${marked}&select=id`);
    const opened = signed?.length
      ? await rows(
          `cash_sessions?opened_by=in.(${signed.map((p) => p.id).join(",")})&select=id,opened_by`
        )
      : signed;
    const name =
      "los turnos de caja y las alertas de la suite no quedan en la base (F-80)";
    if (!moves || !reviewed || !alerts || !opened) {
      check(name, false, "no se pudieron consultar: no se borró nada");
    } else {
      const shifts = new Set([
        ...moves.map((m) => m.session_id),
        ...reviewed.map((s) => s.id),
        ...opened.map((s) => s.id),
      ]);
      const people = new Set([
        ...moves.map((m) => m.created_by),
        ...reviewed.map((s) => s.opened_by),
        ...opened.map((s) => s.opened_by),
        ...alerts.map((a) => a.person_id),
      ]);
      const alertFilter = `cash_alerts?person_id=in.(${[...people].join(",")})`;
      if (people.size) await rest("DELETE", alertFilter, { token: service });
      const booked = await deleteSuiteShifts([...shifts]);
      const alertsLeft = people.size ? await rows(`${alertFilter}&select=id`) : [];
      const shiftsLeft = shifts.size
        ? await rows(`cash_sessions?id=in.(${[...shifts].join(",")})&select=id`)
        : [];
      check(
        name,
        alertsLeft?.length === 0 && shiftsLeft?.length === 0,
        `restos: ${shifts.size} turnos y ${people.size} cuentas · quedan ${shiftsLeft?.length ?? "?"} turnos y ${alertsLeft?.length ?? "?"} alertas` +
          (booked === null
            ? " · no se pudo ver si Contabilidad los tomó: no se borraron"
            : booked.length
              ? ` · con asientos en Contabilidad, no se borran: ${booked.join(", ")}`
              : "")
      );
    }
  }
  if (CAN_TOUCH_SHARED && rack && inv) {
    await rpc(
      "set_recipe",
      {
        p_menu_item_id: rack.id,
        p_target_batch: origTargetBatch,
        p_rows: (origRecipe ?? []).map((r) => ({
          inventory_item_id: r.inventory_item_id,
          quantity_needed: r.quantity_needed,
        })),
      },
      admin.token
    );
    await rpc(
      "adjust_stock",
      { p: { id: inv.id, quantity: origQty, reason: "verify:schema" } },
      admin.token
    );
    const qtyNow = (
      await rest("GET", `inventory_items?id=eq.${inv.id}&select=quantity`, {
        token: admin.token,
      })
    ).json?.[0]?.quantity;
    const rowsNow =
      (
        await rest(
          "GET",
          `recipes?menu_item_id=eq.${rack.id}&select=inventory_item_id,quantity_needed`,
          { token: admin.token }
        )
      ).json ?? [];
    check(
      "stock y receta restaurados a su valor original",
      Number(qtyNow) === origQty && rowsNow.length === (origRecipe ?? []).length,
      `stock=${qtyNow} (original ${origQty}), receta=${rowsNow.length} filas`
    );
  }
  if (objName) {
    // F-373 (D97): la cola no se escribe por la API, tampoco el dueño; su
    // fila de prueba se borra con service_role, como la cuenta de prueba (D55).
    await rest("DELETE", `receipt_cleanup_queue?path=eq.${encodeURIComponent(objName)}`, {
      token: mintServiceRole(),
    });
  }
  // Los comprobantes inventados que la anonimización o la supresión de la
  // suite encolaron (revisión pr-1): por su ruta exacta y en tandas.
  let queuedLeft = 0;
  for (let i = 0; i < receiptPaths.length; i += RECEIPT_PATH_BATCH) {
    const list = receiptPaths
      .slice(i, i + RECEIPT_PATH_BATCH)
      .map((path) => `"${path}"`)
      .join(",");
    const filter = `receipt_cleanup_queue?path=in.(${encodeURIComponent(list)})`;
    // F-373 (D97): con service_role; la sesión del dueño ya no borra la cola.
    await rest("DELETE", filter, { token: mintServiceRole() });
    queuedLeft +=
      (await rest("GET", `${filter}&select=path`, { token: admin.token })).json?.length ??
      0;
  }
  if (receiptPaths.length)
    check(
      "la cola de borrado de comprobantes no guarda filas de la suite",
      queuedLeft === 0,
      `${queuedLeft} de ${receiptPaths.length} rutas siguen en la cola`
    );
  const left = await rest(
    "GET",
    `orders?select=id&customer_name=like.${encodeURIComponent(TAG + "%")}`,
    { token: admin.token }
  );
  check(
    "pedidos de prueba eliminados",
    (delOrders.status === 204 || delOrders.status === 200) && left.json?.length === 0,
    `restantes=${left.json?.length}`
  );
  await rest("DELETE", `order_events?note=like.${encodeURIComponent("%" + TAG + "%")}`, {
    token: admin.token,
  }).catch(() => {});
  for (const token of signupTokens) {
    await deleteTestAccount(token).catch(() => {});
  }
  if (mfaSwitchedOn) {
    // D56: con service_role (la sesión firmada ya no la apaga).
    const r = await switchOffAsService("admin_mfa_required");
    check(
      "exigencia de MFA apagada al terminar",
      r !== null && r.status >= 200 && r.status < 300,
      `HTTP ${r?.status}`
    );
  }
  if (origIssuer) {
    // D113 (B13): con service_role, como setIssuerDoc (S15 pide la app del dueño).
    const { legal_entity_id: entity, ...fields } = origIssuer;
    const r = await rest("PATCH", `sri_issuer_settings?legal_entity_id=eq.${entity}`, {
      token: mintServiceRole(),
      body: fields,
    });
    check(
      "D113: el emisor del SRI queda como estaba",
      r.status >= 200 && r.status < 300,
      `HTTP ${r.status}`
    );
  }
  if (origEstablishment) {
    const r = await rest("PATCH", `sri_establishments?id=eq.${origEstablishment.id}`, {
      token: mintServiceRole(),
      body: { address: origEstablishment.address },
    });
    check(
      "D113: la dirección del establecimiento 001 queda como estaba",
      r.status >= 200 && r.status < 300,
      `HTTP ${r.status}`
    );
  }
  if (origBusiness) {
    await setBusinessIdentity(origBusiness.ruc, origBusiness.legal_name);
    const r = await rpc("update_business_profile", { p: origBusiness }, admin.token);
    check("perfil del negocio restaurado", r.json?.ok === true, JSON.stringify(r.json));
  }
  // D123: el horario de antes, después de la ficha (que se guardó con el del día entero).
  // Con service_role, día por día, como setBusinessIdentity: al final de la suite el
  // dueño ya tiene una app autenticadora de menos de 24 h y update_business_profile
  // pide la reautenticación fuerte, que la suite no tiene (corrida del 4-nov).
  if (origHours) {
    const service = mintServiceRole();
    const results = service
      ? await Promise.all(
          origHours.map((h) =>
            rest("PATCH", `business_hours?weekday=eq.${h.weekday}`, {
              token: service,
              body: { opens_at: h.opens_at, closes_at: h.closes_at, closed: h.closed },
            })
          )
        )
      : [];
    check(
      "D123: el horario vuelve a como estaba",
      results.length === origHours.length &&
        results.every((x) => x.status >= 200 && x.status < 300),
      results.map((x) => x.status).join(" ")
    );
  }
  const resumed = await pauseLimits(0);
  check("límites de intentos reactivados al terminar", resumed.json?.ok === true);
}

function fin() {
  const bad = results.filter((r) => !r.ok);
  console.log(
    `\n${results.length - bad.length}/${results.length} verificaciones correctas`
  );
  if (bad.length) {
    console.log("FALLARON:");
    for (const b of bad)
      console.log("  ✗ " + b.name + (b.detail ? " — " + b.detail : ""));
  }
  process.exit(bad.length ? 1 : 0);
}

(async () => {
  try {
    await main();
  } finally {
    await cleanup();
    await removeUploadedReceipts();
  }
  fin();
})().catch((e) => {
  console.error("ERROR inesperado:", e);
  process.exit(1);
});
