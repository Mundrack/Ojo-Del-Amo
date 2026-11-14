import { expect, test, type APIRequestContext } from "@playwright/test";
import { PRIVACY_VERSION } from "@/lib/legal";
import {
  acceptNotice,
  ADMIN_EMAIL,
  ADMIN_PASSWORD,
  HAS_ADMIN,
  loginAdmin,
  moduleIsOn,
  NO_ADMIN_REASON,
  deleteTestAccount,
  deleteTestOrders,
  deleteTestRows,
  patchOrdersAsService,
  tokenSub,
} from "./helpers";
import { undoList } from "./undo";

/**
 * Envíos asistidos (H17, docs/21): con `module_envios` encendido, la
 * tarjeta de un pedido a domicilio ofrece Maps, Waze y el WhatsApp ya
 * escrito; elegir motorizado y costo lo pasa a «En camino» en un solo paso.
 * Desde la revisión de 2.3, el pago al motorizado de un envío de días
 * anteriores se marca desde el historial (Gerencia → Órdenes abre el pedido).
 * Desde D94 (F-268), un domicilio que ya salió no ofrece «Volver a la
 * cocina» y la base no lo vuelve ni lo despacha otra vez. Desde D118 (lote
 * 6), con Envíos encendido el personal no tiene «Enviar con motorizado» (el
 * botón de cocina): lo despacha el dueño, y la base tampoco lo deja por la API.
 * Solo en la CI (Supabase local); deja el módulo como estaba y borra el
 * pedido y al motorizado. Las pruebas van una tras otra (mismo
 * archivo): todas prenden y apagan el módulo.
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";
/** HTTP con el que PostgREST devuelve un error de negocio de un disparador (P0001). */
const HTTP_BAD_REQUEST = 400;
/** El día de 2024 del envío viejo (12:00 de Quito). */
const OLD_DAY = "2024-06-11";
const OLD_AT = `${OLD_DAY}T17:00:00Z`;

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
    /** El id del dueño: con él se fija `state_changed_at` a mano (D51). */
    ownerId: tokenSub(token),
    rpc: async (fn: string, data: object) =>
      (await request.post(`${URL}/rest/v1/rpc/${fn}`, { headers, data })).json(),
    patch: (path: string, data: object) =>
      request.patch(`${URL}/rest/v1/${path}`, { headers, data }),
    get: async (path: string) =>
      (await request.get(`${URL}/rest/v1/${path}`, { headers })).json(),
    del: (path: string) => request.delete(`${URL}/rest/v1/${path}`, { headers }),
  };
}

/**
 * Un plato activo de la carta que se vende a domicilio: no uno de una
 * categoría solo para reservas grandes (4.1, «Parrillada de pollo»), que
 * create_order rechaza con item_not_available fuera de una reserva.
 */
async function anyDish(request: APIRequestContext): Promise<string> {
  const categories = (await (
    await request.get(
      `${URL}/rest/v1/menu_categories?select=key&reservation_only=eq.false`,
      {
        headers: { apikey: KEY },
      }
    )
  ).json()) as { key: string }[];
  const keys = categories.map((c) => `"${c.key}"`).join(",");
  const items = await (
    await request.get(
      `${URL}/rest/v1/menu_items?select=id&is_active=eq.true&category=in.(${encodeURIComponent(keys)})&order=name&limit=1`,
      { headers: { apikey: KEY } }
    )
  ).json();
  return items[0].id as string;
}

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

