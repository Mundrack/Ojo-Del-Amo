import { randomUUID } from "node:crypto";
import { expect, test, type APIRequestContext } from "@playwright/test";
import { PRIVACY_VERSION } from "@/lib/legal";
import {
  ADMIN_EMAIL,
  ADMIN_PASSWORD,
  HAS_ADMIN,
  loginAdmin,
  NO_ADMIN_REASON,
  deleteTestReservation,
  serviceRoleToken,
  settle,
} from "./helpers";
import { expectFits } from "./overflow";
import { undoList } from "./undo";

/**
 * La reserva por cuentas en el panel (6.1, parte B-3, docs/42): la pestaña
 * Reservas titila con una reserva nueva de la web y deja de titilar al
 * abrirla; la transferencia se verifica y queda repartida en los platos; a
 * una cuenta vacía se le agregan platos; una cuenta se cobra por lo que le
 * falta («Cobrar» lo dice); y con anticipo verificado la reserva no se
 * cancela (primero se devuelve). Siembra una reserva real de la web en el
 * Supabase local y la borra al terminar.
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";
const DAY_MS = 86_400_000;
const HOLDER = `Prueba e2e Panel ${Date.now()}`;
/** Lo que deja la mitad verificada en la cuenta de Ana (16,50 de 18,50): 8,25. */
const ANA_HALF = /8[.,]25/;
/** La imagen de prueba (1 × 1 px) que se sube como captura del anticipo. */
const PNG_BASE64 =
  "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==";
/** Las capturas que subió `seedReservation`: se borran después de cada prueba. */
const uploadedReceipts: string[] = [];
let receiptSeq = 0;

test.describe.configure({ mode: "serial" });

test.afterEach(async ({ request }) => {
  if (!uploadedReceipts.length) return;
  await request.delete(`${URL}/storage/v1/object/payment-receipts`, {
    headers: { apikey: KEY, Authorization: `Bearer ${serviceRoleToken()}` },
    data: { prefixes: uploadedReceipts.splice(0) },
  });
});

/**
 * F-85 (migración 20261028010000): `create_reservation` exige que la captura
 * exista en el bucket y sea de la última hora, como `attach_order_receipt`.
 * Se sube de verdad, como la web: la ruta que reserva la base y el Storage
 * como anon. Cada subida va con una dirección de prueba propia
 * (`cf-connecting-ip`, como en verify:schema), para no gastar el tope de 10
 * por hora y conexión que comparten las otras pruebas.
 */
async function uploadReceipt(request: APIRequestContext, host: string): Promise<string> {
  receiptSeq += 1;
  const slot = await request.post(`${URL}/rest/v1/rpc/reserve_receipt_upload`, {
    headers: {
      apikey: KEY,
      "Content-Type": "application/json",
      "cf-connecting-ip": `198.18.200.${receiptSeq}`,
    },
    data: { p_mime: "image/png" },
  });
  const path = String(((await slot.json()) as { path?: string }).path ?? "");
  expect(path).toMatch(/^\d{4}-\d{2}-\d{2}\/[0-9a-f]{32}\.png$/);
  const upload = await request.post(`${URL}/storage/v1/object/payment-receipts/${path}`, {
    headers: { apikey: KEY, "Content-Type": "image/png" },
    data: Buffer.from(PNG_BASE64, "base64"),
  });
  expect(upload.ok(), await upload.text()).toBe(true);
  uploadedReceipts.push(path);
  return `${host}/storage/v1/object/public/payment-receipts/${path}`;
}

async function ownerRpc(request: APIRequestContext) {
  const login = await request.post(`${URL}/auth/v1/token?grant_type=password`, {
    headers: { apikey: KEY, "Content-Type": "application/json" },
    data: { email: ADMIN_EMAIL, password: ADMIN_PASSWORD },
  });
  const token = (await login.json()).access_token as string;
  return async (fn: string, data: object) =>
    (
      await request.post(`${URL}/rest/v1/rpc/${fn}`, {
        headers: { apikey: KEY, Authorization: `Bearer ${token}` },
        data,
      })
    ).json();
}

/**
 * La reserva de la web, como la crea `/pedido`: tres cuentas, una vacía, la
 * mitad de anticipo. `anaExtra` suma platos a la cuenta de Ana (para dividir).
 */
