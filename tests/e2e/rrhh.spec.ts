import { readFileSync } from "node:fs";
import { expect, test, type APIRequestContext } from "@playwright/test";
import type { PayrollSlip } from "@/lib/payroll-pure";
import { formatMoney } from "@/lib/utils";
import {
  acceptConfirms,
  ADMIN_EMAIL,
  ADMIN_PASSWORD,
  HAS_ADMIN,
  loginAdmin,
  NO_ADMIN_REASON,
  serviceGet,
  serviceRoleToken,
} from "./helpers";
import { undoList } from "./undo";

/**
 * RRHH → Personal (G09): con el módulo encendido, el dueño da de alta una
 * ficha en la Matriz (Sierra: décimo cuarto desde agosto), cambia la región
 * de la sucursal a Galápagos y la ficha pasa a contar desde marzo. Solo en
 * la CI (Supabase local); la región y el módulo vuelven a como estaban.
 */
const URL = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "";
const KEY = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? "";
/** El sueldo de las fichas de prueba de la nómina y de la salida. */
const BASE_SALARY = 600;
/** El aporte personal al IESS (9,45 %, el valor legal de la semilla). */
const IESS_PERSONAL_PCT = 0.0945;
const CENTS = 100;
/** El idioma del panel en las e2e. */
const LOCALE = "es";

const cents = (n: unknown) => Math.round(Number(n ?? 0) * CENTS);
const money = (n: number) => formatMoney(n, LOCALE);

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

/** Los encabezados de service_role (el secreto del Supabase local), o null sin él. */
function serviceHeaders() {
  const token = serviceRoleToken();
  if (!token) return null;
  return {
    apikey: KEY,
    Authorization: `Bearer ${token}`,
    "Content-Type": "application/json",
  };
}

/**
 * Borra por id las fichas de prueba (`filter` de PostgREST), con sus
 * documentos y sus archivos, con service_role (B13; F-331, lote 2b): el dueño
 * no borra fichas (la conservación las anonimiza) y terminarlas con un PATCH,
 * como antes, las dejaba sin retention_until (lo fija solo la RPC de salida),
 * así que la conservación nunca las alcanzaba. La ficha de «Salida» no se
 * borra: su salida cancelada la retiene (el candado de las salidas no deja
 * borrarla) y queda como la deja el flujo; la limpieza de la base local
 * (`scripts/limpiar-restos-de-pruebas.mjs`) se la lleva. Sin el secreto, no
 * se toca nada.
 */
async function deleteTestEmployees(request: APIRequestContext, filter: string) {
  const headers = serviceHeaders();
  if (!headers) return;
  const people = (await (
    await request.get(`${URL}/rest/v1/employees?${filter}&select=id`, { headers })
  ).json()) as { id: string }[];
  if (!Array.isArray(people) || people.length === 0) return;
  const list = `in.(${people.map((p) => p.id).join(",")})`;
  const docs = (await (
    await request.get(
      `${URL}/rest/v1/employee_documents?employee_id=${list}&select=file_path,file_removed_at`,
      { headers }
    )
  ).json()) as { file_path: string | null; file_removed_at: string | null }[];
  const files = docs
    .filter((d) => d.file_path && !d.file_removed_at)
    .map((d) => d.file_path);
  if (files.length)
    await request.delete(`${URL}/storage/v1/object/employee-documents`, {
      headers,
      data: { prefixes: files },
    });
  await request.delete(`${URL}/rest/v1/employee_documents?employee_id=${list}`, {
    headers,
  });
  await request.delete(`${URL}/rest/v1/employees?id=${list}`, { headers });
}

/**
 * Lo que el dueño no puede deshacer desde el panel (el calendario y la
 * persona de prueba), con un token de service_role firmado con el secreto del
 * Supabase local (como verify:schema). Sin el secreto, no se toca nada.
 */
