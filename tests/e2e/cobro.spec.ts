import { expect, test, type APIRequestContext, type Page } from "@playwright/test";
import { PRIVACY_VERSION } from "@/lib/legal";
import {
  ADMIN_EMAIL,
  ADMIN_PASSWORD,
  HAS_ADMIN,
  loginAdmin,
  NO_ADMIN_REASON,
  NO_SERVICE_REASON,
  createTestDishes,
  deleteTestAccount,
  deleteTestDishes,
  deleteTestOrders,
  invoicingOff,
  loginAs,
} from "./helpers";
import { invoicingSeed, salesInvoice, salesPoints, TEST_RUC } from "./invoicing-seed";
import { expectMoreMenuInView, openMoreMenu } from "./more-menu";
import { undoList } from "./undo";

/**
 * Cobrar con comprobante y revertir con motivo y autorización (filas 3.3 y
 * 3.4 del plan de la fase 2, migración 20261016020000): «Cobrar» a
 * consumidor final; por encima del tope pide la cédula o el RUC y no deja
 * seguir sin ellos; con factura, el pedido muestra su número y no ofrece
 * «Revertir»; el encargado de caja revierte con el correo y la contraseña
 * del dueño (una contraseña mala muestra el mensaje). Solo en la CI
 * (Supabase local); lo que crea se borra al terminar. El código de la app
 * autenticadora, cuando la cuenta la tiene, lo prueba
 * tests/unit/authorize.test.ts con dobles.
 *
 * F-247 (28-oct): un ticket de mesa guardado sin cobrar suma platos con
 * «Agregar platos» (la carta de «Nueva orden») y después se cobra una vez.
 * F-487 (5-nov): con los platos agregados, «Más» suma opciones y ninguna
 * queda recortada por la tarjeta («Cancelar pedido» se ve y se alcanza).
 *
 * Revisión de P2 (P2-04): la prueba con factura siembra ella misma, con las
 * RPC del dueño, lo que hace falta para facturar (antes dependía de lo que
 * dejaba verify:schema) y lo deja como estaba. Cambia interruptores globales
 * (Facturación, la ficha del negocio): por eso la CI corre las e2e con un
 * solo worker (playwright.config.ts).
 *
 * Lote 6 (r4): la factura se compara con el punto de emisión que la base
 * eligió: su número es establecimiento-punto-secuencial con el «siguiente
 * secuencial» que el punto tenía, y el punto sube en uno. La limpieza va en
 * afterEach (undo.ts): corre también si la prueba se pasa de tiempo.
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";
/** USD de más sobre el tope de consumidor final para la venta grande. */
const OVER_CAP_MARGIN = 1;
/** Dígitos del secuencial en el número de la factura. */
const SEQUENTIAL_DIGITS = 9;

test.describe.configure({ mode: "serial" });

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

type Json = Record<string, unknown>;

async function api(request: APIRequestContext, token?: string) {
  const access =
    token ??
    ((
      await (
        await request.post(`${URL}/auth/v1/token?grant_type=password`, {
          headers: { apikey: KEY, "Content-Type": "application/json" },
          data: { email: ADMIN_EMAIL, password: ADMIN_PASSWORD },
        })
      ).json()
    ).access_token as string);
  const headers = {
    apikey: KEY,
    Authorization: `Bearer ${access}`,
    "Content-Type": "application/json",
  };
  return {
    rpc: async (fn: string, data: object) =>
      (await request.post(`${URL}/rest/v1/rpc/${fn}`, { headers, data })).json(),
    get: async (path: string) =>
      (await request.get(`${URL}/rest/v1/${path}`, { headers })).json(),
    del: (path: string) => request.delete(`${URL}/rest/v1/${path}`, { headers }),
  };
}
type Api = Awaited<ReturnType<typeof api>>;

const DISH_PRICE = 20;
/** F-247: un plato de la semilla que «Nueva orden» ya agrega en sus e2e. */
const SEEDED_DISH = "Rack de Cordero";

/**
 * Un plato de prueba sin receta (no depende del stock de la base; F-105) con
 * el nombre del pedido, y cuántos hacen falta para pasar `over`, si se pide.
 * Lo borra `deleteTestDishes` con el prefijo de la prueba.
 */
async function dish(
  request: APIRequestContext,
  name: string,
  over = 0
): Promise<{ id: string; quantity: number }> {
  const [item] = await createTestDishes(request, name, [DISH_PRICE]);
  expect(item, NO_SERVICE_REASON).toBeTruthy();
  return { id: item.id, quantity: over ? Math.ceil(over / item.price) : 1 };
}

