import { expect, test, type APIRequestContext, type Page } from "@playwright/test";
import {
  addDish,
  atConfirm,
  confirmOrder,
  fillContact,
  finalConsumer,
  nextStep,
  openDish,
  pickTable,
  startOrder,
} from "./guided";
import {
  ADMIN_EMAIL,
  ADMIN_PASSWORD,
  HAS_ADMIN,
  NO_ADMIN_REASON,
  deleteTestOrders,
  deleteTestReservation,
  settle,
} from "./helpers";
import { undoList } from "./undo";

/**
 * Formas de pago por tipo de pedido y reservas que sí pasan (1.7): la mesa
 * paga con «Tarjeta en el local» (datáfono), el domicilio no ofrece tarjeta y
 * la reserva paga su anticipo por transferencia. Desde 6.1, por el pedido
 * guiado (docs/42); desde 6.1 B, la reserva la crea `create_reservation`;
 * desde 6.4 (B6.1) la captura se puede subir después, desde el seguimiento
 * (`attach_order_receipt`), y sin ella la cocina no empieza. Corren en la CI contra el Supabase
 * local. Nunca contra producción: las que crean pedidos necesitan el admin de
 * esa base y borran al terminar lo que crearon (el pedido o la reserva y el
 * comprobante subido).
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";
const DISH = "Rack de Cordero";
const DAY_MS = 86_400_000;
const RESERVATION_DAYS_AHEAD = 2;
const RECEIPT = "tests/fixtures/comprobante.png";
const RECEIPT_PREFIX =
  /^https?:\/\/[^/]+(\/storage\/v1\/object\/public\/payment-receipts\/)/;

/** Teléfono distinto en cada corrida, para no chocar con los límites por teléfono. */
function testPhone(): string {
  return `09${String(Date.now()).slice(-8)}`;
}

