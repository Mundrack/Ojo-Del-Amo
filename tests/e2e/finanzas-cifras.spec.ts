import { expect, test, type APIRequestContext } from "@playwright/test";
import { formatMoney } from "@/lib/utils";
import {
  ADMIN_EMAIL,
  ADMIN_PASSWORD,
  deleteTestOrders,
  deleteTestRows,
  HAS_ADMIN,
  loginAdmin,
  NO_ADMIN_REASON,
  rpcAs,
  serviceRoleToken,
  session,
  settle,
} from "./helpers";
import { undoList } from "./undo";

/**
 * Lote 6 (r4): Finanzas con cifras, no solo pantallas que abren
 * (finanzas-avanzadas.spec). Cada prueba lee la cifra de la base con la RPC
 * de su pantalla (la sesión del dueño), siembra lo suyo, comprueba que la base
 * sumó exactamente eso y que la pantalla dice lo mismo que la base:
 * - Resultados de mayo de 2023 (nadie más siembra ahí): dos pedidos y un
 *   gasto del restaurante; anulado el gasto, deja de contar.
 * - La «proyección al cierre» del mes con ventas sembradas (una de hoy con
 *   envío, que lleva IVA, y una de hace 6 días): la misma en el Resumen y en
 *   Proyección (F-398, D111), mayor que cero y distinta de la cifra con IVA
 *   y de la lineal, así que la pantalla no puede mostrar otra cuenta.
 * - Los ingresos de hoy: los mismos en el Resumen, en el Diario y en la base.
 * Las reglas las prueba scripts/sql/verificar-finanzas.sql; aquí, que la
 * pantalla muestre lo que la base calcula. Lo sembrado se borra en afterEach
 * (undo.ts), aunque la prueba se pase de tiempo.
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";
/** El idioma del panel en las e2e (el navegador pide es-EC). */
const LOCALE = "es";
const MONTH_FROM = "2023-05-01";
const MONTH_TO = "2023-05-31";
/** Los pedidos de mayo de 2023 (local y para llevar) y el gasto del mes. */
const DINE_IN_TOTAL = 30;
const TAKEAWAY_TOTAL = 12.5;
const EXPENSE_AMOUNT = 40;
/** Un gasto fijo mensual: con él el Resumen muestra la meta y su proyección. */
const MONTHLY_RENT = 300;
/** Un pedido de hoy. */
const TODAY_TOTAL = 7.77;
/**
 * Los pedidos de la proyección: uno de hoy a domicilio (su envío lleva el IVA
 * general: finance_vat_between) y uno para llevar de hace 6 días, que cae el
 * mismo día de la semana que mañana y entra en su promedio de 8 semanas.
 */
const PROJ_TODAY_TOTAL = 22.3;
const PROJ_TODAY_FEE = 2.3;
const PROJ_PAST_TOTAL = 18.4;
const DAYS_BACK_TO_TOMORROW_WEEKDAY = 6;
/** Las 12:00 de Quito (UTC−5) en UTC: el pedido cae en su día también en Quito. */
const QUITO_NOON_UTC = "T17:00:00Z";
/** Sin IVA, sea cual sea la fecha: el RIMPE negocio popular (sri_tax_rate). */
const NO_VAT_REGIME = "rimpe_popular";
const DAY_MS = 86_400_000;
const CENTS = 100;

type Json = Record<string, unknown>;
interface PnlMonth {
  orders: number;
  by_channel: Record<string, number>;
  gross_sales: number;
  expenses_total: number;
  operating_total: number;
  operating_result: number;
  result: number;
  [line: string]: unknown;
}

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

/** Centavos enteros: las sumas de dinero se comparan sin errores de coma flotante. */
const cents = (n: unknown) => Math.round(Number(n ?? 0) * CENTS);

/** El día en Quito (YYYY-MM-DD) de un instante, como lo cuenta Finanzas. */
function quitoDate(at: Date | string): string {
  return new Intl.DateTimeFormat("en-CA", { timeZone: "America/Guayaquil" }).format(
    new Date(at)
  );
}
const quitoToday = () => quitoDate(new Date());

/** `days` días antes de un día YYYY-MM-DD. */
function daysBefore(day: string, days: number): string {
  return new Date(Date.parse(`${day}T12:00:00Z`) - days * DAY_MS)
    .toISOString()
    .slice(0, 10);
}