async function seedReservation(
  request: APIRequestContext,
  anaExtra: { name: string; quantity: number }[] = []
): Promise<string> {
  const rpc = await ownerRpc(request);
  const host = (await rpc("app_storage_host", {})) as string;
  const menu = (await (
    await request.get(
      `${URL}/rest/v1/menu_items?select=id,name&name=in.(%22Rack%20de%20Cordero%22,%22Limonada%22)&archived_at=is.null&order=created_at`,
      { headers: { apikey: KEY } }
    )
  ).json()) as { id: string; name: string }[];
  const id = (name: string) => menu.find((m) => m.name === name)?.id;
  const receiptUrl = await uploadReceipt(request, host);
  const res = await request.post(`${URL}/rest/v1/rpc/create_reservation`, {
    headers: { apikey: KEY, "Content-Type": "application/json" },
    data: {
      p_reservation: {
        client_ref: randomUUID(),
        customer_name: HOLDER,
        customer_phone: `09${String(Date.now()).slice(-8)}`,
        reservation_at: new Date(Date.now() + 3 * DAY_MS).toISOString(),
        people_count: 6,
        advance_plan: "mitad",
        payment_method: "transferencia",
        payment_receipt_url: receiptUrl,
        consent_version: PRIVACY_VERSION,
      },
      p_accounts: [
        {
          name: "Ana",
          items: [
            { menu_item_id: id("Rack de Cordero"), quantity: 1 },
            ...anaExtra.map((x) => ({ menu_item_id: id(x.name), quantity: x.quantity })),
          ],
        },
        { name: "Luis", items: [{ menu_item_id: id("Limonada"), quantity: 1 }] },
        { name: "Familia Pérez", items: [] },
      ],
    },
  });
  const body = (await res.json()) as { ok?: boolean; orders?: { id: string }[] };
  expect(body.ok, JSON.stringify(body)).toBe(true);
  return body.orders?.[0]?.id ?? "";
}

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

test("la pestaña Reservas: verificar, agregar platos, cobrar una cuenta y no cancelar con anticipo", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL || !serviceRoleToken(), NO_ADMIN_REASON);
  const anaOrder = await seedReservation(request);
  undo.push(async () => {
    if (anaOrder) await deleteTestReservation(request, anaOrder);
  });

  await loginAdmin(page);
  await page.goto("/admin/ordenes");
  // La pestaña titila mientras haya una reserva que nadie abrió.
  const tab = page.getByTestId("orders-filters").getByRole("link", { name: /Reservas/ });
  await expect(tab).toHaveAttribute("data-alert", "true");
  await tab.click();
  // F-122: la lista llega por navegación; sin settle, a veces la copia oculta.
  await settle(page);
  const row = page.getByTestId("reservation-row").filter({ hasText: HOLDER });
  await expect(row.getByTestId("reservation-unseen")).toBeVisible({ timeout: 15_000 });
  await row.click();

  const detail = page.getByTestId("reservation-detail");
  await expect(detail).toContainText(`Reserva de ${HOLDER}`);
  const accounts = detail.getByTestId("reservation-account");
  await expect(accounts).toHaveCount(3);
  await expect(accounts.nth(2)).toContainText("Todavía sin platos.");

  // La transferencia de la web: se verifica y queda repartida en los platos.
  const payments = page.getByTestId("reservation-payments");
  await expect(payments.getByTestId("reservation-payment")).toContainText(
    "Por verificar"
  );
  await payments.getByTestId("reservation-payment-verify").click();
  await expect(payments.getByTestId("reservation-payment")).toContainText("Verificado");
  await expect(accounts.nth(0).getByTestId("reservation-account-due")).toHaveText(
    ANA_HALF
  );

  // A la cuenta vacía se le agregan platos en el local.
  await accounts.nth(2).getByTestId("reservation-add-items").click();
  await page.getByPlaceholder("Buscar en el menú...").fill("Limonada");
  await page
    .getByRole("button", { name: /Limonada/ })
    .first()
    .click();
  await page.getByTestId("reservation-add-submit").click();
  await expect(accounts.nth(2)).toContainText("1 × Limonada");

  // Al volver a la lista, la reserva ya no es nueva.
  await page.getByRole("link", { name: "← Todas las reservas" }).click();
  await expect(row).toBeVisible();
  await expect(row.getByTestId("reservation-unseen")).toHaveCount(0);
  await row.click();

  // La cuenta de Ana se cobra por lo que falta.
  await accounts
    .nth(0)
    .getByRole("link", { name: /Abrir la cuenta/ })
    .click();
  await page.getByRole("button", { name: "Cobrar", exact: true }).click();
  const form = page.getByTestId("charge-form");
  await expect(page.getByTestId("charge-advance")).toContainText(
    "Ya pagado con el anticipo"
  );
  await expect(page.getByTestId("charge-advance")).toContainText(ANA_HALF);
  await form.getByRole("combobox", { name: "Forma de pago" }).selectOption("tarjeta");
  await form.getByTestId("charge-submit").click();
  await expect(page.getByText(/^Cobrado/)).toBeVisible();

  // De la tarjeta a su reserva: Ana cobrada; con anticipo verificado no se cancela.
  await page.getByTestId("order-reservation-link").first().click();
  await expect(accounts.nth(0)).toContainText("Cobrada");
  await page.getByTestId("reservation-cancel").click();
  const dialog = page.getByTestId("reservation-cancel-form");
  await dialog.getByRole("combobox").first().selectOption({ index: 1 });
  await dialog.locator('input[type="password"]').fill(ADMIN_PASSWORD ?? "");
  await page.getByTestId("reservation-cancel-submit").click();
  await expect(page.getByTestId("reservation-cancel-error")).toContainText(
    /devol|devuelv/i
  );
});

