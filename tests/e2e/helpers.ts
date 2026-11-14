import { createHmac } from "node:crypto";
import { expect, type APIRequestContext, type Page } from "@playwright/test";
import { businessPayload, type HoursRow } from "./estado-global";

/**
 * Ayudas compartidas de las e2e. El admin solo existe en el Supabase local de
 * la CI (`.github/workflows/ci.yml` lo crea): fuera de ella, las pruebas del
 * panel se saltan.
 */
export const ADMIN_EMAIL = process.env.ADMIN_EMAIL;
export const ADMIN_PASSWORD = process.env.ADMIN_PASSWORD;
export const HAS_ADMIN = Boolean(ADMIN_EMAIL && ADMIN_PASSWORD);
export const NO_ADMIN_REASON = "Solo en la CI: necesita el admin del Supabase local.";
export const NO_SERVICE_REASON =
  "Necesita el secreto del Supabase local (SUPABASE_JWT_SECRET) para crear sus platos de prueba.";
/**
 * El admin con el que el dueño revisa su base local tiene su app
 * autenticadora: las e2e entran con pruebas@local.test (B2 del plan de
 * cierre). Las pruebas que registran o quitan apps, o apagan la exigencia de
 * código, se saltan con la cuenta del dueño para no tocar la suya.
 */
export const IS_OWNER_ADMIN = ADMIN_EMAIL === "admin@local.test";
export const OWNER_ADMIN_REASON =
  "Con la cuenta del dueño (admin@local.test) no se tocan las apps autenticadoras: las e2e usan pruebas@local.test.";
const SUPABASE_URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const ANON_KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";
/** Cuánto se espera un cuadro de confirmación que puede no aparecer. */
const CONFIRM_WAIT_MS = 1_500;

/**
 * Si un módulo está encendido ahora (`get_module_switches` es público). La
 * prueba que lo enciende o lo apaga lo deja como estaba (F-73): `ci:local`
 * corre contra la base local con la que el dueño revisa la app.
 */
export async function moduleIsOn(
  request: APIRequestContext,
  key: string
): Promise<boolean> {
  const res = await request.post(`${SUPABASE_URL}/rest/v1/rpc/get_module_switches`, {
    headers: { apikey: ANON_KEY, "Content-Type": "application/json" },
    data: {},
  });
  const body = (await res.json().catch(() => null)) as {
    data?: Record<string, boolean>;
  } | null;
  return body?.data?.[key] === true;
}

/** Cierra el aviso de términos que sale al entrar (H03) para que no tape el formulario. */
export async function acceptNotice(page: Page) {
  const notice = page.getByTestId("welcome-notice");
  await notice.getByRole("button", { name: "Aceptar" }).click();
  await expect(notice).toBeHidden();
}

/** Dónde entra una cuenta y a qué dirección debe llegar (o null si la prueba lo mira). */
export interface LoginOptions {
  next?: string;
  landing?: RegExp | null;
}

/**
 * Entra con una cuenta por el login único (G01: la misma pantalla para todos;
 * el servidor manda al panel según el rol). «Ingresar» se activa al hidratar:
 * lo escrito antes se perdería (en WebKit la página tarda más, T3 de B9.4,
 * F-143). El aviso de bienvenida sale con un efecto, antes o después de eso:
 * mientras se entra, un manejador lo acepta apenas tape algo (lote 6, r4;
 * antes cada spec lo miraba una sola vez con `isVisible`, que no espera).
 * Los campos van por su etiqueta, no por su posición.
 */
export async function loginAs(
  page: Page,
  email: string,
  password: string,
  { next = "/admin", landing = null }: LoginOptions = {}
) {
  await page.goto(`/login?next=${encodeURIComponent(next)}`);
  const notice = page.getByTestId("welcome-notice");
  await page.addLocatorHandler(notice, async (shown) => {
    await shown.getByRole("button", { name: "Aceptar" }).click();
  });
  const submit = page.getByRole("button", { name: "Ingresar", exact: true });
  await expect(submit).toBeEnabled({ timeout: 20_000 });
  await page.getByLabel("Email", { exact: true }).fill(email);
  await page.getByLabel("Contraseña", { exact: true }).fill(password);
  await submit.click();
  if (landing) await expect(page).toHaveURL(landing, { timeout: 20_000 });
  await page.removeLocatorHandler(notice);
}

