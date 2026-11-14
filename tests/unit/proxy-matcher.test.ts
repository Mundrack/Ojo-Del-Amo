import { describe, expect, it, vi } from "vitest";
import * as pageStaticInfo from "next/dist/build/analysis/get-page-static-info";
import nextConfig from "@/next.config";

vi.mock("@/lib/supabase/middleware", () => ({ updateSession: vi.fn() }));

import { config } from "@/proxy";

/**
 * F-348 (H32 y S9 de docs/00): el proxy (la sesión de Supabase y la CSP con
 * nonce de cada página) no corre en los archivos estáticos de public/. La
 * expresión sale de la misma función con la que Next convierte el `matcher`
 * al compilar (`getMiddlewareMatchers`, interna: no está en sus tipos, y si
 * un Next nuevo la mueve, esta prueba falla al importarla y se actualiza).
 * Las páginas reales y su CSP las cuida tests/e2e/csp.spec.ts.
 */
type Matcher = { regexp: string; missing?: unknown };
const { getMiddlewareMatchers } = pageStaticInfo as unknown as {
  getMiddlewareMatchers: (matcher: unknown, nextConfig: object) => Matcher[];
};

const [matcher] = getMiddlewareMatchers(config.matcher, {});
const runsOn = (path: string) => new RegExp(matcher.regexp).test(path);

describe("proxy.ts: dónde corre (F-348)", () => {
  it.each([
    "/",
    "/menu",
    "/pedido",
    "/pedido/3f1c9a52-1b2c-4d5e-8f90-123456789abc",
    "/admin",
    "/admin/menu",
    "/ingreso",
    // Una página que no existe recibe la 404 con su CSP, termine como termine.
    "/no-existe.js",
    "/sw.jsx",
  ])("corre en la página %s", (path) => {
    expect(runsOn(path)).toBe(true);
  });

  it.each([
    "/draco/draco_decoder.js",
    "/draco/draco_decoder.wasm",
    "/draco/draco_wasm_wrapper.js",
    "/ort/ort-wasm-simd-threaded.mjs",
    "/ort/ort-wasm-simd-threaded.jsep.wasm",
    "/modelos/kit-porciones.glb",
    "/sw.js",
  ])("no corre en el archivo estático %s (F-348)", (path) => {
    expect(runsOn(path)).toBe(false);
  });

  it.each([
    "/_next/static/chunks/main.js",
    "/maplibre/maplibre-gl-worker.mjs",
    "/favicon.ico",
    "/sitemap.xml",
    "/robots.txt",
    "/api/health",
    "/api/csp-report",
    "/hero-parrilla.webp",
    "/og-default.jpg",
  ])("sigue sin correr en %s", (path) => {
    expect(runsOn(path)).toBe(false);
  });

  it("sigue sin correr en los prefetch del router", () => {
    expect(matcher.missing).toEqual([
      { type: "header", key: "next-router-prefetch" },
      { type: "header", key: "purpose", value: "prefetch" },
    ]);
  });
});

describe("next.config.ts: el service worker conserva una CSP (F-348)", () => {
  type Rule = { source: string; headers: { key: string; value: string }[] };
  const csp = (rule: Rule | undefined) =>
    rule?.headers.find((h) => h.key === "Content-Security-Policy")?.value;

  it("sw.js lleva la política pública sin nonce, la misma de /_next/static", async () => {
    const rules = (await nextConfig.headers?.()) as Rule[];
    const sw = csp(rules.find((r) => r.source === "/sw.js"));
    expect(sw).toBeTruthy();
    expect(sw).toBe(csp(rules.find((r) => r.source === "/_next/static/:path*")));
    expect(sw).not.toContain("nonce-");
  });

  it("las páginas siguen sin CSP en next.config.ts: la pone el proxy (H32)", async () => {
    const rules = (await nextConfig.headers?.()) as Rule[];
    expect(csp(rules.find((r) => r.source === "/(.*)"))).toBeUndefined();
  });
});