test("dividir la cuenta al llegar: una cuenta nueva, otro nombre y un plato que pasa", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL || !serviceRoleToken(), NO_ADMIN_REASON);
  const anaOrder = await seedReservation(request, [{ name: "Limonada", quantity: 2 }]);
  undo.push(async () => {
    if (anaOrder) await deleteTestReservation(request, anaOrder);
  });

  await loginAdmin(page);
  await page.goto("/admin/ordenes?estado=reservas");
  await settle(page);
  await page.getByTestId("reservation-row").filter({ hasText: HOLDER }).click();
  await settle(page);
  const accounts = page.getByTestId("reservation-account");
  await expect(accounts).toHaveCount(3);

  // Llega una persona más: su propia cuenta, que nace sin platos.
  await page.getByTestId("reservation-add-account").click();
  await page.getByTestId("reservation-add-account-name").fill("Pedro");
  await page.getByTestId("reservation-add-account-submit").click();
  await expect(accounts).toHaveCount(4);
  await expect(accounts.nth(3)).toContainText("Todavía sin platos.");

  // «Familia Pérez» resulta ser una sola persona.
  await accounts.nth(2).getByTestId("reservation-account-rename").click();
  await accounts.nth(2).getByTestId("reservation-account-name-input").fill("Juan");
  await accounts.nth(2).getByTestId("reservation-account-rename-save").click();
  await expect(accounts.nth(2).locator("h3")).toHaveText("Juan");

  // Una de las dos limonadas de Ana es de Pedro.
  await accounts
    .nth(0)
    .getByTestId("reservation-account-line")
    .filter({ hasText: "Limonada" })
    .getByTestId("reservation-move-item")
    .click();
  const dialog = page.getByTestId("reservation-move-form");
  await dialog
    .getByTestId("reservation-move-target")
    .filter({ hasText: "Pedro" })
    .click();
  await expect(dialog.getByTestId("reservation-move-quantity")).toHaveText("1");
  await expectFits(page, "pasar un plato", "[role='dialog'] *");
  await page.getByTestId("reservation-move-submit").click();
  await expect(accounts.nth(3)).toContainText("1 × Limonada");
  await expect(accounts.nth(0)).toContainText("1 × Limonada");
  // A Luis le queda una sola limonada: no se puede quedar sin platos.
  await expect(accounts.nth(1).getByTestId("reservation-move-item")).toHaveCount(0);
});