/** La sesión del dueño: sus RPC y sus escrituras por PostgREST. */
async function owner(request: APIRequestContext) {
  const token = await session(request, ADMIN_EMAIL ?? "", ADMIN_PASSWORD ?? "");
  const headers = {
    apikey: KEY,
    Authorization: `Bearer ${token}`,
    "Content-Type": "application/json",
  };
  return {
    rpc: rpcAs(request, token),
    /** Una lectura por PostgREST con la sesión del dueño (su RLS). */
    async get(path: string): Promise<Json[]> {
      const res = await request.get(`${URL}/rest/v1/${path}`, { headers });
      expect(res.ok(), await res.text()).toBe(true);
      return (await res.json()) as Json[];
    },
    /** Un gasto como lo guarda el formulario de Gastos (insertExpense). */
    async insertExpense(row: object): Promise<Json> {
      const res = await request.post(`${URL}/rest/v1/expenses`, {
        headers: { ...headers, Prefer: "return=representation" },
        data: row,
      });
      expect(res.ok(), await res.text()).toBe(true);
      return ((await res.json()) as Json[])[0];
    },
  };
}
type Owner = Awaited<ReturnType<typeof owner>>;

/** Un pedido de prueba: el envío (si lo hay) va dentro del total. */
interface SeedOrder {
  order_type: string;
  channel: string;
  created_at: string;
  total: number;
  delivery_fee?: number;
  address?: string;
}

/**
 * Pedidos de prueba con service_role, como finanzas-calor.spec: entregados,
 * en efectivo y sin platos (no tocan el stock; el único IVA es el del envío,
 * si lo llevan). Devuelve lo que guardó la base: de ahí sale lo que deben
 * sumar las ventas (total menos el servicio, la regla de order_net_sale).
 */
async function seedOrders(
  request: APIRequestContext,
  name: string,
  rows: SeedOrder[]
): Promise<Json[]> {
  const res = await request.post(`${URL}/rest/v1/orders`, {
    headers: {
      apikey: KEY,
      Authorization: `Bearer ${serviceRoleToken()}`,
      "Content-Type": "application/json",
      Prefer: "return=representation",
    },
    data: rows.map(({ delivery_fee = 0, address = null, ...r }) => ({
      ...r,
      delivery_fee,
      address,
      customer_name: name,
      status: "entregado",
      payment_method: "efectivo",
      subtotal: (cents(r.total) - cents(delivery_fee)) / CENTS,
    })),
  });
  expect(res.status(), await res.text()).toBe(201);
  return (await res.json()) as Json[];
}

/** Lo vendido de unos pedidos, en centavos: total menos el servicio. */
const netSale = (orders: Json[]) =>
  orders.reduce((s, o) => s + cents(o.total) - cents(o.service_charge), 0);

async function pnlMay(api: Owner): Promise<PnlMonth> {
  const res = (await api.rpc("finance_pnl", {
    p_from: MONTH_FROM,
    p_to: MONTH_TO,
  })) as Json;
  expect(res.ok, JSON.stringify(res)).toBe(true);
  return (res.months as PnlMonth[])[0];
}

