import { expect, test, type APIRequestContext } from "@playwright/test";
import {
  acceptConfirms,
  ADMIN_EMAIL,
  ADMIN_PASSWORD,
  HAS_ADMIN,
  loginAdmin,
  NO_ADMIN_REASON,
} from "./helpers";
import { undoList } from "./undo";

/**
 * Activos fijos (G15a): con el módulo encendido y el primer mes del sistema
 * puesto (el mes pasado), el dueño registra el POS del caso de libro (1.200
 * a 36 meses), ve la vista previa (33,33 y 33,00), su ficha con el
 * calendario, y cierra el mes pasado desde el Resumen (33,33 contable). Solo
 * en la CI (Supabase local): el módulo vuelve a como estaba.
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

/** El primer día del mes anterior a hoy (AAAA-MM-01). */
function previousMonth(today: string): string {
  const [y, m] = today.split("-").map(Number);
  const d = new Date(Date.UTC(y, m - 2, 1));
  return `${d.getUTCFullYear()}-${String(d.getUTCMonth() + 1).padStart(2, "0")}-01`;
}

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

test("Activos fijos: registrar el POS del caso de libro, ver su calendario y cerrar el mes pasado si está por cerrar", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
  const admin = await adminRpc(request);
  const switches = (await admin("get_module_switches", {}))?.data ?? {};
  await admin("set_module_switch", { p_key: "module_activos", p_enabled: true });
  const name = `POS e2e ${Date.now()}`;
  undo.push(async () => {
    await admin("set_module_switch", {
      p_key: "module_activos",
      p_enabled: switches.module_activos === true,
    });
  });

  await loginAdmin(page);
  // Cerrar el mes desde el Resumen pregunta desde G02b; el cuadro se acepta solo.
  await acceptConfirms(page);
  const overview = await admin("asset_overview", {});
  const start = previousMonth(String(overview.today));
  if (!overview?.settings?.start_period) {
    const saved = await admin("asset_settings_save", { p: { start_period: start } });
    expect(saved.ok).toBe(true);
  }
  // Solo lo visible: el streaming de React deja una copia oculta de cada bloque.
  const vis = (id: string) => page.locator(`[data-testid="${id}"]:visible`);

  await page.goto("/admin/activos/bienes?nuevo=1");
  const form = vis("asset-form");
  await form.getByLabel("Nombre").fill(name);
  await form.getByLabel("Categoría (clase fiscal y tope)").selectOption({ index: 0 });
  const options = await form
    .getByLabel("Categoría (clase fiscal y tope)")
    .locator("option")
    .allTextContents();
  const it = options.findIndex((o) => /cómputo/i.test(o));
  await form.getByLabel("Categoría (clase fiscal y tope)").selectOption({ index: it });
  await form.getByLabel("Disponible para uso desde").fill(start);
  await form.getByLabel("Costo (con instalación y transporte)").fill("1200");
  await form.getByLabel("Vida útil (meses)").fill("36");
  await expect(vis("asset-preview")).toContainText("33,33");
  await expect(vis("asset-preview")).toContainText("33,00");
  await form.getByRole("button", { name: "Guardar", exact: true }).click();

  const detail = vis("asset-detail");
  await expect(detail.getByRole("heading", { name })).toBeVisible();
  await expect(detail.getByText(/AF-\d{4}/).first()).toBeVisible();
  await expect(vis("asset-schedule")).toContainText("37 meses");

  // El cierre del mes pasado desde el Resumen (si todavía está por cerrar).
  const fresh = await admin("asset_overview", {});
  await page.goto("/admin/activos");
  await expect(vis("assets-summary")).toBeVisible();
  if (fresh.next_period === start && fresh.next_period_ready) {
    await vis("assets-close-month").click();
    // F-28: al cerrar, la página se refresca y, si el mes siguiente todavía no
    // termina, el botón y su recuadro de resultado desaparecen; el mes cerrado
    // pasa a «Últimos meses cerrados». Se espera ese enlace (el cierre puede
    // tardar más de 5 s con la base cargada).
    const monthPath = "/admin/activos/depreciacion?mes=" + start.slice(0, 7);
    await expect(page.locator(`a[href="${monthPath}"]:visible`)).toBeVisible({
      timeout: 20_000,
    });
    await page.goto(monthPath);
    await expect(vis("assets-period-lines")).toContainText(name);
  } else {
    // Lote 6 (r4): en una base que dura el mes pasado ya puede estar cerrado;
    // el informe lo dice en vez de dar por probado el cierre.
    test.info().annotations.push({
      type: "condicional",
      description: "El mes pasado ya estaba cerrado en Activos: no se probó el cierre.",
    });
  }
  await page.goto("/admin/activos/reportes");
  await expect(vis("assets-reports")).toBeVisible();
  await page.goto("/admin/activos/toma-fisica");
  await expect(vis("assets-count")).toBeVisible();
});
