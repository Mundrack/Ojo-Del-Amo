import { expect, test } from "@playwright/test";
import { HAS_ADMIN, loginAdmin, NO_ADMIN_REASON, serviceRoleToken } from "./helpers";
import { undoList } from "./undo";

/**
 * Gerencia → Facturación electrónica (fila 3.2, docs/39 P3). Una venta
 * cobrada sin comprobante (sembrada con service_role: la facturación puede
 * estar apagada en la base de la CI) sale con la etiqueta «Sin comprobante»
 * en su tarjeta de Órdenes y en rojo en su grupo de Gerencia → Facturación;
 * «Descartar» pide el motivo (el aviso es el de la base) y con él la quita.
 * Configuración → Facturación ya no lista facturas: enlaza aquí. Emitir el
 * comprobante, los permisos y los filtros los prueba verify:schema (§8o).
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

test("una venta sin comprobante: su etiqueta en Órdenes, en rojo en Gerencia → Facturación y «Descartar» con motivo", async ({
  page,
  request,
}) => {
  const service = serviceRoleToken();
  test.skip(!HAS_ADMIN || !URL || !service, NO_ADMIN_REASON);
  test.setTimeout(90_000);
  const headers = {
    apikey: KEY,
    Authorization: `Bearer ${service}`,
    "Content-Type": "application/json",
  };
  const name = `e2e-3.2 ${Date.now()}`;
  const tenant = (
    await (
      await request.get(`${URL}/rest/v1/tenants?select=id&limit=1`, { headers })
    ).json()
  )[0]?.id as string;
  const created = await request.post(`${URL}/rest/v1/orders`, {
    headers: { ...headers, Prefer: "return=representation" },
    data: {
      customer_name: name,
      order_type: "para_llevar",
      payment_method: "efectivo",
      status: "entregado",
      payment_status: "pagada",
      subtotal: 3,
      total: 3,
    },
  });
  expect(created.status()).toBe(201);
  const orderId = (await created.json())[0].id as string;
  const marked = await request.post(`${URL}/rest/v1/uninvoiced_sales`, {
    headers: { ...headers, Prefer: "resolution=merge-duplicates,return=minimal" },
    data: {
      order_id: orderId,
      tenant_id: tenant,
      error: "not_configured",
      message: "Completa el RUC (prueba e2e).",
    },
  });
  expect(marked.status()).toBeLessThan(300);

  undo.push(async () => {
    await request.delete(`${URL}/rest/v1/orders?id=eq.${orderId}`, { headers });
  });

  await loginAdmin(page);
  // La etiqueta de la tarjeta (la ve todo el personal que ve el pedido).
  await page.goto(`/admin/ordenes?pedido=${orderId}`);
  await expect(page.getByTestId("order-invoice-badge")).toHaveText("Sin comprobante");

  await page.goto("/admin/gerencia");
  await page
    .getByTestId("management-tabs")
    .getByRole("link", { name: "Facturación", exact: true })
    .click();
  await expect(page).toHaveURL(/\/admin\/gerencia\/facturacion$/);
  await expect(page.getByTestId("invoicing-page")).toBeVisible();
  await expect(page.getByTestId("confirm-send")).toBeVisible();
  await page
    .getByTestId("invoice-groups")
    .locator('[data-group="sin_comprobante"]')
    .click();
  await expect(page).toHaveURL(/grupo=sin_comprobante/);
  const row = page.locator(`[data-uninvoiced="${orderId}"]`);
  await expect(row).toContainText("prueba e2e");

  await row.getByRole("button", { name: "Descartar" }).click();
  const dialog = page.getByRole("dialog");
  await dialog.getByTestId("uninvoiced-submit").click();
  await expect(dialog.getByTestId("uninvoiced-error")).toContainText(
    "Escribe por qué se descarta"
  );
  await dialog
    .getByRole("textbox", { name: "Motivo" })
    .fill("Factura hecha a mano (e2e)");
  await dialog.getByTestId("uninvoiced-submit").click();
  await expect(dialog).toBeHidden();
  await expect(row).toHaveCount(0);

  await page.goto("/admin/configuracion/facturacion");
  // Mientras la página llega por partes (streaming) el recuadro puede
  // aparecer un instante dos veces (F-25 de docs/41): se espera a que quede uno.
  await expect(page.getByTestId("billing-moved")).toHaveCount(1);
  await expect(page.getByTestId("billing-moved")).toBeVisible();
  await expect(page.getByTestId("sri-invoices")).toHaveCount(0);
});