test("despachar un pedido a domicilio lo pasa a «En camino» con el WhatsApp listo", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  const api = await adminApi(request);
  const stamp = Date.now();
  const name = `Prueba envío ${stamp}`;
  const alias = `Moto ${stamp}`;
  let orderId: string | null = null;
  let driverId: string | null = null;
  const enviosBefore = await moduleIsOn(request, "module_envios");
  await api.rpc("set_module_switch", { p_key: "module_envios", p_enabled: true });
  undo.push(async () => {
    if (orderId) await deleteTestOrders(request, `id=eq.${orderId}`);
    if (driverId)
      await api.rpc("set_driver_active", { p_driver_id: driverId, p_active: false });
    // B13 (F-331, lote 2b): el motorizado de prueba tampoco queda en una base
    // que dura; el panel no borra (R6b-2), así que va con service_role, ya
    // sin su pedido (sin la clave local, solo queda desactivado).
    if (driverId) await deleteTestRows(request, "delivery_drivers", `id=eq.${driverId}`);
    await api.rpc("set_module_switch", {
      p_key: "module_envios",
      p_enabled: enviosBefore,
    });
  });

  const phone = "09" + String(stamp).slice(-8);
  driverId = (
    await api.rpc("save_delivery_driver", { p: { alias, phone, permission: true } })
  ).id;
  orderId = (
    await api.rpc("create_order", {
      p_order: {
        customer_name: name,
        order_type: "domicilio",
        address: "Av. de prueba e2e 123",
        payment_method: "efectivo",
      },
      p_items: [{ menu_item_id: await anyDish(request), quantity: 1 }],
    })
  ).order_id;
  expect(orderId).toBeTruthy();

  await loginAdmin(page);
  await page.goto("/admin/ordenes");
  const card = page.getByTestId("order-card").filter({ hasText: name }).first();
  const panel = card.getByTestId("dispatch-panel");
  await expect(panel).toBeVisible();
  await expect(panel.getByRole("link", { name: "Abrir en Waze" })).toHaveAttribute(
    "href",
    /waze\.com\/ul\?q=/
  );
  await panel.getByTestId("dispatch-driver").selectOption({ label: alias });
  await expect(panel.getByTestId("dispatch-whatsapp")).toHaveAttribute(
    "href",
    new RegExp(`wa\\.me/593${phone.slice(1)}\\?text=Pedido`)
  );
  await panel.getByTestId("dispatch-cost").fill("3.50");
  await panel.getByTestId("dispatch-send").click();
  await expect(page.getByText(`En camino con ${alias}`)).toBeVisible();
  await expect(card.getByText("EN CAMINO")).toBeVisible({ timeout: 15_000 });
  await expect(card.getByTestId("dispatch-info")).toContainText(alias);
});

test("el dueño paga al motorizado un envío de días anteriores desde el historial (revisión de 2.3)", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  const api = await adminApi(request);
  const stamp = Date.now();
  const name = `Prueba envío viejo ${stamp}`;
  const alias = `Moto vieja ${stamp}`;
  let orderId: string | null = null;
  let driverId: string | null = null;
  const enviosBefore = await moduleIsOn(request, "module_envios");
  await api.rpc("set_module_switch", { p_key: "module_envios", p_enabled: true });
  undo.push(async () => {
    if (orderId) await deleteTestOrders(request, `id=eq.${orderId}`);
    if (driverId)
      await api.rpc("set_driver_active", { p_driver_id: driverId, p_active: false });
    // B13 (F-331, lote 2b): el motorizado de prueba tampoco queda en una base
    // que dura; el panel no borra (R6b-2), así que va con service_role, ya
    // sin su pedido (sin la clave local, solo queda desactivado).
    if (driverId) await deleteTestRows(request, "delivery_drivers", `id=eq.${driverId}`);
    await api.rpc("set_module_switch", {
      p_key: "module_envios",
      p_enabled: enviosBefore,
    });
  });

  const phone = "09" + String(stamp + 1).slice(-8);
  driverId = (
    await api.rpc("save_delivery_driver", { p: { alias, phone, permission: true } })
  ).id;
  orderId = (
    await api.rpc("create_order", {
      p_order: {
        customer_name: name,
        order_type: "domicilio",
        address: "Av. de prueba e2e 456",
        payment_method: "efectivo",
      },
      p_items: [{ menu_item_id: await anyDish(request), quantity: 1 }],
    })
  ).order_id;
  expect(orderId).toBeTruthy();
  const sent = await api.rpc("dispatch_order", {
    p_order_id: orderId,
    p_driver_id: driverId,
    p_driver_cost: 2.5,
  });
  expect(sent.ok).toBe(true);
  // Entregado y cobrado, y de 2024: ya no está en Órdenes, sí en el historial.
  // Desde 3.3 el cobro va por confirm_payment (el PATCH del cobro da 403).
  await api.patch(`orders?id=eq.${orderId}`, { status: "entregado" });
  const paid = await api.rpc("confirm_payment", {
    p: { order_id: orderId, from: "pendiente" },
  });
  expect(paid.ok).toBe(true);
  // D51: por la API solo cambia el estado; las fechas, a mano (service_role
  // con el id del dueño).
  await patchOrdersAsService(
    request,
    `id=eq.${orderId}`,
    { created_at: OLD_AT, state_changed_at: OLD_AT },
    api.ownerId
  );

  await loginAdmin(page);
  await page.goto(
    `/admin/gerencia/ordenes?desde=${OLD_DAY}&hasta=${OLD_DAY}&cliente=${encodeURIComponent(name)}`
  );
  // Solo lo visible: la página se refresca sola y React puede tener una copia oculta.
  const rows = page.locator('[data-testid="order-history-row"]:visible');
  await expect(rows).toHaveCount(1);
  await rows.first().getByTestId("order-history-open").click();
  const panel = page
    .locator('[data-testid="single-order"]:visible')
    .getByTestId("dispatch-panel");
  await expect(panel.getByTestId("dispatch-info")).toContainText(alias);
  await panel.getByRole("button", { name: "Marcar pagado al motorizado" }).click();
  await expect(page.getByText("Pago al motorizado registrado")).toBeVisible();
  await expect
    .poll(
      async () =>
        (await api.get(`order_delivery?order_id=eq.${orderId}&select=driver_paid_at`))[0]
          ?.driver_paid_at ?? null
    )
    .not.toBeNull();
});

