import { expect, test, type APIRequestContext } from "@playwright/test";
import {
  acceptNotice,
  ADMIN_EMAIL,
  ADMIN_PASSWORD,
  deleteTestAccount,
  HAS_ADMIN,
  loginAdmin,
  NO_ADMIN_REASON,
  session,
  loginAs,
} from "./helpers";
import { undoList } from "./undo";

/**
 * Login único y bitácora (G01): una sola pantalla para todos; el servidor
 * manda al personal al panel y al cliente de vuelta a la web. La web sigue
 * el tema del sistema si nadie eligió uno (DR7). La bitácora muestra lo que
 * hizo el admin.
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";

async function adminRpc(request: APIRequestContext) {
  const login = await request.post(`${URL}/auth/v1/token?grant_type=password`, {
    headers: { apikey: KEY, "Content-Type": "application/json" },
    data: { email: ADMIN_EMAIL, password: ADMIN_PASSWORD },
  });
  const token = (await login.json()).access_token as string;
  return async (fn: string, data: object) =>
    (
      await request.post(`${URL}/rest/v1/rpc/${fn}`, {
        headers: {
          apikey: KEY,
          Authorization: `Bearer ${token}`,
          "Content-Type": "application/json",
        },
        data,
      })
    ).json();
}

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

test.describe("con el sistema en modo oscuro", () => {
  test.use({ colorScheme: "dark" });
  test("sin tema guardado, la web se ve oscura (DR7)", async ({ page }) => {
    await page.goto("/");
    await expect(page.locator("html")).toHaveAttribute("data-theme", "dark");
  });
});

test("el admin entra por el login de todos y llega al panel aunque viniera de la web", async ({
  page,
}) => {
  test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
  await loginAs(page, ADMIN_EMAIL ?? "", ADMIN_PASSWORD ?? "", {
    next: "/pedido",
    landing: /\/admin$/,
  });
});

test("el cliente se queda en la web, aunque pida el panel", async ({
  page,
  browser,
  request,
}) => {
  // Cuenta propia: la suite de la base borra al cliente de prueba al terminar
  // (prueba de delete_my_account), y la CI corre esa suite antes que las e2e.
  test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
  const email = `e2e-login-${Date.now()}@ci.test`;
  const password = "Prueba-e2e-2026!";
  undo.push(async () => {
    // B13 (F-331, lote 2b): la cuenta de prueba no queda en una base que dura;
    // la borra la API de administración de Auth con la clave local.
    await deleteTestAccount(
      request,
      await session(request, email, password).catch(() => null)
    );
  });

  await page.goto("/registro");
  const notice = page.getByTestId("welcome-notice");
  if (await notice.isVisible().catch(() => false)) await acceptNotice(page);
  await page.getByPlaceholder(/María Pérez/).fill("Prueba login único");
  await page.getByPlaceholder("tu@correo.com").fill(email);
  await page.getByPlaceholder(/Mínimo \d+ caracteres/).fill(password);
  await page.getByTestId("consent-checkbox").check();
  await page.getByRole("button", { name: "Crear cuenta" }).click();
  await expect(page).toHaveURL(/\/pedido/, { timeout: 20_000 });

  // Otra sesión: entra pidiendo el panel y se queda en la web.
  const context = await browser.newContext({ locale: "es-EC" });
  const fresh = await context.newPage();
  await loginAs(fresh, email, password, {
    landing: /127\.0\.0\.1:\d+\/$|localhost:\d+\/$/,
  });
  await context.close();
});

test("la bitácora muestra quién encendió y apagó un módulo", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  const rpc = await adminRpc(request);
  const switches = await rpc("get_module_switches", {});
  const before = switches?.data?.module_mapa === true;
  await rpc("set_module_switch", { p_key: "module_mapa", p_enabled: !before });
  await rpc("set_module_switch", { p_key: "module_mapa", p_enabled: before });
  await loginAdmin(page);
  await page.goto("/admin/gerencia");
  const log = page.getByTestId("audit-log");
  await expect(log.getByText("Encendió o apagó un módulo").first()).toBeVisible();
  // D110 (docs/09): «Sobre qué» nombra el módulo como Configuración → Módulos
  // («Mapa de entregas»), no con su clave interna `module_mapa`.
  await expect(log.getByRole("cell", { name: "Mapa de entregas" }).first()).toBeVisible();
  await expect(log.getByText("module_mapa")).toHaveCount(0);
  // La celda de la tabla (el mismo correo también está en el filtro, oculto).
  await expect(log.getByRole("cell", { name: ADMIN_EMAIL ?? "" }).first()).toBeVisible();
});
