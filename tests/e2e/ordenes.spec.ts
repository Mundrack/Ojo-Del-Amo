import { expect, test, type APIRequestContext, type Page } from "@playwright/test";
import { PRIVACY_VERSION } from "@/lib/legal";
import {
  ADMIN_EMAIL,
  ADMIN_PASSWORD,
  HAS_ADMIN,
  loginAdmin,
  NO_ADMIN_REASON,
  patchOrdersAsService,
  rpcAs,
  session,
  tokenSub,
  deleteTestAccount,
  deleteTestOrders,
  loginAs,
} from "./helpers";
import { undoList } from "./undo";

/**
 * Panel → Órdenes (H33, PERF-06 de docs/11): la lista se pagina en la base de
 * a 50 y los indicadores cuentan todos los pedidos, no solo los que se ven.
 * Desde 2.3 (fila del plan de la fase 2) Órdenes es la pantalla del día: lo de
 * hoy, lo abierto de días anteriores (con su fecha) y las reservas que vienen;
 * el historial completo está en Gerencia → Órdenes, con `orders.history`, y
 * cada fila abre su pedido en Órdenes con sus acciones (revisión de 2.3). Las
 * páginas siguen por hora e id: dos pedidos con la misma hora en el borde no
 * se saltan. Las pruebas siembran reservas sin platos (no tocan stock)
 * movidas a 2024, así no se mezclan con los pedidos de las otras pruebas, y
 * las borran al terminar. Solo en la CI (Supabase local).
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";
const PAGE_SIZE = 50;
const SEEDED = 55;
const DAY_MS = 86_400_000;
const AFTER_SEEDED = "2024-01-02T00:00:00Z";
/** El día de 2024 del historial (10:00 de Quito) y el cursor del día siguiente. */
const OLD_DAY = "2024-03-05";
const OLD_DAY_AT = (minute: number) => `${OLD_DAY}T15:0${minute}:00Z`;
const AFTER_OLD_DAY = "2024-03-06T00:00:00Z";
/** Los días de 2024 de las pruebas del historial que abren un pedido y que paginan. */
const REVERT_DAY = "2024-04-09";
const PAGING_DAY = "2024-05-07";
/** En la prueba de las páginas del historial: una de más y un empate en el borde. */
const HISTORY_SEEDED = PAGE_SIZE + 2;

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
    del: (path: string) => request.delete(`${URL}/rest/v1/${path}`, { headers }),
    /** Cuántas órdenes cumplen el filtro, contadas por PostgREST. */
    count: async (filter: string) => {
      const res = await request.get(`${URL}/rest/v1/orders?select=id&${filter}`, {
        headers: { ...headers, Prefer: "count=exact", Range: "0-0" },
      });
      return Number((res.headers()["content-range"] ?? "*/0").split("/")[1]);
    },
  };
}

/**
 * Lo que se ve con ese data-testid. Órdenes se refresca sola (Realtime) y,
 * mientras llega el streaming, React puede tener una copia oculta de la
 * página: sin `:visible`, el modo estricto encuentra dos (revisión de 2.3).
 */
function onScreen(page: Page, testId: string) {
  return page.locator(`[data-testid="${testId}"]:visible`);
}

/** Las tarjetas de pedido que se ven (las de la copia oculta, no). */
function visibleCards(page: Page, prefix: string) {
  return page.locator('[data-testid="order-card"]:visible').filter({ hasText: prefix });
}

/** El número que muestra un indicador de la cabecera. */
async function statOf(page: Page, testId: string): Promise<number> {
  const text = await onScreen(page, testId).locator("[data-value]").innerText();
  return Number(text.replace(/\D/g, ""));
}

/** Los «#NN» de las reservas sembradas que se ven en una lista. */
async function seededNumbers(
  texts: Promise<string[]>,
  prefix: string
): Promise<string[]> {
  return (await texts).flatMap((t) => t.match(new RegExp(`${prefix} #\\d+`, "g")) ?? []);
}

/** Crea `count` reservas sin platos, sin pagar, para dentro de una semana. */
async function seedReservations(
  api: Awaited<ReturnType<typeof adminApi>>,
  prefix: string,
  count: number
): Promise<string[]> {
  const reservation = new Date(Date.now() + 7 * DAY_MS).toISOString();
  const ids: string[] = [];
  for (let i = 0; i < count; i++) {
    const res = await api.rpc("create_order", {
      p_order: {
        customer_name: `${prefix} #${String(i).padStart(2, "0")}`,
        order_type: "reserva",
        reservation_at: reservation,
        people_count: 2,
        payment_method: "pendiente",
      },
      p_items: [],
    });
    expect(res.ok).toBe(true);
    ids.push(res.order_id as string);
  }
  return ids;
}

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