/** Un pedido del local sin cobrar (efectivo, para llevar). */
async function unpaidOrder(
  owner: Api,
  request: APIRequestContext,
  name: string,
  over = 0
): Promise<string> {
  const item = await dish(request, name, over);
  const res = (await owner.rpc("create_order", {
    p_order: {
      customer_name: name,
      order_type: "para_llevar",
      payment_method: "efectivo",
    },
    p_items: [{ menu_item_id: item.id, quantity: item.quantity }],
  })) as Json;
  expect(res.ok).toBe(true);
  return res.order_id as string;
}

/** Abre la tarjeta del pedido en Órdenes (lo visible: React puede tener una copia oculta). */
async function openOrder(page: Page, id: string) {
  await page.goto(`/admin/ordenes?pedido=${id}`);
  const view = page.locator('[data-testid="single-order"]:visible');
  await expect(view).toBeVisible();
  return view;
}

test("cobrar a consumidor final: el cuadro pide la forma de pago y el comprobante", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  const owner = await api(request);
  const prefix = `zz e2e cobro ${Date.now()}`;
  undo.push((r) => deleteTestDishes(r, prefix));
  undo.push((r) =>
    deleteTestOrders(r, `customer_name=like.${encodeURIComponent(prefix)}*`)
  );
  const id = await unpaidOrder(owner, request, `${prefix} chico`);
  await loginAdmin(page);
  const view = await openOrder(page, id);
  await view.getByRole("button", { name: "Cobrar", exact: true }).click();
  const form = page.getByTestId("charge-form");
  await expect(form.getByRole("radio", { name: "Consumidor final" })).toBeChecked();
  await expect(form.getByRole("combobox", { name: "Forma de pago" })).toHaveValue(
    "efectivo"
  );
  await form.getByTestId("charge-submit").click();
  await expect(page.getByText(/^Cobrado/)).toBeVisible();
  const rows = (await owner.get(`orders?id=eq.${id}&select=payment_status`)) as Json[];
  expect(rows[0]?.payment_status).toBe("pagada");
});

test("un ticket de mesa sin cobrar suma platos con «Agregar platos» y se cobra una vez (F-247)", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  const owner = await api(request);
  const prefix = `zz e2e agregar ${Date.now()}`;
  undo.push((r) => deleteTestDishes(r, prefix));
  undo.push((r) =>
    deleteTestOrders(r, `customer_name=like.${encodeURIComponent(prefix)}*`)
  );
  // El ticket, como «Guardar sin cobrar» de «Nueva orden»: en la mesa, sin
  // cobrar y en la cocina (F-246), con un plato de prueba sin receta.
  const item = await dish(request, `${prefix} mesa`);
  const created = (await owner.rpc("create_order", {
    p_order: {
      customer_name: `${prefix} mesa`,
      order_type: "restaurante",
      table_number: 1,
      payment_method: "efectivo",
      status: "preparando",
    },
    p_items: [{ menu_item_id: item.id, quantity: item.quantity }],
  })) as Json;
  expect(created.ok).toBe(true);
  const id = created.order_id as string;
  const snapshot = async () => {
    const [row] = (await owner.get(
      `orders?id=eq.${id}&select=total,payment_status,items:order_items(id)`
    )) as Json[];
    return {
      total: Number(row?.total),
      lines: ((row?.items as Json[] | undefined) ?? []).length,
      payment: row?.payment_status,
    };
  };
  const before = await snapshot();

  await loginAdmin(page);
  const view = await openOrder(page, id);
  // En «Más», como lo poco común de la tarjeta (C + D del dueño, 20-oct).
  await view.getByTestId("order-more").getByRole("button").first().click();
  await page.getByRole("menuitem", { name: "Agregar platos" }).click();
  const dialog = page.getByRole("dialog", { name: "Agregar platos" });
  await expect(dialog).toBeVisible();
  // La carta de «Nueva orden», con un plato de la semilla: la carta se
  // guarda un minuto en caché y un plato de prueba recién creado no saldría.
  await dialog.getByTestId("panel-order-search").fill(SEEDED_DISH);
  await dialog
    .getByTestId("panel-order-found")
    .getByTestId("guided-dish-card")
    .filter({ hasText: SEEDED_DISH })
    .first()
    .click();
  await expect(page.getByTestId("guided-dish")).toBeVisible();
  await page.getByTestId("guided-add").click();
  await expect(page.getByTestId("guided-dish")).toBeHidden();
  await dialog.getByTestId("append-items-next").click();
  await expect(dialog.getByTestId("append-items-lines")).toContainText(SEEDED_DISH);
  await dialog.getByTestId("append-items-submit").click();
  await expect(page.getByText(/^Platos agregados/)).toBeVisible();

  // La misma orden, sin cobrar, con una línea más y un total mayor.
  await expect.poll(async () => (await snapshot()).lines).toBe(before.lines + 1);
  const after = await snapshot();
  expect(after.total).toBeGreaterThan(before.total);
  expect(after.payment).toBe("pendiente");

  // Se cobra una vez, todo junto; cobrada, ya no ofrece «Agregar platos».
  // «Cobrar» manda el total que muestra y la base no cobra otro (F-249):
  // la tarjeta se abre de nuevo para cobrar con el total que ya suma lo
  // agregado, sin depender de cuándo llega el refresco de la lista.
  const fresh = await openOrder(page, id);
  // F-487: con dos platos «Más» ofrece también «Quitar un plato sin cobrar»;
  // la tarjeta no recorta el menú y «Cancelar pedido» se ve entero.
  const menu = await openMoreMenu(page, fresh);
  await expect(menu.getByRole("menuitem", { name: "Cancelar pedido" })).toBeVisible();
  await expect(
    menu.getByRole("menuitem", { name: "Quitar un plato sin cobrar" })
  ).toBeVisible();
  await expectMoreMenuInView(menu);
  await page.keyboard.press("Escape");
  await expect(menu).toBeHidden();
  await fresh.getByRole("button", { name: "Cobrar", exact: true }).click();
  await page.getByTestId("charge-form").getByTestId("charge-submit").click();
  await expect(page.getByText(/^Cobrado/)).toBeVisible();
  await expect.poll(async () => (await snapshot()).payment).toBe("pagada");
  const charged = await openOrder(page, id);
  await expect(charged.getByRole("button", { name: "Cobrar", exact: true })).toHaveCount(
    0
  );
  const more = charged.getByTestId("order-more");
  if (await more.count()) {
    await more.getByRole("button").first().click();
    await expect(page.getByRole("menuitem", { name: "Agregar platos" })).toHaveCount(0);
  }
});

