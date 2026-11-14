import { expect, test } from "@playwright/test";
import {
  acceptConfirms,
  deleteTestRows,
  HAS_ADMIN,
  loginAdmin,
  NO_ADMIN_REASON,
  NO_SERVICE_REASON,
  ownerRpc,
  serviceGet,
  serviceRoleToken,
} from "./helpers";
import { undoList } from "./undo";

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

/**
 * Marketing I (H11, docs/21): las pestañas, los filtros que viven en la
 * dirección y Configuración → Operación. Los números exactos los prueba
 * `verify:schema` §9 con pedidos sembrados; aquí se comprueba la pantalla.
 * Solo en la CI (admin del Supabase local).
 */
test("Marketing → Platos lee los filtros de la dirección y los conserva al cambiar de pestaña", async ({
  page,
}) => {
  test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
  await loginAdmin(page);
  await page.goto(
    "/admin/marketing/platos?from=2026-09-01&to=2026-09-30&weekday=5&channel=local"
  );
  const form = page.getByTestId("marketing-filters");
  await expect(form.locator("#from")).toHaveValue("2026-09-01");
  await expect(form.locator("#weekday")).toHaveValue("5");
  await expect(form.locator("#channel")).toHaveValue("local");
  await expect(page.getByTestId("sales-table")).toBeVisible();
  await expect(page.getByTestId("csv-download").filter({ visible: true })).toBeVisible();

  // La pestaña Días y horas recibe los mismos filtros.
  await page.getByRole("link", { name: "Días y horas" }).click();
  await expect(page).toHaveURL(
    /dias-horas\?from=2026-09-01&to=2026-09-30&weekday=5&channel=local/
  );
  await expect(page.getByTestId("heatmap")).toBeVisible();

  // Un filtro inválido se ignora sin romper la página.
  await page.goto("/admin/marketing/platos?weekday=9&hour_from=abc");
  await expect(page.getByTestId("marketing-filters").locator("#weekday")).toHaveValue("");
  await expect(page.getByText(/error de nuestro lado/i)).toHaveCount(0);
});

test("Marketing → Resumen muestra la sugerencia de preparación y los hallazgos", async ({
  page,
}) => {
  test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
  await loginAdmin(page);
  await page.goto("/admin/marketing");
  await expect(page.getByTestId("prep-suggestion")).toBeVisible();
  await expect(page.getByTestId("patterns")).toBeVisible();
  await expect(page.getByTestId("top-items")).toBeVisible();
  // Sectores existe desde H20; su prueba completa está en marketing-sectores.spec.
  // Solo lo visible: el streaming deja una copia oculta de la página, como
  // en marketing-sectores.spec (docs/10).
  await page.goto("/admin/marketing/sectores");
  await expect(page.getByTestId("sectors-page").filter({ visible: true })).toBeVisible();
});