test("Órdenes pagina en la base y sus indicadores cuentan todos los pedidos (H33)", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  test.setTimeout(120_000);
  const api = await adminApi(request);
  const prefix = `zz e2e paginacion ${Date.now()}`;
  const boundary = SEEDED - PAGE_SIZE - 1;
  undo.push(async () => {
    await deleteTestOrders(request, `customer_name=like.${encodeURIComponent(prefix)}*`);
  });

  const ids = await seedReservations(api, prefix, SEEDED);
  // #00 queda como la más vieja y #54 como la más nueva, a un minuto cada
  // una; #04 empata con #05 en el borde de la página (revisión de 2.3: el
  // cursor lleva el id y no salta ninguna). Desde D51 las fechas se mueven
  // con service_role: por la API solo cambia el estado.
  await Promise.all(
    ids.map((id, i) =>
      patchOrdersAsService(request, `id=eq.${id}`, {
        created_at: new Date(
          Date.UTC(2024, 0, 1, 10, i === boundary ? boundary + 1 : i)
        ).toISOString(),
      })
    )
  );

  // Son reservas que vienen y sin pagar: Órdenes las muestra (2.3), con su fecha.
  await loginAdmin(page);
  const cards = visibleCards(page, prefix);
  await page.goto(`/admin/ordenes?estado=todas&antes=${AFTER_SEEDED}`);
  await expect(cards).toHaveCount(PAGE_SIZE);
  await expect(cards.first()).toContainText(`${prefix} #54`);
  await expect(cards.first().getByTestId("order-previous-day")).toBeVisible();
  const first = await seededNumbers(cards.allInnerTexts(), prefix);
  await onScreen(page, "orders-more").click();
  await expect(page).toHaveURL(/antes=2024-01-01T10%3A05/);
  await expect(cards).toHaveCount(SEEDED - PAGE_SIZE);
  await expect(cards.last()).toContainText(`${prefix} #00`);
  await expect(onScreen(page, "orders-more")).toHaveCount(0);
  // Las dos páginas juntas: las 55, cada una una sola vez (también las del empate).
  const second = await seededNumbers(cards.allInnerTexts(), prefix);
  expect(new Set([...first, ...second]).size).toBe(SEEDED);
  expect(first.length + second.length).toBe(SEEDED);

  // Las 55 reservas siguen sin pagar: la cabecera las cuenta, se vean o no en la página.
  // Otras pruebas corren en paralelo: el valor tiene que caer entre lo que la
  // base contaba antes y después de cargar la página.
  const unpaid = "payment_status=neq.pagada&status=neq.cancelada";
  const active =
    "status=neq.cancelada&or=(status.in.(nueva,preparando,motorizado,retirada),payment_status.neq.pagada)";
  // D50 (F-260): «Ventas de hoy» es la cifra de Finanzas (daily_points de
  // hoy en Quito), en centavos como la lee statOf.
  const salesToday = async () => {
    const today = new Date().toLocaleDateString("en-CA", {
      timeZone: "America/Guayaquil",
    });
    const rows = (await api.rpc("daily_points", { p_from: today, p_to: today })) as {
      revenue: number | string;
    }[];
    return Math.round(Number(rows[0]?.revenue ?? 0) * 100);
  };
  const before = [await api.count(unpaid), await api.count(active), await salesToday()];
  await page.goto("/admin/ordenes");
  const shown = [
    await statOf(page, "orders-stat-unpaid"),
    await statOf(page, "orders-stat-active"),
    await statOf(page, "orders-stat-sales"),
  ];
  const after = [await api.count(unpaid), await api.count(active), await salesToday()];
  for (const i of [0, 1, 2]) {
    expect(shown[i]).toBeGreaterThanOrEqual(Math.min(before[i], after[i]));
    expect(shown[i]).toBeLessThanOrEqual(Math.max(before[i], after[i]));
  }
  for (const i of [0, 1]) expect(shown[i]).toBeGreaterThanOrEqual(SEEDED);
});