test("un domicilio que ya salió no ofrece «Volver a la cocina» y la base no lo vuelve ni lo despacha otra vez (D94)", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  const api = await adminApi(request);
  const stamp = Date.now();
  const name = `Prueba envío D94 ${stamp}`;
  const alias = `Moto D94 ${stamp}`;
  let orderId: string | null = null;
  let driverId: string | null = null;
  const enviosBefore = await moduleIsOn(request, "module_envios");
  await api.rpc("set_module_switch", { p_key: "module_envios", p_enabled: true });
  undo.push(async () => {
    if (orderId) await deleteTestOrders(request, `id=eq.${orderId}`);
    if (driverId)
      await api.rpc("set_driver_active", { p_driver_id: driverId, p_active: false });
    // B13 (F-331, lote 2b): el motorizado de prueba tampoco queda en una base
    // que dura; el panel no borra (R6b-2), así que va con service_role, ya
    // sin su pedido (sin la clave local, solo queda desactivado).
    if (driverId) await deleteTestRows(request, "delivery_drivers", `id=eq.${driverId}`);
    await api.rpc("set_module_switch", {
      p_key: "module_envios",
      p_enabled: enviosBefore,
    });
  });

  const phone = "09" + String(stamp + 2).slice(-8);
  driverId = (
    await api.rpc("save_delivery_driver", { p: { alias, phone, permission: true } })
  ).id;
  orderId = (
    await api.rpc("create_order", {
      p_order: {
        customer_name: name,
        order_type: "domicilio",
        address: "Av. de prueba e2e 789",
        payment_method: "efectivo",
      },
      p_items: [{ menu_item_id: await anyDish(request), quantity: 1 }],
    })
  ).order_id;
  expect(orderId).toBeTruthy();
  const sent = await api.rpc("dispatch_order", {
    p_order_id: orderId,
    p_driver_id: driverId,
    p_driver_cost: 3,
  });
  expect(sent.ok).toBe(true);

  // La base: en camino no vuelve a la cocina, ni con el dueño, y el viaje
  // no se pisa con un segundo despacho.
  const reopen = await api.rpc("reopen_order", {
    p: { order_id: orderId, reason_code: "status_by_mistake" },
  });
  expect(reopen.error).toBe("invalid_state");
  expect(reopen.message).toContain("no vuelve a la cocina");
  const again = await api.rpc("dispatch_order", {
    p_order_id: orderId,
    p_driver_id: driverId,
    p_driver_cost: 4,
  });
  expect(again.error).toBe("invalid_state");
  expect(again.message).toContain(alias);
  const trip = (
    await api.get(`order_delivery?order_id=eq.${orderId}&select=driver_cost`)
  )[0];
  expect(Number(trip?.driver_cost)).toBe(3);

  // La tarjeta: «Más» no ofrece «Volver a la cocina» (sí lo demás).
  await loginAdmin(page);
  await page.goto(`/admin/ordenes?pedido=${orderId}`);
  const view = page.locator('[data-testid="single-order"]:visible');
  await expect(view).toBeVisible();
  await expect(view.getByText("EN CAMINO", { exact: true }).first()).toBeVisible({
    timeout: 15_000,
  });
  await view.getByTestId("order-more").getByRole("button").first().click();
  await expect(page.getByRole("menuitem", { name: "Cancelar pedido" })).toBeVisible();
  await expect(page.getByRole("menuitem", { name: "Volver a la cocina" })).toHaveCount(0);
  await page.keyboard.press("Escape");
});

