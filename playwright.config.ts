import { defineConfig, devices } from "@playwright/test";

// Pruebas de humo de extremo a extremo contra la app construida (`next start`).
// En CI corre contra un Supabase local; en local reutiliza un servidor abierto.
const baseURL = process.env.PLAYWRIGHT_BASE_URL ?? "http://127.0.0.1:3000";

// T3 (B9.4, docs/07 «Navegadores»): el dueño y buena parte de los clientes
// usan iPhone. WebKit, el motor de Safari, corre con la pantalla de un
// iPhone 13 los tres recorridos que más dependen del navegador; todo lo
// demás, en Chromium.
const WEBKIT_SPECS = [
  "smoke.spec.ts",
  "pedido-guiado.spec.ts",
  "celular-tableta.spec.ts",
];

export default defineConfig({
  testDir: "tests/e2e",
  timeout: 30_000,
  retries: process.env.CI ? 1 : 0,
  // En la CI, un solo worker (revisión de P2 de 3.3, P2-04): varias e2e
  // cambian interruptores globales de la misma base (Facturación, la ficha del
  // negocio, los módulos) y no pueden correr a la vez. Igual que
  // `npm run ci:local`, que ya pasa --workers=1. Aquí y no en ci.yml para que
  // valga en cualquier corrida con CI, sin repetir la bandera en cada paso.
  workers: process.env.CI ? 1 : undefined,
  reporter: process.env.CI ? [["list"], ["html", { open: "never" }]] : "list",
  // Lote 6 (r4): anota los módulos y las formas de pago al empezar y, al
  // terminar, devuelve lo que una prueba haya dejado cambiado y falla diciendo
  // cuál (tests/e2e/estado-global.ts).
  globalSetup: "./tests/e2e/global-setup.ts",
  use: {
    baseURL,
    trace: "retain-on-failure",
    // El navegador pide español: la web arranca en el idioma fuente y la
    // prueba del botón de idioma cambia al inglés de forma explícita.
    locale: "es-EC",
  },
  projects: [
    { name: "chromium", use: { ...devices["Desktop Chrome"] } },
    { name: "webkit", use: { ...devices["iPhone 13"] }, testMatch: WEBKIT_SPECS },
  ],
  webServer: {
    command: "npm run start",
    url: baseURL,
    reuseExistingServer: !process.env.CI,
    timeout: 120_000,
  },
});