/** Valor de un `datetime-local` en hora de Ecuador, a unos días, a la 13:00. */
function reservationInput(daysAhead: number): string {
  const day = new Intl.DateTimeFormat("en-CA", {
    timeZone: "America/Guayaquil",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).format(new Date(Date.now() + daysAhead * DAY_MS));
  return `${day}T13:00`;
}

/** El id del pedido en la dirección de seguimiento, o null. */
function orderIdOf(page: Page): string | null {
  return page.url().match(/\/pedido\/([0-9a-f-]{36})/)?.[1] ?? null;
}

async function adminApi(request: APIRequestContext) {
  const login = await request.post(`${URL}/auth/v1/token?grant_type=password`, {
    headers: { apikey: KEY, "Content-Type": "application/json" },
    data: { email: ADMIN_EMAIL, password: ADMIN_PASSWORD },
  });
  const token = (await login.json()).access_token as string;
  const headers = {
    apikey: KEY,
    Authorization: `Bearer ${token}`,
    "Content-Type": "application/json",
  };
  return {
    rpc: async (fn: string, data: object) =>
      (await request.post(`${URL}/rest/v1/rpc/${fn}`, { headers, data })).json(),
    del: (path: string) => request.delete(`${URL}/rest/v1/${path}`, { headers }),
    /** El paso de cocina como lo da la tarjeta de Órdenes (un PATCH del estado). */
    toKitchen: (id: string) =>
      request.patch(`${URL}/rest/v1/orders?id=eq.${id}`, {
        headers: { ...headers, Prefer: "return=representation" },
        data: { status: "preparando" },
      }),
    /** Borra un comprobante del bucket (policy receipts_delete_admin), como §4 de verify:schema. */
    removeReceipt: (path: string) =>
      request.delete(`${URL}/storage/v1/object/payment-receipts`, {
        headers,
        data: { prefixes: [path] },
      }),
  };
}

/**
 * La base solo acepta capturas con el host de app_storage_host(), que es el de
 * producción también en la pila local (docs/26 seguridad-bd-3): el archivo se
 * sube de verdad al Storage local y en la llamada a `attach_order_receipt`
 * solo cambia el host. Devuelve la ruta subida, para borrarla al final.
 */
async function routeAttach(page: Page, host: string): Promise<() => string> {
  let uploadedPath = "";
  await page.route("**/rest/v1/rpc/attach_order_receipt", async (route) => {
    const body = route.request().postDataJSON() as { p: { receipt_url: string } };
    uploadedPath = body.p.receipt_url.replace(/^.*\/payment-receipts\//, "");
    body.p.receipt_url = body.p.receipt_url.replace(RECEIPT_PREFIX, `${host}$1`);
    await route.continue({ postData: JSON.stringify(body) });
  });
  return () => uploadedPath;
}

/** Desde la carta: el plato al pedido, el repaso y la pantalla del pago (o del anticipo). */
async function dishToPayment(page: Page) {
  await openDish(page, DISH);
  await addDish(page);
  await nextStep(page); // carta → tu pedido
  await nextStep(page); // tu pedido → pago o anticipo
}

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

test("en la mesa se paga con «Tarjeta en el local» y el pedido entra", async ({
  page,
  request,
}) => {
  // Crea un pedido real: solo con el admin de la base local, para borrarlo.
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  const api = await adminApi(request);
  // La tarjeta en el local nace encendida, pero en una base que dura (ci:local)
  // el dueño puede haberla apagado en Configuración → Pagos: se enciende para
  // la prueba y se deja como estaba. La web lee las opciones una vez al abrir.
  const options = (await api.rpc("get_payment_options", {})) as {
    card_on_site?: boolean;
  };
  const switchedOn = options.card_on_site === false;
  if (switchedOn) {
    const on = await api.rpc("update_payment_options", { p: { card_on_site: true } });
    expect(on?.ok, "encender «Tarjeta en el local» para la prueba").toBe(true);
  }
  undo.push(async () => {
    const id = orderIdOf(page);
    if (id) await deleteTestOrders(request, `id=eq.${id}`);
    if (switchedOn)
      await api.rpc("update_payment_options", { p: { card_on_site: false } });
  });

  await startOrder(page, "restaurante");
  await pickTable(page, 3);
  await dishToPayment(page);

  await page.getByRole("button", { name: "Tarjeta en el local" }).click();
  await expect(page.getByTestId("payment-note")).toHaveText(
    "Pagas con tarjeta en el local, con nuestro datáfono, al recibir tu pedido."
  );
  await nextStep(page);
  await finalConsumer(page);
  await fillContact(page, "Prueba e2e tarjeta en el local", testPhone());
  await confirmOrder(page);

  await expect(page.getByText(DISH).first()).toBeVisible({ timeout: 20_000 });
  // La tarjeta pendiente se paga en el local, no queda como «Pago pendiente».
  await expect(page.getByText("Pagas en el local")).toBeVisible();
});

test("a domicilio y en reserva la web no ofrece tarjeta", async ({ page }) => {
  await startOrder(page, "domicilio", "?tipo=domicilio");
  await page.getByTestId("guided-address").fill("Av. Siempre Viva 123");
  await fillContact(page, "Prueba e2e domicilio", testPhone());
  await nextStep(page);
  await dishToPayment(page);
  await expect(page.getByRole("button", { name: "Transferencia" })).toBeVisible();
  await expect(page.getByRole("button", { name: "Tarjeta en el local" })).toHaveCount(0);

  // La reserva: el carrito sigue (vive en el teléfono) y solo se transfiere.
  // El aviso de bienvenida ya se aceptó: no vuelve a salir. Se espera a que la
  // página esté lista (sin eso, lo escrito antes de hidratar se pierde): la
  // marca de la hidratación (settle), no la red en silencio (lote 6, r4).
  await page.goto("/pedido?tipo=reserva");
  await settle(page);
  await page
    .getByTestId("guided-reservation-at")
    .fill(reservationInput(RESERVATION_DAYS_AHEAD));
  await nextStep(page);
  await fillContact(page, "Prueba e2e reserva", testPhone());
  await nextStep(page); // titular → cuentas
  await nextStep(page); // una sola cuenta → carta
  await nextStep(page); // carta (ya con el plato) → tu pedido
  await nextStep(page); // tu pedido → anticipo
  // 6.1 B: el anticipo (todo o la mitad) se paga por transferencia.
  await expect(page.getByTestId("guided-advance-total")).toBeVisible();
  await expect(page.getByRole("button", { name: "Tarjeta en el local" })).toHaveCount(0);
  await expect(page.getByRole("button", { name: "Efectivo" })).toHaveCount(0);
});

test("la reserva web se confirma sin captura y el anticipo se sube desde el seguimiento (6.4)", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  const api = await adminApi(request);
  // Guarda la ruta para borrar el archivo al final (borrar no lo borra).
  const host = (await api.rpc("app_storage_host", {})) as string;
  const uploadedPath = await routeAttach(page, host);

  undo.push(async () => {
    const id = orderIdOf(page);
    if (id) await deleteTestReservation(request, id);
    if (uploadedPath()) await api.removeReceipt(uploadedPath());
  });

  await startOrder(page, "reserva", "?tipo=reserva");
  // La fecha arranca vacía y el campo solo ofrece la ventana de la web
  // (al menos una hora antes y hasta 90 días): se paga antes de que la base
  // la valide (1.7, flujo-1).
  const date = page.getByTestId("guided-reservation-at");
  await expect(date).toHaveValue("");
  await expect(date).toHaveAttribute("min", /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$/);
  await expect(date).toHaveAttribute("max", /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$/);
  await date.fill(reservationInput(RESERVATION_DAYS_AHEAD));
  await nextStep(page);
  await fillContact(page, "Prueba e2e reserva con transferencia", testPhone());
  await nextStep(page); // titular → cuentas
  await expect(page.getByTestId("guided-accounts-one")).toHaveAttribute(
    "aria-pressed",
    "true"
  );
  await nextStep(page); // una sola cuenta → carta

  // Sin platos no se continúa: la reserva del público lleva los platos del grupo.
  await expect(page.getByTestId("guided-next")).toBeDisabled();
  await dishToPayment(page); // … tu pedido → anticipo
  // 6.1 B: por omisión, todo; la transferencia y su captura se piden al confirmar.
  await expect(page.getByTestId("guided-advance-total")).toHaveAttribute(
    "aria-pressed",
    "true"
  );
  await expect(page.getByText(/Pagas con transferencia/)).toBeVisible();
  await nextStep(page);
  await finalConsumer(page);

  // 6.4: sin la captura se confirma igual; el seguimiento la pide.
  await atConfirm(page);
  await expect(page.getByTestId("receipt-later-note")).toBeVisible();
  await confirmOrder(page);

  await expect(page.getByText(DISH).first()).toBeVisible({ timeout: 20_000 });
  const box = page.getByTestId("receipt-box");
  await expect(box).toContainText("Sube la captura del anticipo de tu reserva");
  await box.getByTestId("receipt-input").setInputFiles(RECEIPT);
  await box.getByTestId("receipt-send").click();
  await expect(page.getByTestId("receipt-box-sent")).toBeVisible({ timeout: 20_000 });
  // El seguimiento de la cuenta dice que el anticipo está en verificación.
  await expect(page.getByTestId("tracking-reservation")).toContainText(
    "Anticipo en verificación",
    { timeout: 20_000 }
  );
});

test("un pedido por transferencia se confirma sin captura; con ella, la cocina lo empieza (6.4)", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  const api = await adminApi(request);
  const host = (await api.rpc("app_storage_host", {})) as string;
  const uploadedPath = await routeAttach(page, host);
  undo.push(async () => {
    const id = orderIdOf(page);
    if (id) await deleteTestOrders(request, `id=eq.${id}`);
    if (uploadedPath()) await api.removeReceipt(uploadedPath());
  });

  await startOrder(page, "para_llevar", "?tipo=para_llevar");
  await fillContact(page, "Prueba e2e captura después", testPhone());
  await nextStep(page); // retiro → carta
  await dishToPayment(page);
  await page.getByRole("button", { name: "Transferencia" }).click();
  await nextStep(page); // pago → comprobante (consumidor final o factura)
  await finalConsumer(page);
  await atConfirm(page);
  await expect(page.getByTestId("receipt-later-note")).toBeVisible();
  await confirmOrder(page);

  // Sin captura la cocina no lo empieza: la base responde receipt_missing.
  const id = orderIdOf(page) ?? "";
  const early = await api.toKitchen(id);
  expect(early.status(), "sin captura la cocina no empieza").toBeGreaterThanOrEqual(400);
  expect(((await early.json()) as { details?: string }).details).toBe("receipt_missing");

  const box = page.getByTestId("receipt-box");
  await expect(box).toContainText("Sube la captura de tu transferencia");
  await box.getByTestId("receipt-input").setInputFiles(RECEIPT);
  await box.getByTestId("receipt-send").click();
  await expect(page.getByTestId("receipt-box-sent")).toBeVisible({ timeout: 20_000 });

  const kitchen = await api.toKitchen(id);
  expect(kitchen.ok(), "con la captura la cocina lo empieza").toBe(true);
});
