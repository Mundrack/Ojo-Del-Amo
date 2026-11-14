import { describe, expect, it } from "vitest";
import {
  adminCsp,
  createNonce,
  CSP_REPORT_PATH,
  isAdminPath,
  publicCsp,
  pageCsp,
} from "@/lib/csp";
import { parseCspReports } from "@/lib/csp-report-pure";
import { isLocalHttp } from "@/lib/local-http";

/**
 * H32: la CSP con nonce que el proxy pone en cada página. La de los archivos
 * estáticos (sin nonce) no cambia: la cuida `csp.test.ts`.
 */
const OPTIONS = { supabaseOrigin: "https://proyecto.supabase.co", isDev: false };

describe("CSP con nonce", () => {
  it("cambia 'unsafe-inline' por el nonce y 'strict-dynamic' solo en script-src", () => {
    const withNonce = publicCsp({ ...OPTIONS, nonce: "abc123" });
    expect(withNonce).toContain(
      "script-src 'self' 'nonce-abc123' 'strict-dynamic' 'wasm-unsafe-eval';"
    );
    expect(withNonce).not.toMatch(/script-src[^;]*'unsafe-inline'/);
    // Los estilos siguen con 'unsafe-inline' (framer-motion, Recharts, sonner).
    expect(withNonce).toContain("style-src 'self' 'unsafe-inline'");
    // Sin nonce, la política obligatoria de siempre.
    expect(publicCsp(OPTIONS)).toContain(
      "script-src 'self' 'unsafe-inline' 'wasm-unsafe-eval';"
    );
  });

  it("el panel conserva WASM y Hugging Face también con nonce", () => {
    const admin = adminCsp({ ...OPTIONS, nonce: "n" });
    expect(admin).toContain(
      "script-src 'self' 'nonce-n' 'strict-dynamic' 'wasm-unsafe-eval';"
    );
    expect(admin).toContain("https://huggingface.co");
  });

  it("pageCsp elige la política por la ruta y manda los informes al colector", () => {
    const pub = pageCsp(OPTIONS, "x", "/menu");
    const adm = pageCsp(OPTIONS, "x", "/admin/finanzas");
    expect(pub.endsWith(`; report-uri ${CSP_REPORT_PATH}`)).toBe(true);
    // H29: la pública también lleva el WASM (Draco); la del panel, además, Hugging Face.
    expect(pub).toContain("wasm-unsafe-eval");
    expect(pub).not.toContain("huggingface");
    expect(adm).toContain("wasm-unsafe-eval");
    expect(isAdminPath("/admin")).toBe(true);
    expect(isAdminPath("/administracion")).toBe(false);
  });

  it("cada nonce es nuevo y de 128 bits en base64", () => {
    const a = createNonce();
    const b = createNonce();
    expect(a).not.toBe(b);
    expect(a).toMatch(/^[A-Za-z0-9+/]{22}==$/);
  });
});

describe("parseCspReports", () => {
  it("reduce un informe de report-uri a directiva, origen, ruta y archivo", () => {
    const body = JSON.stringify({
      "csp-report": {
        "document-uri": "https://ojo-del-amo.vercel.app/pedido/abc?nuevo=1&tel=0999",
        "effective-directive": "script-src-elem",
        "blocked-uri": "https://evil.example/x.js?token=1",
        "source-file": "https://ojo-del-amo.vercel.app/_next/static/chunks/a.js?v=2",
        "line-number": 12,
      },
    });
    expect(parseCspReports(body)).toEqual([
      {
        directive: "script-src-elem",
        blocked: "https://evil.example",
        page: "/pedido/abc",
        source: "/_next/static/chunks/a.js:12",
      },
    ]);
  });

  it("entiende la API de Reporting y las palabras clave", () => {
    const body = JSON.stringify([
      {
        type: "csp-violation",
        body: {
          documentURL: "https://ojo-del-amo.vercel.app/",
          effectiveDirective: "script-src-elem",
          blockedURL: "inline",
        },
      },
    ]);
    expect(parseCspReports(body)).toEqual([
      { directive: "script-src-elem", blocked: "inline", page: "/", source: "" },
    ]);
  });

  it("descarta lo que no entiende", () => {
    expect(parseCspReports("no es json")).toEqual([]);
    expect(parseCspReports(JSON.stringify({ otra: 1 }))).toEqual([]);
  });
});

describe("CSP por http en la propia máquina (T3, B9.4)", () => {
  it("solo http a localhost, 127.0.0.1 o ::1 cuenta como local", () => {
    expect(isLocalHttp(new URL("http://127.0.0.1:3000/menu"))).toBe(true);
    expect(isLocalHttp(new URL("http://localhost:3000/"))).toBe(true);
    expect(isLocalHttp(new URL("http://[::1]:3000/"))).toBe(true);
    expect(isLocalHttp(new URL("https://localhost:3000/"))).toBe(false);
    expect(isLocalHttp(new URL("http://ojodelamo.com/"))).toBe(false);
    expect(isLocalHttp(new URL("https://ojodelamo.com/"))).toBe(false);
    expect(isLocalHttp(new URL("http://192.168.100.213:3000/"))).toBe(false);
  });

  it("sin subir a https solo por http local; en producción la directiva sigue", () => {
    const local = pageCsp({ ...OPTIONS, localHttp: true }, "n", "/menu");
    expect(local).not.toContain("upgrade-insecure-requests");
    expect(pageCsp(OPTIONS, "n", "/menu")).toContain("upgrade-insecure-requests");
    expect(pageCsp({ ...OPTIONS, localHttp: false }, "n", "/admin")).toContain(
      "upgrade-insecure-requests"
    );
    // Todo lo demás de la política no cambia.
    expect(local.replace("; report-uri", "; upgrade-insecure-requests; report-uri")).toBe(
      pageCsp(OPTIONS, "n", "/menu")
    );
  });
});
