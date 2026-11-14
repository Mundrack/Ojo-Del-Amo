import { expect, test, type APIRequestContext } from "@playwright/test";
import {
  ADMIN_EMAIL,
  ADMIN_PASSWORD,
  deleteTestRows,
  HAS_ADMIN,
  loginAdmin,
  NO_ADMIN_REASON,
} from "./helpers";

/**
 * Fuentes oficiales (H24, docs/16 §5): con un canal de YouTube vigilado, el
 * dueño pulsa «Recolectar ahora» en Marketing → Competencia; en la pila
 * local (sin clave) corre el recolector simulado, la corrida queda anotada
 * y las publicaciones aparecen en el tablero. Solo en la CI (Supabase local
 * con `supabase functions serve`); borra la cuenta al final (y, en cascada,
 * sus publicaciones) y las corridas que anotó (D113).
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";
const STAMP = Date.now();
const NAME = `Fuente e2e ${STAMP}`;
const DAY_MS = 86_400_000;
const ECUADOR_UTC_OFFSET_H = 5;
const WINDOW_DAYS = 8;
let token = "";
let competitorId = "";

/** Hoy en Quito, como AAAA-MM-DD. */
function todayEcuador(): string {
  return new Date(Date.now() - ECUADOR_UTC_OFFSET_H * 3_600_000)
    .toISOString()
    .slice(0, 10);
}
const shift = (key: string, days: number) =>
  new Date(Date.parse(`${key}T00:00:00Z`) + days * DAY_MS).toISOString().slice(0, 10);

async function seed(request: APIRequestContext) {
  const login = await request.post(`${URL}/auth/v1/token?grant_type=password`, {
    headers: { apikey: KEY, "Content-Type": "application/json" },
    data: { email: ADMIN_EMAIL, password: ADMIN_PASSWORD },
  });
  token = (await login.json()).access_token ?? "";
  const res = await request.post(`${URL}/rest/v1/competitors`, {
    headers: {
      apikey: KEY,
      Authorization: `Bearer ${token}`,
      "Content-Type": "application/json",
      Prefer: "return=representation",
    },
    data: { name: NAME, platform: "youtube", handle: `e2e-${STAMP}` },
  });
  competitorId = (await res.json())[0]?.id ?? "";
  expect(competitorId).not.toBe("");
}

test.describe("fuentes oficiales", () => {
  test.beforeAll(async ({ request }) => {
    test.skip(!HAS_ADMIN || !URL || !KEY, NO_ADMIN_REASON);
    await seed(request);
  });
  test.afterAll(async ({ request }) => {
    // R6b-2: por la API una cuenta no se borra (se archiva); se limpia con service_role.
    if (competitorId)
      await deleteTestRows(request, "competitors", `id=eq.${competitorId}`);
    // D113 (B13): también las corridas de YouTube que anotó la prueba; en la
    // base del dueño quedaban «1 cuentas, 2 publicaciones» sin ninguna cuenta.
    await deleteTestRows(
      request,
      "source_runs",
      `platform=eq.youtube&started_at=gte.${new Date(STAMP).toISOString()}`
    );
  });

  test("recolecta (simulado en local), anota la corrida y llena el tablero", async ({
    page,
  }) => {
    test.setTimeout(120_000);
    await loginAdmin(page);
    await page.goto("/admin/marketing/competencia");
    await expect(page.getByTestId("sources-panel")).toBeVisible();
    await page.getByTestId("collect-sources").click();
    await expect(page.getByText(/YouTube: \(simulado\)/)).toBeVisible({
      timeout: 60_000,
    });
    const youtube = page.getByTestId("sources-runs").locator('[data-platform="youtube"]');
    await expect(youtube).toContainText("recolectado", { timeout: 20_000 });
    await expect(youtube).toContainText("(simulado)");

    const today = todayEcuador();
    await page.goto(
      `/admin/marketing/competencia?from=${shift(today, -WINDOW_DAYS)}&to=${today}`
    );
    const rows = page.getByTestId("board-row").filter({ hasText: NAME });
    await expect(rows.first()).toBeVisible();
    await expect(rows).toHaveCount(2);
  });
});
