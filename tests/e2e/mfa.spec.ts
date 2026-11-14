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
  serviceRoleToken,
  settle,
  loginAs,
} from "./helpers";
import { secondsUntilNextCode, totpCode } from "./totp";

/**
 * MFA del admin (H09, docs/21): registra la app desde Configuración →
 * Seguridad, enciende la exigencia, vuelve a entrar con contraseña y código,
 * y lo deja todo como estaba. Solo en la CI (Supabase local con TOTP
 * habilitado en supabase/config.toml). Se limpia aunque falle a medias.
 *
 * Desde D56 (migración 20261029180000) apagar la exigencia pide la
 * reautenticación fuerte, con una app registrada hace más de 24 horas: la de
 * esta prueba tiene minutos. Por eso la prueba ve que el clic abre el cuadro
 * y apaga la exigencia con service_role (como el procedimiento de docs/08), y
 * la limpieza también; sin el secreto del Supabase local no corre, porque
 * dejaría la exigencia encendida para el resto de la suite.
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";
let enrolledSecret: string | null = null;
const NO_SERVICE_MFA_REASON =
  "Necesita el secreto del Supabase local (SUPABASE_JWT_SECRET): desde D56 la exigencia se apaga con service_role.";

/**
 * D56: apaga la exigencia con service_role (la app de la prueba es nueva y no
 * sirve para la reautenticación fuerte). true si la base la apagó.
 */
async function switchOffAsService(): Promise<boolean> {
  const service = serviceRoleToken();
  if (!service || !URL) return false;
  const res = await fetch(`${URL}/rest/v1/app_settings?key=eq.admin_mfa_required`, {
    method: "PATCH",
    headers: {
      apikey: KEY,
      Authorization: `Bearer ${service}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({ value: false }),
  });
  return res.ok;
}

/** Un código recién emitido: si al actual le queda poco, espera al siguiente. */
async function freshCode(secret: string): Promise<string> {
  if (secondsUntilNextCode() < 4) await new Promise((r) => setTimeout(r, 4500));
  return totpCode(secret);
}

/** Limpieza por API: apaga la exigencia (con service_role, D56) y quita los factores del admin. */
async function cleanupByApi() {
  // Primero, y aunque el admin no pueda entrar: si quedara encendida, el resto
  // de la suite caería.
  await switchOffAsService();
  const headers = { apikey: KEY, "Content-Type": "application/json" };
  const login = await fetch(`${URL}/auth/v1/token?grant_type=password`, {
    method: "POST",
    headers,
    body: JSON.stringify({ email: ADMIN_EMAIL, password: ADMIN_PASSWORD }),
  });
  const session = await login.json();
  let token: string = session.access_token;
  if (!token) return;
  const auth = () => ({ ...headers, Authorization: `Bearer ${token}` });
  // GoTrue lista los factores dentro del usuario (/auth/v1/user), no en /factors.
  const me = (await (await fetch(`${URL}/auth/v1/user`, { headers: auth() })).json()) as {
    factors?: { id: string; status: string }[];
  };
  const factors = me.factors ?? [];
  // Subir a aal2 con el secreto conocido (Supabase Auth lo pide para quitar una app verificada).
  const verified = Array.isArray(factors)
    ? factors.find((f) => f.status === "verified")
    : null;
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
  for (const f of Array.isArray(factors) ? factors : []) {
    await fetch(`${URL}/auth/v1/factors/${f.id}`, { method: "DELETE", headers: auth() });
  }
}

test.afterAll(async () => {
  if (HAS_ADMIN && URL && KEY && !IS_OWNER_ADMIN) await cleanupByApi();
});

async function enterCode(page: Page, secret: string) {
  await page.getByTestId("mfa-code").fill(await freshCode(secret));
  await page.getByRole("button", { name: "Verificar" }).click();
}

test("el admin registra su app, enciende la exigencia y vuelve a entrar con el código", async ({
  page,
  browser,
}) => {
  test.skip(!HAS_ADMIN || !URL || !KEY, NO_ADMIN_REASON);
  test.skip(IS_OWNER_ADMIN, OWNER_ADMIN_REASON);
  test.skip(!serviceRoleToken(), NO_SERVICE_MFA_REASON);

  // 1) Registro de la app desde Configuración → Seguridad.
  await loginAdmin(page);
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

  // 2) Se enciende la exigencia (la sesión ya está en aal2 tras verificar).
  // El interruptor es un input controlado que cambia cuando responde la RPC:
  // se hace clic y se espera el estado, en vez de check(), que lo exige al instante.
  await acceptConfirms(page);
  await page.getByTestId("mfa-required").click();
  await expect(page.getByTestId("mfa-required")).toBeChecked({ timeout: 20_000 });
  await expect(page.getByText("La exigencia de código quedó encendida")).toBeVisible({
    timeout: 20_000,
  });

  // 3) Otra sesión: contraseña → pantalla del código → panel.
  const context = await browser.newContext({ locale: "es-EC" });
  const second = await context.newPage();
  await loginAs(second, ADMIN_EMAIL ?? "", ADMIN_PASSWORD ?? "");
  await expect(second.getByTestId("mfa-code")).toBeVisible({ timeout: 20_000 });
  // Sin el código, la base niega al admin: la pantalla del panel no aparece.
  await expect(second.getByRole("link", { name: "Órdenes", exact: true })).toHaveCount(0);
  await enterCode(second, secret);
  await expect(second.getByRole("link", { name: "Órdenes", exact: true })).toBeVisible({
    timeout: 20_000,
  });
  await context.close();

  // 4) Apagar la exigencia pide la reautenticación fuerte (D56): el clic abre
  //    el cuadro de la contraseña, el código y el motivo, y la app de la prueba
  //    tiene minutos (la base pide más de 24 horas). Se cierra sin cambiar
  //    nada, se apaga con service_role y se quita la app, para dejar el admin
  //    como estaba.
  await page.getByTestId("mfa-required").click();
  const strong = page.getByRole("dialog");
  await expect(strong.getByText("Cambiar un ajuste sensible")).toBeVisible({
    timeout: 20_000,
  });
  await strong.getByRole("button", { name: "No, volver" }).click();
  await expect(page.getByTestId("mfa-required")).toBeChecked();
  expect(await switchOffAsService(), "apagar la exigencia con service_role").toBe(true);
  await page.reload();
  await settle(page);
  await expect(page.getByTestId("mfa-required")).not.toBeChecked({ timeout: 20_000 });
  await page.getByRole("button", { name: "Quitar la app" }).click();
  await expect(page.getByRole("button", { name: "Registrar la app" })).toBeVisible({
    timeout: 20_000,
  });
  enrolledSecret = null;
});
