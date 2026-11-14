import { expect, test, type APIRequestContext, type Page } from "@playwright/test";
import { PRIVACY_VERSION } from "@/lib/legal";
import {
  acceptConfirms,
  ADMIN_EMAIL,
  ADMIN_PASSWORD,
  createTestDishes,
  deleteTestAccount,
  deleteTestDishes,
  deleteTestOrders,
  deleteTestRows,
  HAS_ADMIN,
  invoicingOff,
  loginAdmin,
  NO_ADMIN_REASON,
  NO_SERVICE_REASON,
  rpcAs,
  serviceRoleToken,
  session,
  loginAs,
} from "./helpers";
import { undoList } from "./undo";

/**
 * Turnos de caja (G05): con el módulo encendido, un encargado de caja abre
 * su turno, registra una entrada, cuenta sin ver el esperado (el primer
 * conteo no cuadra y el segundo cierra con diferencia), y el dueño revisa la
 * diferencia. Solo en la CI (Supabase local); la cuenta y su turno se borran
 * (F-80) y el módulo vuelve a como estaba.
 *
 * Lote 6 (r4): la regla central de G05 de punta a punta. Antes de abrir su
 * turno, el encargado no cobra en efectivo (la base lo dice); con el turno
 * abierto, cobra un pedido de 20,00 desde Órdenes y ese efectivo entra en su
 * turno: el esperado es 125,00 (fondo 100 + entrada 5 + venta 20).
 */
/** El fondo, la entrada y la venta en efectivo del turno de prueba. */
const OPENING_FLOAT = 100;
const CASH_IN = 5;
const CASH_SALE = 20;
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";
/** Motivo de la entrada del turno; con la cuenta ya borrada, marca sus restos (F-80). */
const TEST_REASON = "Monedas para cambio";
/** Nombre de la cuenta de prueba (cobro.spec usa el mismo, pero no abre turnos). */
const CASHIER_NAME = "Prueba e2e caja";
/**
 * Edad (una hora) desde la que el turno de una cuenta de prueba que sigue viva
 * es un resto (F-80): así no se toca el de otra corrida en curso.
 */
const STALE_SHIFT_MS = 3_600_000;

type Row = Record<string, string>;
/** Filtro `in.(…)` de PostgREST, sin repetidos. */
const inList = (ids: string[]) => `in.(${[...new Set(ids)].join(",")})`;

/** Lee con service_role (F-80); null sin la clave local o si la consulta falla. */
async function serviceGet(request: APIRequestContext, path: string) {
  const service = serviceRoleToken();
  if (!service || !URL) return null;
  const res = await request.get(`${URL}/rest/v1/${path}`, {
    headers: { apikey: KEY, Authorization: `Bearer ${service}` },
  });
  return res.ok() ? ((await res.json()) as Row[]) : null;
}

/**
 * F-80: borra los turnos que Contabilidad no tomó y devuelve los que sí (su
 * cierre o un movimiento tiene asiento, en borrador o aprobado), o null si una
 * consulta falla (entonces no borra ninguno). acct_generate_core revierte un
 * movimiento borrado, pero nunca el cierre de un turno que ya no existe: su
 * faltante quedaría en los libros sin turno detrás.
 */
async function deleteUnbookedShifts(request: APIRequestContext, shiftIds: string[]) {
  if (!shiftIds.length) return [];
  const list = inList(shiftIds);
  const moves = await serviceGet(
    request,
    `cash_movements?session_id=${list}&select=id,session_id`
  );
  const closes = await serviceGet(
    request,
    `journal_source_postings?source_type=eq.cash_close&source_id=${list}&select=source_id`
  );
  const moved = moves?.length
    ? await serviceGet(
        request,
        `journal_source_postings?source_type=eq.cash_movement&source_id=${inList(moves.map((m) => m.id))}&select=source_id`
      )
    : moves;
  if (!moves || !closes || !moved) return null;
  const postedMoves = new Set(moved.map((p) => p.source_id));
  const booked = new Set([
    ...closes.map((p) => p.source_id),
    ...moves.filter((m) => postedMoves.has(m.id)).map((m) => m.session_id),
  ]);
  const free = [...new Set(shiftIds)].filter((id) => !booked.has(id));
  if (free.length) await deleteTestRows(request, "cash_sessions", `id=${inList(free)}`);
  return [...booked];
}

