import { expect, test } from "@playwright/test";
import {
  deleteTestOrders,
  HAS_ADMIN,
  loginAdmin,
  NO_ADMIN_REASON,
  serviceRoleToken,
} from "./helpers";
import { undoList } from "./undo";

/**
 * Finanzas → Cuándo vendo (D49, pedido 5b): con tres pedidos sembrados la
 * semana del lunes 6 de marzo de 2023 (nadie más siembra ahí), la pestaña
 * abre con sus cifras, la celda dice lo que vale por la hora de Quito (el
 * pedido de las 00:30 UTC del martes es del lunes a las 19:30), el valor se
 * ve al enfocar la celda con el teclado y un filtro sin ventas lo dice. Las
 * cuentas las prueba scripts/sql/verificar-finanzas-calor.sql. Solo en la CI
 * (Supabase local, con el secreto para sembrar); los pedidos se borran al
 * final.
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";
const FROM = "2023-03-06";
const TO = "2023-03-12";
const PAGE = `/admin/finanzas/cuando-vendo?desde=${FROM}&hasta=${TO}`;

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

test("Cuándo vendo pinta las ventas por día y hora de Quito y deja ver el valor al enfocar", async ({
  page,
  request,
}) => {
  const service = serviceRoleToken();
  test.skip(!HAS_ADMIN || !URL || !service, NO_ADMIN_REASON);
  test.setTimeout(120_000);
  const name = `e2e-calor ${Date.now()}`;
  // Lunes 12:00 de Quito (17:00 UTC) dos de 10,00; lunes 19:30 de Quito
  // (martes 00:30 UTC) uno de 5,00. En el local, sin servicio.
  const order = (created_at: string, total: number) => ({
    customer_name: name,
    order_type: "restaurante",
    channel: "dine_in",
    status: "entregado",
    payment_method: "efectivo",
    subtotal: total,
    total,
    created_at,
  });
  const seeded = await request.post(`${URL}/rest/v1/orders`, {
    headers: {
      apikey: KEY,
      Authorization: `Bearer ${service}`,
      "Content-Type": "application/json",
      Prefer: "return=minimal",
    },
    data: [
      order("2023-03-06T17:00:00Z", 10),
      order("2023-03-06T17:20:00Z", 10),
      order("2023-03-07T00:30:00Z", 5),
    ],
  });
  expect(seeded.status()).toBe(201);

  undo.push(async () => {
    await deleteTestOrders(request, `customer_name=eq.${encodeURIComponent(name)}`);
  });

  await loginAdmin(page);
  await page.goto(PAGE);
  // Solo lo visible: el streaming puede dejar una copia oculta (docs/10).
  const vis = (id: string) => page.getByTestId(id).filter({ visible: true });
  await expect(vis("heatmap-page")).toBeVisible();
  await expect(
    vis("finance-tabs").getByRole("link", { name: "Cuándo vendo", exact: true })
  ).toHaveAttribute("aria-current", "page");
  await expect(vis("heatmap-summary")).toContainText("$25,00");

  const map = vis("finance-heatmap");
  await expect(map).toBeVisible();
  const noon = map.locator('[data-cell="1-12"]');
  await expect(noon).toContainText("$20,00");
  await expect(noon).toContainText("2 pedidos");
  await expect(map.locator('[data-cell="1-19"]')).toContainText("$5,00");
  // La hora es la de Quito: nada del martes tiene los 5,00.
  await expect(map.locator('[data-cell^="2-"]').filter({ hasText: "$5,00" })).toHaveCount(
    0
  );
  await expect(vis("heat-legend")).toContainText("Sin ventas");
  await expect(vis("heat-legend")).toContainText("Más");

  // Con el teclado: la celda recibe el foco y su valor queda a la vista.
  const value = noon.locator("[data-heat-value]");
  await expect(value).toBeHidden();
  await noon.locator('[tabindex="0"]').focus();
  await expect(value).toBeVisible();
  await expect(value).toHaveText("$20,00");

  // Pintar los pedidos: el valor corto pasa a ser el número de pedidos.
  await vis("heatmap-metric").getByRole("link", { name: "Pedidos", exact: true }).click();
  await expect(page).toHaveURL(/metrica=orders/);
  await expect(
    vis("heatmap-metric").getByRole("link", { name: "Pedidos", exact: true })
  ).toHaveAttribute("aria-current", "page");
  await expect(
    vis("finance-heatmap").locator('[data-cell="1-12"] [data-heat-value]')
  ).toHaveText("2");
  await expect(page.getByRole("button", { name: "Descargar CSV" })).toBeEnabled();

  // Un filtro sin ventas en ese rango lo dice, sin cifras en cero.
  await page.goto(`${PAGE}&tipo=domicilio`);
  await expect(
    page.getByText("Sin ventas en ese rango con estos filtros.").filter({ visible: true })
  ).toBeVisible();
  await expect(vis("heat-grid")).toHaveCount(0);
});

/**
 * El calendario del mes (D49): tres pedidos sembrados el miércoles 5 de abril
 * de 2023 de Quito (el de las 04:30 UTC del 6 es del 5 a las 23:30), el día
 * dice lo que vale, el 6 queda en cero, el mes anterior se enlaza y tocar el
 * día abre su detalle (el del Diario) con esos pedidos.
 */