async function serviceCleanup(
  request: APIRequestContext,
  hadCalendar: boolean,
  personId: string | null
) {
  const headers = serviceHeaders();
  if (!headers) return;
  if (!hadCalendar)
    for (const t of [
      "compliance_receipts",
      "compliance_obligations",
      "compliance_settings",
    ])
      await request.delete(`${URL}/rest/v1/${t}?tenant_id=not.is.null`, { headers });
  if (personId) await deleteTestEmployees(request, `id=eq.${personId}`);
}

/** Cédula sintética válida (provincia 17, tercer dígito 0): nunca una real. */
function syntheticId(): string {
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

test("RRHH: alta de una ficha y el décimo cuarto sigue la región de la sucursal", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
  const admin = await adminRpc(request);
  const before = (await admin("get_module_switches", {}))?.data?.module_rrhh === true;
  await admin("set_module_switch", { p_key: "module_rrhh", p_enabled: true });
  const lastNames = `E2E ${Date.now()}`;
  // Lote 6 (r4): la región de cada sucursal vuelve a la que tenía (antes
  // quedaban todas en «sierra»).
  const regionsBefore = ((await admin("employees_overview", {}))?.branches ?? []) as {
    id: string;
    labor_region: string;
  }[];
  undo.push(async () => {
    await deleteTestEmployees(request, `last_names=eq.${encodeURIComponent(lastNames)}`);
    for (const b of regionsBefore)
      await admin("set_branch_labor_region", {
        p: { branch_id: b.id, region: b.labor_region },
      });
    await admin("set_module_switch", { p_key: "module_rrhh", p_enabled: before });
  });

  await loginAdmin(page);
  await page.goto("/admin/rrhh");
  const list = page.locator('[data-testid="employees"]:visible');
  await list.getByRole("button", { name: "Nueva ficha" }).click();
  const form = page.locator('[data-testid="employee-form"]:visible').first();
  await form.getByLabel("Nombres").fill("Prueba");
  await form.getByLabel("Apellidos").fill(lastNames);
  await form.getByLabel("Número").fill(syntheticId());
  await form.getByLabel("Fecha de nacimiento").fill("1995-05-10");
  await form.getByLabel("Fecha de ingreso").fill("2024-07-01");
  // Por encima del SBU: un SBU nuevo no rompe la prueba.
  await form.getByLabel("Sueldo").fill("600");
  await form.getByRole("button", { name: "Guardar ficha" }).click();

  const row = list.locator("li", { hasText: lastNames }).first();
  await expect(row).toBeVisible({ timeout: 15_000 });
  await row.getByRole("button").first().click();
  await expect(row).toContainText("desde agosto");

  const regions = page.locator('[data-testid="labor-regions"]:visible');
  await regions.getByRole("combobox").first().selectOption("insular");
  // La base guardó la región: el aviso sale con su respuesta (sin espera fija).
  await expect(page.getByText("Región guardada.")).toBeVisible();
  await page.reload();
  const again = page
    .locator('[data-testid="employees"]:visible')
    .locator("li", { hasText: lastNames })
    .first();
  await again.getByRole("button").first().click();
  await expect(again).toContainText("desde marzo");
});