test("B6.7: cambiar la fecha, juntar dos cuentas y cancelar una cuenta sola desde la reserva", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL || !serviceRoleToken(), NO_ADMIN_REASON);
  test.setTimeout(120_000);
  const anaOrder = await seedReservation(request);
  const rpc = await ownerRpc(request);
  const headers = { apikey: KEY, Authorization: `Bearer ${serviceRoleToken()}` };
  const get = async (path: string) =>
    (await (await request.get(`${URL}/rest/v1/${path}`, { headers })).json()) as Record<
      string,
      unknown
    >[];
  undo.push(async () => {
    if (anaOrder) await deleteTestReservation(request, anaOrder);
  });

  const [link] = await get(
    `orders?id=eq.${anaOrder}&select=reservation_accounts(reservation_id)`
  );
  const reservationId = (link?.reservation_accounts as { reservation_id: string })
    .reservation_id;
  const [payment] = await get(
    `reservation_payments?reservation_id=eq.${reservationId}&select=id`
  );
  expect(
    (
      await rpc("verify_reservation_payment", {
        p: { payment_id: payment?.id, approve: true },
      })
    ).ok
  ).toBe(true);
  // Familia Pérez pide en el local: su cuenta tendrá algo que cancelar.
  const [perez] = await get(
    `reservation_accounts?reservation_id=eq.${reservationId}&name=eq.Familia%20P%C3%A9rez&select=id`
  );
  const [lemon] = await get(
    "menu_items?select=id&name=eq.Limonada&archived_at=is.null&order=created_at&limit=1"
  );
  expect(
    (
      await rpc("add_order_items", {
        p: { account_id: perez?.id, items: [{ menu_item_id: lemon?.id, quantity: 1 }] },
      })
    ).ok
  ).toBe(true);

  await loginAdmin(page);
  await page.goto(`/admin/ordenes?estado=reservas&reserva=${reservationId}`);
  const detail = page.getByTestId("reservation-detail");
  const accounts = detail.getByTestId("reservation-account");
  await expect(accounts).toHaveCount(3);

  // Cambiar la fecha: a las 20:00 de Quito, dentro de cinco días.
  const day = new Intl.DateTimeFormat("en-CA", {
    timeZone: "America/Guayaquil",
  }).format(new Date(Date.now() + 5 * DAY_MS));
  await detail.getByTestId("reservation-reschedule").click();
  await page.getByTestId("reservation-reschedule-at").fill(`${day}T20:00`);
  await page.getByTestId("reservation-reschedule-submit").click();
  await expect(page.getByTestId("reservation-reschedule-form")).toBeHidden({
    timeout: 20_000,
  });
  await expect
    .poll(async () => {
      const [r] = await get(`reservations?id=eq.${reservationId}&select=reserved_at`);
      return new Date(String(r?.reserved_at)).toISOString();
    })
    .toBe(new Date(`${day}T20:00:00-05:00`).toISOString());

  // Juntar la cuenta de Luis con la de Ana.
  await accounts.nth(1).getByTestId("reservation-merge").click();
  await page.getByTestId("reservation-merge-form").getByRole("combobox").selectOption({
    label: "Ana",
  });
  await page.getByTestId("reservation-merge-submit").click();
  await expect(accounts.nth(1)).toContainText("Juntada");
  await expect(accounts.nth(0)).toContainText("Limonada");

  // Cancelar la cuenta de Familia Pérez, con el motivo y la contraseña.
  await accounts.nth(2).getByTestId("reservation-cancel-account").click();
  const form = page.getByTestId("reservation-cancel-account-form");
  await form.getByRole("combobox", { name: "Motivo" }).selectOption({
    label: "El cliente lo pidió",
  });
  await form.getByLabel("Correo de quien autoriza").fill(ADMIN_EMAIL ?? "");
  await form.getByLabel("Contraseña", { exact: true }).fill(ADMIN_PASSWORD ?? "");
  await page.getByTestId("reservation-cancel-account-submit").click();
  await expect(form).toBeHidden({ timeout: 20_000 });
  await expect(accounts.nth(2)).toContainText("Cancelada");
  // Ana queda sola: ya no se cancela ni se junta desde aquí.
  await expect(accounts.nth(0).getByTestId("reservation-cancel-account")).toHaveCount(0);
  await expect(accounts.nth(0).getByTestId("reservation-merge")).toHaveCount(0);
});

test("una reserva de días anteriores que sigue abierta va aparte, debajo de las que vienen", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL || !serviceRoleToken(), NO_ADMIN_REASON);
  const anaOrder = await seedReservation(request);
  undo.push(async () => {
    if (anaOrder) await deleteTestReservation(request, anaOrder);
  });

  // Como si fuera de hace dos días (la base no deja reservar en el pasado).
  const headers = {
    apikey: KEY,
    Authorization: `Bearer ${serviceRoleToken()}`,
    "Content-Type": "application/json",
  };
  const [order] = (await (
    await request.get(
      `${URL}/rest/v1/orders?id=eq.${anaOrder}&select=reservation_accounts(reservation_id)`,
      { headers }
    )
  ).json()) as { reservation_accounts: { reservation_id: string } }[];
  const id = order?.reservation_accounts.reservation_id;
  await request.patch(`${URL}/rest/v1/reservations?id=eq.${id}`, {
    headers,
    data: { reserved_at: new Date(Date.now() - 2 * DAY_MS).toISOString() },
  });
  await loginAdmin(page);
  await page.goto("/admin/ordenes?estado=reservas");
  await settle(page);
  await expect(page.getByTestId("reservations-earlier")).toContainText(HOLDER);
});

