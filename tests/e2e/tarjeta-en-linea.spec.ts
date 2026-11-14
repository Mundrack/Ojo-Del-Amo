import { expect, test, type APIRequestContext, type Page } from "@playwright/test";
import {
  addDish,
  atConfirm,
  fillContact,
  finalConsumer,
  nextStep,
  openDish,
  payWith,
  startOrder,
} from "./guided";
import {
  ADMIN_EMAIL,
  ADMIN_PASSWORD,
  HAS_ADMIN,
  NO_ADMIN_REASON,
  NO_SERVICE_ROWS_REASON,
  deleteTestOrders,
  deleteTestRows,
  insertTestRow,
  serviceRoleToken,
} from "./helpers";
import { undoList } from "./undo";

/**
 * La tarjeta en línea (3b.2) de punta a punta con el PayPhone simulado: el
 * dueño guarda las claves y prende la opción; el cliente pide para llevar con
 * «Tarjeta en línea», pasa por PayPhone (el simulado vuelve aprobado al
 * instante), la web confirma el pago y el seguimiento lo muestra pagado.
 * Solo en la CI (Supabase local): al terminar se apaga la opción, se quitan
 * las claves y se borra el pedido.
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";
const DISH = "Rack de Cordero";
const PAID_WAIT_MS = 30_000;

async function ownerApi(request: APIRequestContext) {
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
    get: async (path: string) =>
      (await request.get(`${URL}/rest/v1/${path}`, { headers })).json() as Promise<
        unknown[]
      >,
    integration: async (body: object) =>
      (
        await request.post(`${URL}/functions/v1/integrations`, { headers, data: body })
      ).json(),
  };
}

function orderIdOf(page: Page): string | null {
  return page.url().match(/\/pedido\/([0-9a-f-]{36})/)?.[1] ?? null;
}

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

test("la tarjeta en línea: elegirla, pagar en PayPhone (simulado) y ver el pedido pagado", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  test.setTimeout(120_000);
  const owner = await ownerApi(request);
  let orderId: string | null = null;
  // Prender la opción pide la cuenta para transferencias guardada: si la base no la tiene, se crea y se borra al final.
  const hadAccount = (await owner.get("payment_settings?id=eq.1&select=id")).length === 1;
  // D97 (docs/09; migración 20261030130000): la primera cuenta pide la
  // reautenticación fuerte, que la prueba no tiene; antes la creaba
  // update_payment_settings con la sesión del dueño. Ahora se siembra con
  // service_role, como la CI (D82), y sin el secreto la prueba se salta.
  test.skip(!hadAccount && !serviceRoleToken(), NO_SERVICE_ROWS_REASON);
  undo.push(async () => {
    await owner.rpc("update_payment_options", { p: { card_online: false } });
    await owner.rpc("remove_integration_secret", { p_provider: "payphone" });
    if (orderId) await deleteTestOrders(request, `id=eq.${orderId}`);
    if (!hadAccount) await deleteTestRows(request, "payment_settings", "id=eq.1");
  });

  if (!hadAccount) {
    await insertTestRow(request, "payment_settings", {
      id: 1,
      bank: "Banco de prueba",
      account_type: "Ahorros",
      account_number: "1234567890",
      holder_name: "Prueba e2e",
      show_holder_id: false,
    });
  }
  const saved = await owner.integration({
    action: "save",
    provider: "payphone",
    value: "t".repeat(60),
    config: { store_id: "tienda-de-prueba" },
  });
  expect(saved?.ok, JSON.stringify(saved)).toBe(true);
  const on = await owner.rpc("update_payment_options", { p: { card_online: true } });
  expect(on?.card_online, JSON.stringify(on)).toBe(true);

  // Para llevar por el pedido guiado (6.1): quién retira, el plato y la tarjeta en línea.
  await startOrder(page, "para_llevar");
  await fillContact(
    page,
    "Prueba e2e tarjeta en línea",
    `09${String(Date.now()).slice(-8)}`
  );
  await nextStep(page);
  await openDish(page, DISH);
  await addDish(page);
  await payWith(page, "Tarjeta en línea");
  await finalConsumer(page);
  await atConfirm(page);
  const consent = page.getByTestId("consent-checkbox");
  if (await consent.isVisible().catch(() => false)) await consent.check();
  await expect(page.getByTestId("online-card-note")).toBeVisible();
  await nextStep(page);

  // PayPhone (simulado) vuelve a /pago/payphone; la web confirma y lleva al pedido.
  await expect(page).toHaveURL(/\/pedido\/[0-9a-f-]{36}$/, { timeout: PAID_WAIT_MS });
  orderId = orderIdOf(page);
  await expect(page.getByText("Pago confirmado")).toBeVisible({
    timeout: PAID_WAIT_MS,
  });
  await expect(page.getByTestId("online-pay-box")).toHaveCount(0);
});
