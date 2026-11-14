import { expect, test, type APIRequestContext } from "@playwright/test";
import {
  ADMIN_EMAIL,
  ADMIN_PASSWORD,
  HAS_ADMIN,
  loginAdmin,
  NO_ADMIN_REASON,
} from "./helpers";
import { undoList } from "./undo";

/**
 * Contabilidad (G16a): con el módulo encendido, el dueño pone la fecha de
 * inicio de los libros (si falta), arma un asiento manual (el editor dice en
 * vivo si no cuadra), lo aprueba (el dueño puede aprobar lo suyo) y lo ve en
 * el libro diario como «provisional» y en el balance de comprobación con las
 * sumas iguales. Solo en la CI (Supabase local): lo aprobado no se borra
 * (B14); el módulo vuelve a como estaba.
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";

async function adminRpc(request: APIRequestContext) {
  const r = await request.post(`${URL}/auth/v1/token?grant_type=password`, {
    headers: { apikey: KEY, "Content-Type": "application/json" },
    data: { email: ADMIN_EMAIL, password: ADMIN_PASSWORD },
  });
  const token = (await r.json()).access_token as string;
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

test("Contabilidad: un asiento manual cuadra, se aprueba y sale en el libro diario y el balance", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
  const admin = await adminRpc(request);
  const switches = (await admin("get_module_switches", {}))?.data ?? {};
  await admin("set_module_switch", { p_key: "module_contabilidad", p_enabled: true });
  const memo = `Aporte de prueba e2e ${Date.now()}`;
  undo.push(async () => {
    await admin("set_module_switch", {
      p_key: "module_contabilidad",
      p_enabled: switches.module_contabilidad === true,
    });
  });

  await loginAdmin(page);
  const overview = await admin("acct_overview", {});
  if (!overview?.settings?.start_date) {
    await page.goto("/admin/contabilidad/periodos");
    await page
      .getByLabel("Inicio de los libros")
      .fill(String(overview.today).slice(0, 7));
    await page.getByRole("button", { name: "Guardar", exact: true }).click();
    await expect(page.getByText("Ajustes guardados.")).toBeVisible();
  }

  // Solo lo visible: el streaming de React deja una copia oculta de cada bloque.
  const vis = (id: string) => page.locator(`[data-testid="${id}"]:visible`);
  await page.goto("/admin/contabilidad/asientos?nuevo=manual");
  const editor = vis("accounting-editor");
  await editor.getByLabel("Glosa").fill(memo);
  await editor.getByLabel("Cuenta (línea 1)").selectOption({ label: "1.1.01 Caja" });
  await editor.getByLabel("Debe").nth(0).fill("25");
  await editor
    .getByLabel("Cuenta (línea 2)")
    .selectOption({ label: "3.1 Capital o patrimonio del propietario" });
  await editor.getByLabel("Haber").nth(1).fill("24,99");
  await expect(editor.getByTestId("accounting-balance")).toContainText("diferencia");
  await editor.getByLabel("Haber").nth(1).fill("25");
  await expect(editor.getByTestId("accounting-balance")).toContainText("cuadra");
  await editor.getByRole("button", { name: "Guardar en borrador" }).click();

  const detail = vis("accounting-entry");
  await expect(detail.getByRole("heading", { name: memo })).toBeVisible();
  await detail.getByRole("button", { name: "Aprobar", exact: true }).click();
  await expect(page.getByText("Asiento aprobado.")).toBeVisible();

  await page.goto("/admin/contabilidad/libro-diario");
  const journal = vis("accounting-journal");
  await expect(journal.getByText(memo)).toBeVisible();
  await expect(journal.getByText(/provisional/).first()).toBeVisible();

  await page.goto("/admin/contabilidad/balance");
  await expect(vis("trial-check")).toHaveText(
    "Las sumas del debe y del haber son iguales."
  );

  // G16b: los estados cuadran, las conciliaciones del mes se ven y simular
  // un rango no escribe nada (el conteo de borradores no cambia).
  await page.goto("/admin/contabilidad/estados");
  await expect(vis("statements-check")).toContainText("Cuadra");
  await page.goto("/admin/contabilidad/conciliaciones");
  await expect(vis("reconciliation-sales")).toBeVisible();
  const before = (await admin("acct_overview", {}))?.drafts ?? [];
  await page.goto("/admin/contabilidad");
  // Solo el día de hoy: la base local puede traer meses de pedidos de prueba.
  await vis("accounting-generate")
    .getByLabel("Desde")
    .fill(String(overview.today).slice(0, 10));
  await vis("accounting-generate")
    .getByRole("button", { name: "Simular", exact: true })
    .click();
  await expect(vis("accounting-preview")).toBeVisible();
  const after = (await admin("acct_overview", {}))?.drafts ?? [];
  expect(after).toEqual(before);
});
