import { expect, test, type Page } from "@playwright/test";
import { acceptNotice, HAS_ADMIN, loginAdmin, NO_ADMIN_REASON, settle } from "./helpers";

/**
 * H32: la CSP obligatoria de cada página lleva un nonce distinto por
 * petición, `'strict-dynamic'`, ningún `'unsafe-inline'` en `script-src` y el
 * colector de informes. Todos los scripts de la página llevan el nonce y
 * ninguna pantalla provoca una violación.
 */
const PUBLIC_PAGES = ["/", "/menu", "/pedido", "/mis-pedidos", "/privacidad"];
const ADMIN_PAGES = [
  "/admin",
  "/admin/ordenes",
  "/admin/finanzas",
  "/admin/marketing",
  "/admin/configuracion/idiomas",
];

/** Anota en la página cada violación de CSP que dispara el navegador. */
async function watchViolations(page: Page) {
  await page.addInitScript(() => {
    const w = window as unknown as { __csp: string[] };
    w.__csp = [];
    document.addEventListener("securitypolicyviolation", (e) => {
      // Solo el origen: la consulta puede traer claves (el apikey del Realtime).
      let blocked = e.blockedURI;
      try {
        blocked = new URL(e.blockedURI).origin;
      } catch {
        /* «inline», «eval»…: se deja tal cual */
      }
      w.__csp.push(`${e.disposition} ${e.effectiveDirective} ${blocked}`);
    });
  });
}

async function violationsOn(page: Page, path: string): Promise<string[]> {
  await page.goto(path);
  // Lote 6 (r4): sin margen fijo. Primero React toma la página (settle) y
  // después se espera a que no quede ningún pedido de red, para que los
  // chunks diferidos ya hayan cargado (y violado la CSP, si fuera el caso).
  await settle(page);
  await page.waitForLoadState("networkidle");
  const found = await page.evaluate(
    () => (window as unknown as { __csp?: string[] }).__csp ?? []
  );
  return found.map((v) => `${path} · ${v}`);
}

test("la CSP obligatoria lleva un nonce nuevo por petición y todos los scripts lo llevan", async ({
  request,
}) => {
  const first = await request.get("/");
  const second = await request.get("/");
  const csp = first.headers()["content-security-policy"] ?? "";
  expect(csp).toMatch(/script-src 'self' 'nonce-[A-Za-z0-9+/=]+' 'strict-dynamic'/);
  expect(csp).not.toMatch(/script-src[^;]*'unsafe-inline'/);
  expect(csp).toContain("report-uri /api/csp-report");
  expect(first.headers()["content-security-policy-report-only"]).toBeUndefined();
  const nonceOf = (h: string) => h.match(/'nonce-([^']+)'/)?.[1];
  const nonce = nonceOf(csp);
  expect(nonce).not.toBe(nonceOf(second.headers()["content-security-policy"] ?? ""));
  // Todo <script> ejecutable lleva el nonce de la cabecera (el JSON-LD no se
  // ejecuta y no lo necesita). Así se vio fallar en Vercel el 2026-10-11.
  const html = await first.text();
  const scripts = [...html.matchAll(/<script\b[^>]*>/g)]
    .map((m) => m[0])
    .filter((tag) => !tag.includes('type="application/ld+json"'));
  expect(scripts.length).toBeGreaterThan(0);
  expect(scripts.filter((tag) => !tag.includes(`nonce="${nonce}"`))).toEqual([]);
});

test("el colector acepta un informe y rechaza uno demasiado grande", async ({
  request,
}) => {
  const ok = await request.post("/api/csp-report", {
    headers: { "Content-Type": "application/csp-report" },
    data: JSON.stringify({
      "csp-report": {
        "document-uri": "http://127.0.0.1:3000/",
        "effective-directive": "script-src-elem",
        "blocked-uri": "inline",
      },
    }),
  });
  expect(ok.status()).toBe(204);
  const big = await request.post("/api/csp-report", {
    headers: { "Content-Type": "application/csp-report" },
    data: "x".repeat(20_000),
  });
  expect(big.status()).toBe(413);
});

test("la web pública no provoca violaciones de la CSP con nonce", async ({ page }) => {
  await watchViolations(page);
  await page.goto("/");
  await acceptNotice(page);
  const found: string[] = [];
  for (const path of PUBLIC_PAGES) found.push(...(await violationsOn(page, path)));
  expect(found).toEqual([]);
});

test("el panel no provoca violaciones de la CSP con nonce", async ({ page }) => {
  test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
  test.setTimeout(90_000);
  await watchViolations(page);
  await loginAdmin(page);
  const found: string[] = [];
  for (const path of ADMIN_PAGES) found.push(...(await violationsOn(page, path)));
  expect(found).toEqual([]);
});
