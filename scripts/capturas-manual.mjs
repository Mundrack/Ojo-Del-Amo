#!/usr/bin/env node
/**
 * Las capturas del manual del dueño (B10.1): cada pantalla del panel con la
 * base local sembrada (`npm run demo:operacion`), en la PC y algunas en el
 * celular, en `docs/dueno/manual/capturas/`. Se rehacen el día que se
 * necesiten, con la misma lista.
 *
 *   node scripts/capturas-manual.mjs            (con la app servida en local)
 *
 * Solo contra la app local (127.0.0.1:3000) y con la cuenta de pruebas
 * (ADMIN_EMAIL y ADMIN_PASSWORD; `pruebas@local.test` en la laptop). No
 * escribe nada en la base. Antes de guardarlas en el repositorio, cada
 * captura se revisa a mano: sin datos personales reales (regla de
 * CLAUDE.md). Quedan fuera Configuración → Negocio (el RUC de una persona
 * natural es su cédula) y Pagos (el titular de la cuenta bancaria).
 */
import { mkdirSync } from "node:fs";
import { join } from "node:path";
import { chromium } from "@playwright/test";

const BASE = "http://127.0.0.1:3000";
const OUT = "docs/dueno/manual/capturas";
const DESKTOP = { width: 1366, height: 900 };
const PHONE = { width: 390, height: 844 };
const JPEG_QUALITY = 70;
/**
 * Un pedido y una reserva de la siembra de B5 (semilla operacion-2026-07-24,
 * que da siempre los mismos ids): la lista de Órdenes muestra también lo que
 * el dueño probó a mano, con nombres y teléfonos de otras personas, y eso no
 * va al repositorio. Se pueden cambiar con PEDIDO_EJEMPLO y RESERVA_EJEMPLO.
 */
const ORDER = process.env.PEDIDO_EJEMPLO ?? "28538718-614f-a078-c471-fecc6d915338";
const RESERVATION = process.env.RESERVA_EJEMPLO ?? "54bc90fb-fca5-203b-e631-582413d9d834";

/** Las pantallas: nombre del archivo, ruta y tamaño. */
const SCREENS = [
  ["inicio", "/admin", DESKTOP],
  ["ordenes", `/admin/ordenes?pedido=${ORDER}`, DESKTOP],
  ["ordenes-celular", `/admin/ordenes?pedido=${ORDER}`, PHONE],
  ["reservas", `/admin/ordenes?estado=reservas&reserva=${RESERVATION}`, DESKTOP],
  ["menu", "/admin/menu", DESKTOP],
  ["inventario", "/admin/inventario", DESKTOP],
  ["gastos", "/admin/gastos", DESKTOP],
  ["finanzas", "/admin/finanzas", DESKTOP],
  ["marketing", "/admin/marketing", DESKTOP],
  ["caja", "/admin/gerencia/caja", DESKTOP],
  ["facturacion", "/admin/gerencia/facturacion", DESKTOP],
  ["historial", "/admin/gerencia/ordenes", DESKTOP],
  ["contabilidad", "/admin/contabilidad", DESKTOP],
  ["activos", "/admin/activos", DESKTOP],
  ["rrhh", "/admin/rrhh", DESKTOP],
  ["configuracion-operacion", "/admin/configuracion/operacion", DESKTOP],
  ["configuracion-modulos", "/admin/configuracion/modulos", DESKTOP],
];

const email = process.env.ADMIN_EMAIL;
const password = process.env.ADMIN_PASSWORD;
if (!email || !password) {
  console.error(
    "Faltan ADMIN_EMAIL y ADMIN_PASSWORD (la cuenta de pruebas de la base local)."
  );
  process.exit(1);
}

mkdirSync(OUT, { recursive: true });
const browser = await chromium.launch();
try {
  const context = await browser.newContext({ locale: "es-EC", viewport: DESKTOP });
  // El tema claro, el de fábrica (el aviso de bienvenida se acepta al entrar).
  await context.addInitScript(() => {
    try {
      localStorage.setItem("theme", "light");
    } catch {
      /* sin almacenamiento: queda el tema claro */
    }
  });
  const page = await context.newPage();
  await page.goto(`${BASE}/login?next=%2Fadmin`);
  const submit = page.getByRole("button", { name: "Ingresar", exact: true });
  await submit.waitFor();
  await page.waitForFunction(() =>
    document.documentElement.hasAttribute("data-hydrated")
  );
  const notice = page.getByTestId("welcome-notice");
  if (await notice.isVisible().catch(() => false))
    await notice.getByRole("button", { name: "Aceptar" }).click();
  await page.getByRole("textbox").first().fill(email);
  await page.locator('input[type="password"]').fill(password);
  await submit.click();
  await page.waitForURL(/\/admin$/, { timeout: 30_000 });
  for (const [name, path, size] of SCREENS) {
    await page.setViewportSize(size);
    await page.goto(`${BASE}${path}`);
    await page.waitForLoadState("networkidle").catch(() => {});
    await page.waitForFunction(() => !document.querySelector('div[hidden][id^="S:"]'));
    // Las entradas animadas terminan antes de la foto.
    await page.waitForTimeout(1200);
    await page.screenshot({
      path: join(OUT, `${name}.jpg`),
      type: "jpeg",
      quality: JPEG_QUALITY,
    });
    console.log(`${name}.jpg ← ${path}`);
  }
} finally {
  await browser.close();
}