test("Resultados de mayo de 2023 dicen lo que calcula la base, suman lo sembrado y un gasto anulado deja de contar", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL || !serviceRoleToken(), NO_ADMIN_REASON);
  test.setTimeout(120_000);
  const api = await owner(request);
  const name = `e2e-cifras ${Date.now()}`;
  undo.push((r) => deleteTestRows(r, "expenses", `name=eq.${encodeURIComponent(name)}`));
  undo.push((r) => deleteTestOrders(r, `customer_name=eq.${encodeURIComponent(name)}`));

  const before = await pnlMay(api);
  const orders = await seedOrders(request, name, [
    {
      order_type: "restaurante",
      channel: "dine_in",
      created_at: "2023-05-10T17:00:00Z",
      total: DINE_IN_TOTAL,
    },
    {
      order_type: "para_llevar",
      channel: "takeaway",
      created_at: "2023-05-10T18:00:00Z",
      total: TAKEAWAY_TOTAL,
    },
  ]);
  const dineIn = orders.filter((o) => o.order_type === "restaurante");
  const expense = await api.insertExpense({
    scope: "restaurante",
    name,
    amount: EXPENSE_AMOUNT,
    frequency: "unico",
    start_date: "2023-05-15",
    category: "otros",
  });

  // La base sumó exactamente lo sembrado (sin platos: el IVA y el costo de
  // ventas no cambian).
  const after = await pnlMay(api);
  const sales = netSale(orders);
  expect({
    orders: after.orders,
    dineIn: cents(after.by_channel.restaurante),
    gross: cents(after.gross_sales),
    expenses: cents(after.expenses_total),
    operating: cents(after.operating_result),
  }).toEqual({
    orders: before.orders + orders.length,
    dineIn: cents(before.by_channel.restaurante) + netSale(dineIn),
    gross: cents(before.gross_sales) + sales,
    expenses: cents(before.expenses_total) + cents(EXPENSE_AMOUNT),
    operating: cents(before.operating_result) + sales - cents(EXPENSE_AMOUNT),
  });

  // La pantalla dice lo mismo que la base, línea por línea.
  await loginAdmin(page);
  const resultados = `/admin/finanzas/resultados?desde=${MONTH_FROM}&hasta=${MONTH_TO}`;
  await page.goto(resultados);
  await settle(page);
  const table = page.getByTestId("pnl-table").filter({ visible: true });
  await expect(table.locator("thead th")).toHaveCount(2);
  const cell = (line: string) => table.locator(`tr[data-line="${line}"] td`).nth(1);
  const lines = [
    "gross_sales",
    "expenses_total",
    "operating_total",
    "operating_result",
    "result",
  ] as const;
  for (const line of lines)
    await expect(cell(line), line).toHaveText(formatMoney(after[line], LOCALE));
  await expect(table.getByRole("row", { name: new RegExp(name) })).toContainText(
    formatMoney(EXPENSE_AMOUNT, LOCALE)
  );

  // «Fue un error»: anulado, el gasto sale de Resultados (R6b-2).
  const voided = (await api.rpc("void_expense", {
    p_id: expense.id,
    p_reason: "e2e: lo registré dos veces",
  })) as Json;
  expect(voided.ok, JSON.stringify(voided)).toBe(true);
  const final = await pnlMay(api);
  expect(cents(final.expenses_total)).toBe(cents(before.expenses_total));
  expect(cents(final.operating_result)).toBe(cents(before.operating_result) + sales);
  await page.reload();
  await settle(page);
  for (const line of lines)
    await expect(cell(line), line).toHaveText(formatMoney(final[line], LOCALE));
  await expect(table.getByRole("row", { name: new RegExp(name) })).toHaveCount(0);
});

/** Lo que el Resumen y Proyección usan de finance_projection. */
interface Projection {
  actual: number;
  actual_ex_vat: number;
  projected: number;
  projected_ex_vat: number;
  days_elapsed: number;
  days_left: number;
}

async function projectionOf(api: Owner, month: string): Promise<Projection> {
  const res = (await api.rpc("finance_projection", { p_month: month })) as Json;
  expect(res.ok, JSON.stringify(res)).toBe(true);
  return {
    actual: Number(res.actual),
    actual_ex_vat: Number(res.actual_ex_vat),
    projected: Number(res.projected),
    projected_ex_vat: Number(res.projected_ex_vat),
    days_elapsed: Number(res.days_elapsed),
    days_left: Number(res.days_left),
  };
}