export async function loginAdmin(page: Page) {
  await loginAs(page, ADMIN_EMAIL ?? "", ADMIN_PASSWORD ?? "", { landing: /\/admin$/ });
}

/**
 * Acepta el cuadro de confirmación del panel (G02b) cada vez que aparezca.
 * Playwright corre el manejador antes de cada acción o aserción de locator
 * (y en sus reintentos), como antes hacía `page.on("dialog")` con el diálogo
 * nativo; `toHaveURL` también lo dispara. Lo que NO lo dispara es una
 * navegación o espera de red (`goto`, `waitForURL`, `waitForResponse`): si
 * tras el clic solo sigue una de esas, va `acceptConfirmIfShown`.
 */
export async function acceptConfirms(page: Page) {
  await page.addLocatorHandler(page.getByTestId("confirm-dialog"), async (dialog) => {
    await dialog.getByTestId("confirm-ok").click();
  });
}

/**
 * Espera a que React termine de revelar lo que llegó por streaming (F-122).
 * Con Next 16.4, justo después de cargar (`goto` o `reload`), una página lenta
 * del panel tiene su contenido un instante también en el contenedor oculto del
 * streaming (`<div hidden id="S:0">`), y un localizador estricto encuentra dos
 * copias. Una navegación dentro de la app no lo necesita. Desde T3 (B9.4)
 * espera también a que React tome la página (`<html data-hydrated>`,
 * HydrationMark): en WebKit un toque antes de eso se perdía.
 */
export async function settle(page: Page) {
  await page.waitForFunction(
    () =>
      document.documentElement.hasAttribute("data-hydrated") &&
      !document.querySelector('div[hidden][id^="S:"]')
  );
}

/**
 * Acepta el cuadro si aparece en `timeout` ms (acciones que a veces no
 * preguntan). No se combina con `acceptConfirms` en el mismo spec: con el
 * manejador registrado, el clic explícito siempre llega tarde.
 */
export async function acceptConfirmIfShown(page: Page, timeout = CONFIRM_WAIT_MS) {
  const dialog = page.getByTestId("confirm-dialog");
  const shown = await dialog.waitFor({ state: "visible", timeout }).then(
    () => true,
    () => false
  );
  if (shown) await dialog.getByTestId("confirm-ok").click();
}

/** Token de sesión de una cuenta (correo y contraseña) por la API de Supabase. */
export async function session(
  request: APIRequestContext,
  email: string,
  password: string
) {
  const r = await request.post(`${SUPABASE_URL}/auth/v1/token?grant_type=password`, {
    headers: { apikey: ANON_KEY, "Content-Type": "application/json" },
    data: { email, password },
  });
  return (await r.json()).access_token as string;
}

/** Llama a una RPC de la base con la sesión dada y devuelve el JSON de la respuesta. */
export function rpcAs(request: APIRequestContext, token: string) {
  return async (fn: string, data: object) =>
    (
      await request.post(`${SUPABASE_URL}/rest/v1/rpc/${fn}`, {
        headers: {
          apikey: ANON_KEY,
          Authorization: `Bearer ${token}`,
          "Content-Type": "application/json",
        },
        data,
      })
    ).json();
}

/** Las RPC del dueño con su sesión (correo y contraseña de las e2e). */
export async function ownerRpc(request: APIRequestContext) {
  return rpcAs(request, await session(request, ADMIN_EMAIL ?? "", ADMIN_PASSWORD ?? ""));
}

/**
 * Lote 6 (r4): deja un módulo encendido o apagado y devuelve cómo dejarlo
 * como estaba; la prueba lo anota en su undo (undo.ts).
 */
export async function switchModule(
  request: APIRequestContext,
  key: string,
  enabled: boolean
): Promise<() => Promise<unknown>> {
  const rpc = await ownerRpc(request);
  const before = await moduleIsOn(request, key);
  if (before !== enabled)
    await rpc("set_module_switch", { p_key: key, p_enabled: enabled });
  return async () => {
    if ((await moduleIsOn(request, key)) !== before)
      await rpc("set_module_switch", { p_key: key, p_enabled: before });
  };
}

/**
 * Lote 6 (r4): la ficha del negocio como estaba, para devolverla si una
 * prueba la cambió (un teléfono, el pin): la función que devuelve la guarda
 * otra vez solo si algo cambió.
 */
