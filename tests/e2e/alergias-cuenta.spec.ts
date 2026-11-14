import { randomUUID } from "node:crypto";
import { expect, test, type APIRequestContext } from "@playwright/test";
import { addDish, openDish, pickTable } from "./guided";
import {
  ADMIN_EMAIL,
  ADMIN_PASSWORD,
  HAS_ADMIN,
  NO_ADMIN_REASON,
  rpcAs,
  session,
  loginAs,
} from "./helpers";

/**
 * 6.5 (B6.3): las alergias en la cuenta, «listas pero apagadas». Con la
 * opción encendida (solo durante la prueba y devuelta al final, F-73), un
 * cliente nuevo las guarda en «Mi cuenta» con su autorización y el pedido
 * guiado abre el plato con ellas marcadas. El cliente se elimina al final
 * (delete_my_account, que también borra sus alergias). Solo en local: el
 * registro sin confirmar el correo es de la pila local.
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";
const IS_LOCAL = /127\.0\.0\.1|localhost/.test(URL);
const DISH = "Rack de Cordero";
const SETTING = "allergens_in_account_enabled";

async function setSwitch(request: APIRequestContext, on: boolean) {
  const token = await session(request, ADMIN_EMAIL ?? "", ADMIN_PASSWORD ?? "");
  const r = (await rpcAs(request, token)("set_app_setting", {
    p_key: SETTING,
    p_value: on,
  })) as { ok?: boolean };
  expect(r?.ok, `cambiar ${SETTING}`).toBe(true);
}

async function readSwitch(request: APIRequestContext): Promise<boolean> {
  const token = await session(request, ADMIN_EMAIL ?? "", ADMIN_PASSWORD ?? "");
  const res = await request.get(
    `${URL}/rest/v1/app_settings?key=eq.${SETTING}&select=value`,
    {
      headers: { apikey: KEY, Authorization: `Bearer ${token}` },
    }
  );
  const rows = (await res.json()) as { value: unknown }[];
  return rows[0]?.value === true;
}

/** Lo que la prueba deja para limpiar: corre aunque se pase del tiempo. */
let cleanup: { token: string; before: boolean } | null = null;
/** Registro, inicio de sesión, Mi cuenta y el plato: más que los 30 s de siempre. */
const TEST_TIMEOUT_MS = 90_000;

test.afterEach(async ({ request }) => {
  if (!cleanup) return;
  const { token, before } = cleanup;
  cleanup = null;
  if (token) {
    await request.post(`${URL}/rest/v1/rpc/delete_my_account`, {
      headers: {
        apikey: KEY,
        Authorization: `Bearer ${token}`,
        "Content-Type": "application/json",
      },
      data: {},
    });
  }
  await setSwitch(request, before);
});

test("con la opción encendida: «Mis alergias» se guardan y el plato las abre marcadas", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL || !IS_LOCAL, NO_ADMIN_REASON);
  test.setTimeout(TEST_TIMEOUT_MS);
  const before = await readSwitch(request);
  const email = `e2e-alergias-${Date.now()}@ci.test`;
  const password = randomUUID();
  cleanup = { token: "", before };
  await setSwitch(request, true);
  const signup = await request.post(`${URL}/auth/v1/signup`, {
    headers: { apikey: KEY, "Content-Type": "application/json" },
    data: { email, password, data: { full_name: "Cliente e2e alergias" } },
  });
  const token = ((await signup.json()) as { access_token?: string }).access_token ?? "";
  expect(token, "registro del cliente de prueba").toBeTruthy();
  cleanup = { token, before };

  await loginAs(page, email, password, {
    next: "/mis-pedidos",
    landing: /\/mis-pedidos/,
  });

  const box = page.getByTestId("account-allergies");
  await expect(box).toBeVisible();
  await box.getByRole("button", { name: "Gluten", exact: true }).click();
  await expect(box.getByTestId("account-allergies-save")).toBeDisabled();
  await box.getByTestId("account-allergies-consent").check();
  await box.getByTestId("account-allergies-save").click();
  await expect(box.getByTestId("account-allergies-forget")).toBeVisible({
    timeout: 20_000,
  });

  // El aviso de bienvenida ya se aceptó al iniciar sesión (startOrder lo espera).
  await page.goto("/pedido");
  await page.getByTestId("guided-type-restaurante").click();
  await pickTable(page, 3);
  await openDish(page, DISH);
  await expect(page.getByTestId("guided-allergy-from-account")).toBeVisible();
  await expect(page.getByRole("button", { name: "Gluten", exact: true })).toHaveAttribute(
    "aria-pressed",
    "true"
  );
  // Con la autorización del pedido, el plato va al carrito con su alergia (no se confirma).
  await page.getByTestId("guided-health-consent").check();
  await addDish(page);
});