test("RRHH → Documentos: se sube un PDF, queda en revisión, el dueño lo libera y se abre", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
  const admin = await adminRpc(request);
  const before = (await admin("get_module_switches", {}))?.data?.module_rrhh === true;
  await admin("set_module_switch", { p_key: "module_rrhh", p_enabled: true });
  let personId: string | null = null;
  undo.push(async () => {
    if (personId) await deleteTestEmployees(request, `id=eq.${personId}`);
    await admin("set_module_switch", { p_key: "module_rrhh", p_enabled: before });
  });

  const branch = ((await admin("employees_overview", {}))?.branches ?? [])[0];
  const saved = await admin("save_employee", {
    p: {
      branch_id: branch?.id,
      first_names: "Documentos",
      last_names: `E2E ${Date.now()}`,
      id_type: "cedula",
      id_number: syntheticId(),
      birth_date: "1990-01-01",
      hired_on: "2025-01-02",
      base_salary: 500,
    },
  });
  personId = saved?.id ?? null;
  await loginAdmin(page);
  await page.goto(`/admin/rrhh/documentos?empleado=${saved.id}`);
  const form = page.locator('[data-testid="document-upload"]:visible');
  await form.locator('input[name="file"]').setInputFiles({
    name: "contrato.pdf",
    mimeType: "application/pdf",
    buffer: Buffer.from("%PDF-1.4\n% contrato de prueba e2e\n"),
  });
  await form.getByRole("button", { name: "Subir" }).click();
  const list = page.locator('[data-testid="documents"]:visible');
  // La primera llamada descarga las dependencias de la función (arranque en frío).
  await expect(list).toContainText("En revisión", { timeout: 60_000 });
  await list.getByLabel(/Motivo o nota/).fill("Revisado a mano en la prueba");
  await list.getByRole("button", { name: /Liberar/ }).click();
  await expect(list).toContainText("Liberado");
  // El PDF se descarga en el navegador de prueba: basta ver que se pide la URL firmada.
  const signed = page
    .context()
    .waitForEvent("request", (r) =>
      r.url().includes("/storage/v1/object/sign/employee-documents/")
    );
  await list.getByRole("button", { name: "Abrir" }).click();
  expect((await signed).url()).toContain("token=");
});

test("RRHH → Horarios: una marcación a mano de 14:00 a 02:00 separa las suplementarias", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
  const admin = await adminRpc(request);
  const before = (await admin("get_module_switches", {}))?.data?.module_rrhh === true;
  await admin("set_module_switch", { p_key: "module_rrhh", p_enabled: true });
  let personId: string | null = null;
  undo.push(async () => {
    if (personId) await deleteTestEmployees(request, `id=eq.${personId}`);
    await admin("set_module_switch", { p_key: "module_rrhh", p_enabled: before });
  });

  const branch = ((await admin("employees_overview", {}))?.branches ?? [])[0];
  const saved = await admin("save_employee", {
    p: {
      branch_id: branch?.id,
      first_names: "Horarios",
      last_names: `E2E ${Date.now()}`,
      id_type: "cedula",
      id_number: syntheticId(),
      birth_date: "1990-01-01",
      hired_on: "2025-01-02",
      base_salary: 500,
    },
  });
  personId = saved?.id ?? null;
  await loginAdmin(page);
  await page.goto(`/admin/rrhh/horarios?empleado=${saved.id}&mes=2026-10`);
  const entries = page.locator('[data-testid="time-entries"]:visible');
  await entries.getByLabel("Entrada").fill("2026-10-14T14:00");
  await entries.getByLabel("Salida (opcional)").fill("2026-10-15T02:00");
  await entries.getByLabel("Motivo").fill("Olvidó marcar (prueba e2e)");
  await entries.getByRole("button", { name: "Agregar a mano" }).click();
  // 8 ordinarias, 2 suplementarias (22:00–24:00) y 2 de madrugada (00:00–02:00).
  await expect(entries.locator("li").first()).toContainText("Suplementarias 2", {
    timeout: 15_000,
  });
  await expect(entries.locator("li").first()).toContainText(
    "Suplementarias de madrugada 2"
  );
});