/**
 * F-80: borra con service_role los turnos de prueba (sus movimientos y conteos
 * se van con ellos) y sus alertas; antes se borraba solo la cuenta y el turno
 * quedaba en la Caja de una base que dura. Son el de esta corrida, el de una
 * cuenta de prueba que sigue viva, de hace más de una hora (la corrida se
 * cortó antes del finally y su turno abierto ocupa la caja), y los que tienen
 * la entrada de esta prueba y cuya cuenta ya no existe (la entrada solo la
 * registra quien abrió el turno). Es la huella con la que
 * `demo:operacion -- --estado` avisa de restos de caja: los turnos del
 * sembrador los abre el dueño, y la cuenta de alguien del personal se retira
 * recién a los 5 años de su salida (F-179). Un turno que Contabilidad ya tomó
 * no se borra y se avisa. Sin la clave local, o si una consulta falla, no
 * borra nada.
 */
async function deleteTestShifts(request: APIRequestContext, cashierId?: string) {
  const testers = await serviceGet(
    request,
    `profiles?full_name=eq.${encodeURIComponent(CASHIER_NAME)}&select=id`
  );
  const moves = await serviceGet(
    request,
    `cash_movements?reason=eq.${encodeURIComponent(TEST_REASON)}&select=session_id,created_by`
  );
  if (!testers || !moves) return;
  const accounts = testers.map((p) => p.id).concat(cashierId ? [cashierId] : []);
  const opened = accounts.length
    ? await serviceGet(
        request,
        `cash_sessions?opened_by=${inList(accounts)}&select=id,opened_by,opened_at`
      )
    : [];
  const alive = moves.length
    ? await serviceGet(
        request,
        `profiles?id=${inList(moves.map((m) => m.created_by))}&select=id`
      )
    : [];
  if (!opened || !alive) return;
  const staleBefore = Date.now() - STALE_SHIFT_MS;
  const mine = opened.filter(
    (s) => s.opened_by === cashierId || Date.parse(s.opened_at) < staleBefore
  );
  const people = mine.map((s) => s.opened_by).concat(cashierId ? [cashierId] : []);
  if (people.length)
    await deleteTestRows(request, "cash_alerts", `person_id=${inList(people)}`);
  const living = new Set(alive.map((p) => p.id));
  const orphans = moves.filter((m) => !living.has(m.created_by)).map((m) => m.session_id);
  const booked = await deleteUnbookedShifts(
    request,
    mine.map((s) => s.id).concat(orphans)
  );
  if (booked === null)
    console.warn(
      "F-80: no se pudo ver si Contabilidad tomó los turnos de prueba; no se borraron."
    );
  else if (booked.length)
    console.warn(
      `F-80: turnos de prueba con asientos en Contabilidad, sin borrar: ${booked.join(", ")}`
    );
}

/** Abre la tarjeta del pedido y lo cobra en efectivo a consumidor final. */
async function chargeCash(page: Page, orderId: string) {
  await page.goto(`/admin/ordenes?pedido=${orderId}`);
  const view = page.locator('[data-testid="single-order"]:visible');
  await view.getByRole("button", { name: "Cobrar", exact: true }).click();
  const form = page.getByTestId("charge-form");
  await expect(form.getByRole("combobox", { name: "Forma de pago" })).toHaveValue(
    "efectivo"
  );
  await form.getByTestId("charge-submit").click();
  return form;
}

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

