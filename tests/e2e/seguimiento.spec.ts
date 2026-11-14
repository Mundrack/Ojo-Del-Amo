import { expect, test } from "@playwright/test";
import {
  acceptNotice,
  ADMIN_EMAIL,
  ADMIN_PASSWORD,
  HAS_ADMIN,
  NO_ADMIN_REASON,
  serviceRoleToken,
  deleteTestOrders,
} from "./helpers";
import { undoList } from "./undo";

/**
 * Seguimiento de un pedido (H31b): la confirmación grande, la línea de tiempo
 * de un domicilio, el aviso cuando la cocina cambia el estado (consulta cada
 * 10 s), la cancelación y un enlace que no existe. El pedido se crea y se
 * borra por la API con el admin. Solo en la CI (Supabase local).
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";
/** La página consulta cada 10 s: se espera un poco más. */
const POLL_WAIT_MS = 25_000;

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

test("el seguimiento muestra la línea de tiempo, avisa el cambio de estado y la cancelación", async ({
  page,
  request,
}) => {
  // Desde la P2 nadie inserta pedidos por la API (solo create_order): el pedido
  // de prueba se crea con service_role; el estado lo sigue cambiando el dueño.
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
  const name = `e2e-seguimiento ${Date.now()}`;
  const created = await request.post(`${URL}/rest/v1/orders`, {
    headers: {
      ...headers,
      Authorization: `Bearer ${service}`,
      Prefer: "return=representation",
    },
    data: {
      customer_name: name,
      order_type: "domicilio",
      // Un domicilio exige dirección (orders_domicilio_address_chk); es inventada.
      address: "Calle de prueba e2e",
      payment_method: "efectivo",
      subtotal: 12,
      total: 12,
    },
  });
  expect(created.status()).toBe(201);
  const id = (await created.json())[0].id as string;
  const setStatus = (status: string) =>
    request.patch(`${URL}/rest/v1/orders?id=eq.${id}`, { headers, data: { status } });

  undo.push(async () => {
    await deleteTestOrders(request, `id=eq.${id}`);
  });

  await page.goto(`/pedido/${id}?nuevo=1`);
  await acceptNotice(page);
  await expect(page.getByText("¡Pedido recibido!")).toBeVisible({ timeout: 20_000 });
  await expect(page.getByText(`Pedido #${id.slice(-6).toUpperCase()}`)).toBeVisible();
  for (const step of ["Recibido", "En preparación", "En camino", "Entregado"]) {
    await expect(page.getByText(step, { exact: true }).first()).toBeVisible();
  }

  // 6.7: «Activar sonido» arranca el audio con el toque y lo recuerda en este teléfono.
  await page.getByRole("button", { name: "Activar sonido" }).click();
  await expect(page.getByRole("button", { name: "Silenciar" })).toBeVisible();
  expect(await page.evaluate(() => localStorage.getItem("ojo-sound"))).toBe("1");

  // La cocina lo pasa a preparación: la próxima consulta lo avisa.
  expect((await setStatus("preparando")).ok()).toBe(true);
  await expect(page.getByText("Tu pedido cambió de estado: En preparación")).toBeVisible({
    timeout: POLL_WAIT_MS,
  });

  // Cancelado: el seguimiento lo dice y deja de mostrar la línea de tiempo.
  // Desde P4, ya en preparación se anula con motivo (void_order), no por PATCH.
  const voided = await request.post(`${URL}/rest/v1/rpc/void_order`, {
    headers,
    data: { p: { order_id: id, reason_code: "restaurant_error" } },
  });
  expect((await voided.json()).ok).toBe(true);
  await expect(page.getByText("Este pedido fue cancelado.")).toBeVisible({
    timeout: POLL_WAIT_MS,
  });
  await expect(page.getByText("En camino", { exact: true })).toHaveCount(0);

  // Un enlace que no existe no se confunde con un error.
  await page.goto("/pedido/00000000-0000-4000-8000-000000000000");
  await expect(
    page.getByText("No encontramos este pedido. Revisa que el enlace esté completo.")
  ).toBeVisible({ timeout: 20_000 });
  await expect(page.getByRole("link", { name: "Hacer un pedido" })).toBeVisible();
});
