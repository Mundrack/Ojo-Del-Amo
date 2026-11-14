import { expect, test, type APIRequestContext } from "@playwright/test";
import {
  acceptConfirms,
  acceptNotice,
  ADMIN_EMAIL,
  ADMIN_PASSWORD,
  HAS_ADMIN,
  loginAdmin,
  moduleIsOn,
  NO_ADMIN_REASON,
} from "./helpers";
import { undoList } from "./undo";

/**
 * Clientes frecuentes (H16, docs/21): con `module_clientes` encendido, el
 * registro ofrece las dos casillas sin marcar; Mi cuenta da y retira cada
 * finalidad por separado; el admin registra a un cliente en el local, lo
 * encuentra por cédula desde la orden y lo retira. Solo en la CI (Supabase
 * local); deja el módulo apagado y borra la cuenta que crea.
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";

async function setClientes(request: APIRequestContext, enabled: boolean) {
  const login = await request.post(`${URL}/auth/v1/token?grant_type=password`, {
    headers: { apikey: KEY, "Content-Type": "application/json" },
    data: { email: ADMIN_EMAIL, password: ADMIN_PASSWORD },
  });
  const token = (await login.json()).access_token as string;
  await request.post(`${URL}/rest/v1/rpc/set_module_switch`, {
    headers: {
      apikey: KEY,
      Authorization: `Bearer ${token}`,
      "Content-Type": "application/json",
    },
    data: { p_key: "module_clientes", p_enabled: enabled },
  });
}

/** Cédula sintética válida por módulo 10 (provincia 17): nunca una real. */
function syntheticCedula(): string {
  const digits = [
    1,
    7,
    0,
    ...Array.from({ length: 6 }, () => Math.floor(Math.random() * 10)),
  ];
  const sum = digits.reduce((acc, d, i) => {
    const v = d * (i % 2 === 0 ? 2 : 1);
    return acc + (v > 9 ? v - 9 : v);
  }, 0);
  return digits.join("") + ((10 - (sum % 10)) % 10);
}

const undo = undoList();
test.afterEach(async ({ request }) => {
  await undo.run(request);
});

test("el registro ofrece las casillas sin marcar y Mi cuenta da y retira cada una por separado", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  // Registro, Mi cuenta con tres cambios y borrado de la cuenta: más que el tope por defecto.
  test.setTimeout(60_000);
  const clientesBefore = await moduleIsOn(request, "module_clientes");
  await setClientes(request, true);
  undo.push(async () => {
    await setClientes(request, clientesBefore);
  });

  await page.goto("/registro");
  await acceptNotice(page);
  const loyalty = page.getByTestId("consent-cliente_frecuente");
  const promos = page.getByTestId("consent-contacto_promociones");
  await expect(loyalty).not.toBeChecked();
  await expect(promos).not.toBeChecked();
  await page.getByPlaceholder(/María Pérez/).fill("Prueba e2e clientes");
  await page.getByPlaceholder("tu@correo.com").fill(`e2e-h16-${Date.now()}@ci.test`);
  await page.getByPlaceholder(/Mínimo \d+ caracteres/).fill("Prueba-e2e-2026!");
  await page.getByTestId("consent-checkbox").check();
  await loyalty.check();
  await page.getByRole("button", { name: "Crear cuenta" }).click();
  await expect(page).toHaveURL(/\/pedido$/, { timeout: 20_000 });

  // Mi cuenta: solo la casilla marcada en el registro quedó autorizada.
  await page.goto("/mis-pedidos");
  await expect(page.getByTestId("consent-cliente_frecuente")).toBeChecked({
    timeout: 15_000,
  });
  await expect(page.getByTestId("consent-contacto_promociones")).not.toBeChecked();

  await page.getByTestId("consent-contacto_promociones").check();
  await expect(page.getByText("Listo, quedó autorizado.")).toBeVisible();
  await page.getByTestId("consent-cliente_frecuente").uncheck();
  await expect(page.getByText("Listo, retiramos tu autorización.")).toBeVisible();

  // Lo guardó la base: al volver, cada finalidad sigue como se dejó.
  await page.reload();
  await expect(page.getByTestId("consent-contacto_promociones")).toBeChecked({
    timeout: 15_000,
  });
  await expect(page.getByTestId("consent-cliente_frecuente")).not.toBeChecked();
  await page.getByTestId("consent-contacto_promociones").uncheck();
  await expect(page.getByText("Listo, retiramos tu autorización.")).toBeVisible();

  // La cuenta de prueba se elimina sola (y con ella sus consentimientos).
  page.once("dialog", (d) => d.accept());
  await page.getByRole("button", { name: "Eliminar cuenta" }).click();
  await expect(page).toHaveURL(/\/$/, { timeout: 20_000 });
});

test("el admin registra a un cliente en el local, lo encuentra desde la orden y lo retira", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN || !URL, NO_ADMIN_REASON);
  const cedula = syntheticCedula();
  const name = `Prueba local ${Date.now()}`;
  const clientesBefore = await moduleIsOn(request, "module_clientes");
  await setClientes(request, true);
  undo.push(async () => {
    await setClientes(request, clientesBefore);
  });

  await loginAdmin(page);
  await page.goto("/admin/configuracion/marketing");
  await expect(page.getByLabel("Ventana del programa (meses)")).toHaveValue("24");

  await page.goto("/admin/marketing/clientes");
  await page.getByLabel("Nombre").fill(name);
  // A veces queda en el DOM, oculta, la vista anterior con el mismo id
  // (22-oct, intermitente): se usa la que se ve.
  await page.locator("#loyalty-register-cedula:visible").fill(cedula);
  await page.getByTestId("loyalty-form-signed").check();
  await page.getByRole("button", { name: "Registrar" }).click();
  await expect(page.getByText(`${name} quedó registrado`)).toBeVisible();

  // Desde la orden del panel se encuentra por cédula y queda vinculado.
  await page.goto("/admin/ordenes");
  await page.getByRole("button", { name: "Nueva orden" }).first().click();
  // 6.1 C: el cliente frecuente va en los datos, después de elegir el tipo.
  await page.getByTestId("guided-type-para_llevar").click();
  await page.getByTestId("loyalty-cedula").fill(cedula);
  await page.getByRole("button", { name: "Buscar" }).click();
  await expect(page.getByTestId("loyalty-linked")).toContainText(name);
  await expect(page.getByTestId("loyalty-linked")).toContainText(
    `*******${cedula.slice(-3)}`
  );

  // Retirarlo del programa: deja de aparecer.
  await page.goto("/admin/marketing/clientes");
  await page.locator("#loyalty-lookup-cedula").fill(cedula);
  await page.getByRole("button", { name: "Buscar" }).click();
  await expect(page.getByTestId("loyalty-member")).toContainText(name);
  await acceptConfirms(page);
  await page.getByRole("button", { name: "Retirar del programa" }).click();
  await expect(page.getByText("Autorización retirada")).toBeVisible();
  await page.getByRole("button", { name: "Buscar" }).click();
  await expect(
    page.getByText("Esa cédula no está en el programa o retiró su autorización.")
  ).toBeVisible();
});