test("Órdenes muestra hoy y lo abierto; el historial, con filtros, está en Gerencia → Órdenes (2.3)", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  test.setTimeout(120_000);
  const api = await adminApi(request);
  const prefix = `zz e2e historial ${Date.now()}`;
  const tomorrow = new Date(Date.now() + DAY_MS).toISOString();
  const reserve = async (label: string, extra: object = {}) => {
    const res = await api.rpc("create_order", {
      p_order: {
        customer_name: `${prefix} ${label}`,
        order_type: "reserva",
        reservation_at: tomorrow,
        people_count: 2,
        payment_method: "pendiente",
        ...extra,
      },
      p_items: [],
    });
    expect(res.ok).toBe(true);
    return res.order_id as string;
  };
  const closed = {
    status: "entregado",
    payment_status: "pagada",
    payment_method: "efectivo",
  };
  undo.push(async () => {
    await deleteTestOrders(request, `customer_name=like.${encodeURIComponent(prefix)}*`);
  });

  const today = await reserve("hoy cerrada", closed);
  const closedOld = await reserve("2024 cerrada", closed);
  const openOld = await reserve("2024 abierta");
  const cancelledOld = await reserve("2024 cancelada");
  // La de hoy, con su reserva ya pasada: se ve solo por ser de hoy (D51:
  // la fecha, con service_role).
  await patchOrdersAsService(request, `id=eq.${today}`, {
    reservation_at: new Date(Date.now() - DAY_MS).toISOString(),
  });
  // Desde P4 se cancela con motivo y contraseña (cancel_order), no por PATCH.
  const cancelOld = await api.rpc("cancel_order", {
    p: { order_id: cancelledOld, reason_code: "customer_request" },
  });
  expect(cancelOld.ok).toBe(true);
  // Cancelarla hoy la deja a la vista hasta que cambia el día de Órdenes; el
  // dueño corrige esa hora a mano (state_changed_at) para que sea de 2024:
  // desde D51, fuera de la API (service_role con su id).
  for (const [i, id] of [closedOld, openOld, cancelledOld].entries())
    await patchOrdersAsService(
      request,
      `id=eq.${id}`,
      {
        created_at: OLD_DAY_AT(i),
        reservation_at: OLD_DAY_AT(i),
        ...(id === cancelledOld ? { state_changed_at: OLD_DAY_AT(i) } : {}),
      },
      api.ownerId
    );

  await loginAdmin(page);
  const cards = visibleCards(page, prefix);
  // Desde un minuto adelante: la de hoy queda arriba aunque haya muchas de hoy.
  const soon = new Date(Date.now() + 60_000).toISOString();
  await page.goto(`/admin/ordenes?estado=todas&antes=${soon}`);
  await expect(onScreen(page, "orders-scope")).toBeVisible();
  await expect(cards.filter({ hasText: "hoy cerrada" })).toHaveCount(1);
  await expect(
    cards.filter({ hasText: "hoy cerrada" }).getByTestId("order-previous-day")
  ).toHaveCount(0);
  // De 2024: la abierta sí, con su fecha a la vista; la cerrada y la cancelada no.
  await page.goto(`/admin/ordenes?estado=todas&antes=${AFTER_OLD_DAY}`);
  const open = cards.filter({ hasText: "2024 abierta" });
  await expect(open).toHaveCount(1);
  await expect(open.getByTestId("order-previous-day")).toBeVisible();
  await expect(cards.filter({ hasText: "2024 cerrada" })).toHaveCount(0);
  await expect(cards.filter({ hasText: "2024 cancelada" })).toHaveCount(0);

  // El historial: el enlace lleva a Gerencia → Órdenes y los filtros van en la URL.
  await onScreen(page, "orders-history").click();
  await expect(page).toHaveURL(/\/admin\/gerencia\/ordenes$/);
  const form = onScreen(page, "order-history-filters");
  await form.getByLabel("Desde").fill(OLD_DAY);
  await form.getByLabel("Hasta").fill(OLD_DAY);
  await form.getByRole("searchbox", { name: "Nombre del cliente" }).fill(prefix);
  await form.getByRole("button", { name: "Filtrar" }).click();
  await expect(page).toHaveURL(/desde=2024-03-05&hasta=2024-03-05&cliente=/);
  const rows = onScreen(page, "order-history-row");
  await expect(rows).toHaveCount(3);
  await expect(rows.first()).toContainText("2024 cancelada");
  await expect(rows.last()).toContainText("2024 cerrada");
  await expect(rows.filter({ hasText: "hoy cerrada" })).toHaveCount(0);

  await form.getByLabel("Estado").selectOption({ label: "Canceladas" });
  await form.getByRole("button", { name: "Filtrar" }).click();
  await expect(page).toHaveURL(/estado=canceladas/);
  await expect(rows).toHaveCount(1);
  await expect(rows.first()).toContainText("Cancelada");

  const query = `desde=${OLD_DAY}&hasta=${OLD_DAY}&cliente=${encodeURIComponent(prefix)}`;
  await page.goto(`/admin/gerencia/ordenes?${query}&tipo=domicilio`);
  await expect(page.getByText("No hay órdenes con estos filtros.")).toBeVisible();
  await expect(rows).toHaveCount(0);
  // Un valor raro en la dirección se ignora (regla S11): vuelven las tres.
  await page.goto(`/admin/gerencia/ordenes?${query}&estado=nada&tipo=x&antes=ayer`);
  await expect(rows).toHaveCount(3);
});

