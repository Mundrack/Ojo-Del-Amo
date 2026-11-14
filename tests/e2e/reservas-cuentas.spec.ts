import { expect, test, type APIRequestContext, type Page } from "@playwright/test";
import {
  addDish,
  atConfirm,
  fillContact,
  nextStep,
  openDish,
  ORDER_URL,
  startOrder,
} from "./guided";
import {
  ADMIN_EMAIL,
  ADMIN_PASSWORD,
  HAS_ADMIN,
  NO_ADMIN_REASON,
  deleteTestReservation,
  serviceRoleToken,
} from "./helpers";
import { undoList } from "./undo";

/**
 * La reserva por cuentas en la web (6.1, parte B, docs/42): tres cuentas
 * separadas (una sin platos), «Pidiendo para», la mitad de anticipo por
 * transferencia con su captura, lo que guarda la base (una reserva, un pedido
 * por cuenta con platos y el pago por verificar por la mitad que calcula
 * ella) y el seguimiento de la cuenta. Crea una reserva real en el Supabase
 * local y la borra al terminar, con el comprobante subido.
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";
const DAY_MS = 86_400_000;
const RESERVATION_DAYS_AHEAD = 3;
const RECEIPT = "tests/fixtures/comprobante.png";
const RECEIPT_PREFIX =
  /^https?:\/\/[^/]+(\/storage\/v1\/object\/public\/payment-receipts\/)/;
const HOLDER = "Prueba e2e Cuentas Ana";
/** Rack de Cordero (16,50) para Ana y una Limonada (2,00) para Luis: la mitad, 9,25. */
const HALF = "9,25";

function testPhone(): string {
  return `09${String(Date.now()).slice(-8)}`;
}