test("RRHH → Nómina: se abre y calcula un mes, se revisa, quien revisó no puede aprobar y los roles se imprimen", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
  const admin = await adminRpc(request);
  const before = (await admin("get_module_switches", {}))?.data?.module_rrhh === true;
  await admin("set_module_switch", { p_key: "module_rrhh", p_enabled: true });
  // Un mes de 2026 que todavía no tenga nómina (la suite borra la suya).
  const used = new Set(
    (
      ((await admin("payroll_runs_overview", {}))?.runs ?? []) as { period: string }[]
    ).map((r) => r.period.slice(0, 7))
  );
  const month = Array.from(
    { length: 10 },
    (_, i) => `2026-${String(10 - i).padStart(2, "0")}`
  ).find((m) => !used.has(m));
  test.skip(!month, "No queda un mes libre en 2026 en esta base");
  let personId: string | null = null;
  undo.push(async () => {
    // Limpieza por mes, aunque la prueba falle antes de leer el id.
    const run = (
      ((await admin("payroll_runs_overview", {}))?.runs ?? []) as {
        id: string;
        period: string;
        status: string;
      }[]
    ).find((r) => r.period.startsWith(month as string));
    if (run && run.status !== "draft") {
      await admin("advance_payroll_run", {
        p: { run_id: run.id, action: "return", reason: "limpieza de la prueba e2e" },
      });
    }
    if (run) await admin("delete_payroll_run", { p_id: run.id });
    // Después de su nómina (sus roles de pago retienen la ficha).
    if (personId) await deleteTestEmployees(request, `id=eq.${personId}`);
    await admin("set_module_switch", { p_key: "module_rrhh", p_enabled: before });
  });

  const branch = ((await admin("employees_overview", {}))?.branches ?? [])[0];
  const person = await admin("save_employee", {
    p: {
      branch_id: branch?.id,
      first_names: "Nomina",
      last_names: `E2E ${Date.now()}`,
      id_type: "cedula",
      id_number: syntheticId(),
      birth_date: "1990-01-01",
      hired_on: "2024-01-02",
      base_salary: BASE_SALARY,
    },
  });
  personId = person?.id ?? null;
  await loginAdmin(page);
  await page.goto("/admin/rrhh/nomina");
  const runs = page.locator('[data-testid="payroll-runs"]:visible');
  await runs.getByLabel("Mes").fill(month as string);
  await runs.getByRole("button", { name: "Abrir y calcular" }).click();
  await expect(page.locator('[data-testid="payroll-slips"]:visible')).toBeVisible({
    timeout: 20_000,
  });
  // F-299 (D99): la tabla trae «Total de ingresos», como el rol impreso y el
  // rol general; ganado − descuentos no es el neto con décimos o fondos.
  await expect(page.locator('[data-testid="payroll-slips"]:visible')).toContainText(
    "Total de ingresos"
  );
  // Si datos de otras pruebas bloquean ese mes, se dice cuáles (en la CI
  // la base empieza vacía y la suite borra sus fichas).
  const opened = (
    ((await admin("payroll_runs_overview", {}))?.runs ?? []) as {
      id: string;
      period: string;
    }[]
  ).find((r) => r.period.startsWith(month as string));
  const runDetail = await admin("payroll_run_detail", { p: { run_id: opened?.id } });
  const blockers = (runDetail?.run?.blockers as string[] | undefined) ?? [];
  expect(blockers, `bloqueos de ${month}`).toEqual([]);
  // Lote 6 (r4): las cifras del rol, no solo sus rótulos. La ficha gana 600 el
  // mes entero: el aporte personal es el 9,45 % (56,70, el valor legal que
  // usan verificar-rrhh.sql y verificar-rrhh-conservacion.sql), el neto es el
  // total de ingresos menos los descuentos, y la tabla dice lo que guardó la
  // base (F-299: antes una columna mostraba otro campo).
  const slip = ((runDetail?.slips ?? []) as PayrollSlip[]).find(
    (x) => x.employee_id === personId
  );
  expect(slip, "el rol de la ficha de prueba").toBeTruthy();
  if (!slip) return;
  const iess = Number(slip.lines.find((l) => l.concept === "iess_personal")?.amount);
  expect({
    gross: cents(slip.gross),
    iess: cents(iess),
    net: cents(slip.net),
  }).toEqual({
    gross: cents(BASE_SALARY),
    iess: Math.round(BASE_SALARY * IESS_PERSONAL_PCT * CENTS),
    net: cents(slip.income_total) - cents(slip.deduction_total),
  });
  const slips = page.locator('[data-testid="payroll-slips"]:visible');
  const cells = slips.locator(`tr[data-slip="${personId}"] td`);
  // Persona, días, lo ganado, total de ingresos, descuentos, neto y costo.
  await expect(cells.nth(2)).toHaveText(money(slip.gross));
  await expect(cells.nth(3)).toHaveText(money(slip.income_total));
  await expect(cells.nth(4)).toHaveText(money(slip.deduction_total));
  await expect(cells.nth(5)).toHaveText(money(slip.net));
  await expect(cells.nth(6)).toHaveText(money(slip.employer_cost));
  await cells.nth(0).getByRole("button").click();
  await expect(
    slips.getByRole("listitem").filter({ hasText: "Aporte personal al IESS" })
  ).toContainText(money(iess));
  const actions = page.locator('[data-testid="payroll-run"]:visible');
  await actions.getByRole("button", { name: "Marcar como revisada" }).click();
  // Quien revisó no aprueba: el botón queda deshabilitado y se explica.
  await expect(actions.getByRole("button", { name: "Aprobar" })).toBeDisabled({
    timeout: 15_000,
  });
  await expect(actions.getByText(/la aprueba otra persona/)).toBeVisible();
  // D54: el rol general para el contador, con motivo: un CSV con BOM, «;»
  // y sus columnas, con el mes y el estado en el nombre. D68 (docs/09): 55
  // columnas (la liquidación de cada décimo y las vacaciones gozadas);
  // antes, 52.
  const csvButton = actions.getByTestId("payroll-csv");
  await expect(csvButton).toBeDisabled();
  await actions
    .getByLabel("¿Para qué lo descargas?")
    .fill("Rol general para el contador");
  const [download] = await Promise.all([
    page.waitForEvent("download"),
    csvButton.click(),
  ]);
  expect(download.suggestedFilename()).toBe(`rol-general-${month}-revisada.csv`);
  const csv = readFileSync((await download.path()) ?? "", "utf8");
  expect(csv.startsWith("\uFEFF")).toBe(true);
  expect(csv.split("\n")[0].split(";")).toHaveLength(55);
  expect(csv).toContain("TOTAL");
  // Los roles se imprimen con los rubros como los nombra la ley, y el de la
  // ficha de prueba con su aporte y su neto.
  await actions.getByRole("link", { name: "Imprimir todos los roles" }).click();
  await expect(page.locator('[data-testid="payslip"]').first()).toContainText(
    "Pago mensual de la decimotercera remuneración",
    { timeout: 15_000 }
  );
  const printed = page
    .locator('[data-testid="payslip"]')
    .filter({ hasText: slip.snapshot.last_names });
  await expect(printed).toContainText(money(iess));
  await expect(printed).toContainText(money(slip.net));
});