test("el historial abre un pedido cerrado de 2024 en Órdenes y el dueño revierte su cobro con motivo y contraseña (revisión de 2.3; 3.4)", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  const api = await adminApi(request);
  const prefix = `zz e2e abrir ${Date.now()}`;
  const at = `${REVERT_DAY}T15:00:00Z`;
  undo.push(async () => {
    await deleteTestOrders(request, `customer_name=like.${encodeURIComponent(prefix)}*`);
  });

  const res = await api.rpc("create_order", {
    p_order: {
      customer_name: `${prefix} cobrada`,
      order_type: "reserva",
      reservation_at: new Date(Date.now() + DAY_MS).toISOString(),
      people_count: 2,
      status: "entregado",
      payment_status: "pagada",
      payment_method: "efectivo",
    },
    p_items: [],
  });
  expect(res.ok).toBe(true);
  const id = res.order_id as string;
  // D51: las fechas, a mano (service_role con el id del dueño).
  await patchOrdersAsService(
    request,
    `id=eq.${id}`,
    { created_at: at, reservation_at: at, state_changed_at: at },
    api.ownerId
  );

  // Cerrada y de 2024: Órdenes no la lista; el historial sí, y la abre.
  await loginAdmin(page);
  await page.goto(
    `/admin/gerencia/ordenes?desde=${REVERT_DAY}&hasta=${REVERT_DAY}&cliente=${encodeURIComponent(prefix)}`
  );
  const rows = onScreen(page, "order-history-row");
  await expect(rows).toHaveCount(1);
  await rows.first().getByTestId("order-history-open").click();
  await expect(page).toHaveURL(new RegExp(`/admin/ordenes\\?pedido=${id}$`));
  const view = onScreen(page, "single-order");
  await expect(view).toContainText(`${prefix} cobrada`);
  await expect(view.getByTestId("order-previous-day")).toBeVisible();
  // La tarjeta abierta, con sus acciones: el dueño revierte el cobro. Desde
  // P4c va en dos pasos desde «Más» (el dueño puede hacer los dos): el motivo
  // de la lista y, después, su contraseña (el correo ya viene).
  await view.getByTestId("order-more").getByRole("button").first().click();
  await page.getByRole("menuitem", { name: "Revertir pago" }).click();
  const ask = page.getByTestId("refund-request-form");
  await ask
    .getByRole("combobox", { name: "Motivo" })
    .selectOption({ label: "Se marcó como cobrado por error" });
  await ask.getByTestId("refund-request-submit").click();
  const revert = page.getByTestId("refund-decide");
  await revert.getByLabel("Contraseña", { exact: true }).fill(ADMIN_PASSWORD ?? "");
  await revert.getByTestId("refund-approve").click();
  await expect(page.getByText("Cobro revertido.")).toBeVisible();
  await expect
    .poll(async () => api.count(`id=eq.${id}&payment_status=eq.pendiente`))
    .toBe(1);
  // Sin pagar vuelve a ser «abierta»: Órdenes la muestra de nuevo.
  await expect(view.getByRole("button", { name: "Cobrar" })).toBeVisible();
});

test("el historial pagina por hora e id: un empate en el borde no se salta y los filtros siguen (revisión de 2.3)", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  test.setTimeout(120_000);
  const api = await adminApi(request);
  const prefix = `zz e2e paginas ${Date.now()}`;
  undo.push(async () => {
    await deleteTestOrders(request, `customer_name=like.${encodeURIComponent(prefix)}*`);
  });

  const ids = await seedReservations(api, prefix, HISTORY_SEEDED);
  // De la más vieja (#00) a la más nueva, a un minuto cada una; #01 empata
  // con #02, justo en el borde entre la primera página y la segunda (D51:
  // con service_role).
  await Promise.all(
    ids.map((id, i) =>
      patchOrdersAsService(request, `id=eq.${id}`, {
        created_at: new Date(Date.UTC(2024, 4, 7, 14, i === 1 ? 2 : i)).toISOString(),
      })
    )
  );
  await loginAdmin(page);
  await page.goto(
    `/admin/gerencia/ordenes?desde=${PAGING_DAY}&hasta=${PAGING_DAY}&cliente=${encodeURIComponent(prefix)}`
  );
  const rows = onScreen(page, "order-history-row");
  await expect(rows).toHaveCount(PAGE_SIZE);
  const first = await seededNumbers(rows.allInnerTexts(), prefix);
  await onScreen(page, "order-history-older").click();
  // La página siguiente conserva los filtros y lleva el cursor con el id.
  await expect(page).toHaveURL(
    /desde=2024-05-07&hasta=2024-05-07&cliente=.+&antes=.+_[0-9a-f-]{36}$/
  );
  await expect(rows).toHaveCount(HISTORY_SEEDED - PAGE_SIZE);
  await expect(rows.last()).toContainText(`${prefix} #00`);
  await expect(onScreen(page, "order-history-older")).toHaveCount(0);
  const second = await seededNumbers(rows.allInnerTexts(), prefix);
  expect(new Set([...first, ...second]).size).toBe(HISTORY_SEEDED);
  expect(first.length + second.length).toBe(HISTORY_SEEDED);
});