test("un turno completo: abrir, entrada, conteo ciego y revisión del dueño", async ({
  page,
  browser,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  // F-80: primero lo que dejó una corrida cortada. Su turno abierto ocupa la
  // caja: «Abrir turno» esperaría hasta el límite de la prueba, y entonces el
  // finally ya no corre.
  await deleteTestShifts(request);
  const adminToken = await session(request, ADMIN_EMAIL ?? "", ADMIN_PASSWORD ?? "");
  const admin = rpcAs(request, adminToken);
  const before = (await admin("get_module_switches", {}))?.data?.module_caja === true;
  const email = `e2e-caja-${Date.now()}@ci.test`;
  const password = "Prueba-e2e-2026!";
  const signup = await request.post(`${URL}/auth/v1/signup`, {
    headers: { apikey: KEY, "Content-Type": "application/json" },
    data: {
      email,
      password,
      data: { full_name: CASHIER_NAME, consent_version: PRIVACY_VERSION },
    },
  });
  const created = (await signup.json()) as {
    access_token: string;
    user?: { id?: string };
  };
  const token = created.access_token;
  // Cerrar un turno a la fuerza pregunta desde G02b; el cuadro se acepta solo.
  await acceptConfirms(page);

  undo.push(async () => {
    await admin("set_module_switch", { p_key: "module_caja", p_enabled: before });
    // F-80: el turno y sus alertas, antes de la cuenta (y los de corridas anteriores).
    await deleteTestShifts(request, created.user?.id);
    await deleteTestAccount(request, token);
  });

  await admin("set_module_switch", { p_key: "module_caja", p_enabled: true });
  const roles = (await (
    await request.get(`${URL}/rest/v1/roles?select=id,system_key`, {
      headers: { apikey: KEY, Authorization: `Bearer ${adminToken}` },
    })
  ).json()) as { id: string; system_key: string | null }[];
  const cashier = roles.find((r) => r.system_key === "cashier")?.id;
  await admin("assign_staff_role", { p: { email, role_id: cashier } });

  // El pedido que el encargado cobra en efectivo: un plato de prueba sin
  // receta y sin la factura del cobro (aquí se prueba la caja).
  const restoreInvoicing = await invoicingOff(admin);
  undo.push(() => restoreInvoicing());
  const tag = `caja ${Date.now()}`;
  const [dish] = await createTestDishes(request, tag, [CASH_SALE]);
  expect(dish, NO_SERVICE_REASON).toBeTruthy();
  const orderName = `zz e2e ${tag}`;
  undo.push(async (r) => {
    await deleteTestOrders(r, `customer_name=eq.${encodeURIComponent(orderName)}`);
    await deleteTestDishes(r, tag);
  });
  const order = await admin("create_order", {
    p_order: {
      customer_name: orderName,
      order_type: "para_llevar",
      payment_method: "efectivo",
    },
    p_items: [{ menu_item_id: dish.id, quantity: 1 }],
  });
  expect(order.ok, JSON.stringify(order)).toBe(true);

  const context = await browser.newContext({ locale: "es-EC" });
  const staff = await context.newPage();
  await loginAs(staff, email, password, {
    next: "/admin/gerencia/caja",
    landing: /\/admin\/gerencia\/caja$/,
  });

  // Sin turno abierto, la base no deja cobrar en efectivo (G05).
  const refused = await chargeCash(staff, order.order_id);
  await expect(refused.getByTestId("charge-error")).toHaveText(
    "Abre tu turno de caja en esta sucursal antes de cobrar en efectivo."
  );
  await staff.goto("/admin/gerencia/caja");

  const open = staff.getByTestId("open-shift");
  await open.getByLabel("Fondo inicial").fill(String(OPENING_FLOAT));
  await open.getByRole("button", { name: "Abrir turno" }).click();
  await expect(staff.getByTestId("open-shift-view")).toBeVisible({ timeout: 15_000 });

  // Con el turno abierto, el cobro en efectivo entra en él.
  await chargeCash(staff, order.order_id);
  await expect(staff.getByText(/^Cobrado/)).toBeVisible();
  await staff.goto("/admin/gerencia/caja");
  const shift = staff.getByTestId("open-shift-view");
  await expect(shift).toBeVisible({ timeout: 15_000 });

  await shift.getByRole("spinbutton", { name: "Monto" }).fill(String(CASH_IN));
  await shift.getByRole("textbox", { name: "Motivo" }).fill(TEST_REASON);
  await shift.getByRole("button", { name: "Agregar" }).click();
  await expect(shift).toContainText(TEST_REASON);

  const count = staff.getByTestId("blind-count");
  await count.getByRole("spinbutton", { name: "Efectivo contado" }).fill("0");
  await count.getByRole("button", { name: "Contar y cerrar" }).click();
  await expect(count.getByTestId("count-result")).toContainText("No cuadra");
  await count.getByRole("spinbutton", { name: "Efectivo contado" }).fill("90");
  await count.getByRole("button", { name: "Segundo conteo" }).click();
  // Conteo ciego (G05b): el encargado no ve la diferencia al cerrar.
  await expect(staff.getByText(/Turno cerrado\. El dueño o contabilidad/)).toBeVisible({
    timeout: 15_000,
  });
  await expect(staff.getByText(/diferencia de/)).toHaveCount(0);
  await expect(staff.getByTestId("open-shift")).toBeVisible();
  await context.close();

  // El dueño ve el turno por revisar (esperado 125, contado 90) y lo revisa.
  await loginAdmin(page);
  await page.goto("/admin/gerencia/caja");
  const sessions = page.getByTestId("cash-sessions");
  const row = sessions.locator("li", { hasText: email }).first();
  await expect(row).toContainText("Por revisar");
  await expect(row).toContainText(/125[.,]00/);
  await row.getByRole("button", { name: "Revisar" }).click();
  await row
    .getByRole("textbox", { name: "Nota" })
    .fill("Faltante conversado con el encargado");
  await row.getByRole("button", { name: "Guardar" }).click();
  await expect(row).toContainText("Revisado");
  // G05b: el dueño ve las anulaciones en efectivo y las alertas de caja.
  await expect(page.getByTestId("cash-alerts")).toBeVisible();
  await expect(page.getByTestId("cash-voids")).toBeVisible();
  await expect(page.getByTestId("cash-alert-settings")).toBeVisible();
});
