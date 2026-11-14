import { expect, test, type APIRequestContext, type Page } from "@playwright/test";
import {
  ADMIN_EMAIL,
  ADMIN_PASSWORD,
  HAS_ADMIN,
  loginAdmin,
  NO_ADMIN_REASON,
  NO_SERVICE_REASON,
  createTestDishes,
  deleteTestDishes,
  deleteTestOrders,
  invoicingOff,
  rpcAs,
  serviceRoleToken,
  session,
} from "./helpers";
import { invoicingSeed, TEST_RUC } from "./invoicing-seed";
import { undoList } from "./undo";

/**
 * D100 (F-256): «Más» → «Corregir el cobro», en dos pasos y con la
 * contraseña de quien autoriza (el dueño puede hacer los dos). Sin factura,
 * cambia la forma de pago; con la factura de pruebas ya autorizada (se marca
 * con service_role, como si el SRI hubiera respondido), sale una factura
 * nueva y la nota de crédito de la anterior queda por revisar en Gerencia →
 * Facturación. Solo en la CI (Supabase local); lo que crea se borra al
 * terminar. Lo que decide la base lo prueba
 * scripts/sql/verificar-corregir-cobro.sql.
 *
 * Lote 6 (r4): la prueba con factura siembra la facturación de pruebas con
 * la misma ayuda que cobro.spec (invoicing-seed.ts) en vez de saltarse si
 * la base no traía la que dejaba verify:schema, y la limpieza va en
 * afterEach (undo.ts).
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";
/** Precio del plato de prueba. */
const DISH_PRICE = 12.5;

test.describe.configure({ mode: "serial" });

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

type Json = Record<string, unknown>;

async function owner(request: APIRequestContext) {
  const token = await session(request, ADMIN_EMAIL ?? "", ADMIN_PASSWORD ?? "");
  const headers = { apikey: KEY, Authorization: `Bearer ${token}` };
  return {
    rpc: rpcAs(request, token),
    get: async (path: string) =>
      (await request.get(`${URL}/rest/v1/${path}`, { headers })).json(),
  };
}
type Owner = Awaited<ReturnType<typeof owner>>;

/** Un pedido del local cobrado en efectivo (con comprobante si se pide). */
async function paidOrder(
  api: Owner,
  request: APIRequestContext,
  name: string,
  billing?: object
): Promise<string> {
  const [item] = await createTestDishes(request, name, [DISH_PRICE]);
  expect(item, NO_SERVICE_REASON).toBeTruthy();
  const created = (await api.rpc("create_order", {
    p_order: {
      customer_name: name,
      order_type: "para_llevar",
      payment_method: "efectivo",
    },
    p_items: [{ menu_item_id: item.id, quantity: 1 }],
  })) as Json;
  expect(created.ok).toBe(true);
  const id = created.order_id as string;
  const charged = (await api.rpc("confirm_payment", {
    p: { order_id: id, payment_method: "efectivo", ...(billing ? { billing } : {}) },
  })) as Json;
  expect(charged.ok, JSON.stringify(charged)).toBe(true);
  return id;
}

/** Abre la tarjeta, «Más» → «Corregir el cobro», pide pasarla a tarjeta y la autoriza el dueño. */
async function fixToCard(page: Page, id: string) {
  await page.goto(`/admin/ordenes?pedido=${id}`);
  const view = page.locator('[data-testid="single-order"]:visible');
  await expect(view).toBeVisible();
  await view.getByTestId("order-more").getByRole("button").first().click();
  await page.getByRole("menuitem", { name: "Corregir el cobro" }).click();
  const form = page.getByTestId("payment-fix-form");
  await form.getByTestId("payment-fix-method").selectOption({ label: "Tarjeta" });
  await form
    .getByTestId("payment-fix-note")
    .fill("e2e: pagó con tarjeta y se marcó efectivo");
  await form.getByTestId("payment-fix-submit").click();
  const decide = page.getByTestId("payment-fix-decide");
  await expect(decide.getByTestId("payment-fix-requested")).toContainText("Tarjeta");
  await decide.getByLabel("Contraseña", { exact: true }).fill(ADMIN_PASSWORD ?? "");
  await decide.getByTestId("payment-fix-approve").click();
}

