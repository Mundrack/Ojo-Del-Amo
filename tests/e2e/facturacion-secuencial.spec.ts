import { expect, test } from "@playwright/test";
import {
  ADMIN_EMAIL,
  ADMIN_PASSWORD,
  createTestDishes,
  deleteTestDishes,
  deleteTestOrders,
  deleteTestRows,
  HAS_ADMIN,
  loginAdmin,
  NO_ADMIN_REASON,
  NO_SERVICE_REASON,
  rpcAs,
  serviceRoleToken,
  session,
  settle,
  switchModule,
  tokenSub,
} from "./helpers";
import {
  invoicingSeed,
  salesInvoice,
  salesPoints,
  type OwnerApi,
} from "./invoicing-seed";
import { undoList } from "./undo";

/**
 * La pregunta del dueño (4-nov): el RUC ya factura con otro sistema y va,
 * por ejemplo, por la 001-002-000008908; las facturas de la app tienen que
 * seguir desde la siguiente. No se consulta al SRI: el número lo pone quien
 * emite. En Configuración → Facturación cada caja es un punto de emisión
 * (sus 3 dígitos) con su «siguiente factura»; la base numera con ese valor
 * (`prepare_invoice`) y lo sube en uno. Esta prueba crea una caja de prueba,
 * le pone desde la pantalla un código libre y el siguiente secuencial 8909,
 * cobra una venta en efectivo en el turno de esa caja y comprueba que la
 * factura sale con …-000008909 (en la base y en la tarjeta) y que el punto
 * queda en 8910. Solo en el ambiente de pruebas del SRI; todo lo que crea se
 * borra en afterEach (undo.ts), aunque la prueba se pase de tiempo.
 *
 * Seguir desde la 8909 del mismo punto sirve solo si el otro sistema deja de
 * facturar por ese punto: cada sistema sube su propio contador, así que si
 * los dos siguen emitiendo por el 002 sacan los mismos números. Si el otro
 * sigue, la app necesita su propio punto de emisión (por ejemplo, el 003
 * desde la 1).
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";
/** El número que sigue al último del otro sistema (…-000008908). */
const FIRST_SEQUENTIAL = 8909;
/** Dígitos del secuencial en el número de la factura. */
const SEQUENTIAL_DIGITS = 9;
/** Dígitos del código del punto de emisión; se busca uno libre desde el más alto. */
const POINT_CODE_DIGITS = 3;
const HIGHEST_POINT_CODE = 999;
/** El ambiente de pruebas del SRI: las e2e nunca facturan en producción. */
const SRI_TEST_ENVIRONMENT = 1;
/** Precio del plato de prueba: debajo del tope de consumidor final. */
const DISH_PRICE = 9.5;

type Json = Record<string, unknown>;

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

