import { expect, test } from "@playwright/test";
import {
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
 * Configuración → Avisos (6.8): el dueño elige el tono de un estado del
 * seguimiento y apaga la voz; al volver, la pantalla los conserva. Lote 6
 * (r4): si el dueño ya tenía sus avisos, la prueba parte de los de fábrica y
 * al terminar le devuelve los suyos (antes los borraba); si no tenía, borra la
 * clave con service_role y quedan los de fábrica.
 */
test("Configuración → Avisos guarda el tono de un estado y apaga la voz", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
  test.skip(!serviceRoleToken(), NO_SERVICE_REASON);
  const rpc = await ownerRpc(request);
  const [before] = await serviceGet(
    request,
    "app_settings?key=eq.order_sounds&select=value"
  );
  undo.push((r) =>
    before
      ? rpc("set_app_setting", { p_key: "order_sounds", p_value: before.value })
      : deleteTestRows(r, "app_settings", "key=eq.order_sounds")
  );
  if (before) await deleteTestRows(request, "app_settings", "key=eq.order_sounds");
  await loginAdmin(page);

  await page.goto("/admin/configuracion/avisos");
  const ready = page.getByLabel("Listo para retirar", { exact: true });
  await expect(ready).toHaveValue("doble");
  await ready.selectOption("fiesta");
  await page.getByLabel(/Voz que dice el estado/).uncheck();
  await page.getByRole("button", { name: "Guardar avisos" }).click();
  await expect(page.getByText("Avisos guardados.")).toBeVisible({ timeout: 20_000 });
  await page.reload();
  await expect(page.getByLabel("Listo para retirar", { exact: true })).toHaveValue(
    "fiesta"
  );
  await expect(page.getByLabel(/Voz que dice el estado/)).not.toBeChecked();
  await expect(
    page.getByRole("button", { name: "Probar el tono de Listo para retirar" })
  ).toBeEnabled();
});