test("sin factura: la caja pide la corrección y el dueño la autoriza con su contraseña", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  const api = await owner(request);
  const prefix = `zz e2e corregir cobro ${Date.now()}`;
  const restoreInvoicing = await invoicingOff(api.rpc);
  undo.push(() => restoreInvoicing());
  undo.push((r) => deleteTestDishes(r, prefix));
  undo.push((r) =>
    deleteTestOrders(r, `customer_name=like.${encodeURIComponent(prefix)}*`)
  );
  const id = await paidOrder(api, request, `${prefix} sin factura`);
  await loginAdmin(page);
  await fixToCard(page, id);
  await expect(page.getByText("Cobro corregido: de Efectivo a Tarjeta.")).toBeVisible();
  await expect
    .poll(
      async () =>
        ((await api.get(`orders?id=eq.${id}&select=payment_method`)) as Json[])[0]
          ?.payment_method
    )
    .toBe("tarjeta");
});

test("con la factura autorizada con datos: sale una nueva y la nota de crédito queda por revisar", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  const service = serviceRoleToken();
  test.skip(!service, NO_SERVICE_REASON);
  const api = await owner(request);
  const prefix = `zz e2e corregir factura ${Date.now()}`;
  const invoices: string[] = [];
  // La facturación de pruebas: el módulo, el RUC, el emisor, el establecimiento
  // y el punto de emisión, si faltan; al final, todo como estaba.
  const seed = await invoicingSeed(request, api, prefix);
  undo.push(() => seed.restore());
  undo.push((r) => deleteTestDishes(r, prefix));
  undo.push((r) =>
    deleteTestOrders(r, `customer_name=like.${encodeURIComponent(prefix)}*`)
  );
  // Sus solicitudes de nota de crédito se van con la factura (en cascada).
  undo.push(async () => {
    for (const invoice of invoices)
      await api.rpc("delete_test_invoice", { p_id: invoice });
  });
  await seed.apply();
  const id = await paidOrder(api, request, `${prefix} con datos`, {
    type: "factura",
    id: TEST_RUC,
    name: `${prefix} S.A.`,
  });
  const [old] = (await api.get(
    `electronic_invoices?order_id=eq.${id}&doc_type=eq.01&select=id`
  )) as Json[];
  expect(old, "la factura de prueba se emitió").toBeTruthy();
  invoices.push(old.id as string);
  // Como si el SRI la hubiera autorizado (solo service_role escribe ese estado).
  const patched = await request.patch(
    `${URL}/rest/v1/electronic_invoices?id=eq.${old.id}`,
    {
      headers: {
        apikey: KEY,
        Authorization: `Bearer ${service}`,
        "Content-Type": "application/json",
      },
      data: { status: "autorizada", authorized_at: new Date().toISOString() },
    }
  );
  expect(patched.ok()).toBe(true);
  await loginAdmin(page);
  await fixToCard(page, id);
  await expect(page.getByText(/^Cobro corregido\. Factura nueva/)).toBeVisible();
  const [fresh] = (await api.get(
    `electronic_invoices?order_id=eq.${id}&doc_type=eq.01&select=id,payment_code`
  )) as Json[];
  expect(fresh.id).not.toBe(old.id);
  invoices.push(fresh.id as string);
  // La nota de crédito de la anterior, por revisar en Gerencia → Facturación.
  await page.goto("/admin/gerencia/facturacion?grupo=notas");
  const requests = page.getByTestId("credit-note-requests");
  await expect(requests).toContainText("Forma de pago corregida");
});