test("RRHH → Anual y salidas: se simula y se registra una salida, se ve su liquidación y el acta, y los saldos de vacaciones", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
  const admin = await adminRpc(request);
  const before = (await admin("get_module_switches", {}))?.data?.module_rrhh === true;
  await admin("set_module_switch", { p_key: "module_rrhh", p_enabled: true });
  let terminationId: string | null = null;
  undo.push(async () => {
    // Limpieza: la salida se cancela y la ficha vuelve a como estaba. La ficha
    // no se borra: su salida cancelada la retiene (deleteTestEmployees, arriba).
    if (terminationId)
      await admin("cancel_termination", {
        p: { termination_id: terminationId, reason: "limpieza de la prueba e2e" },
      });
    await admin("set_module_switch", { p_key: "module_rrhh", p_enabled: before });
  });

  const branch = ((await admin("employees_overview", {}))?.branches ?? [])[0];
  const saved = await admin("save_employee", {
    p: {
      branch_id: branch?.id,
      first_names: "Salida",
      last_names: `E2E ${Date.now()}`,
      id_type: "cedula",
      id_number: syntheticId(),
      birth_date: "1990-01-01",
      hired_on: "2024-07-01",
      base_salary: 600,
    },
  });
  await loginAdmin(page);
  await page.goto(`/admin/rrhh/anual?vista=salidas&nueva_salida=1&empleado=${saved.id}`);
  const form = page.locator('[data-testid="termination-form"]:visible');
  const today = new Intl.DateTimeFormat("en-CA", {
    timeZone: "America/Guayaquil",
  }).format(new Date());
  await form.getByLabel("Fecha de salida").fill(today);
  // Simular no guarda nada: muestra los rubros con el neto.
  await form.getByRole("button", { name: "Simular (sin guardar)" }).click();
  const preview = page.locator('[data-testid="termination-preview"]');
  await expect(preview).toContainText("Neto a pagar", { timeout: 15_000 });
  const previewNet = (await preview.getByTestId("termination-net").innerText()).trim();
  // Registrar pide confirmación y deja la liquidación en borrador.
  await acceptConfirms(page);
  await form.getByRole("button", { name: "Registrar la salida" }).click();
  const detail = page.locator('[data-testid="termination-detail"]:visible');
  await expect(detail).toContainText("Renuncia (con desahucio)", { timeout: 20_000 });
  terminationId = new globalThis.URL(page.url()).searchParams.get("salida");
  // Lote 6 (r4): lo registrado es lo que mostró la simulación, en la base y en
  // el detalle (el neto, los ingresos menos los descuentos).
  const [registered] = await serviceGet(
    request,
    `employee_terminations?id=eq.${terminationId}&select=net,income_total,deduction_total`
  );
  expect(cents(registered.net)).toBe(
    cents(registered.income_total) - cents(registered.deduction_total)
  );
  expect(money(Number(registered.net))).toBe(previewNet);
  await expect(detail.getByTestId("termination-net")).toHaveText(previewNet);
  // El acta para imprimir.
  await detail.getByRole("link", { name: "Imprimir o guardar en PDF" }).click();
  await expect(page.locator('[data-testid="settlement"]')).toContainText(
    "Liquidación de haberes",
    { timeout: 15_000 }
  );
  // Los saldos de vacaciones.
  await page.goto("/admin/rrhh/anual?vista=vacaciones");
  await expect(page.locator('[data-testid="vacation-balances"]:visible')).toBeVisible({
    timeout: 15_000,
  });
});

