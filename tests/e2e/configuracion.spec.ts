import { expect, test } from "@playwright/test";
import {
  HAS_ADMIN,
  keepBusinessProfile,
  loginAdmin,
  moduleIsOn,
  NO_ADMIN_REASON,
  ownerRpc,
} from "./helpers";
import { undoList } from "./undo";

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

/**
 * Configuración → Negocio (H07, docs/21): el dueño cambia un teléfono en el
 * panel y el pie de página de la web lo muestra. Solo en la CI (admin del
 * Supabase local); deja el dato como estaba (lote 6, r4: si la prueba falla
 * antes de devolverlo desde la pantalla, la ficha vuelve en afterEach).
 */
test("si el admin cambia el teléfono en Configuración, el footer lo muestra", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
  const restoreProfile = await keepBusinessProfile(request);
  undo.push(() => restoreProfile());
  await loginAdmin(page);
  await page.goto("/admin/configuracion");
  const phone = page.locator("#phone_0");
  await expect(phone).toBeVisible();
  const original = await phone.inputValue();
  const changed = `0999${String(Date.now()).slice(-6)}`;

  await phone.fill(changed);
  await page.getByRole("button", { name: "Guardar cambios" }).click();
  await expect(page.getByText("Datos del negocio guardados")).toBeVisible({
    timeout: 20_000,
  });

  await page.goto("/");
  await expect(page.locator("footer")).toContainText(changed);

  // Dejar el teléfono original.
  await page.goto("/admin/configuracion");
  await page.locator("#phone_0").fill(original);
  await page.getByRole("button", { name: "Guardar cambios" }).click();
  await expect(page.getByText("Datos del negocio guardados")).toBeVisible({
    timeout: 20_000,
  });
  await page.goto("/");
  await expect(page.locator("footer")).toContainText(original);
});

test("Configuración → Módulos enciende y apaga un módulo y la base lo refleja", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
  await loginAdmin(page);
  await page.goto("/admin/configuracion/modulos");
  const mapa = page.getByTestId("switch-module_mapa");
  await expect(mapa).toBeVisible();
  // La base local del dueño puede tenerlo encendido: se apaga antes y al
  // final queda como estaba (F-73); si la prueba falla a mitad, en afterEach.
  const wasOn = await moduleIsOn(request, "module_mapa");
  const rpc = await ownerRpc(request);
  undo.push(async (r) => {
    if ((await moduleIsOn(r, "module_mapa")) !== wasOn)
      await rpc("set_module_switch", { p_key: "module_mapa", p_enabled: wasOn });
  });
  if (wasOn) {
    await mapa.click();
    await expect(page.getByText("Mapa de entregas: apagado.")).toBeVisible({
      timeout: 20_000,
    });
  }
  await expect(mapa).not.toBeChecked();
  await mapa.click();
  await expect(page.getByText("Mapa de entregas: encendido.")).toBeVisible({
    timeout: 20_000,
  });
  await page.reload();
  await expect(page.getByTestId("switch-module_mapa")).toBeChecked();
  // La web lo lee sin sesión, solo los booleanos.
  const anon = await request.post(
    `${process.env.NEXT_PUBLIC_SUPABASE_URL}/rest/v1/rpc/get_module_switches`,
    {
      headers: {
        apikey: process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "",
        "Content-Type": "application/json",
      },
      data: {},
    }
  );
  expect((await anon.json()).data.module_mapa).toBe(true);
  await page.getByTestId("switch-module_mapa").click();
  await expect(page.getByText("Mapa de entregas: apagado.")).toBeVisible({
    timeout: 20_000,
  });
  if (wasOn) {
    await page.getByTestId("switch-module_mapa").click();
    await expect(page.getByText("Mapa de entregas: encendido.")).toBeVisible({
      timeout: 20_000,
    });
  }
});

test("Configuración → Datos y retención carga el estado y el formulario (sin error del panel)", async ({
  page,
}) => {
  test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
  await loginAdmin(page);
  await page.goto("/admin/configuracion/datos");
  // 2026-10-10: la página lanzaba «RETENTION_KEYS is not iterable» en producción
  // (constante importada desde un módulo "use client"); ninguna e2e la abría.
  await expect(page.getByText(/Última corrida de la conservación/)).toBeVisible();
  await expect(page.getByText(/error de nuestro lado/i)).toHaveCount(0);
  await expect(page.getByRole("button", { name: "Guardar cambios" })).toBeVisible();
});

test("Facturación ya existe (H25) y una sección desconocida da la 404 del panel", async ({
  page,
}) => {
  test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
  await loginAdmin(page);
  // Desde H25 todas las secciones de Configuración existen; Facturación carga.
  await page.goto("/admin/configuracion/facturacion");
  await expect(page.getByTestId("billing-page")).toBeVisible();
  await page.goto("/admin/configuracion/no-existe");
  await expect(page.getByRole("heading", { level: 1 })).toContainText(
    /no existe en el panel/i
  );
});

test("Operación muestra la compra sugerida y Configuración → IA ya no (D98, F-340)", async ({
  page,
}) => {
  test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
  await loginAdmin(page);
  // D98: los días de la compra sugerida se mudaron de Configuración → IA a
  // Configuración → Operación, con sus propios textos y su botón.
  await page.goto("/admin/configuracion/operacion");
  await expect(page.getByRole("heading", { name: "Compra sugerida" })).toBeVisible();
  await expect(page.locator("#purchase_lead_days")).toBeVisible();
  await expect(page.locator("#purchase_safety_days")).toBeVisible();
  await expect(page.locator("#purchase_lead_days")).not.toHaveValue("");
  await expect(
    page.getByRole("button", { name: "Guardar compra sugerida" })
  ).toBeVisible();
  await page.goto("/admin/configuracion/ia");
  await expect(page.getByTestId("ai-config-page")).toBeVisible();
  await expect(page.locator("#purchase_lead_days")).toHaveCount(0);
  await expect(page.locator("#purchase_safety_days")).toHaveCount(0);
  // Marketing → Compras lleva a Operación.
  await page.goto("/admin/marketing/compras");
  await expect(
    page.getByRole("link", { name: "Configuración → Operación" })
  ).toHaveAttribute("href", "/admin/configuracion/operacion");
});
