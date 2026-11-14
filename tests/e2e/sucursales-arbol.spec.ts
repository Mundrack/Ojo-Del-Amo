import { expect, test, type APIRequestContext, type Page } from "@playwright/test";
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
 * El tablero del árbol de la cadena (G02b): con `module_sucursales` encendido
 * por RPC (y restaurado al final) se crean dos niveles por las ventanas, se
 * mueve uno con «Mover» + «Soltar arriba de todo» (el camino del celular y
 * del teclado), se vuelve a colgar desde «Editar nivel → Cuelga de», se
 * comprueba el bloqueo del ciclo, se borran los dos con el cuadro y la
 * bitácora los nombra. El arrastre con el ratón va en una prueba aparte.
 * Solo en la CI (Supabase local); lo que quede se borra en `test.afterEach`
 * (`undo.ts`).
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";

/** El bloque (`li`) del nivel con ese nombre, a partir de su botón de nombre. */
function block(page: Page, name: string) {
  return page
    .getByRole("button", { name, exact: true })
    .locator("xpath=ancestor::li[@data-testid='org-unit'][1]");
}

/** Crea un nivel por la ventana: arriba de todo o con el «+» del bloque `under`. */
async function createUnit(page: Page, name: string, under?: string) {
  if (under) {
    await block(page, under)
      .getByRole("button", { name: `Agregar nivel debajo de ${under}` })
      .click();
  } else {
    await page
      .getByTestId("org-tree")
      .getByRole("button", { name: "Agregar nivel", exact: true })
      .click();
  }
  const dialog = page.getByRole("dialog");
  await dialog.getByRole("textbox", { name: /Nombre del nivel/ }).fill(name);
  await dialog.getByRole("button", { name: "Guardar" }).click();
  await expect(block(page, name)).toBeVisible();
}

/** Enciende el módulo y devuelve cómo restaurarlo. */
async function enableBranchesModule(request: APIRequestContext) {
  const token = await session(request, ADMIN_EMAIL ?? "", ADMIN_PASSWORD ?? "");
  const admin = rpcAs(request, token);
  const before =
    (await admin("get_module_switches", {}))?.data?.module_sucursales === true;
  await admin("set_module_switch", { p_key: "module_sucursales", p_enabled: true });
  return {
    token,
    restore: () =>
      admin("set_module_switch", { p_key: "module_sucursales", p_enabled: before }),
  };
}

/** Borra por RPC los niveles de prueba que hayan quedado (los de abajo primero). */
async function cleanupUnits(request: APIRequestContext, token: string, stamp: string) {
  const r = await request.get(
    `${URL}/rest/v1/org_units?select=id,path&name=like.E2E*${stamp}`,
    { headers: { apikey: KEY, Authorization: `Bearer ${token}` } }
  );
  const rows = (await r.json()) as { id: string; path: string }[];
  if (!Array.isArray(rows)) return;
  const admin = rpcAs(request, token);
  for (const u of rows.sort((a, b) => b.path.length - a.path.length)) {
    await admin("delete_org_unit", { p_id: u.id });
  }
}

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

test("el tablero del árbol: crear, mover tocando, colgar y borrar niveles", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  const stamp = String(Date.now());
  const country = `E2E País ${stamp}`;
  const city = `E2E Ciudad ${stamp}`;
  const { token, restore } = await enableBranchesModule(request);
  undo.push(async () => {
    await cleanupUnits(request, token, stamp);
    await restore();
  });

  await loginAdmin(page);
  await page.goto("/admin/gerencia/sucursales");
  const board = page.getByTestId("org-tree");
  const dialog = page.getByRole("dialog");
  const confirm = page.getByTestId("confirm-dialog");

  await createUnit(page, country);
  await createUnit(page, city, country);
  await expect(
    block(page, country).getByTestId("org-unit").filter({ hasText: city })
  ).toBeVisible();

  // Mover tocando: «Mover» + la ficha «Soltar arriba de todo» + el cuadro.
  await board.getByRole("button", { name: `Mover ${city}` }).click();
  await board.getByTestId("org-top-level").click();
  await expect(confirm).toBeVisible();
  await page.getByTestId("confirm-ok").click();
  await expect(block(page, city).locator("xpath=..")).toHaveAttribute(
    "data-testid",
    "org-roots"
  );

  // El segundo camino: «Editar nivel → Cuelga de».
  await page.getByRole("button", { name: city, exact: true }).click();
  await expect(dialog.getByRole("heading", { name: "Editar nivel" })).toBeVisible();
  await dialog
    .getByRole("combobox", { name: "Cuelga de" })
    .selectOption({ label: country });
  await dialog.getByRole("button", { name: "Guardar" }).click();
  await expect(
    block(page, country).getByTestId("org-unit").filter({ hasText: city })
  ).toBeVisible();

  // Un nivel no puede quedar debajo de sí mismo: el destino va deshabilitado.
  await board.getByRole("button", { name: `Mover ${country}` }).click();
  await expect(board.getByRole("button", { name: `Soltar en ${city}` })).toBeDisabled();
  await page.keyboard.press("Escape");
  await expect(board.getByRole("button", { name: `Soltar en ${city}` })).toHaveCount(0);

  // Borrar los dos desde la ventana, con el cuadro (la ciudad primero).
  for (const name of [city, country]) {
    await page.getByRole("button", { name, exact: true }).click();
    await dialog.getByTestId("unit-delete").click();
    await expect(confirm).toBeVisible();
    await page.getByTestId("confirm-ok").click();
    await expect(page.getByRole("button", { name, exact: true })).toHaveCount(0);
  }

  await page.goto("/admin/gerencia?grupo=branch");
  const log = page.getByTestId("audit-log");
  await expect(log.getByText("Movió un nivel del árbol").first()).toBeVisible();
  await expect(log.getByText("Borró un nivel del árbol").first()).toBeVisible();
  await expect(log.getByText(city).first()).toBeVisible();
});

test("arrastrar un nivel con el ratón hasta «arriba de todo» pregunta y lo mueve", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  const stamp = String(Date.now());
  const country = `E2E País ${stamp}`;
  const city = `E2E Ciudad ${stamp}`;
  const { token, restore } = await enableBranchesModule(request);
  undo.push(async () => {
    await cleanupUnits(request, token, stamp);
    await restore();
  });

  await loginAdmin(page);
  await page.goto("/admin/gerencia/sucursales");
  await createUnit(page, country);
  await createUnit(page, city, country);

  // Arrastre HTML5 en Chromium: el primer movimiento inicia el arrastre (y
  // aparece la ficha), los dos siguientes entran en ella y el drop pregunta.
  const handle = block(page, city).locator("svg").first();
  await handle.hover();
  await page.mouse.down();
  const box = await handle.boundingBox();
  if (box)
    await page.mouse.move(box.x + box.width + 20, box.y + box.height, { steps: 5 });
  const top = page.getByTestId("org-top-level");
  await expect(top).toBeVisible();
  await top.hover();
  await top.hover();
  await page.mouse.up();
  await expect(page.getByTestId("confirm-dialog")).toBeVisible();
  await page.getByTestId("confirm-ok").click();
  await expect(block(page, city).locator("xpath=..")).toHaveAttribute(
    "data-testid",
    "org-roots"
  );
});
