import { expect, test, type APIRequestContext } from "@playwright/test";
import { PRIVACY_VERSION } from "@/lib/legal";
import {
  acceptConfirms,
  deleteTestAccount,
  HAS_ADMIN,
  loginAdmin,
  NO_ADMIN_REASON,
  settle,
  loginAs,
} from "./helpers";
import { undoList } from "./undo";

/**
 * Roles y permisos (G03): el dueño crea un rol propio y le asigna a una
 * cuenta el rol «Empleado». Ese empleado entra al panel, ve solo Órdenes (sin
 * «Nueva orden» ni Finanzas en el menú) y recibe «sin permiso» si entra a
 * Finanzas por la URL. Acceso en vivo (G03b): sin recargar, cuando el dueño le
 * da «Contabilidad» aparece en su menú (con Finanzas y el inventario, sin sus
 * botones de cambio: DR34), y cuando se lo quita estando adentro vuelve a
 * Órdenes. Solo en la CI (Supabase local); la cuenta se borra al terminar.
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";

async function signUp(request: APIRequestContext, email: string, password: string) {
  const res = await request.post(`${URL}/auth/v1/signup`, {
    headers: { apikey: KEY, "Content-Type": "application/json" },
    data: {
      email,
      password,
      data: { full_name: "Prueba e2e personal", consent_version: PRIVACY_VERSION },
    },
  });
  return (await res.json()).access_token as string;
}

/** F-155: el personal no borra su cuenta; la borra service_role. */
async function deleteAccount(request: APIRequestContext, token: string) {
  await deleteTestAccount(request, token);
}

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

test("el dueño asigna «Empleado» y esa persona ve solo Órdenes", async ({
  page,
  browser,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  const email = `e2e-personal-${Date.now()}@ci.test`;
  const password = "Prueba-e2e-2026!";
  const token = await signUp(request, email, password);
  expect(token).toBeTruthy();
  await acceptConfirms(page);

  undo.push(async () => {
    await deleteAccount(request, token);
  });

  await loginAdmin(page);
  await page.goto("/admin/gerencia/roles");

  // Un rol propio, con «crear nueva opción» (R30), que después se borra.
  const roleName = `E2E Barra ${Date.now()}`;
  const roles = page.getByTestId("roles-list");
  await roles.getByRole("button", { name: "Nuevo rol" }).click();
  const editor = roles.getByTestId("role-editor");
  await editor.getByRole("textbox", { name: "Nombre del rol" }).fill(roleName);
  await editor.getByLabel("Ver pedidos").check();
  await editor.getByRole("button", { name: "Guardar rol" }).click();
  await expect(roles.locator(`[data-role="${roleName}"]`)).toContainText("Ver pedidos");
  await roles.getByRole("button", { name: `Eliminar el rol ${roleName}` }).click();
  await expect(roles.locator(`[data-role="${roleName}"]`)).toHaveCount(0);

  const assign = page.getByTestId("assign-role");
  await assign.getByRole("textbox", { name: "Correo de la cuenta" }).fill(email);
  await assign.getByRole("combobox", { name: "Rol", exact: true }).selectOption({
    label: "Empleado",
  });
  await assign.getByRole("button", { name: "Asignar rol" }).click();
  await expect(page.locator(`[data-assignment="${email}"]`)).toContainText("Empleado");

  // El empleado, en otra sesión.
  const context = await browser.newContext({ locale: "es-EC" });
  const staff = await context.newPage();
  await loginAs(staff, email, password, { landing: /\/admin\/ordenes$/ });
  const menu = staff.locator("aside").first();
  await expect(menu.getByRole("link", { name: "Órdenes" })).toBeVisible();
  await expect(menu.getByRole("link", { name: "Finanzas" })).toHaveCount(0);
  await expect(staff.getByRole("button", { name: "Nueva orden" })).toHaveCount(0);

  await staff.goto("/admin/finanzas");
  // Solo el visible: mientras llega el streaming, React puede tener la copia oculta.
  await expect(staff.locator('[data-testid="no-permission"]:visible')).toBeVisible();

  // G03b: el dueño le da «Contabilidad» y el menú del empleado la muestra
  // sin recargar; se la quita estando adentro y vuelve a Órdenes.
  await staff.goto("/admin/ordenes");
  await expect(menu.getByRole("link", { name: "Contabilidad" })).toHaveCount(0);
  await assign.getByRole("textbox", { name: "Correo de la cuenta" }).fill(email);
  await assign.getByRole("combobox", { name: "Rol", exact: true }).selectOption({
    label: "Contabilidad",
  });
  await assign.getByRole("button", { name: "Asignar rol" }).click();
  const accountingRow = page.locator(`[data-assignment="${email}"]`, {
    hasText: "Contabilidad",
  });
  await expect(accountingRow).toBeVisible();
  await expect(menu.getByRole("link", { name: "Contabilidad" })).toBeVisible({
    timeout: 15_000,
  });
  // DR34: Contabilidad también ve Finanzas y el inventario (sin los
  // botones que lo cambian); Configuración sigue siendo del dueño. El
  // cambio de permisos refresca la pantalla: se espera a que termine antes
  // de navegar, y cada página puede tardar como los demás pasos en vivo.
  await expect(menu.getByRole("link", { name: "Finanzas" })).toBeVisible();
  await expect(menu.getByRole("link", { name: "Configuración" })).toHaveCount(0);
  await settle(staff);
  await menu.getByRole("link", { name: "Inventario" }).click();
  await expect(staff).toHaveURL(/\/admin\/inventario$/, { timeout: 15_000 });
  await settle(staff);
  await expect(
    staff.getByRole("heading", { level: 1, name: "Inventario" })
  ).toBeVisible();
  // D110: el botón pasó de «Nuevo item» a «Nuevo insumo».
  await expect(staff.getByRole("button", { name: "Nuevo insumo" })).toHaveCount(0);
  await expect(staff.getByRole("button", { name: "Objetivos y recetas" })).toHaveCount(0);
  await menu.getByRole("link", { name: "Finanzas" }).click();
  await expect(staff).toHaveURL(/\/admin\/finanzas$/, { timeout: 15_000 });
  await settle(staff);
  await expect(staff.locator('[data-testid="no-permission"]:visible')).toHaveCount(0);
  await menu.getByRole("link", { name: "Contabilidad" }).click();
  await expect(staff).toHaveURL(/\/admin\/contabilidad$/);
  await accountingRow.getByRole("button", { name: `Quitar el rol a ${email}` }).click();
  await expect(accountingRow).toHaveCount(0);
  await expect(staff).toHaveURL(/\/admin\/ordenes$/, { timeout: 15_000 });
  await expect(menu.getByRole("link", { name: "Contabilidad" })).toHaveCount(0);
  await expect(menu.getByRole("link", { name: "Finanzas" })).toHaveCount(0);
  await context.close();

  // La bitácora registra la asignación.
  await page.goto("/admin/gerencia?grupo=staff");
  await expect(
    page.getByTestId("audit-log").getByText("Asignó un rol").first()
  ).toBeVisible();
});