export async function keepBusinessProfile(
  request: APIRequestContext
): Promise<() => Promise<void>> {
  const token = await session(request, ADMIN_EMAIL ?? "", ADMIN_PASSWORD ?? "");
  const headers = { apikey: ANON_KEY, Authorization: `Bearer ${token}` };
  const get = async (path: string) =>
    (await (
      await request.get(`${SUPABASE_URL}/rest/v1/${path}`, { headers })
    ).json()) as Record<string, unknown>[];
  const read = async () => (await get("business_profile?select=*"))[0] ?? {};
  // La ficha sin la hora de su último cambio: así se ve si algo cambió.
  const fingerprint = ({ updated_at: _stamp, ...rest }: Record<string, unknown>) =>
    JSON.stringify(rest);
  const before = await read();
  const hours = (await get(
    "business_hours?select=weekday,opens_at,closes_at,closed&order=weekday"
  )) as unknown as HoursRow[];
  const payload = businessPayload(before, hours);
  return async () => {
    if (fingerprint(await read()) === fingerprint(before)) return;
    const res = (await rpcAs(request, token)("update_business_profile", {
      p: payload,
    })) as { ok?: boolean };
    expect(res.ok, JSON.stringify(res)).toBe(true);
  };
}

/** Vida del token de service_role de las pruebas, en segundos. */
const SERVICE_TOKEN_TTL_S = 300;
/** Por qué falla una prueba que mueve fechas de sus pedidos sin el secreto local (D51). */
const NO_SERVICE_DATES_REASON =
  "Necesita el secreto del Supabase local (SUPABASE_JWT_SECRET) para mover las fechas de sus pedidos de prueba (D51).";

/**
 * Token de service_role firmado con el secreto del Supabase local (como
 * verify:schema), o null sin SUPABASE_JWT_SECRET. Para sembrar o borrar lo que
 * el dueño no hace por la API: desde la P2 (revisión, P2-02) nadie inserta
 * pedidos directo, solo create_order. Con `asUser` lleva el `sub` (y aal2) de
 * esa persona, para lo que la base deja hacer a mano solo al dueño
 * (`patchOrdersAsService`).
 */
export function serviceRoleToken(asUser?: string): string | null {
  const secret = process.env.SUPABASE_JWT_SECRET;
  if (!secret) return null;
  const b64 = (o: object) => Buffer.from(JSON.stringify(o)).toString("base64url");
  const now = Math.floor(Date.now() / 1000);
  const head = b64({ alg: "HS256", typ: "JWT" });
  const body = b64({
    role: "service_role",
    iss: "supabase-demo",
    ...(asUser ? { sub: asUser, aal: "aal2" } : {}),
    iat: now,
    exp: now + SERVICE_TOKEN_TTL_S,
  });
  const signature = createHmac("sha256", secret)
    .update(`${head}.${body}`)
    .digest("base64url");
  return `${head}.${body}.${signature}`;
}

/** El `sub` (el id de la persona) de un token de sesión, o null. */
export function tokenSub(token: string | null | undefined): string | null {
  if (!token) return null;
  const claims = JSON.parse(
    Buffer.from(token.split(".")[1] ?? "", "base64url").toString()
  ) as {
    sub?: string;
  };
  return claims.sub ?? null;
}

/**
 * Borra una cuenta de prueba con la API de administración de Auth
 * (service_role): desde F-155 el personal no borra la suya con
 * `delete_my_account`. El id sale del propio token. Sin la clave local, no
 * hace nada.
 */
export async function deleteTestAccount(
  request: APIRequestContext,
  token: string | null | undefined
): Promise<void> {
  const service = serviceRoleToken();
  if (!token || !service || !SUPABASE_URL) return;
  const sub = tokenSub(token);
  if (!sub) return;
  await request.delete(`${SUPABASE_URL}/auth/v1/admin/users/${sub}`, {
    headers: { apikey: ANON_KEY, Authorization: `Bearer ${service}` },
  });
}

/**
 * D51 (migración 20261029110000): por la API a un pedido solo se le cambia el
 * estado, también al dueño. Las pruebas que mueven la fecha o la hora de sus
 * pedidos de prueba (a 2024, a otro día) lo hacen «a mano», fuera de la API
 * del panel: un PATCH con service_role. Con `asUser` (el id del dueño) el token
 * lleva su `sub`: `orders_state_changed_at` deja fijar `state_changed_at` solo
 * al dueño. `filter` es el de PostgREST, sin `orders?`. Falla si falta el
 * secreto del Supabase local o si el PATCH no pasa.
 */
