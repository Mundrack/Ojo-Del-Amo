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
 * Marketing II (H19): con el programa de clientes frecuentes encendido,
 * Marketing → Clientes muestra el análisis por persona con los filtros de
 * las otras pestañas (y los conserva en la dirección), el Explorador ofrece
 * la dimensión «Persona» y, apagado, la pestaña solo registra y busca. Los
 * números los prueba `verify:schema`. Solo en la CI (Supabase local).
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

test("Marketing → Clientes: el análisis por persona aparece con el programa encendido y lee los filtros", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
  const admin = await adminRpc(request);
  const switches = (await admin("get_module_switches", {}))?.data ?? {};
  await admin("set_module_switch", { p_key: "module_clientes", p_enabled: true });
  // Lote 6 (r4): se devuelve también en afterEach, aunque la prueba se pase
  // de tiempo; aquí, antes de mirar la pestaña apagada.
  const restore = () =>
    admin("set_module_switch", {
      p_key: "module_clientes",
      p_enabled: switches.module_clientes === true,
    });
  undo.push(restore);

  await loginAdmin(page);
  const vis = (id: string) => page.locator(`[data-testid="${id}"]:visible`);
  await page.goto("/admin/marketing/clientes?from=2026-09-01&to=2026-09-30&weekday=5");
  await expect(vis("customers-analysis")).toBeVisible();
  await expect(vis("customers-table")).toBeVisible();
  await expect(vis("top-buyers")).toBeVisible();
  await expect(vis("regularity-list")).toBeVisible();
  await expect(page.getByTestId("marketing-filters").locator("#weekday")).toHaveValue(
    "5"
  );
  await expect(page.getByTestId("loyalty-disabled")).toHaveCount(0);

  await page.goto("/admin/marketing/explorador");
  await expect(
    vis("explorer-dimensions").getByLabel("Persona (con consentimiento)")
  ).toBeVisible();

  await restore();
  // Apagado: la pestaña solo registra y busca.
  if (switches.module_clientes !== true) {
    await page.goto("/admin/marketing/clientes");
    await expect(
      page.getByTestId("loyalty-disabled").filter({ visible: true })
    ).toBeVisible();
    await expect(page.getByTestId("customers-analysis")).toHaveCount(0);
  }
});
