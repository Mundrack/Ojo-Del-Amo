import { expect, test } from "@playwright/test";
import {
  HAS_ADMIN,
  loginAdmin,
  NO_ADMIN_REASON,
  serviceRoleToken,
  settle,
} from "./helpers";
import { expectFits } from "./overflow";

/**
 * Configuración → IA (B8.5, docs/16 §11): las dos claves (Anthropic y
 * Google), los topes con el mensaje de la base (0,51 en las imágenes no
 * entra), el gasto en seis montos con los últimos frenos, la pestaña cómoda
 * a 390 px y el aviso en Integraciones de dónde quedaron las claves. El tope
 * mensual en 0 desde esta pestaña lo prueba `contenido-semana.spec.ts`. El
 * tope de las imágenes vuelve a 0,50 al final, aunque la prueba falle: con
 * service_role, porque desde B9.1 (S15) subir un tope pide la app del dueño.
 */
test.describe("Configuración → IA", () => {
  test.beforeEach(() => test.skip(!HAS_ADMIN, NO_ADMIN_REASON));
  test.afterAll(async ({ request }) => {
    const service = serviceRoleToken();
    const url = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
    if (!HAS_ADMIN || !service || !url) return;
    const restored = await request.patch(
      `${url}/rest/v1/app_settings?key=eq.ai_image_weekly_budget_usd`,
      {
        headers: {
          apikey: process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "",
          Authorization: `Bearer ${service}`,
          "Content-Type": "application/json",
        },
        data: { value: 0.5 },
      }
    );
    expect(restored.ok(), "no se pudo dejar el tope de las imágenes como estaba").toBe(
      true
    );
  });

  test("las claves, los topes con el mensaje de la base y el gasto en seis montos", async ({
    page,
  }) => {
    await loginAdmin(page);
    await page.goto("/admin/configuracion/ia");
    await settle(page);
    await expect(page.getByTestId("integration-anthropic")).toBeVisible();
    await expect(page.getByTestId("integration-google")).toBeVisible();
    for (const line of [
      "claude_week",
      "claude_month",
      "translation",
      "images",
      "video",
      "total",
    ])
      await expect(page.getByTestId(`ai-spend-${line}`)).toBeVisible();
    await expect(page.getByTestId("ai-stops")).toBeVisible();

    const field = page.locator("#ai_image_weekly_budget_usd");
    const form = page.locator("form", { has: field });
    await field.fill("0.51");
    await form.getByRole("button", { name: "Guardar" }).click();
    await expect(
      page.getByText("El tope semanal de las imágenes con IA va de 0 a 0,50 dólares.")
    ).toBeVisible();
    await field.fill("0.25");
    await form.getByRole("button", { name: "Guardar" }).click();
    await expect(page.getByText("Configuración guardada")).toBeVisible();
    await page.reload();
    await settle(page);
    await expect(page.locator("#ai_image_weekly_budget_usd")).toHaveValue("0.25");
    await expect(page.locator("#ai_video_mode")).toHaveValue("copiar_prompt");

    // B9.1 (S15, Q-B8.4): bajar el tope no esperó; subirlo abre el cuadro de
    // la contraseña, el código de la app y el motivo, y sin él no cambia.
    await page.locator("#ai_image_weekly_budget_usd").fill("0.3");
    await page
      .locator("form", { has: page.locator("#ai_image_weekly_budget_usd") })
      .getByRole("button", { name: "Guardar" })
      .click();
    const strong = page.getByRole("dialog");
    await expect(strong.getByText("Cambiar un ajuste sensible")).toBeVisible();
    await strong.getByRole("button", { name: "No, volver" }).click();
    await page.reload();
    await settle(page);
    await expect(page.locator("#ai_image_weekly_budget_usd")).toHaveValue("0.25");
  });

  test("en el celular (390 px) nada se sale de su caja", async ({ page }) => {
    await page.setViewportSize({ width: 390, height: 844 });
    await loginAdmin(page);
    await page.goto("/admin/configuracion/ia");
    await settle(page);
    await expect(page.getByTestId("ai-spend")).toBeVisible();
    await expectFits(page, "Configuración → IA a 390 px", "body *");
  });

  test("Integraciones dice dónde quedaron las claves de la IA", async ({ page }) => {
    await loginAdmin(page);
    await page.goto("/admin/configuracion/integraciones");
    await settle(page);
    await expect(page.getByTestId("integration-anthropic")).toHaveCount(0);
    await page.getByTestId("ai-keys-moved").getByRole("link").click();
    await expect(page).toHaveURL(/\/admin\/configuracion\/ia$/);
  });
});
