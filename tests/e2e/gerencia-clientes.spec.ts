import { randomUUID } from "node:crypto";
import { expect, test, type Page } from "@playwright/test";
import {
  acceptConfirms,
  ADMIN_EMAIL,
  ADMIN_PASSWORD,
  HAS_ADMIN,
  IS_OWNER_ADMIN,
  loginAdmin,
  NO_ADMIN_REASON,
  OWNER_ADMIN_REASON,
} from "./helpers";
import { secondsUntilNextCode, totpCode } from "./totp";

/**
 * Gerencia → Clientes (G06): el admin registra su app (la sesión queda en
 * aal2), busca a un cliente recién registrado y abre su ficha con motivo,
 * registra un oficio de prueba, lo aprueba, exporta solo el periodo pedido
 * (nadie con ese correo: 0 titulares hallados, pero el archivo y su huella
 * existen) y anota la entrega con esa huella. Al final quita la app. Solo en
 * la CI (Supabase local con TOTP habilitado). Se limpia aunque falle a medias.
 *
 * El cliente lo registra la prueba (signup, como §8b de verify:schema, solo
 * contra el Supabase local) y se elimina al final con delete_my_account. El
 * de la CI (TEST_CLIENT_EMAIL) no sirve: la suite prueba con él el derecho
 * de supresión (§8) y ya no existe cuando corren las e2e.
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";
/** Solo contra el Supabase local se registra una cuenta de prueba. */
const IS_LOCAL = (() => {
  try {
    return ["127.0.0.1", "localhost"].includes(new globalThis.URL(URL).hostname);
  } catch {
    return false;
  }
})();
/** El cliente de la prueba: con su sesión se elimina al final. */
let client: { email: string; token: string } | null = null;
let enrolledSecret: string | null = null;

async function freshCode(secret: string): Promise<string> {
  if (secondsUntilNextCode() < 4) await new Promise((r) => setTimeout(r, 4500));
  return totpCode(secret);
}

/** Limpieza por API: quita los factores del admin (hace falta subir a aal2). */
async function cleanupByApi() {
  const headers = { apikey: KEY, "Content-Type": "application/json" };
  const login = await fetch(`${URL}/auth/v1/token?grant_type=password`, {
    method: "POST",
    headers,
    body: JSON.stringify({ email: ADMIN_EMAIL, password: ADMIN_PASSWORD }),
  });
  let token: string = (await login.json()).access_token;
  if (!token) return;
  const auth = () => ({ ...headers, Authorization: `Bearer ${token}` });
  const me = (await (await fetch(`${URL}/auth/v1/user`, { headers: auth() })).json()) as {
    factors?: { id: string; status: string }[];
  };
  const factors = Array.isArray(me.factors) ? me.factors : [];
  const verified = factors.find((f) => f.status === "verified");
  if (verified && enrolledSecret) {
    const challenge = await (
      await fetch(`${URL}/auth/v1/factors/${verified.id}/challenge`, {
        method: "POST",
        headers: auth(),
      })
    ).json();
    const upgraded = await (
      await fetch(`${URL}/auth/v1/factors/${verified.id}/verify`, {
        method: "POST",
        headers: auth(),
        body: JSON.stringify({
          challenge_id: challenge.id,
          code: await freshCode(enrolledSecret),
        }),
      })
    ).json();
    if (upgraded.access_token) token = upgraded.access_token;
  }
  for (const f of factors) {
    await fetch(`${URL}/auth/v1/factors/${f.id}`, { method: "DELETE", headers: auth() });
  }
}

/** Un cliente recién registrado, como desde la web (en local no se confirma el correo). */
async function signUpClient(): Promise<{ email: string; token: string } | null> {
  if (!IS_LOCAL) return null;
  const email = `e2e-ficha-${Date.now()}@ci.test`;
  const res = await fetch(`${URL}/auth/v1/signup`, {
    method: "POST",
    headers: { apikey: KEY, "Content-Type": "application/json" },
    body: JSON.stringify({
      email,
      password: randomUUID(),
      data: { full_name: "Cliente e2e de la ficha" },
    }),
  });
  const json = (await res.json()) as { access_token?: string; msg?: string };
  expect(json.access_token, json.msg ?? `HTTP ${res.status}`).toBeTruthy();
  return { email, token: json.access_token ?? "" };
}

/** El cliente de la prueba se elimina solo, como desde su cuenta (delete_my_account). */
async function deleteClient(token: string) {
  const res = await fetch(`${URL}/rest/v1/rpc/delete_my_account`, {
    method: "POST",
    headers: {
      apikey: KEY,
      Authorization: `Bearer ${token}`,
      "Content-Type": "application/json",
    },
    body: "{}",
  });
  expect(res.ok, await res.text()).toBe(true);
}

test.afterAll(async () => {
  if (HAS_ADMIN && URL && KEY && enrolledSecret) await cleanupByApi();
  if (client) {
    const { token } = client;
    client = null;
    await deleteClient(token);
  }
});