test("el encargado de caja no ve el historial: ni el enlace, ni la pestaña, ni por la URL (2.3)", async ({
  browser,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  const adminToken = await session(request, ADMIN_EMAIL ?? "", ADMIN_PASSWORD ?? "");
  const admin = rpcAs(request, adminToken);
  const api = await adminApi(request);
  const prefix = `zz e2e caja historial ${Date.now()}`;
  const email = `e2e-historial-${Date.now()}@ci.test`;
  const password = "Prueba-e2e-2026!";
  const signup = await request.post(`${URL}/auth/v1/signup`, {
    headers: { apikey: KEY, "Content-Type": "application/json" },
    data: {
      email,
      password,
      data: { full_name: "Prueba e2e historial", consent_version: PRIVACY_VERSION },
    },
  });
  const token = (await signup.json()).access_token as string;
  expect(token).toBeTruthy();
  undo.push(async () => {
    await deleteTestAccount(request, token);
    await deleteTestOrders(request, `customer_name=like.${encodeURIComponent(prefix)}*`);
  });

  const roles = (await (
    await request.get(`${URL}/rest/v1/roles?select=id,system_key`, {
      headers: { apikey: KEY, Authorization: `Bearer ${adminToken}` },
    })
  ).json()) as { id: string; system_key: string | null }[];
  const cashier = roles.find((r) => r.system_key === "cashier")?.id;
  const assigned = await admin("assign_staff_role", { p: { email, role_id: cashier } });
  expect(assigned.ok).toBe(true);
  // Un pedido cerrado de 2024: por su id tampoco se abre (la base no se lo da).
  const old = await admin("create_order", {
    p_order: {
      customer_name: `${prefix} cerrada`,
      order_type: "reserva",
      reservation_at: new Date(Date.now() + DAY_MS).toISOString(),
      people_count: 2,
      status: "entregado",
      payment_status: "pagada",
      payment_method: "efectivo",
    },
    p_items: [],
  });
  expect(old.ok).toBe(true);
  const oldAt = `${REVERT_DAY}T16:00:00Z`;
  // D51: las fechas, a mano (service_role con el id del dueño).
  await patchOrdersAsService(
    request,
    `id=eq.${old.order_id}`,
    { created_at: oldAt, reservation_at: oldAt, state_changed_at: oldAt },
    api.ownerId
  );

  const context = await browser.newContext({ locale: "es-EC" });
  const staff = await context.newPage();
  await loginAs(staff, email, password, { landing: /\/admin\/ordenes$/ });
  await expect(onScreen(staff, "orders-scope")).toBeVisible();
  await expect(onScreen(staff, "orders-history")).toHaveCount(0);

  // Entra a Gerencia por la caja, pero la pestaña del historial no está.
  await staff.goto("/admin/gerencia/caja");
  // Solo la visible: la copia oculta del streaming también lleva la pestaña.
  await expect(staff.locator('a[href="/admin/gerencia/caja"]:visible')).toBeVisible();
  await expect(staff.locator('a[href="/admin/gerencia/ordenes"]')).toHaveCount(0);
  await staff.goto("/admin/gerencia/ordenes");
  // Solo el visible: mientras llega el streaming, React puede tener la copia oculta.
  await expect(staff.locator('[data-testid="no-permission"]:visible')).toBeVisible();
  await expect(staff.getByTestId("order-history")).toHaveCount(0);
  await staff.goto(`/admin/ordenes?pedido=${old.order_id}`);
  await expect(onScreen(staff, "single-order-missing")).toBeVisible();
  await expect(staff.getByText(`${prefix} cerrada`)).toHaveCount(0);
  await context.close();
});