test("el «siguiente secuencial» que se guarda en Configuración → Facturación es el número de la primera factura de esa caja", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  test.skip(!serviceRoleToken(), NO_SERVICE_REASON);
  test.setTimeout(120_000);
  const token = await session(request, ADMIN_EMAIL ?? "", ADMIN_PASSWORD ?? "");
  const headers = { apikey: KEY, Authorization: `Bearer ${token}` };
  const owner: OwnerApi = {
    rpc: rpcAs(request, token),
    get: async (path) =>
      (await request.get(`${URL}/rest/v1/${path}`, { headers })).json(),
  };
  const stamp = Date.now();
  const prefix = `zz e2e secuencial ${stamp}`;
  const registerName = `Caja e2e ${stamp}`;

  // La facturación de pruebas (módulo, RUC, emisor, establecimiento).
  const seed = await invoicingSeed(request, owner, prefix);
  undo.push(() => seed.restore());
  await seed.apply();
  const [issuer] = (await owner.get(
    `sri_issuer_settings?select=environment&legal_entity_id=eq.${seed.place.legalEntityId}`
  )) as Json[];
  expect(Number(issuer?.environment), "las e2e facturan solo en pruebas").toBe(
    SRI_TEST_ENVIRONMENT
  );
  // Los turnos de caja: el cobro en efectivo del dueño entra en su turno
  // abierto y la factura sale del punto de la caja de ese turno.
  undo.push(await switchModule(request, "module_caja", true));
  const me = tokenSub(token);
  expect(
    await owner.get(`cash_sessions?opened_by=eq.${me}&status=eq.open&select=id`),
    "el dueño no tiene otro turno abierto"
  ).toEqual([]);

  // Una caja de prueba en la sucursal principal; al final se borra con sus
  // puntos y su turno (delete_cash_register no la borra si queda algo).
  const created = (await owner.rpc("save_cash_register", {
    p: { branch_id: seed.place.branchId, name: registerName, active: true },
  })) as Json;
  expect(created.ok, JSON.stringify(created)).toBe(true);
  const registerId = created.id as string;
  undo.push(async () => {
    const res = (await owner.rpc("delete_cash_register", { p_id: registerId })) as Json;
    expect(res.ok, JSON.stringify(res)).toBe(true);
  });
  undo.push((r) =>
    deleteTestRows(r, "sri_emission_points", `cash_register_id=eq.${registerId}`)
  );
  // Un código que ningún punto del establecimiento usa.
  const [establishment] = (await owner.get(
    `sri_establishments?select=id,code&branch_id=eq.${seed.place.branchId}`
  )) as Json[];
  const used = new Set(
    (
      (await owner.get(
        `sri_emission_points?select=code&establishment_id=eq.${establishment.id}`
      )) as Json[]
    ).map((p) => String(p.code))
  );
  const code = Array.from({ length: HIGHEST_POINT_CODE }, (_, i) =>
    String(HIGHEST_POINT_CODE - i).padStart(POINT_CODE_DIGITS, "0")
  ).find((c) => !used.has(c));
  expect(code, "queda un código de punto libre").toBeTruthy();
  if (!code) return;

  // Desde la pantalla: el código del punto y la siguiente factura en pruebas.
  await loginAdmin(page);
  await page.goto("/admin/configuracion/facturacion");
  await settle(page);
  const form = page.locator(`form[data-register="${registerName}"]`);
  await expect(form).toBeVisible();
  await form
    .getByLabel(`Punto de emisión de ${registerName}`, { exact: true })
    .fill(code);
  await form
    .getByLabel(`Siguiente factura en pruebas de ${registerName}`, { exact: true })
    .fill(String(FIRST_SEQUENTIAL));
  await form.getByRole("button", { name: "Guardar", exact: true }).click();
  await expect(page.getByText("Guardado", { exact: true }).first()).toBeVisible();
  await expect
    .poll(
      async () =>
        (
          (await owner.get(
            `sri_emission_points?cash_register_id=eq.${registerId}&environment=eq.${SRI_TEST_ENVIRONMENT}&doc_type=eq.01&select=code,next_sequential`
          )) as Json[]
        )[0]
    )
    .toEqual({ code, next_sequential: FIRST_SEQUENTIAL });

  // El turno del dueño en esa caja y una venta en efectivo a consumidor final.
  const opened = (await owner.rpc("open_cash_session", {
    p: { register_id: registerId, opening_float: 0 },
  })) as Json;
  expect(opened.ok, JSON.stringify(opened)).toBe(true);
  undo.push((r) => deleteTestRows(r, "cash_sessions", `id=eq.${opened.id}`));
  undo.push((r) => deleteTestDishes(r, prefix));
  undo.push((r) =>
    deleteTestOrders(r, `customer_name=like.${encodeURIComponent(prefix)}*`)
  );
  let invoiceId: string | null = null;
  undo.push(async () => {
    if (invoiceId) await owner.rpc("delete_test_invoice", { p_id: invoiceId });
  });
  const [item] = await createTestDishes(request, prefix, [DISH_PRICE]);
  expect(item, NO_SERVICE_REASON).toBeTruthy();
  const order = (await owner.rpc("create_order", {
    p_order: {
      customer_name: `${prefix} venta`,
      order_type: "para_llevar",
      payment_method: "efectivo",
    },
    p_items: [{ menu_item_id: item.id, quantity: 1 }],
  })) as Json;
  expect(order.ok, JSON.stringify(order)).toBe(true);
  const id = order.order_id as string;
  const charged = (await owner.rpc("confirm_payment", {
    p: { order_id: id, payment_method: "efectivo" },
  })) as Json;
  expect(charged.ok, JSON.stringify(charged)).toBe(true);

  // La factura: del establecimiento de la sucursal, con el código de esa caja
  // y el 8909; el punto queda en 8910.
  const invoice = await salesInvoice(owner, id);
  invoiceId = invoice?.id ?? null;
  expect(invoice, "la factura de venta salió").toBeTruthy();
  if (!invoice) return;
  const point = (await salesPoints(owner)).get(invoice.pointId);
  expect({
    establishment: invoice.establishment,
    code: invoice.code,
    sequential: invoice.sequential,
    next: point?.next,
  }).toEqual({
    establishment: String(establishment.code),
    code,
    sequential: FIRST_SEQUENTIAL,
    next: FIRST_SEQUENTIAL + 1,
  });
  const expected = `${establishment.code}-${code}-${String(FIRST_SEQUENTIAL).padStart(
    SEQUENTIAL_DIGITS,
    "0"
  )}`;
  expect(charged.number).toBe(expected);

  // La tarjeta del pedido dice ese número.
  await page.goto(`/admin/ordenes?pedido=${id}`);
  const view = page.locator('[data-testid="single-order"]:visible');
  await expect(view.getByTestId("order-invoice-badge")).toContainText(
    `Factura ${expected}`
  );
});
