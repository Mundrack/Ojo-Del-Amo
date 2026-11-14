import { expect, test, type APIRequestContext } from "@playwright/test";
import {
  acceptNotice,
  ADMIN_EMAIL,
  ADMIN_PASSWORD,
  HAS_ADMIN,
  loginAdmin,
  NO_ADMIN_REASON,
  deleteTestOrders,
  serviceRoleToken,
} from "./helpers";
import { undoList } from "./undo";

/**
 * Los avisos con el teléfono bloqueado (6.9), en pantalla. El envío (cifrado,
 * firma y el servicio de push) lo prueba verify:schema §8p-ter de punta a
 * punta; aquí: el dueño prepara las claves y los enciende en Configuración →
 * Avisos, y el cliente suscribe su teléfono con «Avisarme cuando avance». El
 * Chrome de las pruebas no llega al servicio de push de Google: la
 * suscripción del navegador se simula con un endpoint de FCM inventado y las
 * claves del ejemplo del RFC 8291. Solo en la CI (Supabase local): al
 * terminar se apagan, se borra el pedido y vuelve el correo de privacidad,
 * en cada prueba y otra vez al final de todas (F-57).
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";
const FAKE = {
  p256dh:
    "BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4",
  auth: "BTBZMqHH6r4Tts7J_aSIgg",
};

/** La API del dueño y la de service_role para preparar y limpiar. */
async function apis(request: APIRequestContext, service: string) {
  const login = await request.post(`${URL}/auth/v1/token?grant_type=password`, {
    headers: { apikey: KEY, "Content-Type": "application/json" },
    data: { email: ADMIN_EMAIL, password: ADMIN_PASSWORD },
  });
  const owner = {
    apikey: KEY,
    Authorization: `Bearer ${(await login.json()).access_token as string}`,
    "Content-Type": "application/json",
  };
  const asService = { ...owner, Authorization: `Bearer ${service}` };
  const profile = (await (
    await request.get(
      `${URL}/rest/v1/business_profile?select=tenant_id,privacy_email&limit=1`,
      {
        headers: asService,
      }
    )
  ).json()) as { tenant_id: string; privacy_email: string | null }[];
  const tenant = profile[0]?.tenant_id;
  return {
    original: profile[0]?.privacy_email ?? null,
    setContact: (email: string | null) =>
      request.patch(`${URL}/rest/v1/business_profile?tenant_id=eq.${tenant}`, {
        headers: asService,
        data: { privacy_email: email },
      }),
    setup: async () =>
      (
        await request.post(`${URL}/functions/v1/push-order`, {
          headers: owner,
          data: { action: "setup" },
        })
      ).json(),
    switchTo: async (enabled: boolean) =>
      (
        await request.post(`${URL}/rest/v1/rpc/set_app_setting`, {
          headers: owner,
          data: { p_key: "push_notifications", p_value: { enabled } },
        })
      ).json() as Promise<{ ok?: boolean }>,
    subscriptions: async (orderId: string) =>
      (await (
        await request.get(
          `${URL}/rest/v1/push_subscriptions?order_id=eq.${orderId}&select=endpoint,texts`,
          { headers: asService }
        )
      ).json()) as { endpoint: string; texts: Record<string, string> }[],
    createOrder: async (name: string) => {
      const created = await request.post(`${URL}/rest/v1/orders`, {
        headers: { ...asService, Prefer: "return=representation" },
        data: {
          customer_name: name,
          order_type: "para_llevar",
          payment_method: "efectivo",
          subtotal: 9,
          total: 9,
        },
      });
      return ((await created.json()) as { id: string }[])[0].id;
    },
  };
}

/** El correo de privacidad de antes de las pruebas, para dejarlo igual. */
let originalContact: string | null | undefined;
/** El prefijo de los pedidos de prueba: la limpieza los encuentra por él. */
const ORDER_PREFIX = "e2e-avisos-push";

test.beforeAll(async ({ request }) => {
  const service = serviceRoleToken();
  if (!HAS_ADMIN || !URL || !service) return;
  originalContact = (await apis(request, service)).original;
});

// F-57: la limpieza no depende de que cada prueba termine a tiempo. Aunque
// una se pase de tiempo (y su `finally` no alcance), aquí se apagan los
// avisos, vuelve el correo de privacidad y se borran los pedidos de prueba
// por su prefijo, con service_role.
test.afterAll(async ({ request }) => {
  const service = serviceRoleToken();
  if (!HAS_ADMIN || !URL || !service) return;
  const api = await apis(request, service);
  await api.switchTo(false);
  if (originalContact !== undefined) await api.setContact(originalContact);
  await deleteTestOrders(
    request,
    `customer_name=like.${encodeURIComponent(`${ORDER_PREFIX} `)}*`
  );
});

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