/** Lo que se revisa en el panel: la lista, la reserva y las ventanas. */
const PANEL_SCOPE =
  "[data-testid='reservations-list'] *, [data-testid='reservation-detail'] *, [role='dialog'] *";
const WIDTHS = [
  { width: 360, height: 740 },
  { width: 390, height: 844 },
  { width: 768, height: 1024 },
  { width: 1440, height: 900 },
] as const;

for (const viewport of WIDTHS) {
  test(`las reservas del panel a ${viewport.width} px: nada se sale`, async ({
    browser,
    request,
  }) => {
    test.skip(!HAS_ADMIN || !URL || !serviceRoleToken(), NO_ADMIN_REASON);
    const anaOrder = await seedReservation(request);
    const context = await browser.newContext({ viewport });
    const page = await context.newPage();
    undo.push(async () => {
      await context.close();
      if (anaOrder) await deleteTestReservation(request, anaOrder);
    });

    await loginAdmin(page);
    await page.goto("/admin/ordenes?estado=reservas");
    await settle(page);
    await expect(page.getByTestId("reservation-row").first()).toBeVisible();
    await expectFits(page, "la lista de reservas", PANEL_SCOPE);
    await page.getByTestId("reservation-row").filter({ hasText: HOLDER }).click();
    await settle(page);
    await expect(page.getByTestId("reservation-account")).toHaveCount(3);
    await expectFits(page, "la reserva", PANEL_SCOPE);
    await page.getByTestId("reservation-add-account").click();
    await page
      .getByTestId("reservation-add-account-name")
      .fill("Persona con un nombre largo");
    await page.getByTestId("reservation-account-rename").first().click();
    await expectFits(page, "agregar cuenta y cambiar nombre", PANEL_SCOPE);
    await page.getByTestId("reservation-add-items").first().click();
    await expect(page.getByTestId("reservation-add-lines")).toBeVisible();
    await page
      .getByRole("button", { name: /Limonada/ })
      .first()
      .click();
    await expectFits(page, "agregar platos", PANEL_SCOPE);
    // B6.7: el cuadro de cambiar la fecha.
    await page.keyboard.press("Escape");
    await expect(page.getByTestId("reservation-add-lines")).toBeHidden();
    await page.getByTestId("reservation-reschedule").click();
    await expect(page.getByTestId("reservation-reschedule-form")).toBeVisible();
    await expectFits(page, "cambiar la fecha", PANEL_SCOPE);
  });
}

test("devolver el anticipo en dos pasos: se pide, se autoriza y la reserva se cancela (B11.5)", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL || !serviceRoleToken(), NO_ADMIN_REASON);
  const anaOrder = await seedReservation(request);
  undo.push(async () => {
    if (anaOrder) await deleteTestReservation(request, anaOrder);
  });

  await loginAdmin(page);
  await page.goto("/admin/ordenes?estado=reservas");
  await settle(page);
  await page.getByTestId("reservation-row").filter({ hasText: HOLDER }).click();
  await settle(page);
  const payments = page.getByTestId("reservation-payments");
  await payments.getByTestId("reservation-payment-verify").click();
  await expect(payments.getByTestId("reservation-payment")).toContainText("Verificado");

  // Paso 1: quien cobra lo pide (por transferencia; faltan más de 48 horas).
  await page.getByTestId("reservation-refund").click();
  const form = page.getByTestId("reservation-refund-form");
  await form.getByRole("combobox").first().selectOption("customer_request");
  await page.getByTestId("reservation-refund-submit").click();
  await expect(page.getByTestId("reservation-refund-pending")).toBeVisible();

  // Paso 2: lo autoriza con su contraseña (el dueño puede autorizar lo que pidió).
  await page.getByTestId("reservation-refund-approve").click();
  const decide = page.getByTestId("reservation-refund-decide-form");
  await decide.locator('input[type="password"]').fill(ADMIN_PASSWORD ?? "");
  await page.getByTestId("reservation-refund-decide-submit").click();
  await expect(page.getByText("Anticipo devuelto.")).toBeVisible();
  await expect(page.getByTestId("reservation-refund")).toHaveCount(0);
  await expect(page.getByTestId("reservation-cancel")).toHaveCount(0);
});
