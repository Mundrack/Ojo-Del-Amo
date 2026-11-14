import { expect, test } from "@playwright/test";
import { acceptConfirms, HAS_ADMIN, loginAdmin, NO_ADMIN_REASON } from "./helpers";

/**
 * Configuración → Integraciones: el dueño configura su correo propio
 * (SMTP; en la CI es Mailpit por el puerto 1025), ve «Conectada» sin que la
 * clave vuelva a la página, la prueba otra vez y la quita. Solo en la CI
 * (Supabase local con la Edge Function integrations).
 */
const SECRET = "clave-e2e-smtp-123";

test("el dueño guarda su correo de salida, ve la conexión y lo quita", async ({
  page,
}) => {
  test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
  await acceptConfirms(page);
  await loginAdmin(page);
  await page.goto("/admin/configuracion/integraciones");
  // Solo la visible: mientras llega el streaming, React puede tener la copia oculta.
  const card = page.locator('[data-testid="integration-email"]:visible');
  await card.getByRole("radio", { name: "Mi correo (Gmail u otro)" }).click();
  await card.getByLabel("Correo remitente").fill("e2e@ci.test");
  await card.getByLabel("Contraseña de aplicación").fill(SECRET);
  await card.getByLabel("Servidor (Gmail: smtp.gmail.com)").fill("inbucket");
  await card.getByLabel("Puerto (465)").fill("1025");
  await card.getByRole("button", { name: /Guardar clave|Reemplazar clave/ }).click();
  await expect(card.getByTestId("integration-connection")).toContainText("Conectada", {
    // La primera llamada descarga las dependencias de la función (arranque en frío).
    timeout: 60_000,
  });
  await expect(card.getByTestId("integration-status")).toContainText("e2e@ci.test");
  expect(await page.content()).not.toContain(SECRET);

  await card.getByRole("button", { name: "Probar conexión" }).click();
  await expect(card.getByTestId("integration-connection")).toContainText("Conectada");
  await card.getByRole("button", { name: "Quitar" }).click();
  await expect(card.getByTestId("integration-status")).toContainText(
    "Sin clave cargada."
  );
});
