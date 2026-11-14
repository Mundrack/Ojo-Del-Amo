import { readFileSync } from "node:fs";
import { expect, test } from "@playwright/test";
import {
  acceptNotice,
  deleteTestAccount,
  HAS_ADMIN,
  NO_ADMIN_REASON,
  session,
} from "./helpers";
import { undoList } from "./undo";

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

/**
 * Registro real desde el formulario (hallazgo pruebas-8, docs/26): el signup
 * con metadatos dispara `handle_new_user`, la cuenta entra directo (en el
 * Supabase local no se confirma el correo), «Mi cuenta» muestra la versión de
 * la política aceptada y la barrera del panel manda al cliente a la portada
 * (pruebas-9). Lote 6 (r4): al final la persona elimina su cuenta desde «Mi
 * cuenta» (supresión, LOPDP), vuelve a la portada y la cuenta ya no entra;
 * antes la e2e solo miraba que el botón estuviera. Solo en la CI: crea una
 * cuenta en el Supabase local y, si la prueba falla antes, la borra al
 * terminar.
 */
test("una persona se registra, ve su cuenta con el consentimiento y no entra al panel", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
  const email = `e2e-${Date.now()}@ci.test`;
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
  await acceptNotice(page);
  await page.getByPlaceholder(/María Pérez/).fill("Prueba e2e cuenta");
  await page.getByPlaceholder("tu@correo.com").fill(email);
  await page.getByPlaceholder(/Mínimo \d+ caracteres/).fill(password);
  await page.getByTestId("consent-checkbox").check();
  await page.getByRole("button", { name: "Crear cuenta" }).click();

  // Sin confirmación de correo, el registro inicia sesión y lleva a pedir.
  await expect(page).toHaveURL(/\/pedido$/, { timeout: 20_000 });

  // Mi cuenta: el perfil existe (handle_new_user) con la versión aceptada y
  // ofrece los derechos LOPDP de acceso y supresión.
  await page.goto("/mis-pedidos");
  await expect(
    page.getByText(/Aceptaste la política de privacidad/).first()
  ).toBeVisible();
  await expect(page.getByText("Descargar mis datos").first()).toBeVisible();
  await expect(page.getByText("Eliminar mi cuenta").first()).toBeVisible();

  // Rectificación (H31b): cambia su nombre y la base lo guarda.
  await page.getByLabel("Nombre completo").fill("Prueba e2e cuenta editada");
  await page.getByRole("button", { name: "Guardar cambios" }).click();
  await expect(page.getByText("Datos actualizados")).toBeVisible();

  // Acceso y portabilidad: el archivo trae su cuenta con el correo.
  const [download] = await Promise.all([
    page.waitForEvent("download"),
    page.getByRole("button", { name: "Descargar", exact: true }).click(),
  ]);
  const exported = readFileSync((await download.path()) ?? "", "utf8");
  expect(exported).toContain(email);
  expect(exported).toContain("Prueba e2e cuenta editada");

  // Una sesión sin rol admin no ve ni el cascarón del panel.
  await page.goto("/admin");
  await expect(page).toHaveURL(/\/$/);
  await expect(page.getByRole("button", { name: /ingresar al panel/i })).toHaveCount(0);

  // Supresión: «Eliminar cuenta» pide confirmar, borra la cuenta y lleva a la
  // portada; con esa contraseña ya no se entra.
  await page.goto("/mis-pedidos");
  page.once("dialog", (dialog) => void dialog.accept());
  await page.getByRole("button", { name: "Eliminar cuenta", exact: true }).click();
  await expect(
    page.getByText("Cuenta eliminada. Gracias por habernos visitado.")
  ).toBeVisible({
    timeout: 20_000,
  });
  await expect(page).toHaveURL(/\/$/);
  expect(await session(request, email, password)).toBeUndefined();
});