test("Configuración → Avisos prepara las claves y enciende los avisos con el teléfono bloqueado", async ({
  page,
  request,
}) => {
  const service = serviceRoleToken();
  test.skip(!HAS_ADMIN || !URL || !service, NO_ADMIN_REASON);
  test.setTimeout(90_000);
  const api = await apis(request, service as string);
  undo.push(async () => {
    await api.switchTo(false);
    await api.setContact(api.original);
  });

  await api.setContact(null);
  await loginAdmin(page);
  await page.goto("/admin/configuracion/avisos");
  const card = page.getByTestId("push-settings");
  await expect(card).toBeVisible();
  const toggle = card.getByLabel("Enviar avisos con el teléfono bloqueado");
  // Sin el correo de privacidad (el contacto de VAPID) no se puede encender.
  await expect(card.getByText(/Falta el correo de privacidad del negocio/)).toBeVisible();
  await expect(toggle).toBeDisabled();
  const prepare = card.getByRole("button", { name: "Preparar los avisos" });
  if (await prepare.isVisible()) {
    await prepare.click();
    await expect(
      page.getByText("Las claves de los avisos están listas.").first()
    ).toBeVisible({
      timeout: 20_000,
    });
  }
  await api.setContact("privacidad@ci.test");
  await page.reload();
  await expect(toggle).toBeEnabled();
  // El interruptor lo marca la respuesta de la base (no se marca solo al tocarlo):
  // `check()` exigiría el cambio al instante.
  await toggle.click();
  await expect(
    page.getByText("Avisos con el teléfono bloqueado encendidos.")
  ).toBeVisible({
    timeout: 20_000,
  });
  await page.reload();
  await expect(toggle).toBeChecked();
  await expect(card.getByTestId("push-live")).toBeVisible();
});

test("el seguimiento suscribe el teléfono con «Avisarme cuando avance»", async ({
  page,
  context,
  request,
}) => {
  const service = serviceRoleToken();
  test.skip(!HAS_ADMIN || !URL || !service, NO_ADMIN_REASON);
  test.setTimeout(90_000);
  const api = await apis(request, service as string);
  const name = `${ORDER_PREFIX} ${Date.now()}`;
  const endpoint = `https://fcm.googleapis.com/fcm/send/e2e-${Date.now()}`;
  let orderId: string | null = null;
  undo.push(async () => {
    await api.switchTo(false);
    await api.setContact(api.original);
    await deleteTestOrders(request, `customer_name=eq.${encodeURIComponent(name)}`);
  });

  await api.setContact("privacidad@ci.test");
  expect((await api.setup()).ok).toBe(true);
  expect((await api.switchTo(true)).ok).toBe(true);
  orderId = await api.createOrder(name);
  // El servicio de push del navegador, simulado: la misma forma que FCM.
  await page.addInitScript(
    ({ endpoint, p256dh, auth }) => {
      const fake = {
        endpoint,
        toJSON: () => ({ endpoint, keys: { p256dh, auth } }),
      };
      PushManager.prototype.getSubscription = async () => null;
      PushManager.prototype.subscribe = async () => fake as unknown as PushSubscription;
      // Chromium sin ventana dice «denied» aunque se conceda el permiso: aquí,
      // como el servicio de push, el permiso también se simula.
      Object.defineProperty(Notification, "permission", { get: () => "granted" });
      Notification.requestPermission = async () => "granted";
    },
    { endpoint, ...FAKE }
  );
  await context.grantPermissions(["notifications"]);
  await page.goto(`/pedido/${orderId}`);
  await acceptNotice(page);
  await page.getByRole("button", { name: "Avisarme cuando avance" }).click();
  await expect(
    page.getByText("Listo — te avisaremos aunque el teléfono esté bloqueado.")
  ).toBeVisible({ timeout: 20_000 });
  await expect(
    page.getByText("Avisos activados, también con el teléfono bloqueado")
  ).toBeVisible();
  const saved = await api.subscriptions(orderId);
  expect(saved).toHaveLength(1);
  expect(saved[0].endpoint).toBe(endpoint);
  // Los textos son los del aviso con la página abierta, en el idioma de la página.
  expect(saved[0].texts.ready_for_pickup).toBe("Tu pedido: ¡Lista para retirar!");
  expect(saved[0].texts.paid).toBe("Tu pago fue confirmado ✔");
});