test("RRHH → Declaraciones: con la fecha de inicio, el calendario sale con sus obligaciones y el pago de sueldos se marca hecho", async ({
  page,
  request,
}) => {
  test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
  const admin = await adminRpc(request);
  const switches = (await admin("get_module_switches", {}))?.data ?? {};
  await admin("set_module_switch", { p_key: "module_rrhh", p_enabled: true });
  await admin("set_module_switch", { p_key: "module_declaraciones", p_enabled: true });
  // Sin RUC no hay calendario: uno de prueba, y la ficha del negocio vuelve
  // a como estaba al final (como verify:schema §8o).
  const token = (
    await (
      await request.post(`${URL}/auth/v1/token?grant_type=password`, {
        headers: { apikey: KEY, "Content-Type": "application/json" },
        data: { email: ADMIN_EMAIL, password: ADMIN_PASSWORD },
      })
    ).json()
  ).access_token as string;
  const read = async (path: string) =>
    (
      await request.get(`${URL}/rest/v1/${path}`, {
        headers: { apikey: KEY, Authorization: `Bearer ${token}` },
      })
    ).json();
  const profile = ((await read("business_profile?select=*")) ?? [])[0];
  const hours: {
    weekday: number;
    closed: boolean;
    opens_at: string | null;
    closes_at: string | null;
  }[] =
    (await read(
      "business_hours?select=weekday,opens_at,closes_at,closed&order=weekday"
    )) ?? [];
  const payload = {
    ...profile,
    founded_year: profile?.founded_year ?? "",
    lat: profile?.lat ?? "",
    lng: profile?.lng ?? "",
    hours: hours.map((h) => ({
      weekday: h.weekday,
      closed: h.closed,
      opens: h.opens_at ? String(h.opens_at).slice(0, 5) : "",
      closes: h.closes_at ? String(h.closes_at).slice(0, 5) : "",
    })),
  };
  const year = new Intl.DateTimeFormat("en-CA", {
    timeZone: "America/Guayaquil",
    year: "numeric",
  }).format(new Date());
  let doneId: string | null = null;
  const hadCalendar =
    ((await read("compliance_settings?select=tenant_id")) ?? []).length > 0;
  let personId: string | null = null;
  undo.push(async () => {
    // Limpieza: la obligación se reabre, y la ficha del negocio y los
    // módulos vuelven a como estaban.
    if (doneId)
      await admin("compliance_set_status", {
        p: { id: doneId, action: "reopen", reason: "limpieza de la prueba e2e" },
      });
    if (profile) await admin("update_business_profile", { p: payload });
    await serviceCleanup(request, hadCalendar, personId);
    await admin("set_module_switch", {
      p_key: "module_declaraciones",
      p_enabled: switches.module_declaraciones === true,
    });
    await admin("set_module_switch", {
      p_key: "module_rrhh",
      p_enabled: switches.module_rrhh === true,
    });
  });

  await admin("update_business_profile", {
    p: {
      ...payload,
      ruc: "1790000000001",
      legal_name: profile?.legal_name || "E2E S.A.",
    },
  });
  // Alguien en la nómina desde enero: así hay sueldos que pagar.
  const branch = ((await admin("employees_overview", {}))?.branches ?? [])[0];
  const person = await admin("save_employee", {
    p: {
      branch_id: branch?.id,
      first_names: "Calendario",
      last_names: `E2E ${Date.now()}`,
      id_type: "cedula",
      id_number: syntheticId(),
      birth_date: "1990-01-01",
      hired_on: `${year}-01-05`,
      base_salary: 600,
    },
  });
  personId = person?.id ?? null;
  await loginAdmin(page);
  // Ajustes: desde cuándo el sistema lleva el calendario (D36).
  await page.goto("/admin/rrhh/declaraciones?vista=ajustes");
  const settings = page.locator('[data-testid="compliance-settings"]:visible');
  await settings.getByLabel("Desde").fill(`${year}-01-01`);
  await settings.getByRole("button", { name: "Guardar" }).click();
  await expect(page.getByText("Ajustes guardados.")).toBeVisible({ timeout: 15_000 });
  // El calendario del año: el pago de sueldos de enero se marca hecho.
  await page.goto(`/admin/rrhh/declaraciones?vista=calendario&anio=${year}`);
  const row = page
    .locator('[data-testid="obligation"]:visible')
    .filter({ hasText: "Pago de sueldos" })
    .first();
  await expect(row).toBeVisible({ timeout: 20_000 });
  await row.getByRole("button", { name: "Marcar hecha" }).click();
  const form = row.locator('[data-testid="obligation-done"]');
  await form.getByLabel("Referencia").fill("Transferencia E2E");
  await form.getByRole("button", { name: "Guardar como hecha" }).click();
  await expect(page.getByText("Marcada como hecha.")).toBeVisible({ timeout: 15_000 });
  const calendar = await admin("compliance_calendar", { p: { year: Number(year) } });
  doneId =
    (calendar?.items ?? []).find(
      (o: { reference: string | null }) => o.reference === "Transferencia E2E"
    )?.id ?? null;
  expect(doneId).not.toBeNull();
});