test("por encima del tope pide la cédula o el RUC; la factura sigue el secuencial de su punto y no se ofrece «Revertir»", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  const owner = await api(request);
  const prefix = `zz e2e tope ${Date.now()}`;
  let invoiceId: string | null = null;
  // El RUC, el emisor, el establecimiento y el punto de emisión: sin ellos la
  // factura no sale (se siembran si faltan y se restauran al final).
  const seed = await invoicingSeed(request, owner, prefix);
  undo.push(() => seed.restore());
  undo.push((r) => deleteTestDishes(r, prefix));
  undo.push((r) =>
    deleteTestOrders(r, `customer_name=like.${encodeURIComponent(prefix)}*`)
  );
  undo.push(async () => {
    if (invoiceId) await owner.rpc("delete_test_invoice", { p_id: invoiceId });
  });
  await seed.apply();
  const options = (await owner.rpc("get_payment_options", {})) as Json;
  const cap = Number(options.final_consumer_cap);
  const id = await unpaidOrder(owner, request, `${prefix} grande`, cap + OVER_CAP_MARGIN);
  // Cómo estaban los puntos de emisión antes del cobro.
  const pointsBefore = await salesPoints(owner);
  await loginAdmin(page);
  const view = await openOrder(page, id);
  await view.getByRole("button", { name: "Cobrar", exact: true }).click();
  const form = page.getByTestId("charge-form");
  await expect(form.getByRole("radio", { name: "Consumidor final" })).toBeDisabled();
  await expect(form.getByTestId("charge-over-cap")).toContainText("el SRI pide");
  // Sin la cédula no sigue.
  await form.getByTestId("charge-submit").click();
  await expect(form.getByTestId("charge-error")).toContainText("Revisa la cédula");
  await form.getByLabel("Cédula o RUC").fill(TEST_RUC);
  await form.getByLabel("Nombre o razón social").fill(`${prefix} S.A.`);
  await form.getByTestId("charge-submit").click();
  await expect(page.getByText(/^Cobrado/)).toBeVisible();
  const invoice = await salesInvoice(owner, id);
  invoiceId = invoice?.id ?? null;
  expect(invoice, "la factura de venta salió").toBeTruthy();
  if (!invoice) return;
  // La factura lleva el establecimiento, el código y el «siguiente
  // secuencial» que tenía su punto (Configuración → Facturación), y el punto
  // queda listo para el número que sigue.
  const point = pointsBefore.get(invoice.pointId);
  expect(point, "la factura salió de un punto que ya estaba configurado").toBeTruthy();
  if (!point) return;
  expect({
    establishment: invoice.establishment,
    code: invoice.code,
    sequential: invoice.sequential,
  }).toEqual({
    establishment: point.establishment,
    code: point.code,
    sequential: point.next,
  });
  expect((await salesPoints(owner)).get(point.id)?.next).toBe(point.next + 1);
  const number = `${point.establishment}-${point.code}-${String(point.next).padStart(
    SEQUENTIAL_DIGITS,
    "0"
  )}`;
  // La tarjeta dice ese número (la etiqueta de la revisión de 3.1) y ya no
  // ofrece «Revertir pago» en «Más»: dice por qué.
  await page.reload();
  const after = await openOrder(page, id);
  await expect(after.getByTestId("order-invoice-badge")).toContainText(
    `Factura ${number}`
  );
  await expect(after.getByTestId("order-has-invoice")).toContainText("ya no se revierte");
  const more = after.getByTestId("order-more");
  if (await more.count()) {
    await more.getByRole("button").first().click();
    await expect(page.getByRole("menuitem", { name: "Revertir pago" })).toHaveCount(0);
  }
});

