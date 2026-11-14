import { expect, test, type APIRequestContext } from "@playwright/test";
import {
  ADMIN_EMAIL,
  ADMIN_PASSWORD,
  HAS_ADMIN,
  loginAdmin,
  NO_ADMIN_REASON,
  rpcAs,
  session,
} from "./helpers";
import { undoList } from "./undo";

/**
 * Gerencia → Sucursales (G02 y G02b): la sucursal principal con sus dos
 * cajas, la guarda de la única caja activa (mensaje de la base), una caja que
 * se crea, se renombra y se borra desde su ventana pasando por el cuadro de
 * confirmación, un permiso que vence pronto (aviso) y su borrado con el
 * cuadro, y la bitácora que lo registra con nombres. Solo en la CI (Supabase
 * local). Aquí el cuadro se acepta con clics explícitos (se comprueba que
 * aparece), así que no se registra `acceptConfirms`. Lo que quede a medias
 * se limpia por RPC en `test.afterEach` (`undo.ts`; ver `cleanup`).
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";
/** Prefijos de lo que crea esta prueba (la caja puede quedar renombrada «… b»). */
const E2E_REGISTER_PREFIX = "E2E caja";
const E2E_PERMIT_PREFIX = "E2E-";
/** La caja «pos» que el backfill de G02 da a la sucursal principal. */
const MAIN_REGISTER = "Caja principal";

/** Filas de una tabla leídas como el admin (RLS de G02: solo lectura por la API). */
async function rows<T>(
  request: APIRequestContext,
  token: string,
  query: string
): Promise<T[]> {
  const r = await request.get(`${URL}/rest/v1/${query}`, {
    headers: { apikey: KEY, Authorization: `Bearer ${token}` },
  });
  const body: unknown = await r.json();
  return Array.isArray(body) ? (body as T[]) : [];
}

/**
 * Deja la Matriz como la encontró la prueba. Con `retries: 1` en la CI, una
 * «E2E caja» activa que sobreviva a una corrida fallida anula la guarda de la
 * única caja activa en el reintento (y la principal sí se desactivaría).
 * Primero se reactiva la principal y después se borran las cajas de prueba,
 * para que ese borrado pase la misma guarda; al final, el permiso E2E si quedó.
 */
async function cleanup(request: APIRequestContext) {
  const token = await session(request, ADMIN_EMAIL ?? "", ADMIN_PASSWORD ?? "");
  const admin = rpcAs(request, token);
  const [main] = await rows<{ id: string }>(
    request,
    token,
    "branches?select=id&is_default=is.true"
  );
  if (main) {
    const [principal] = await rows<{ id: string; name: string; active: boolean }>(
      request,
      token,
      `cash_registers?select=id,name,active&branch_id=eq.${main.id}&kind=eq.pos` +
        `&name=eq.${encodeURIComponent(MAIN_REGISTER)}`
    );
    if (principal && !principal.active) {
      await admin("save_cash_register", {
        p: { id: principal.id, name: principal.name, active: true },
      });
    }
  }
  const registers = await rows<{ id: string }>(
    request,
    token,
    `cash_registers?select=id&name=like.${encodeURIComponent(`${E2E_REGISTER_PREFIX}*`)}`
  );
  for (const r of registers) await admin("delete_cash_register", { p_id: r.id });
  const permits = await rows<{ id: string }>(
    request,
    token,
    `branch_permits?select=id&number=like.${encodeURIComponent(`${E2E_PERMIT_PREFIX}*`)}`
  );
  for (const p of permits) await admin("delete_branch_permit", { p_id: p.id });
}

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

test("la Matriz con sus cajas, un permiso por vencer y la bitácora", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  undo.push(async () => {
    await cleanup(request);
  });

  await loginAdmin(page);
  await page.goto("/admin/gerencia/sucursales");
  const card = page.getByTestId("branch-card").first();
  await expect(card).toContainText("Matriz");
  const mainRegister = card.getByRole("button", {
    name: `${MAIN_REGISTER} · en el local`,
  });
  await expect(mainRegister).toBeVisible();
  await expect(card.getByRole("button", { name: "Web · web" })).toBeDisabled();
  const dialog = page.getByRole("dialog");
  const confirm = page.getByTestId("confirm-dialog");

  // La única caja activa de la Matriz no se desactiva: la base lo dice.
  await mainRegister.click();
  await dialog.getByRole("button", { name: "Desactivar" }).click();
  await expect(confirm).toBeVisible();
  await page.getByTestId("confirm-ok").click();
  await expect(page.getByText(/única caja activa/)).toBeVisible();
  await page.keyboard.press("Escape");
  await expect(dialog).toBeHidden();

  // Una caja nueva: se crea, se renombra y se borra desde su ventana.
  const registerName = `${E2E_REGISTER_PREFIX} ${Date.now()}`;
  const renamed = `${registerName} b`;
  await card.getByRole("textbox", { name: "Nombre de la caja nueva" }).fill(registerName);
  await card.getByRole("button", { name: "Agregar caja" }).click();
  const chip = card.getByTestId("register-chip").filter({ hasText: registerName });
  await expect(chip).toBeVisible();
  await chip.getByRole("button").click();
  await dialog.getByRole("textbox", { name: "Nombre" }).fill(renamed);
  await dialog.getByRole("button", { name: "Guardar" }).click();
  const renamedChip = card.getByTestId("register-chip").filter({ hasText: renamed });
  await expect(renamedChip).toBeVisible();
  await renamedChip.getByRole("button").click();
  await dialog.getByTestId("register-delete").click();
  await expect(confirm).toBeVisible();
  await page.getByTestId("confirm-ok").click();
  await expect(
    card.getByTestId("register-chip").filter({ hasText: registerName })
  ).toHaveCount(0);

  const permits = page.getByTestId("branch-permits");
  // A 10 días de HOY EN ECUADOR (UTC-5, sin horario de verano): entre las 19:00
  // y la medianoche de Quito, la fecha UTC ya es la del día siguiente.
  const ECUADOR_OFFSET_MS = 5 * 3_600_000;
  const soon = new Date(Date.now() - ECUADOR_OFFSET_MS + 10 * 86_400_000)
    .toISOString()
    .slice(0, 10);
  const number = `${E2E_PERMIT_PREFIX}${Date.now()}`;
  await permits.getByRole("textbox", { name: "Número (opcional)" }).fill(number);
  await permits.locator('input[name="expires_on"]').fill(soon);
  await permits.getByRole("button", { name: "Agregar permiso" }).click();
  const row = permits.locator("li", { hasText: number });
  await expect(row.getByTestId("permit-state")).toContainText(
    /vence el .* \(en 10 días\)/
  );
  await row.getByRole("button", { name: "Borrar permiso" }).click();
  await expect(confirm).toBeVisible();
  await page.getByTestId("confirm-ok").click();
  await expect(permits.locator("li", { hasText: number })).toHaveCount(0);

  await page.goto("/admin/gerencia?grupo=branch");
  const log = page.getByTestId("audit-log");
  await expect(log.getByText("Borró una caja").first()).toBeVisible();
  await expect(log.getByText(renamed).first()).toBeVisible();
  await expect(log.getByText("en Matriz").first()).toBeVisible();
  await expect(log.getByText("Borró un permiso de funcionamiento").first()).toBeVisible();
});
