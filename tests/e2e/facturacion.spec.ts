import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { expect, test } from "@playwright/test";
import {
  acceptConfirms,
  deleteTestRows,
  HAS_ADMIN,
  loginAdmin,
  NO_ADMIN_REASON,
} from "./helpers";
import { undoList } from "./undo";

/**
 * Configuración → Facturación (H25): el dueño carga una firma .p12 de
 * prueba, generada dentro de la propia prueba (nunca en el repo), ve
 * «Firma cargada · vence el …» sin que el archivo ni la clave vuelvan a la
 * página, y la quita. Solo en la CI (Supabase local con la Edge Function
 * sri-certificate).
 */
const PASSWORD = "Clave-de-prueba-e2e";

/** Un certificado propio de prueba, con openssl; null si no hay openssl. */
function testP12(): { file: string; dir: string } | null {
  const dir = mkdtempSync(join(tmpdir(), "firma-e2e-"));
  const env = { ...process.env };
  delete env.OPENSSL_CONF;
  try {
    const run = (args: string[]) =>
      execFileSync("openssl", args, { cwd: dir, env, stdio: "pipe" });
    run([
      "req",
      "-x509",
      "-newkey",
      "rsa:2048",
      "-keyout",
      "key.pem",
      "-out",
      "cert.pem",
      "-days",
      "400",
      "-nodes",
      "-subj",
      "/CN=FIRMA DE PRUEBA E2E/O=Prueba",
    ]);
    run([
      "pkcs12",
      "-export",
      "-inkey",
      "key.pem",
      "-in",
      "cert.pem",
      "-out",
      "firma.p12",
      "-passout",
      `pass:${PASSWORD}`,
    ]);
    return { file: join(dir, "firma.p12"), dir };
  } catch {
    rmSync(dir, { recursive: true, force: true });
    return null;
  }
}

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

test("el dueño carga una firma de prueba, ve su vencimiento y quitarla pide reautenticarse", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
  const p12 = testP12();
  test.skip(!p12, "Sin openssl para generar la firma de prueba.");
  if (!p12) return;
  await acceptConfirms(page);
  undo.push(async () => {
    await deleteTestRows(
      request,
      "sri_signing_certificates",
      `subject=like.${encodeURIComponent("*FIRMA DE PRUEBA E2E*")}`
    );
    rmSync(p12.dir, { recursive: true, force: true });
  });

  await loginAdmin(page);
  await page.goto("/admin/configuracion/facturacion");
  // Solo la visible: mientras llega el streaming, React puede tener la copia oculta.
  const card = page.locator('[data-testid="sri-certificate"]:visible');
  await card.locator('input[name="p12"]').setInputFiles(p12.file);
  await card.getByLabel("Clave de la firma").fill(PASSWORD);
  await card.getByRole("button", { name: /Cargar firma|Reemplazar firma/ }).click();
  await expect(card.getByTestId("cert-status")).toContainText(
    "Firma cargada · vence el",
    {
      // La primera llamada descarga las dependencias de la función (arranque en frío).
      timeout: 60_000,
    }
  );
  await expect(card.getByTestId("cert-status")).toContainText("FIRMA DE PRUEBA E2E");

  // Ni la clave ni el archivo vuelven a la página.
  const html = await page.content();
  expect(html).not.toContain(PASSWORD);
  expect(html).not.toContain(readFileSync(p12.file).toString("base64").slice(0, 60));

  // F-164 (S15): quitar la firma pide el motivo, la contraseña y el código de
  // una app con más de 24 horas, que por la API no se fabrica (como
  // automatizaciones.spec): aquí se ve que lo pide; la limpieza la borra con
  // service_role (un disparador quita sus secretos de Vault).
  await card.getByRole("button", { name: "Quitar" }).click();
  const dialog = page.getByRole("dialog", { name: "Quitar la firma electrónica" });
  await expect(dialog).toBeVisible();
  await dialog.getByRole("button", { name: "No, volver" }).click();
  await expect(card.getByTestId("cert-status")).toContainText("FIRMA DE PRUEBA E2E");
});
