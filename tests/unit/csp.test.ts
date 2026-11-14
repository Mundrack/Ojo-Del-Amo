import { describe, expect, it } from "vitest";
import { adminCsp, MAP_HOSTS, MODEL_HOSTS, originOf, publicCsp } from "@/lib/csp";

/**
 * H06: la CSP se movió de next.config.ts a lib/csp.ts sin cambiar nada; esa
 * cadena se compara carácter por carácter. H15b le suma, a propósito, los
 * mosaicos de OpenFreeMap (`img-src`, `connect-src`) y `worker-src 'self'
 * blob:` para MapLibre; nada más. F-178 le quita images.unsplash.com.
 */
const ORIGIN = "https://proyecto.supabase.co";

describe("CSP en lib/csp.ts (H06)", () => {
  it("producción: la política anterior más el mapa (H15b) y el WASM de Draco (H29)", () => {
    expect(publicCsp({ supabaseOrigin: ORIGIN, isDev: false })).toBe(
      "default-src 'self'; script-src 'self' 'unsafe-inline' 'wasm-unsafe-eval'; style-src 'self' 'unsafe-inline'; " +
        `img-src 'self' data: blob: https://proyecto.supabase.co ${MAP_HOSTS}; ` +
        "font-src 'self' data:; " +
        `connect-src 'self' https://proyecto.supabase.co wss://proyecto.supabase.co ${MAP_HOSTS}; ` +
        "worker-src 'self' blob:; " +
        "frame-ancestors 'none'; base-uri 'self'; form-action 'self'; object-src 'none'; " +
        "upgrade-insecure-requests"
    );
  });

  it("desarrollo: con 'unsafe-eval' y sin forzar https", () => {
    const dev = publicCsp({ supabaseOrigin: ORIGIN, isDev: true });
    expect(dev).toContain(
      "script-src 'self' 'unsafe-inline' 'wasm-unsafe-eval' 'unsafe-eval'"
    );
    expect(dev).not.toContain("upgrade-insecure-requests");
  });

  it("sin Supabase configurado no deja espacios sueltos", () => {
    const csp = publicCsp({ supabaseOrigin: "", isDev: false });
    expect(csp).toContain(`img-src 'self' data: blob: ${MAP_HOSTS};`);
    expect(csp).toContain(`connect-src 'self' ${MAP_HOSTS};`);
  });

  it("el panel (H10) suma WASM y Hugging Face; la pública no recibe nada de eso; las dos tienen el mapa", () => {
    const admin = adminCsp({ supabaseOrigin: ORIGIN, isDev: false });
    expect(admin).toContain("script-src 'self' 'unsafe-inline' 'wasm-unsafe-eval';");
    expect(admin).toContain(
      `connect-src 'self' https://proyecto.supabase.co wss://proyecto.supabase.co ${MAP_HOSTS} ${MODEL_HOSTS};`
    );
    expect(admin).toContain("worker-src 'self' blob:;");
    expect(admin).toContain("upgrade-insecure-requests");
    const pub = publicCsp({ supabaseOrigin: ORIGIN, isDev: false });
    // H29: la pública solo suma el WASM de Draco (mismo origen), nada de Hugging Face.
    expect(pub).toContain("wasm-unsafe-eval");
    expect(pub).not.toContain("huggingface");
    expect(pub).toContain("worker-src 'self' blob:;");
    expect(admin).toContain(MAP_HOSTS);
    // Un solo script de confianza: ninguna CDN de scripts.
    expect(admin).not.toContain("jsdelivr");
    expect(adminCsp({ supabaseOrigin: ORIGIN, isDev: true })).toContain(
      "script-src 'self' 'unsafe-inline' 'wasm-unsafe-eval' 'unsafe-eval';"
    );
  });

  it("originOf devuelve el origen o vacío", () => {
    expect(originOf("https://proyecto.supabase.co/rest/v1")).toBe(ORIGIN);
    expect(originOf("no es url")).toBe("");
    expect(originOf(undefined)).toBe("");
  });
});
