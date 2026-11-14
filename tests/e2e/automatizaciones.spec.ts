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
 * Configuración → Automatizaciones (fila 2.5 del plan de la fase 2): la lista
 * agrupada en hora de Quito, que una legal no tenga «Pausar», que las de
 * fuera de la base no tengan botones, que el cuadro pida motivo, contraseña
 * y código, y el camino real de la reautenticación con una app recién
 * registrada (como gerencia-clientes.spec): un código malo no toca la sesión
 * del panel (REAUTH-01: la reautenticación va en un cliente aparte) y el
 * código bueno llega a la base, que pide una app con más de 24 horas (SA-1),
 * así que la hora no cambia. El cambio real con la app del dueño lo prueba
 * scripts/sql/verificar-automatizaciones.sql §5 (por la API no se fabrica una
 * app de más de 24 horas). La app se quita en el mismo cuerpo; el afterAll
 * solo actúa si la prueba cayó antes. Solo en la CI (Supabase local con TOTP).
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";
/** Una tarea de marketing: se puede pausar y cambiar de hora sin tocar nada legal. */
const JOB = "zone-stats-daily";
/** Segundos de un código TOTP (RFC 6238). */
const TOTP_STEP_S = 30;
/** Un código con menos de esto por delante se espera al siguiente. */
const MIN_CODE_LEFT_S = 4;
/** El afterAll espera un código nuevo (hasta 30 s) y habla con Auth: tiempo propio. */
const CLEANUP_TIMEOUT_MS = 90_000;
/** Dígitos y módulo de un código TOTP. */
const TOTP_MODULO = 1_000_000;
let enrolledSecret: string | null = null;
let lastCode: string | null = null;

test.describe.configure({ mode: "serial" });

/** Un código que todavía no se usó: Supabase no acepta dos veces el mismo. */
async function freshCode(secret: string): Promise<string> {
  const deadline = Date.now() + (TOTP_STEP_S + 2) * 1000;
  while (Date.now() < deadline) {
    if (secondsUntilNextCode() >= MIN_CODE_LEFT_S && totpCode(secret) !== lastCode) break;
    await new Promise((r) => setTimeout(r, 1000));
  }
  lastCode = totpCode(secret);
  return lastCode;
}

/** Un código que no es el de ahora (ni, en la práctica, el de la ventana de al lado). */
function wrongCode(secret: string): string {
  const half = TOTP_MODULO / 2;
  return String((Number(totpCode(secret)) + half) % TOTP_MODULO).padStart(6, "0");
}

const headers = { apikey: KEY, "Content-Type": "application/json" };

/** Sesión del admin por la API (solo contraseña, aal1). */
async function adminToken(): Promise<string | null> {
  const login = await fetch(`${URL}/auth/v1/token?grant_type=password`, {
    method: "POST",
    headers,
    body: JSON.stringify({ email: ADMIN_EMAIL, password: ADMIN_PASSWORD }),
  });
  return ((await login.json()) as { access_token?: string }).access_token ?? null;
}

/** La sesión del admin subida a aal2 con un código de ahora; lanza si no sube (sin aal2 no se quita la app). */
async function adminStrongToken(secret: string): Promise<string> {
  const token = await adminToken();
  if (!token) throw new Error("limpieza: no se pudo entrar como admin");
  const auth = { ...headers, Authorization: `Bearer ${token}` };
  const me = (await (await fetch(`${URL}/auth/v1/user`, { headers: auth })).json()) as {
    factors?: { id: string; status: string }[];
  };
  const verified = (me.factors ?? []).find((f) => f.status === "verified");
  if (!verified) return token;
  const challenge = (await (
    await fetch(`${URL}/auth/v1/factors/${verified.id}/challenge`, {
      method: "POST",
      headers: auth,
    })
  ).json()) as { id: string };
  const upgraded = (await (
    await fetch(`${URL}/auth/v1/factors/${verified.id}/verify`, {
      method: "POST",
      headers: auth,
      body: JSON.stringify({ challenge_id: challenge.id, code: await freshCode(secret) }),
    })
  ).json()) as { access_token?: string };
  if (!upgraded.access_token) throw new Error("limpieza: la sesión no subió a aal2");
  return upgraded.access_token;
}

