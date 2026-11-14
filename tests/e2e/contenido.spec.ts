import { expect, test } from "@playwright/test";
import {
  ADMIN_EMAIL,
  ADMIN_PASSWORD,
  HAS_ADMIN,
  loginAdmin,
  NO_ADMIN_REASON,
} from "./helpers";

/**
 * Marketing → Contenido (H23a): con una semana sembrada por `ai_save_week`
 * (lo que guarda el lote), el equipo ve el resumen, aprueba una propuesta,
 * descarta otra con motivo y marca una compra como comprada. Solo en la CI
 * (Supabase local).
 *
 * La semana de prueba es siempre la misma y guardarla otra vez no cambia el
 * estado de su compra: en una base que dura (npm run ci:local) la corrida
 * anterior ya la dejó «Comprada», así que primero se deshace. En la CI la
 * base es nueva y ese paso no ocurre.
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";
const WEEK = "2025-01-06";

test("el equipo decide sobre las propuestas y las compras de la semana", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  const stamp = Date.now();
  const login = await request.post(`${URL}/auth/v1/token?grant_type=password`, {
    headers: { apikey: KEY, "Content-Type": "application/json" },
    data: { email: ADMIN_EMAIL, password: ADMIN_PASSWORD },
  });
  const token = (await login.json()).access_token as string;
  const headers = {
    apikey: KEY,
    Authorization: `Bearer ${token}`,
    "Content-Type": "application/json",
  };
  const item = (
    await (
      await request.get(`${URL}/rest/v1/inventory_items?select=id&limit=1`, { headers })
    ).json()
  )[0];
  const saved = await (
    await request.post(`${URL}/rest/v1/rpc/ai_save_week`, {
      headers,
      data: {
        p: {
          week_start: WEEK,
          summary_3_lines: "Línea uno con 12 comentarios\nLínea dos\nLínea tres",
          proposals: [
            {
              title: `Video del rack e2e ${stamp}`,
              effort: "bajo",
              rubric_score: 80,
              why: "porque sí",
            },
            { title: `Carrusel e2e ${stamp}`, effort: "medio", rubric_score: 60 },
          ],
          purchases: [
            {
              inventory_item_id: item.id,
              suggested_qty: 2,
              coverage_days: 3,
              reason: "Comprar 2.\nPorque.\nNota.",
            },
          ],
        },
      },
    })
  ).json();
  expect(saved.ok).toBe(true);

  await loginAdmin(page);
  await page.goto(`/admin/marketing/contenido?semana=${WEEK}`);
  // Solo lo visible: mientras llega el streaming, React puede tener una copia
  // oculta de la página y el modo estricto encuentra dos (revisión de 2.3).
  const onScreen = (testId: string) => page.locator(`[data-testid="${testId}"]:visible`);
  await expect(onScreen("weekly-brief")).toContainText("Línea uno con 12 comentarios");

  const rack = onScreen("proposal-card").filter({
    hasText: `Video del rack e2e ${stamp}`,
  });
  await expect(rack).toContainText("Recomendada");
  await rack.getByRole("button", { name: "Aprobar" }).click();
  await expect(page.getByText("Propuesta aprobada")).toBeVisible();
  await expect(rack.getByTestId("proposal-status")).toHaveText("Aprobada");

  const carousel = onScreen("proposal-card").filter({ hasText: `Carrusel e2e ${stamp}` });
  await carousel.getByRole("button", { name: "Descartar" }).click();
  await carousel.getByTestId("decline-reason").fill("No va con la marca");
  await carousel.getByRole("button", { name: "Descartar" }).click();
  await expect(carousel).toContainText("Motivo del descarte: No va con la marca");

  const purchases = onScreen("purchase-list");
  const undo = purchases.getByRole("button", { name: "Deshacer" });
  if ((await undo.count()) > 0) {
    await undo.first().click();
    await expect(page.getByText("Vuelve a estar sugerida")).toBeVisible();
  }
  await purchases.getByRole("button", { name: "Comprada" }).first().click();
  await expect(page.getByText("Marcada como comprada")).toBeVisible();
  // D109: la semana se lee como fecha («06 ene 2025»); el ISO sigue en el enlace.
  await expect(
    onScreen("content-history").locator(`a[href$="semana=${WEEK}"]`)
  ).toBeVisible();
});