test("Marketing → Explorador arma la consulta desde la dirección, ignora lo que no está en la lista y guarda con nombre", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
  await loginAdmin(page);
  // Borrar una consulta guardada pregunta desde G02b; el cuadro se acepta solo.
  await acceptConfirms(page);
  // «persona» y una inyección no llegan a la base: la pantalla los descarta.
  await page.goto(
    "/admin/marketing/explorador?from=2026-09-01&to=2026-09-30&dims=persona,weekday,day;%20drop%20table%20orders&metrics=orders,units"
  );
  // Solo lo visible: bajo carga puede quedar una copia oculta del streaming (docs/10).
  await expect(
    page.getByTestId("explorer-table").filter({ visible: true })
  ).toBeVisible();
  await expect(
    page.getByTestId("explorer-chart").filter({ visible: true })
  ).toBeVisible();
  await expect(page.getByTestId("csv-download").filter({ visible: true })).toBeVisible();
  const dims = page.getByTestId("explorer-dimensions").filter({ visible: true });
  await expect(dims.locator('input[value="weekday"]')).toBeChecked();
  await expect(dims.locator('input[value="day"]')).not.toBeChecked();
  await expect(page.getByText(/error de nuestro lado/i)).toHaveCount(0);
  await expect(page.getByTestId("marketing-degraded")).toHaveCount(0);

  const name = `Prueba e2e ${Date.now()}`;
  await page.locator("#saved-name").fill(name);
  await page.getByRole("button", { name: "Guardar consulta" }).click();
  await expect(page.getByText("Consulta guardada.")).toBeVisible({ timeout: 20_000 });
  const saved = page.getByTestId("saved-queries").filter({ visible: true });
  await expect(saved.getByRole("link", { name })).toBeVisible();
  // R6b-2: una consulta no se borra; se archiva y se restaura.
  undo.push(async () => {
    await deleteTestRows(
      request,
      "mkt_saved_queries",
      `name=eq.${encodeURIComponent(name)}`
    );
  });

  await saved.getByRole("button", { name: `Archivar: ${name}` }).click();
  await expect(page.getByText("Consulta archivada.")).toBeVisible({ timeout: 20_000 });
  await expect(saved.getByRole("link", { name })).toHaveCount(0);
  const archived = saved.getByTestId("saved-queries-archived");
  await archived.locator("summary").click();
  await archived.getByRole("button", { name: `Restaurar: ${name}` }).click();
  await expect(page.getByText("Consulta restaurada.")).toBeVisible({ timeout: 20_000 });
  await expect(saved.getByRole("link", { name })).toBeVisible();
});

/** La ventana que guarda la prueba y una fuera de rango (va de 2 a 26). */
const PREP_WEEKS = 12;
const PREP_WEEKS_OUT = 99;

test("Configuración → Operación guarda la ventana de la sugerencia y la base rechaza fuera de rango", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
  test.skip(!serviceRoleToken(), NO_SERVICE_REASON);
  // Lote 6 (r4): la ventana vuelve a la que había aunque la prueba falle (o
  // sin fila, si no había): antes se devolvía en el cuerpo, al final.
  const rpc = await ownerRpc(request);
  const saved = async () =>
    (await serviceGet(request, "app_settings?key=eq.prep_window_weeks&select=value"))[0];
  const before = await saved();
  undo.push((r) =>
    before
      ? rpc("set_app_setting", { p_key: "prep_window_weeks", p_value: before.value })
      : deleteTestRows(r, "app_settings", "key=eq.prep_window_weeks")
  );
  await loginAdmin(page);
  await page.goto("/admin/configuracion/operacion");
  const weeks = page.locator("#prep_window_weeks");
  await expect(weeks).toBeVisible();
  const original = await weeks.inputValue();
  await weeks.fill(String(PREP_WEEKS));
  await page.getByRole("button", { name: "Guardar cambios" }).click();
  await expect(page.getByText("Operación guardada.")).toBeVisible({ timeout: 20_000 });
  await page.reload();
  await expect(page.locator("#prep_window_weeks")).toHaveValue(String(PREP_WEEKS));
  // Fuera de rango: el navegador avisa antes de llamar a la base. Se busca
  // el aviso (toast), no el texto de ayuda del campo, que dice lo mismo.
  await page.locator("#prep_window_weeks").fill(String(PREP_WEEKS_OUT));
  await page.getByRole("button", { name: "Guardar cambios" }).click();
  await expect(
    page.locator("[data-sonner-toast]").filter({ hasText: /entre 2 y 26/i })
  ).toBeVisible();
  // Y la base también: por la API, sin pasar por el navegador, responde con
  // su mensaje y no guarda nada (validate_app_setting).
  expect(
    await rpc("set_app_setting", { p_key: "prep_window_weeks", p_value: PREP_WEEKS_OUT })
  ).toEqual({
    ok: false,
    error: "invalid_input",
    message: "La ventana de la sugerencia de preparación va de 2 a 26 semanas.",
  });
  expect(Number((await saved())?.value)).toBe(PREP_WEEKS);
  await page.locator("#prep_window_weeks").fill(original);
  await page.getByRole("button", { name: "Guardar cambios" }).click();
  await expect(page.getByText("Operación guardada.")).toBeVisible({ timeout: 20_000 });
});
