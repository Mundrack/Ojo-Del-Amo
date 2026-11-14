import { expect, test, type APIRequestContext } from "@playwright/test";
import {
  ADMIN_EMAIL,
  ADMIN_PASSWORD,
  HAS_ADMIN,
  loginAdmin,
  NO_ADMIN_REASON,
  serviceRoleToken,
  deleteTestOrders,
} from "./helpers";
import { undoList } from "./undo";

/**
 * Modales de Finanzas (H31a): con 1001 pedidos sembrados en febrero de 2025
 * (más que el tope de 1000 filas de PostgREST y que el viejo `.limit(500)`),
 * el desglose del rango los cuenta todos y el detalle de un día lista los
 * suyos. Solo en la CI (Supabase local); los pedidos se borran al final.
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";
const SEEDED = 1001;
const FEB_DAYS = 28;
const DAY = 10;
const FROM = "2025-02-01";
const TO = "2025-02-28";
const DAY_KEY = "2025-02-10";
// Medianoche de Ecuador (UTC-5) en UTC, para contar igual que las RPC.
const FEB_START = "2025-02-01T05:00:00Z";
const MAR_START = "2025-03-01T05:00:00Z";
const DAY_START = "2025-02-10T05:00:00Z";
const DAY_END = "2025-02-11T05:00:00Z";
const TYPES = ["restaurante", "para_llevar"];
const PAYMENTS = ["efectivo", "transferencia"];

const digits = (text: string | null) => Number((text ?? "").replace(/\D/g, ""));

async function countOrders(
  request: APIRequestContext,
  headers: Record<string, string>,
  from: string,
  to: string
): Promise<number> {
  const res = await request.head(
    `${URL}/rest/v1/orders?select=id&status=neq.cancelada&created_at=gte.${from}&created_at=lt.${to}`,
    { headers: { ...headers, Prefer: "count=exact" } }
  );
  return Number(res.headers()["content-range"]?.split("/")[1] ?? 0);
}

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

test("los modales de Finanzas cuentan más de 1000 pedidos y muestran el detalle de un día", async ({
  page,
  request,
}) => {
  // Desde la P2 nadie inserta pedidos por la API (solo create_order): los pedidos
  // viejos de la prueba se siembran con service_role, firmado con el secreto local.
  const service = serviceRoleToken();
  test.skip(!HAS_ADMIN || !URL || !service, NO_ADMIN_REASON);
  test.setTimeout(120_000);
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
  const name = `e2e-h31a ${Date.now()}`;
  const baseRange = await countOrders(request, headers, FEB_START, MAR_START);
  const baseDay = await countOrders(request, headers, DAY_START, DAY_END);
  const rows = Array.from({ length: SEEDED }, (_, i) => ({
    customer_name: name,
    order_type: TYPES[i % TYPES.length],
    payment_method: PAYMENTS[i % PAYMENTS.length],
    status: "entregado",
    subtotal: 1,
    total: 1,
    created_at: `2025-02-${String(1 + (i % FEB_DAYS)).padStart(2, "0")}T15:00:00Z`,
  }));
  const seededOnDay = rows.filter((r) => r.created_at.startsWith(DAY_KEY)).length;
  const seeded = await request.post(`${URL}/rest/v1/orders`, {
    headers: { ...headers, Authorization: `Bearer ${service}`, Prefer: "return=minimal" },
    data: rows,
  });
  expect(seeded.status()).toBe(201);
  expect(seededOnDay).toBe(Math.ceil((SEEDED - (DAY - 1)) / FEB_DAYS));

  undo.push(async () => {
    // R6 (P4c): el dueño ya no borra pedidos por la API; la limpieza va con service_role.
    await deleteTestOrders(request, `customer_name=eq.${encodeURIComponent(name)}`);
  });

  await loginAdmin(page);
  await page.goto(`/admin/finanzas/comparativo?modo=custom&desde=${FROM}&hasta=${TO}`);
  await page
    .getByRole("button", { name: /^Ingresos/ })
    .first()
    .click();
  const dialog = page.getByRole("dialog");
  await expect(dialog).toContainText("Desglose · Ingresos");
  const title = dialog.getByRole("heading", { name: /^Ingresos ·/ });
  await expect(title).toBeVisible({ timeout: 20_000 });
  expect(digits(await title.textContent())).toBe(baseRange + SEEDED);
  await dialog.getByRole("button", { name: "Por pago" }).click();
  await expect(dialog).toContainText("Transferencia");
  await page.keyboard.press("Escape");
  await expect(dialog).toBeHidden();

  await page.goto("/admin/ordenes");
  // Por rol y nombre: solo elementos visibles (ver «copia oculta» en docs/10).
  await page.getByRole("textbox", { name: "Día a consultar" }).fill(DAY_KEY);
  await page.getByRole("button", { name: "Ver ese día" }).click();
  await expect(dialog).toContainText("Detalle del día");
  const dayTitle = dialog.getByRole("heading", { name: /Todas las órdenes del día/ });
  await expect(dayTitle).toBeVisible({ timeout: 20_000 });
  expect(digits(await dayTitle.textContent())).toBe(baseDay + seededOnDay);
  await expect(dialog.getByText(name).first()).toBeVisible();
  await dialog.getByRole("button", { name: "Cerrar" }).click();
  await expect(dialog).toBeHidden();
});