function reservationInput(daysAhead: number): string {
  const day = new Intl.DateTimeFormat("en-CA", {
    timeZone: "America/Guayaquil",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).format(new Date(Date.now() + daysAhead * DAY_MS));
  return `${day}T13:00`;
}

function orderIdOf(page: Page): string | null {
  return page.url().match(/\/pedido\/([0-9a-f-]{36})/)?.[1] ?? null;
}

async function adminApi(request: APIRequestContext) {
  const login = await request.post(`${URL}/auth/v1/token?grant_type=password`, {
    headers: { apikey: KEY, "Content-Type": "application/json" },
    data: { email: ADMIN_EMAIL, password: ADMIN_PASSWORD },
  });
  const token = (await login.json()).access_token as string;
  const headers = { apikey: KEY, Authorization: `Bearer ${token}` };
  return {
    rpc: async (fn: string, data: object) =>
      (await request.post(`${URL}/rest/v1/rpc/${fn}`, { headers, data })).json(),
    removeReceipt: (path: string) =>
      request.delete(`${URL}/storage/v1/object/payment-receipts`, {
        headers,
        data: { prefixes: [path] },
      }),
  };
}

/** Lo que guardó la base para la reserva del pedido `orderId` (con service_role). */
async function storedReservation(request: APIRequestContext, orderId: string) {
  const headers = { apikey: KEY, Authorization: `Bearer ${serviceRoleToken()}` };
  const get = async (path: string) =>
    (await (await request.get(`${URL}/rest/v1/${path}`, { headers })).json()) as Record<
      string,
      unknown
    >[];
  const [order] = await get(
    `orders?id=eq.${orderId}&select=reservation_accounts(reservation_id)`
  );
  const id = (order?.reservation_accounts as { reservation_id: string } | null)
    ?.reservation_id;
  const [reservation] = await get(
    `reservations?id=eq.${id}&select=advance_plan,channel,status,` +
      "reservation_accounts(name,position,orders(total)),reservation_payments(amount,status,method)"
  );
  return reservation as {
    advance_plan: string;
    channel: string;
    status: string;
    reservation_accounts: {
      name: string;
      position: number;
      orders: { total: number }[];
    }[];
    reservation_payments: { amount: number; status: string; method: string }[];
  };
}

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

test("una reserva con tres cuentas: cada una su pedido y la mitad de anticipo", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL || !serviceRoleToken(), NO_ADMIN_REASON);
  const api = await adminApi(request);
  // El comprobante con el host que acepta la base (como en pagos.spec.ts).
  const host = (await api.rpc("app_storage_host", {})) as string;
  let uploadedPath = "";
  await page.route("**/rest/v1/rpc/create_reservation", async (route) => {
    const body = route.request().postDataJSON() as {
      p_reservation: Record<string, unknown>;
      p_accounts: unknown;
    };
    const receipt = String(body.p_reservation.payment_receipt_url ?? "");
    uploadedPath = receipt.replace(/^.*\/payment-receipts\//, "");
    body.p_reservation.payment_receipt_url = receipt.replace(RECEIPT_PREFIX, `${host}$1`);
    await route.continue({ postData: JSON.stringify(body) });
  });

  undo.push(async () => {
    const id = orderIdOf(page);
    if (id) await deleteTestReservation(request, id);
    if (uploadedPath) await api.removeReceipt(uploadedPath);
  });

  await startOrder(page, "reserva", "?tipo=reserva");
  await page
    .getByTestId("guided-reservation-at")
    .fill(reservationInput(RESERVATION_DAYS_AHEAD));
  await nextStep(page);
  await fillContact(page, HOLDER, testPhone());
  await nextStep(page); // titular → cuentas

  // Tres cuentas; la primera ya trae el nombre del titular.
  await page.getByTestId("guided-accounts-split").click();
  await page.getByRole("button", { name: "Una cuenta más" }).click();
  await expect(page.getByTestId("guided-accounts-count")).toHaveText("3");
  const names = page.getByTestId("guided-account-name");
  await expect(names.nth(0)).toHaveValue(HOLDER);
  // Dos con el mismo nombre no siguen.
  await names.nth(1).fill(HOLDER.toUpperCase());
  await names.nth(2).fill("Familia Pérez");
  await nextStep(page);
  await expect(page.getByText("Dos cuentas tienen el mismo nombre")).toBeVisible();
  await names.nth(1).fill("Luis");
  await nextStep(page); // cuentas → carta

  // «Pidiendo para»: el cordero para Ana y la limonada para Luis.
  const chips = page.getByTestId("guided-ordering-for");
  await expect(chips.getByRole("button", { name: HOLDER })).toHaveAttribute(
    "aria-pressed",
    "true"
  );
  await openDish(page, "Rack de Cordero", "especialidades");
  await addDish(page);
  await chips.getByRole("button", { name: "Luis" }).click();
  await openDish(page, "Limonada", "bebidas");
  await addDish(page);
  await nextStep(page); // carta → tu pedido

  const accounts = page.getByTestId("guided-review-account");
  await expect(accounts).toHaveCount(3);
  await expect(accounts.nth(0)).toContainText("Rack de Cordero");
  await expect(accounts.nth(1)).toContainText("Limonada");
  await expect(accounts.nth(2)).toContainText("Todavía sin platos.");
  await nextStep(page); // tu pedido → anticipo

  await page.getByTestId("guided-advance-mitad").click();
  await expect(page.getByTestId("guided-advance-mitad")).toContainText(HALF);
  await nextStep(page); // anticipo → comprobante
  // Con cuentas separadas, cada factura sale en el local: aquí no se pide.
  await expect(page.getByTestId("guided-billing-accounts")).toContainText(
    "Familia Pérez"
  );
  await nextStep(page); // comprobante → confirmar

  await atConfirm(page);
  await expect(page.getByTestId("guided-advance-today")).toContainText(HALF);
  await expect(page.getByTestId("guided-summary-account")).toHaveCount(3);
  await page.getByTestId("receipt-input").setInputFiles(RECEIPT);
  const consent = page.getByTestId("consent-checkbox");
  if (await consent.isVisible().catch(() => false)) await consent.check();
  await nextStep(page);
  await expect(page).toHaveURL(ORDER_URL, { timeout: 20_000 });

  // El seguimiento de la primera cuenta: de quién es y cómo va el anticipo.
  const box = page.getByTestId("tracking-reservation");
  await expect(box).toContainText(`Cuenta de ${HOLDER}`, { timeout: 20_000 });
  await expect(box).toContainText("3 cuentas en la reserva");
  await expect(box).toContainText("Anticipo en verificación");

  // Lo que guardó la base: una reserva web, la mitad por verificar y un
  // pedido por cuenta con platos (la tercera, sin pedido todavía).
  const stored = await storedReservation(request, orderIdOf(page) ?? "");
  expect(stored.channel).toBe("web");
  expect(stored.advance_plan).toBe("mitad");
  expect(stored.status).toBe("abierta");
  expect(stored.reservation_payments).toEqual([
    { amount: 9.25, status: "por_verificar", method: "transferencia" },
  ]);
  const byPosition = [...stored.reservation_accounts].sort(
    (a, b) => a.position - b.position
  );
  expect(byPosition.map((a) => [a.name, a.orders.map((o) => o.total)])).toEqual([
    [HOLDER, [16.5]],
    ["Luis", [2]],
    ["Familia Pérez", []],
  ]);
});
