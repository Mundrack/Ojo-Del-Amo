import { readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";

/**
 * Toda Edge Function que el navegador llama con `supabase.functions.invoke`
 * contesta el preflight de CORS. En producción el gateway de Supabase no lo
 * contesta por ella y, sin eso, el navegador ni siquiera manda el POST; en la
 * pila local sí lo contesta Kong, así que las e2e no lo ven. Pasó con
 * `ai-weekly` y `sources-collect` (2026-10-15): «Preparar la semana» y
 * «Recolectar ahora» fallaban en el panel publicado. Esta prueba no necesita
 * red: lee el código.
 */
const SOURCE_DIRS = ["lib", "components", "app"];
const FUNCTIONS = "supabase/functions";
/** Formas aceptadas de contestar el preflight: la compartida, la de archivos privados o la propia. */
const PREFLIGHT_MARKERS = [
  "preflight(req)",
  "servePrivateFiles(",
  'req.method === "OPTIONS"',
];

function sourceFiles(dir: string): string[] {
  return readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) return sourceFiles(path);
    return /\.(ts|tsx)$/.test(name) ? [path] : [];
  });
}

/** Los nombres de las funciones que el código de la web invoca desde el navegador. */
function invokedFunctions(): string[] {
  const names = new Set<string>();
  for (const file of SOURCE_DIRS.flatMap(sourceFiles)) {
    const text = readFileSync(file, "utf8");
    for (const m of text.matchAll(/functions\.invoke\(\s*["']([a-z0-9-]+)["']/g))
      names.add(m[1]);
  }
  return [...names].sort();
}

describe("CORS de las Edge Functions que llama el navegador", () => {
  const invoked = invokedFunctions();

  it("encuentra las funciones que invoca la web", () => {
    expect(invoked).toEqual(
      expect.arrayContaining(["ai-weekly", "integrations", "sources-collect"])
    );
  });

  it.each(invoked)("%s contesta el preflight (OPTIONS)", (name) => {
    const index = readFileSync(join(FUNCTIONS, name, "index.ts"), "utf8");
    expect(PREFLIGHT_MARKERS.some((m) => index.includes(m))).toBe(true);
  });

  it("las respuestas de ai-weekly y sources-collect llevan las cabeceras CORS", () => {
    // Desde B7.2 las respuestas de ai-weekly (y de translate) salen de _shared/edge-admin.ts.
    const shared = readFileSync(join(FUNCTIONS, "_shared", "edge-admin.ts"), "utf8");
    const aiInfra = readFileSync(join(FUNCTIONS, "ai-weekly", "infra.ts"), "utf8");
    const sources = readFileSync(join(FUNCTIONS, "sources-collect", "index.ts"), "utf8");
    expect(shared).toContain("...CORS_HEADERS");
    expect(aiInfra).toContain('from "../_shared/edge-admin.ts"');
    expect(sources).toContain("...CORS_HEADERS");
  });
});