export async function patchOrdersAsService(
  request: APIRequestContext,
  filter: string,
  data: object,
  asUser?: string | null
): Promise<void> {
  const token = serviceRoleToken(asUser ?? undefined);
  expect(token, NO_SERVICE_DATES_REASON).toBeTruthy();
  const res = await request.patch(`${SUPABASE_URL}/rest/v1/orders?${filter}`, {
    headers: {
      apikey: ANON_KEY,
      Authorization: `Bearer ${token}`,
      "Content-Type": "application/json",
    },
    data,
  });
  expect(res.ok(), await res.text()).toBe(true);
}

/**
 * Borra pedidos de prueba con service_role: desde P4c (regla R6 del dueño)
 * por la API nadie borra pedidos, tampoco el dueño. `filter` es el de
 * PostgREST, sin `orders?` (p. ej. `id=eq.…` o `customer_name=like.zz*`).
 * Sin el secreto del Supabase local no hace nada.
 */
export async function deleteTestOrders(
  request: APIRequestContext,
  filter: string
): Promise<void> {
  await deleteTestRows(request, "orders", filter);
}

/** Por qué se salta una prueba que necesita sembrar una fila con service_role. */
export const NO_SERVICE_ROWS_REASON =
  "Necesita el secreto del Supabase local (SUPABASE_JWT_SECRET) para sembrar su fila de prueba.";

/**
 * Siembra una fila de prueba con service_role, para lo que el dueño ya no
 * escribe por la API sin la reautenticación fuerte (desde D97, la primera
 * cuenta bancaria). `data` es la fila. Falla si falta el secreto del Supabase
 * local o si el POST no pasa; quien la usa se salta antes sin el secreto
 * (`NO_SERVICE_ROWS_REASON`) y la borra al terminar con `deleteTestRows`.
 */
export async function insertTestRow(
  request: APIRequestContext,
  table: string,
  data: object
): Promise<void> {
  const token = serviceRoleToken();
  expect(token, NO_SERVICE_ROWS_REASON).toBeTruthy();
  const res = await request.post(`${SUPABASE_URL}/rest/v1/${table}`, {
    headers: {
      apikey: ANON_KEY,
      Authorization: `Bearer ${token}`,
      "Content-Type": "application/json",
      Prefer: "return=minimal",
    },
    data,
  });
  expect(res.ok(), await res.text()).toBe(true);
}

/**
 * Lote 6 (r4): lee filas con service_role, para comprobar lo que guardó la
 * base aunque quien lo creó (el público, otra cuenta) no las pueda leer.
 * `path` es el de PostgREST, con la tabla. Falla si falta el secreto o si la
 * lectura no pasa.
 */
export async function serviceGet(
  request: APIRequestContext,
  path: string
): Promise<Record<string, unknown>[]> {
  const token = serviceRoleToken();
  expect(token, NO_SERVICE_ROWS_REASON).toBeTruthy();
  const res = await request.get(`${SUPABASE_URL}/rest/v1/${path}`, {
    headers: { apikey: ANON_KEY, Authorization: `Bearer ${token}` },
  });
  expect(res.ok(), await res.text()).toBe(true);
  return (await res.json()) as Record<string, unknown>[];
}

/**
 * Borra filas de prueba con service_role (R6 y R6b: por la API el dueño ya no
 * borra pedidos, platos ni insumos). Sin la clave local, no hace nada.
 */
export async function deleteTestRows(
  request: APIRequestContext,
  table: string,
  filter: string
): Promise<void> {
  const token = serviceRoleToken();
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
  if (!token || !url) return;
  await request.delete(`${url}/rest/v1/${table}?${filter}`, {
    headers: {
      apikey: process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "",
      Authorization: `Bearer ${token}`,
    },
  });
}

/**
 * Apaga la facturación electrónica y devuelve cómo dejarla como estaba. Con
 * ella encendida (la base sembrada de B5; la CI la tiene apagada) cada cobro
 * emite su factura, y con factura el cobro ya no se revierte ni se quita un
 * plato hasta que el SRI la autorice (F-106).
 */
