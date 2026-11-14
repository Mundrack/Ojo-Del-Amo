import { expect, test } from "@playwright/test";
import {
  acceptNotice,
  HAS_ADMIN,
  loginAdmin,
  NO_ADMIN_REASON,
  rpcAs,
  session,
} from "./helpers";
import { undoList } from "./undo";

/**
 * Cerrar sesión siempre a la vista (fase 2, pedido del dueño: con todas sus
 * secciones, el administrador no encontraba el botón porque el menú no se
 * desplazaba). En una laptop y en un celular el botón se ve sin desplazar la
 * página; en la web pública, «Salir» está junto al tema y al idioma. Solo en
 * la CI (Supabase local); la cuenta de cliente que crea se borra al final.
 */
const LAPTOP = { width: 1366, height: 768 };
const PHONE = { width: 390, height: 844 };
const PASSWORD = "Prueba-e2e-2026!";

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

test("panel en laptop: «Cerrar sesión» se ve sin desplazar y saca del panel", async ({
  page,
}) => {
  test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
  await page.setViewportSize(LAPTOP);
  await loginAdmin(page);
  // El menú lateral de escritorio es el primer <aside> de la página.
  const logout = page
    .locator("aside")
    .first()
    .getByRole("button", { name: "Cerrar sesión" });
  await expect(logout).toBeInViewport();
  await logout.click();
  await expect(page).toHaveURL(/\/login/, { timeout: 20_000 });
  // La sesión se cerró: volver al panel pide entrar otra vez.
  await page.goto("/admin");
  await expect(page).toHaveURL(/\/login/, { timeout: 20_000 });
});

test("panel en celular: «Salir» está en la barra de arriba y el menú deja ver el pie", async ({
  page,
}) => {
  test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
  await page.setViewportSize(PHONE);
  await loginAdmin(page);
  // El botón redondo junto al idioma y al tema.
  await expect(
    page.getByRole("button", { name: "Cerrar sesión" }).first()
  ).toBeInViewport();
  // En el menú lateral, el pie con «Cerrar sesión» queda a la vista: la lista
  // de secciones se desplaza sola. Desde la revisión de 2.1 el cajón es una
  // ventana (`ui/Dialog`) con nombre, no un <aside>.
  await page.getByRole("button", { name: "Abrir menú" }).click();
  await expect(
    page
      .getByRole("dialog", { name: "Administración" })
      .getByRole("button", { name: "Cerrar sesión" })
  ).toBeInViewport();
});

test("web pública: con sesión, «Salir» está junto al tema y cierra la sesión", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
  await page.setViewportSize(LAPTOP);
  const email = `e2e-salir-${Date.now()}@ci.test`;
  await page.goto("/registro");
  await acceptNotice(page);
  await page.getByPlaceholder(/María Pérez/).fill("Prueba e2e salir");
  await page.getByPlaceholder("tu@correo.com").fill(email);
  await page.getByPlaceholder(/Mínimo \d+ caracteres/).fill(PASSWORD);
  await page.getByTestId("consent-checkbox").check();
  await page.getByRole("button", { name: "Crear cuenta" }).click();
  await expect(page).toHaveURL(/\/pedido$/, { timeout: 20_000 });
  undo.push(async () => {
    // La cuenta de prueba se borra sola (como en verify:schema §8b).
    const token = await session(request, email, PASSWORD);
    if (token) await rpcAs(request, token)("delete_my_account", {});
  });

  const salir = page.getByRole("button", { name: "Salir" });
  await expect(salir).toBeVisible({ timeout: 20_000 });
  await salir.click();
  await expect(page).toHaveURL(/\/$/, { timeout: 20_000 });
  await expect(page.getByRole("button", { name: "Salir" })).toHaveCount(0);
});
