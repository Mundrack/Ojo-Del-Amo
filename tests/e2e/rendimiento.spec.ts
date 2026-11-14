import { gzipSync } from "node:zlib";
import { expect, test, type APIRequestContext } from "@playwright/test";
import { HAS_ADMIN, loginAdmin, NO_ADMIN_REASON } from "./helpers";

/**
 * H33 (PERF-07 y PERF-14 de docs/11): presupuesto de JavaScript inicial.
 * Se suma, comprimido con gzip, cada `<script src>` del HTML: lo que el
 * navegador descarga antes de poder usar la página. Lo que baja después del
 * primer pintado (gráficos, avisos de pedidos, cliente de Supabase en la web)
 * no cuenta. Si una prueba falla, algo pesado volvió a la carga inicial.
 */
const KB = 1024;
// Antes de H33 (producción, 2026-10-11): portada 381 kB, /pedido 395,
// /admin/ordenes 400 y /admin/finanzas 505. Después: 243, 255, 255 y 236.
// Los topes dejan ~10 kB de margen; el de Finanzas es la meta de docs/21.
const BUDGET_KB = {
  public: 265,
  admin: 265,
  finance: 250,
};

async function initialJsKb(request: APIRequestContext, path: string): Promise<number> {
  const html = await (await request.get(path)).text();
  const srcs = new Set(
    Array.from(html.matchAll(/<script[^>]*\ssrc="([^"]+)"/g), (m) => m[1])
  );
  let total = 0;
  for (const src of srcs) total += gzipSync(await (await request.get(src)).body()).length;
  return Math.round(total / KB);
}

test("la web pública cabe en su presupuesto de JavaScript inicial", async ({
  request,
}) => {
  for (const path of ["/", "/menu", "/pedido"]) {
    const kb = await initialJsKb(request, path);
    test.info().annotations.push({ type: "js", description: `${path}: ${kb} kB` });
    expect(kb, path).toBeLessThanOrEqual(BUDGET_KB.public);
  }
});

/**
 * H33 (mensajes por página): la web pública no manda al navegador los textos
 * del panel (eran dos tercios de messages/*.json); el panel sí los recibe. Un
 * texto que solo existe en el panel (Gerencia → Auditoría):
 */
const PANEL_ONLY_TEXT = "Solo se agregan filas: nadie puede editarlas ni borrarlas";

test("la web pública no manda los textos del panel", async ({ request }) => {
  for (const path of ["/", "/menu", "/pedido"]) {
    const html = await (await request.get(path)).text();
    expect(html, path).not.toContain(PANEL_ONLY_TEXT);
  }
});

test("el panel recibe sus textos", async ({ page }) => {
  test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
  await loginAdmin(page);
  const html = await (await page.request.get("/admin/ordenes")).text();
  expect(html).toContain(PANEL_ONLY_TEXT);
});

test("el panel cabe en su presupuesto de JavaScript inicial", async ({ page }) => {
  test.skip(!HAS_ADMIN, NO_ADMIN_REASON);
  await loginAdmin(page);
  for (const path of ["/admin", "/admin/ordenes", "/admin/marketing/explorador"]) {
    const kb = await initialJsKb(page.request, path);
    test.info().annotations.push({ type: "js", description: `${path}: ${kb} kB` });
    expect(kb, path).toBeLessThanOrEqual(BUDGET_KB.admin);
  }
  for (const path of ["/admin/finanzas", "/admin/finanzas/comparativo"]) {
    const kb = await initialJsKb(page.request, path);
    test.info().annotations.push({ type: "js", description: `${path}: ${kb} kB` });
    expect(kb, path).toBeLessThanOrEqual(BUDGET_KB.finance);
  }
});
