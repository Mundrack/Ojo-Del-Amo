import { expect, test, type APIRequestContext } from "@playwright/test";
import {
  acceptConfirms,
  deleteTestAccount,
  HAS_ADMIN,
  loginAdmin,
  NO_ADMIN_REASON,
  loginAs,
} from "./helpers";
import { undoList } from "./undo";

/**
 * Cuentas del personal (G04): el dueño da de alta a una persona, ve la
 * contraseña temporal una sola vez, la persona entra y está obligada a
 * cambiarla antes de ver el panel, y después el dueño la da de baja. Solo en
 * la CI (Supabase local con la Edge Function `staff-accounts`); la cuenta se
 * borra al terminar.
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";

/** Cédula válida al azar (módulo 10): la ficha es única por cédula y se conserva. */
function randomCedula(): string {
  const province = String(1 + Math.floor(Math.random() * 24)).padStart(2, "0");
  const body =
    province +
    String(Math.floor(Math.random() * 6)) +
    String(Math.floor(Math.random() * 1e6)).padStart(6, "0");
  const sum = [...body].reduce((acc, c, i) => {
    const v = Number(c) * (i % 2 === 0 ? 2 : 1);
    return acc + (v > 9 ? v - 9 : v);
  }, 0);
  return body + String((10 - (sum % 10)) % 10);
}

async function signIn(request: APIRequestContext, email: string, password: string) {
  const login = await request.post(`${URL}/auth/v1/token?grant_type=password`, {
    headers: { apikey: KEY, "Content-Type": "application/json" },
    data: { email, password },
  });
  return (await login.json()).access_token as string | undefined;
}

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

test("alta con contraseña temporal, cambio obligatorio al entrar y baja", async ({
  page,
  browser,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  const email = `e2e-alta-${Date.now()}@ci.test`;
  const chosen = "Clave-Propia-2026";
  // La sesión de la persona, para borrar su cuenta aunque ya esté de baja
  // (el token sigue sirviendo para eso hasta que vence).
  // Empieza vacío: la limpieza de afterEach la lee aunque la prueba falle antes.
  let token: string | undefined = undefined;
  await acceptConfirms(page);

  undo.push(async () => {
    // F-155: el personal no borra su cuenta; la borra service_role.
    await deleteTestAccount(request, token);
  });

  await loginAdmin(page);
  await page.goto("/admin/gerencia/personal");
  const form = page.getByTestId("new-staff");
  await form.getByRole("textbox", { name: "Nombre completo" }).fill("Prueba e2e alta");
  await form.getByRole("textbox", { name: "Cédula" }).fill(randomCedula());
  await form.getByRole("textbox", { name: "Correo" }).fill(email);
  await form.getByRole("combobox", { name: "Rol", exact: true }).selectOption({
    label: "Encargado de caja",
  });
  await form.getByRole("button", { name: "Crear cuenta" }).click();

  const dialog = page.getByTestId("temporary-password");
  await expect(dialog).toBeVisible({ timeout: 20_000 });
  const temporary = (
    await dialog.getByTestId("temporary-password-value").innerText()
  ).trim();
  expect(temporary).toMatch(/^[A-Za-z2-9]{4}(-[A-Za-z2-9]{4}){3}$/);
  // B9.4 (regla F2): el foco entra en el cuadro, Tab no lo saca y Esc no lo
  // cierra (la contraseña se ve una sola vez; se cierra con el botón).
  await expect(dialog.locator(":focus")).toHaveCount(1);
  for (let i = 0; i < 3; i++) await page.keyboard.press("Tab");
  await expect(dialog.locator(":focus")).toHaveCount(1);
  await page.keyboard.press("Escape");
  await expect(dialog).toBeVisible();
  await dialog.getByRole("button", { name: "Ya la entregué" }).click();
  await expect(dialog).toBeHidden();
  const row = page.locator(`[data-staff="${email}"]`);
  await expect(row).toContainText("Encargado de caja");
  await expect(row).toContainText("Debe cambiar la contraseña");

  // La persona entra con la temporal y no ve el panel hasta cambiarla.
  const context = await browser.newContext({ locale: "es-EC" });
  const staff = await context.newPage();
  await loginAs(staff, email, temporary);
  const first = staff.getByTestId("first-password");
  await expect(first).toBeVisible({ timeout: 20_000 });
  await expect(staff.locator("aside")).toHaveCount(0);
  await first.getByLabel("Contraseña nueva").fill(chosen);
  await first.getByLabel("Repite la contraseña").fill(chosen);
  await first.getByRole("button", { name: "Guardar y entrar" }).click();
  await expect(staff).toHaveURL(/\/admin\/ordenes$/, { timeout: 20_000 });
  await expect(staff.getByRole("button", { name: "Nueva orden" })).toBeVisible();
  await context.close();
  token = await signIn(request, email, chosen);

  // El dueño la da de baja: queda en la lista, sin acceso.
  await page.reload();
  await row.getByRole("button", { name: "Dar de baja" }).click();
  await expect(row.getByTestId("staff-status")).toHaveText(/De baja/i);
});