async function rpc(name: string, args: object, token: string) {
  const res = await fetch(`${URL}/rest/v1/rpc/${name}`, {
    method: "POST",
    headers: { ...headers, Authorization: `Bearer ${token}` },
    body: JSON.stringify(args),
  });
  return (await res.json()) as {
    ok?: boolean;
    error?: string;
    data?: { jobname: string; schedule: string; active: boolean }[];
  };
}

/** La tarea de prueba tal como está en pg_cron (horario en UTC y si está activa). */
async function currentJob(token: string) {
  return (await rpc("list_automations", {}, token)).data?.find((r) => r.jobname === JOB);
}

/** Solo si la prueba cayó con la app registrada: la quita por la API (necesita aal2). */
test.afterAll(async () => {
  test.setTimeout(CLEANUP_TIMEOUT_MS);
  const secret = enrolledSecret;
  if (!HAS_ADMIN || !URL || !KEY || !secret) return;
  const auth = { ...headers, Authorization: `Bearer ${await adminStrongToken(secret)}` };
  const me = (await (await fetch(`${URL}/auth/v1/user`, { headers: auth })).json()) as {
    factors?: { id: string }[];
  };
  for (const f of me.factors ?? []) {
    const res = await fetch(`${URL}/auth/v1/factors/${f.id}`, {
      method: "DELETE",
      headers: auth,
    });
    if (!res.ok)
      throw new Error(`limpieza: no se quitó la app ${f.id} (HTTP ${res.status})`);
  }
  enrolledSecret = null;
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

test("la lista: grupos en hora de Quito, legales sin «Pausar» y las de fuera de la base sin botones", async ({
  page,
}) => {
  test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
  await loginAdmin(page);
  await page.goto("/admin/configuracion/automatizaciones");
  await expect(page.getByTestId("automations-page")).toBeVisible();
  await expect(page.getByRole("link", { name: "Automatizaciones" })).toHaveAttribute(
    "aria-current",
    "page"
  );
  for (const group of ["legal", "negocio", "marketing"]) {
    await expect(page.getByTestId(`automations-group-${group}`)).toBeVisible();
  }
  // 4.2 suma «Pedidos sin pagar vencidos» (unpaid-expiry, negocio) y B7.1,
  // «Traducción de la carta con IA» (translation-dispatch, negocio); después
  // refund-expiry (F-35), cron-history-weekly (B9.1) y
  // reservations-closeout-daily (B11.5), del negocio, y payphone-reverse
  // (F-140), legal: devuelve dinero y no se pausa. D64 (docs/09, F-274) suma
  // contact-retention-daily, legal: el contacto vencido cada día.
  await expect(page.getByTestId("automation-row")).toHaveCount(21);

  const legal = page.getByTestId("automations-group-legal");
  await expect(legal.getByTestId("automation-row")).toHaveCount(10);
  await expect(legal.getByRole("button", { name: /^Pausar/ })).toHaveCount(0);
  const retention = page.locator('[data-jobname="retention-monthly"]');
  await expect(retention.getByTestId("automation-when")).toHaveText(
    "El día 1 de cada mes a las 03:00"
  );
  const contact = page.locator('[data-jobname="contact-retention-daily"]');
  await expect(contact.getByTestId("automation-when")).toHaveText(
    "Todos los días a las 03:15"
  );
  await expect(retention.getByRole("button", { name: /^Cambiar hora/ })).toBeVisible();
  const sri = page.locator('[data-jobname="sri-dispatch"]');
  // Desde 3.1 el envío al SRI va en el acto al cobrar; el reloj queda de respaldo cada minuto.
  await expect(sri.getByTestId("automation-when")).toHaveText("Cada minuto");
  await expect(sri.getByRole("button")).toHaveCount(0);

  const zone = page.locator(`[data-jobname="${JOB}"]`);
  await expect(zone.getByRole("button", { name: /^Pausar/ })).toBeVisible();
  await expect(zone.getByRole("button", { name: /^Cambiar hora/ })).toBeVisible();

  const external = page.getByTestId("automations-external");
  await expect(external.getByTestId("external-automation")).toHaveCount(3);
  await expect(external.getByRole("button")).toHaveCount(0);
});

test("el cuadro pide motivo, contraseña y código antes de pausar", async ({ page }) => {
  test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
  await loginAdmin(page);
  await page.goto("/admin/configuracion/automatizaciones");
  const zone = page.locator(`[data-jobname="${JOB}"]`);
  await zone.getByRole("button", { name: /^Pausar/ }).click();
  const dialog = page.getByRole("dialog");
  await expect(dialog).toBeVisible();
  await expect(dialog.getByLabel("Motivo", { exact: true })).toBeVisible();
  await expect(dialog.getByLabel("Tu contraseña", { exact: true })).toBeVisible();
  await expect(
    dialog.getByLabel("Código de tu app autenticadora", { exact: true })
  ).toBeVisible();
  const form = dialog.getByTestId("strong-auth-form");
  await expect(form).not.toHaveAttribute("data-factor", "checking");
  // Sin la app registrada lo dice, enlaza a Seguridad y no deja confirmar.
  if ((await form.getAttribute("data-factor")) === "missing") {
    await expect(dialog.getByTestId("strong-auth-no-factor")).toBeVisible();
    await expect(dialog.getByTestId("strong-auth-submit")).toBeDisabled();
  }
  await dialog.getByRole("button", { name: "No, volver" }).click();
  await expect(dialog).toBeHidden();
  await expect(zone.getByTestId("automation-status")).toHaveText("Activa");
});

test("con una app recién registrada: el código malo no toca la sesión del panel y la base no cambia la hora (24 horas)", async ({
  page,
}) => {
  test.skip(!HAS_ADMIN || !URL || !KEY, NO_ADMIN_REASON);
  test.skip(IS_OWNER_ADMIN, OWNER_ADMIN_REASON);
  test.setTimeout(150_000);
  await acceptConfirms(page);
  const reader = await adminToken();
  expect(reader, "sesión del admin por la API").toBeTruthy();
  const before = await currentJob(reader ?? "");
  expect(before, "la tarea de prueba existe en pg_cron").toBeTruthy();
  // 05:07 de Quito (10:07 UTC); si justo es esa, 05:08.
  const time = before?.schedule === "7 10 * * *" ? "05:08" : "05:07";

  await loginAdmin(page);
  await enrollMfa(page);
  const secret = enrolledSecret ?? "";
  await page.goto("/admin/configuracion/automatizaciones");
  const zone = page.locator(`[data-jobname="${JOB}"]`);
  await zone.getByRole("button", { name: /^Cambiar hora/ }).click();
  const dialog = page.getByRole("dialog");
  // El cuadro ya avisa que la app es nueva, pero deja intentar: la base decide.
  await expect(dialog.getByTestId("strong-auth-form")).toHaveAttribute(
    "data-factor",
    "too_new"
  );
  await expect(dialog.getByTestId("strong-auth-factor-too-new")).toContainText(
    "24 horas"
  );
  await dialog.getByLabel("Hora (Quito)").fill(time);
  await expect(dialog).toContainText(`Quedará: Todos los días a las ${time}`);
  await dialog.getByLabel("Motivo", { exact: true }).fill("Prueba e2e de la hora");
  await dialog.getByLabel("Tu contraseña", { exact: true }).fill(ADMIN_PASSWORD ?? "");
  const codeField = dialog.getByLabel("Código de tu app autenticadora", { exact: true });

  // 1) Código malo (REAUTH-01): falla en el cliente aparte y el panel sigue en aal2.
  await codeField.fill(wrongCode(secret));
  await dialog.getByTestId("strong-auth-submit").click();
  await expect(dialog.getByTestId("strong-auth-error")).toContainText(
    "El código no es correcto",
    { timeout: 20_000 }
  );

  // 2) Código bueno: llega a la base con la sesión aparte, que pide una app de más de 24 horas (SA-1).
  await codeField.fill(await freshCode(secret));
  await dialog.getByTestId("strong-auth-submit").click();
  await expect(dialog.getByTestId("strong-auth-error")).toContainText("24 horas", {
    timeout: 20_000,
  });
  await dialog.getByRole("button", { name: "No, volver" }).click();
  await expect(dialog).toBeHidden();
  expect((await currentJob(reader ?? ""))?.schedule, "la hora no cambió").toBe(
    before?.schedule
  );

  // La sesión del panel quedó como estaba: recargar no vuelve a pedir el código.
  await page.reload();
  await expect(page.getByTestId("automations-page")).toBeVisible();

  // Se quita la app para dejar al admin como estaba.
  await page.goto("/admin/configuracion/seguridad");
  await page.getByRole("button", { name: "Quitar la app" }).click();
  await expect(page.getByRole("button", { name: "Registrar la app" })).toBeVisible({
    timeout: 20_000,
  });
  enrolledSecret = null;
});