test("con Envíos encendido, el encargado de caja no pasa un domicilio a «En camino»: lo despacha el dueño (D118)", async ({
  browser,
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  test.setTimeout(120_000);
  const api = await adminApi(request);
  const stamp = Date.now();
  const name = `Prueba envío D118 ${stamp}`;
  const email = `e2e-envio-d118-${stamp}@ci.test`;
  const password = "Prueba-e2e-2026!";
  let orderId: string | null = null;
  const enviosBefore = await moduleIsOn(request, "module_envios");
  const signup = await request.post(`${URL}/auth/v1/signup`, {
    headers: { apikey: KEY, "Content-Type": "application/json" },
    data: {
      email,
      password,
      data: { full_name: "Prueba e2e envío D118", consent_version: PRIVACY_VERSION },
    },
  });
  const token = (await signup.json()).access_token as string;
  expect(token).toBeTruthy();
  await api.rpc("set_module_switch", { p_key: "module_envios", p_enabled: true });
  undo.push(async () => {
    if (orderId) await deleteTestOrders(request, `id=eq.${orderId}`);
    await deleteTestAccount(request, token);
    await api.rpc("set_module_switch", {
      p_key: "module_envios",
      p_enabled: enviosBefore,
    });
  });
  const roles = (await api.get("roles?select=id,system_key")) as {
    id: string;
    system_key: string | null;
  }[];
  const cashier = roles.find((r) => r.system_key === "cashier")?.id;
  expect(
    (await api.rpc("assign_staff_role", { p: { email, role_id: cashier } })).ok
  ).toBe(true);
  // Un domicilio por teléfono que ya está en la cocina.
  orderId = (
    await api.rpc("create_order", {
      p_order: {
        customer_name: name,
        order_type: "domicilio",
        address: "Av. de prueba e2e D118",
        payment_method: "efectivo",
        status: "preparando",
      },
      p_items: [{ menu_item_id: await anyDish(request), quantity: 1 }],
    })
  ).order_id;
  expect(orderId).toBeTruthy();

  // La tarjeta del encargado: sin el botón de cocina ni el panel de envío, con el aviso.
  const context = await browser.newContext({ locale: "es-EC" });
  const staff = await context.newPage();
  await staff.goto("/login?next=%2Fadmin%2Fordenes");
  const notice = staff.getByTestId("welcome-notice");
  if (await notice.isVisible().catch(() => false)) await acceptNotice(staff);
  await staff.getByRole("textbox").first().fill(email);
  await staff.locator('input[type="password"]').fill(password);
  await staff.getByRole("button", { name: "Ingresar", exact: true }).click();
  await expect(staff).toHaveURL(/\/admin\/ordenes$/, { timeout: 20_000 });
  const card = staff
    .locator('[data-testid="order-card"]:visible')
    .filter({ hasText: name })
    .first();
  await expect(card.getByTestId("dispatch-owner-only")).toHaveText(
    "Con Envíos asistidos encendido, a este domicilio lo despacha el administrador desde su panel de envío (motorizado y costo).",
    { timeout: 15_000 }
  );
  await expect(card.getByRole("button", { name: "Enviar con motorizado" })).toHaveCount(
    0
  );
  await expect(card.getByTestId("dispatch-panel")).toHaveCount(0);
  await context.close();

  // Por la API, tampoco: la base responde con su texto y el pedido no se mueve.
  const patched = await request.patch(`${URL}/rest/v1/orders?id=eq.${orderId}`, {
    headers: {
      apikey: KEY,
      Authorization: `Bearer ${token}`,
      "Content-Type": "application/json",
    },
    data: { status: "motorizado" },
  });
  expect(patched.status()).toBe(HTTP_BAD_REQUEST);
  const body = (await patched.json()) as { code?: string; message?: string };
  expect(body.code).toBe("P0001");
  expect(body.message).toContain("Con Envíos asistidos encendido");
  const [row] = (await api.get(`orders?id=eq.${orderId}&select=status`)) as {
    status: string;
  }[];
  expect(row?.status).toBe("preparando");

  // El dueño sí tiene el panel de envío en ese mismo pedido.
  await loginAdmin(page);
  await page.goto(`/admin/ordenes?pedido=${orderId}`);
  const view = page.locator('[data-testid="single-order"]:visible');
  await expect(view.getByTestId("dispatch-panel")).toBeVisible({ timeout: 15_000 });
  await expect(view.getByTestId("dispatch-owner-only")).toHaveCount(0);
});
