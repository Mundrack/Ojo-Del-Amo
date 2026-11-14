import { expect, test } from "@playwright/test";
import { LOCALE_COOKIE, LOCALE_TAGS, LOCALES, PANEL_LOCALES } from "@/i18n/config";
import { HAS_ADMIN, loginAdmin, NO_ADMIN_REASON, serviceRoleToken } from "./helpers";
import { undoList } from "./undo";

/**
 * F-01 y F-23 de docs/41. El dueño vio que «las facturas no cargaron» al
 * cambiar a italiano o chino (12-oct, en una lista que ya no existe). Esta
 * prueba abre Gerencia → Facturación con la cookie de cada uno de los 7
 * idiomas: la venta sembrada aparece siempre, y el panel se sirve en un idioma
 * completo (español si la cookie trae otro). El menú de idioma del panel solo
 * ofrece esos, y la web pública sigue en los 7.
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

test("las facturas se ven con la cookie de cualquier idioma, y el panel se sirve en uno completo", async ({
  page,
  request,
  baseURL,
}) => {
  const service = serviceRoleToken();
  test.skip(!HAS_ADMIN || !URL || !service, NO_ADMIN_REASON);
  test.setTimeout(120_000);
  const headers = {
    apikey: KEY,
    Authorization: `Bearer ${service}`,
    "Content-Type": "application/json",
  };
  const tenant = (
    await (
      await request.get(`${URL}/rest/v1/tenants?select=id&limit=1`, { headers })
    ).json()
  )[0]?.id as string;
  const created = await request.post(`${URL}/rest/v1/orders`, {
    headers: { ...headers, Prefer: "return=representation" },
    data: {
      customer_name: `e2e idiomas ${Date.now()}`,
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
      message: "Completa el RUC (prueba e2e de idiomas).",
    },
  });
  expect(marked.status()).toBeLessThan(300);

  undo.push(async () => {
    await request.delete(`${URL}/rest/v1/orders?id=eq.${orderId}`, { headers });
  });

  await loginAdmin(page);
  const site = baseURL ?? "http://localhost:3000";
  const setLocaleCookie = (value: string) =>
    page.context().addCookies([{ name: LOCALE_COOKIE, value, url: site }]);
  for (const locale of LOCALES) {
    await setLocaleCookie(locale);
    await page.goto("/admin/gerencia/facturacion?grupo=sin_comprobante");
    const served = PANEL_LOCALES.includes(locale) ? locale : "es";
    await expect(page.locator("html"), locale).toHaveAttribute(
      "lang",
      LOCALE_TAGS[served]
    );
    await expect(page.locator(`[data-uninvoiced="${orderId}"]`), locale).toBeVisible();
  }

  await page
    .locator('[data-testid="language-menu"]:visible')
    .getByRole("button", { name: "Idioma / Language" })
    .click();
  await expect(page.getByRole("menuitemradio")).toHaveCount(PANEL_LOCALES.length);

  await setLocaleCookie("zh");
  await page.goto("/");
  await expect(page.locator("html")).toHaveAttribute("lang", LOCALE_TAGS.zh);
});