/** Registra la app desde Configuración → Seguridad: la sesión sube a aal2. */
async function enrollMfa(page: Page) {
  await page.goto("/admin/configuracion/seguridad");
  await page.getByRole("button", { name: "Registrar la app" }).click();
  const secret = (await page.getByTestId("mfa-secret").textContent())?.trim() ?? "";
  expect(secret.length).toBeGreaterThan(10);
  enrolledSecret = secret;
  await page.getByTestId("mfa-enroll-code").fill(await freshCode(secret));
  await page.getByRole("button", { name: "Confirmar" }).click();
  await expect(page.getByTestId("mfa-status")).toContainText(/activa/i, {
    timeout: 20_000,
  });
}

test("ficha con motivo, oficio aprobado con el segundo factor, exportación limitada y entrega", async ({
  page,
}) => {
  test.skip(!HAS_ADMIN || !URL || !KEY, NO_ADMIN_REASON);
  test.skip(IS_OWNER_ADMIN, OWNER_ADMIN_REASON);
  test.setTimeout(120_000);
  await acceptConfirms(page);
  await loginAdmin(page);
  await enrollMfa(page);

  await page.goto("/admin/gerencia/clientes");
  const search = page.getByTestId("customer-search");
  await expect(search).toBeVisible();
  // 1) La ficha de un cliente recién registrado, con motivo (deja huella).
  client = await signUpClient();
  if (client) {
    const { email } = client;
    await search
      .getByRole("textbox", { name: "Nombre, correo, teléfono o cédula" })
      .fill(email);
    await search
      .getByRole("textbox", { name: /Para qué abres la ficha/ })
      .fill("Prueba e2e de la ficha");
    await search.getByRole("button", { name: "Buscar" }).click();
    const hit = page.getByTestId("customer-hits").locator("li", { hasText: email });
    await expect(hit).toBeVisible();
    await hit.getByRole("button", { name: "Abrir ficha" }).click();
    const record = page.getByTestId("customer-record");
    await expect(record).toBeVisible();
    await expect(record).toContainText(email);
    await record.getByRole("button", { name: "Cerrar ficha" }).click();
  }

  // 2) Un oficio de prueba: nadie tiene ese correo, el periodo es enero de 2020.
  const panel = page.getByTestId("authority-requests");
  await expect(panel.getByTestId("mfa-hint")).toHaveCount(0);
  await panel.getByRole("button", { name: "Registrar un oficio" }).click();
  const form = page.getByTestId("authority-form");
  const reference = `E2E-${Date.now()}`;
  await form.locator('input[name="authority"]').fill("Fiscalía (prueba e2e)");
  await form.locator('input[name="reference"]').fill(reference);
  await form.locator('input[name="legal_basis"]').fill("COIP art. 476 (prueba)");
  await form
    .locator('textarea[name="scope"]')
    .fill("Pedidos del titular en enero de 2020 (prueba)");
  await form.locator('textarea[name="subjects"]').fill("correo: e2e-nadie@ci.test");
  await form.locator('input[name="period_from"]').fill("2020-01-01");
  await form.locator('input[name="period_to"]').fill("2020-01-31");
  await form.getByRole("button", { name: "Guardar" }).click();
  const row = panel.getByTestId("authority-row").filter({ hasText: reference });
  await expect(row).toBeVisible({ timeout: 20_000 });
  await expect(row.getByTestId("request-status")).toHaveText("Registrado");

  // 3) Aprobar (aal2), exportar y comprobar la huella.
  await row
    .getByRole("textbox", { name: /Nota o motivo/ })
    .fill("Aprobado en la prueba e2e");
  await row.getByRole("button", { name: "Aprobar" }).click();
  await expect(row.getByTestId("request-status")).toHaveText("Aprobado", {
    timeout: 20_000,
  });
  await row.getByRole("button", { name: "Exportar lo pedido" }).click();
  const sha = row.getByTestId("export-sha256");
  await expect(sha).toHaveText(/^[0-9a-f]{64}$/, { timeout: 20_000 });
  await expect(row).toContainText("0 titulares hallados");

  // 4) La entrega con esa huella: el registro de comunicaciones.
  const deliver = row.getByTestId("deliver-form");
  await expect(deliver.getByTestId("deliver-sha256")).toHaveValue(/^[0-9a-f]{64}$/);
  await deliver.locator('input[name="recipient"]').fill("Fiscalía (prueba e2e)");
  await deliver.locator('select[name="channel"]').selectOption("correo");
  await deliver.getByRole("button", { name: "Registrar la entrega" }).click();
  await expect(row.getByTestId("request-status")).toHaveText("Entregado", {
    timeout: 20_000,
  });
  await expect(row.getByTestId("disclosures")).toContainText("Fiscalía (prueba e2e)");

  // 5) La bitácora tiene la aprobación y la exportación.
  await page.goto("/admin/gerencia?grupo=authority");
  await expect(
    page.getByTestId("audit-log").getByText("Exportó datos para una autoridad").first()
  ).toBeVisible();

  // 6) Se quita la app para dejar al admin como estaba.
  await page.goto("/admin/configuracion/seguridad");
  await page.getByRole("button", { name: "Quitar la app" }).click();
  await expect(page.getByRole("button", { name: "Registrar la app" })).toBeVisible({
    timeout: 20_000,
  });
  enrolledSecret = null;
});