test("el calendario del mes pinta los ingresos de cada día de Quito y abre su detalle", async ({
  page,
  request,
}) => {
  const service = serviceRoleToken();
  test.skip(!HAS_ADMIN || !URL || !service, NO_ADMIN_REASON);
  test.setTimeout(120_000);
  const name = `e2e-calendario ${Date.now()}`;
  const order = (created_at: string, total: number) => ({
    customer_name: name,
    order_type: "restaurante",
    channel: "dine_in",
    status: "entregado",
    payment_method: "efectivo",
    subtotal: total,
    total,
    created_at,
  });
  const seeded = await request.post(`${URL}/rest/v1/orders`, {
    headers: {
      apikey: KEY,
      Authorization: `Bearer ${service}`,
      "Content-Type": "application/json",
      Prefer: "return=minimal",
    },
    data: [
      order("2023-04-05T17:00:00Z", 10),
      order("2023-04-05T17:20:00Z", 10),
      order("2023-04-06T04:30:00Z", 5),
    ],
  });
  expect(seeded.status()).toBe(201);

  undo.push(async () => {
    await deleteTestOrders(request, `customer_name=eq.${encodeURIComponent(name)}`);
  });

  await loginAdmin(page);
  await page.goto("/admin/finanzas/cuando-vendo/calendario?mes=2023-04");
  const vis = (id: string) => page.getByTestId(id).filter({ visible: true });
  await expect(vis("heatmap-calendar-page")).toBeVisible();
  await expect(
    vis("finance-tabs").getByRole("link", { name: "Cuándo vendo", exact: true })
  ).toHaveAttribute("aria-current", "page");
  await expect(
    vis("heatmap-views").getByRole("link", { name: "Calendario del mes", exact: true })
  ).toHaveAttribute("aria-current", "page");
  // D109: el mes se lee como fecha; la clave queda en data-month.
  await expect(vis("month-label")).toHaveAttribute("data-month", "2023-04");
  await expect(
    vis("month-nav").getByRole("link", { name: "Mes anterior" })
  ).toHaveAttribute("href", "/admin/finanzas/cuando-vendo/calendario?mes=2023-03");
  await expect(vis("calendar-summary")).toContainText("$25,00");

  const calendar = vis("sales-calendar");
  const fifth = calendar.locator('[data-day="2023-04-05"] button');
  await expect(fifth).toHaveAttribute("aria-label", /\$25,00 en 3 pedidos/);
  // La hora es la de Quito: el 6 de abril no tiene nada.
  await expect(calendar.locator('[data-day="2023-04-06"] button')).toHaveAttribute(
    "aria-label",
    /\$0,00 en 0 pedidos/
  );
  await expect(vis("heat-legend")).toContainText("Sin ventas");

  // Tocar el día abre su detalle, con los pedidos sembrados; Esc lo cierra.
  await fifth.click();
  const dialog = page.getByRole("dialog");
  await expect(dialog).toBeVisible();
  await expect(dialog).toContainText("5 de abril");
  await expect(dialog).toContainText(name);
  await page.keyboard.press("Escape");
  await expect(dialog).toBeHidden();

  // Desde el calendario se vuelve al mapa día × hora.
  await vis("heatmap-views")
    .getByRole("link", { name: "Día y hora", exact: true })
    .click();
  await expect(page).toHaveURL(/\/admin\/finanzas\/cuando-vendo$/);
  await expect(vis("heatmap-page")).toBeVisible();
});