test("el encargado de caja revierte con la contraseña del dueño; una mala muestra el mensaje", async ({
  browser,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  const owner = await api(request);
  const prefix = `zz e2e revertir ${Date.now()}`;
  const email = `e2e-caja-${Date.now()}@ci.test`;
  const password = "Prueba-Caja-e2e-2026!";
  const signup = await request.post(`${URL}/auth/v1/signup`, {
    headers: { apikey: KEY, "Content-Type": "application/json" },
    data: {
      email,
      password,
      data: { full_name: "Prueba e2e caja", consent_version: PRIVACY_VERSION },
    },
  });
  const staffToken = (await signup.json()).access_token as string;
  expect(staffToken).toBeTruthy();
  undo.push((r) => deleteTestAccount(r, staffToken));
  // Revertir es solo para un cobro sin factura: con la facturación encendida
  // (la base sembrada) el cobro emitiría la suya (F-106).
  const restoreInvoicing = await invoicingOff(owner.rpc);
  undo.push(() => restoreInvoicing());
  undo.push((r) => deleteTestDishes(r, prefix));
  undo.push((r) =>
    deleteTestOrders(r, `customer_name=like.${encodeURIComponent(prefix)}*`)
  );
  const roles = (await owner.get("roles?select=id,system_key")) as Json[];
  const cashierRole = roles.find((r) => r.system_key === "cashier")?.id;
  const assigned = (await owner.rpc("assign_staff_role", {
    p: { email, role_id: cashierRole },
  })) as Json;
  expect(assigned.ok).toBe(true);
  const id = await unpaidOrder(owner, request, `${prefix} cobrada`);
  expect(((await owner.rpc("confirm_payment", { p: { order_id: id } })) as Json).ok).toBe(
    true
  );

  // El encargado, en su propia sesión.
  const context = await browser.newContext({ locale: "es-EC" });
  undo.push(() => context.close());
  const staff = await context.newPage();
  await loginAs(staff, email, password, { landing: /\/admin\/ordenes$/ });
  const view = await openOrder(staff, id);
  // P4c (F-30): revertir va en dos pasos, desde «Más». La caja lo pide con
  // su sesión y otra persona lo autoriza en el mismo cuadro.
  await view.getByTestId("order-more").getByRole("button").first().click();
  await staff.getByRole("menuitem", { name: "Revertir pago" }).click();
  const ask = staff.getByTestId("refund-request-form");
  await ask
    .getByRole("combobox", { name: "Motivo" })
    .selectOption({ label: "La transferencia no llegó" });
  await ask.getByTestId("refund-request-submit").click();
  const form = staff.getByTestId("refund-decide");
  await expect(form.getByTestId("refund-requested")).toHaveText("Reversión pedida.");
  const authorizer = form.getByLabel("Correo de quien autoriza");
  // Arranca con el correo de la sesión del panel: autoriza otra persona.
  await expect(authorizer).toHaveValue(email);
  // La caja es compartida: el navegador no guarda ni rellena la contraseña
  // de quien autoriza (revisión de P2, P2-09).
  await expect(authorizer).toHaveAttribute("autocomplete", "off");
  await expect(form.getByLabel("Contraseña", { exact: true })).toHaveAttribute(
    "autocomplete",
    "new-password"
  );
  await expect(form.getByTestId("authorize-no-save")).toContainText(
    "No guardes esta contraseña"
  );
  await authorizer.fill(ADMIN_EMAIL ?? "");
  await form.getByLabel("Contraseña", { exact: true }).fill("no-es-la-clave");
  await form.getByTestId("refund-approve").click();
  await expect(form.getByTestId("refund-error")).toContainText(
    "La contraseña no es correcta."
  );
  await form.getByLabel("Contraseña", { exact: true }).fill(ADMIN_PASSWORD ?? "");
  await form.getByTestId("refund-approve").click();
  await expect(staff.getByText("Cobro revertido.")).toBeVisible();
  await expect
    .poll(async () => {
      const rows = (await owner.get(
        `orders?id=eq.${id}&select=payment_status`
      )) as Json[];
      return rows[0]?.payment_status;
    })
    .toBe("pendiente");
  // El encargado sigue con su sesión: la del dueño fue en un cliente aparte.
  await expect(staff.getByRole("button", { name: "Cobrar", exact: true })).toBeVisible();
});