test("la proyección al cierre del mes, con ventas sembradas, es la misma en el Resumen y en Proyección (F-398)", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL || !serviceRoleToken(), NO_ADMIN_REASON);
  test.setTimeout(120_000);
  const api = await owner(request);
  const name = `e2e-proyeccion ${Date.now()}`;
  undo.push((r) => deleteTestRows(r, "expenses", `name=eq.${encodeURIComponent(name)}`));
  undo.push((r) => deleteTestOrders(r, `customer_name=eq.${encodeURIComponent(name)}`));
  const today = quitoToday();
  const month = `${today.slice(0, 7)}-01`;
  // Sin gastos fijos ni nómina el Resumen no muestra la meta: un arriendo
  // mensual de prueba desde hoy (la proyección es de ventas: no la cambia).
  await api.insertExpense({
    scope: "restaurante",
    name,
    amount: MONTHLY_RENT,
    frequency: "mensual",
    start_date: today,
    category: "arriendo",
  });

  // En una base sin ventas la proyección es 0,00 y cualquier cuenta daría lo
  // mismo en las dos pantallas: se siembran ventas antes de comparar.
  const before = await projectionOf(api, month);
  const orders = await seedOrders(request, name, [
    {
      order_type: "domicilio",
      channel: "delivery",
      created_at: new Date().toISOString(),
      total: PROJ_TODAY_TOTAL,
      delivery_fee: PROJ_TODAY_FEE,
      address: name,
    },
    {
      order_type: "para_llevar",
      channel: "takeaway",
      created_at: `${daysBefore(today, DAYS_BACK_TO_TOMORROW_WEEKDAY)}${QUITO_NOON_UTC}`,
      total: PROJ_PAST_TOTAL,
    },
  ]);
  const p = await projectionOf(api, month);
  // Lo real del mes suma lo sembrado de este mes (el de hace 6 días puede ser
  // del mes anterior: entonces solo cuenta en el promedio de su día).
  const inMonth = orders.filter((o) => quitoDate(String(o.created_at)) >= month);
  expect(cents(p.actual)).toBe(cents(before.actual) + netSale(inMonth));
  expect(cents(p.projected_ex_vat)).toBeGreaterThan(cents(before.projected_ex_vat));
  const expected = formatMoney(p.projected_ex_vat, LOCALE);

  // La pantalla no puede estar mostrando otra cuenta: la cifra con IVA (el
  // envío lo lleva, salvo en el RIMPE negocio popular) ni la lineal (el
  // respaldo de financeSummary: lo real sin IVA más su ritmo diario por los
  // días que faltan) dan lo mismo.
  const [main] = await api.get(
    "branches?select=legal_entity:legal_entities(regime)&is_default=eq.true"
  );
  const regime = (main?.legal_entity as Json | null)?.regime ?? null;
  if (regime === NO_VAT_REGIME)
    test.info().annotations.push({
      type: "sin IVA",
      description:
        "La sucursal principal es RIMPE negocio popular: no hay IVA y la proyección con IVA es la misma.",
    });
  else expect(formatMoney(p.projected, LOCALE), "con IVA").not.toBe(expected);
  const linear = p.actual_ex_vat + (p.actual_ex_vat / p.days_elapsed) * p.days_left;
  if (p.days_left === 0)
    test.info().annotations.push({
      type: "último día del mes",
      description:
        "No quedan días por proyectar: la lineal y la de Proyección coinciden.",
    });
  else expect(formatMoney(linear, LOCALE), "la lineal").not.toBe(expected);

  await loginAdmin(page);
  await page.goto("/admin/finanzas");
  await settle(page);
  const goal = page.getByTestId("goal-projection").filter({ visible: true });
  // D111: la del Resumen es la de Proyección (por día de la semana), sin IVA.
  await expect(goal).toHaveAttribute("data-method", "weekday");
  await expect(goal).toHaveText(expected);

  await page.goto("/admin/finanzas/proyeccion");
  await settle(page);
  await expect(
    page.getByTestId("projection-ex-vat").filter({ visible: true })
  ).toContainText(`la proyección al cierre es ${expected}`);
});

test("los ingresos de hoy son los mismos en el Resumen, en el Diario y en la base", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL || !serviceRoleToken(), NO_ADMIN_REASON);
  test.setTimeout(120_000);
  const api = await owner(request);
  const name = `e2e-hoy ${Date.now()}`;
  undo.push((r) => deleteTestOrders(r, `customer_name=eq.${encodeURIComponent(name)}`));
  const today = quitoToday();
  const revenueToday = async () => {
    const rows = (await api.rpc("daily_points", {
      p_from: today,
      p_to: today,
    })) as Json[];
    return cents(rows[0]?.revenue);
  };
  const before = await revenueToday();
  const orders = await seedOrders(request, name, [
    {
      order_type: "para_llevar",
      channel: "takeaway",
      created_at: new Date().toISOString(),
      total: TODAY_TOTAL,
    },
  ]);
  const after = await revenueToday();
  expect(after).toBe(before + netSale(orders));
  const expected = formatMoney(after / CENTS, LOCALE);

  await loginAdmin(page);
  const todayCard = () =>
    page.getByRole("button", { name: /^Ingresos hoy/ }).filter({ visible: true });
  await page.goto("/admin/finanzas");
  await settle(page);
  await expect(todayCard()).toContainText(expected);
  await page.goto("/admin/finanzas/diario");
  await settle(page);
  await expect(todayCard()).toContainText(expected);
});