export async function invoicingOff(
  rpc: (fn: string, data: object) => Promise<unknown>
): Promise<() => Promise<void>> {
  const switches = (await rpc("get_module_switches", {})) as {
    data?: Record<string, boolean>;
  } | null;
  const wasOn = switches?.data?.module_facturacion === true;
  const set = (enabled: boolean) =>
    rpc("set_module_switch", { p_key: "module_facturacion", p_enabled: enabled });
  if (wasOn) await set(false);
  return async () => {
    if (wasOn) await set(true);
  };
}

/** Un plato de prueba: activo, con precio y sin receta ni opciones. */
export interface TestDish {
  id: string;
  name: string;
  price: number;
}

const TEST_DISH_PREFIX = "zz e2e plato";
/** Una categoría sin marcas (no es de extras ni solo para reservas). */
const TEST_DISH_CATEGORY = "entradas";

/**
 * Platos de prueba sin receta (no tocan el stock), creados con service_role:
 * las e2e que cobran, cancelan, corrigen o quitan platos no dependen así de
 * que la carta tenga alguno sin receta, porque con la semilla de
 * demostración (R37) o la de B5 todos la tienen (F-105). Un nombre por
 * precio, con `tag` para borrarlos con `deleteTestDishes`. Sin la clave
 * local devuelve [] y la prueba se salta.
 */
export async function createTestDishes(
  request: APIRequestContext,
  tag: string,
  prices: readonly number[]
): Promise<TestDish[]> {
  const token = serviceRoleToken();
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
  if (!token || !url) return [];
  const res = await request.post(`${url}/rest/v1/menu_items`, {
    headers: {
      apikey: process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "",
      Authorization: `Bearer ${token}`,
      "Content-Type": "application/json",
      Prefer: "return=representation",
    },
    data: prices.map((price, i) => ({
      name: `${TEST_DISH_PREFIX} ${tag} ${i + 1}`,
      category: TEST_DISH_CATEGORY,
      price,
      is_active: true,
    })),
  });
  if (!res.ok())
    throw new Error(`No se crearon los platos de prueba: ${await res.text()}`);
  const rows = (await res.json()) as { id: string; name: string; price: number }[];
  return rows.map((r) => ({ id: r.id, name: r.name, price: Number(r.price) }));
}

/** Borra los platos de prueba de `createTestDishes` (después de sus pedidos). */
export async function deleteTestDishes(
  request: APIRequestContext,
  tag: string
): Promise<void> {
  await deleteTestRows(
    request,
    "menu_items",
    `name=like.${encodeURIComponent(`${TEST_DISH_PREFIX} ${tag} *`)}`
  );
}

/**
 * 6.1 B: borra la reserva de prueba a la que pertenece el pedido `orderId`
 * (los pedidos de sus cuentas, sus pagos, sus cuentas y la reserva), con
 * service_role y en el orden de sus llaves. Sin la clave local, no hace nada.
 */
export async function deleteTestReservation(
  request: APIRequestContext,
  orderId: string
): Promise<void> {
  const token = serviceRoleToken();
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
  if (!token || !url) return;
  const headers = {
    apikey: process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "",
    Authorization: `Bearer ${token}`,
  };
  const get = async (path: string) =>
    (await (await request.get(`${url}/rest/v1/${path}`, { headers })).json()) as Record<
      string,
      string
    >[];
  const [order] = await get(`orders?id=eq.${orderId}&select=reservation_account_id`);
  if (!order?.reservation_account_id) return;
  const [account] = await get(
    `reservation_accounts?id=eq.${order.reservation_account_id}&select=reservation_id`
  );
  const reservation = account?.reservation_id;
  if (!reservation) return;
  const ids = (
    await get(`reservation_accounts?reservation_id=eq.${reservation}&select=id`)
  )
    .map((a) => a.id)
    .join(",");
  await deleteTestRows(request, "orders", `reservation_account_id=in.(${ids})`);
  await deleteTestRows(
    request,
    "reservation_payments",
    `reservation_id=eq.${reservation}`
  );
  // B11.5: las devoluciones del anticipo pedidas en la prueba.
  await deleteTestRows(
    request,
    "reservation_refund_requests",
    `reservation_id=eq.${reservation}`
  );
  await deleteTestRows(request, "reservations", `id=eq.${reservation}`);
}
