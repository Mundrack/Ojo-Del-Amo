import { readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";

/**
 * C3 de docs/00 (sin números mágicos ni copias; D107): un día en
 * milisegundos se escribe una sola vez, `DAY_MS` de `lib/time-pure.ts`. Había
 * diecisiete copias con tres nombres. Esta guarda falla si vuelve a aparecer
 * el número en la app.
 */
const DIRS = ["app", "components", "lib"];
const ONLY = "lib/time-pure.ts";
const DAY_IN_MS = /\b86_?400_?000\b|\b24\s*\*\s*60\s*\*\s*60\s*\*\s*1000\b/;
/**
 * Excepciones, con su porqué:
 * - `lib/ai/weekly.ts` se espeja tal cual en las Edge Functions (Deno);
 *   cambiarlo pide regenerar la copia de `supabase/functions/_shared`.
 * - `lib/branches-pure.ts` es de sucursales, que está cambiando el lote 5:
 *   quien lo integre puede importar `DAY_MS` y quitar la excepción.
 * - `lib/legal-consent-pure.ts`: `MAX_CLOCK_SKEW_MS` es la tolerancia del
 *   reloj del navegador, otra cosa aunque hoy valga un día.
 */
const EXCEPTIONS = [
  "lib/ai/weekly.ts",
  "lib/branches-pure.ts",
  "lib/legal-consent-pure.ts",
];

function sourceFiles(dir: string): string[] {
  return readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) return sourceFiles(path);
    return /\.tsx?$/.test(name) ? [path.replace(/\\/g, "/")] : [];
  });
}

const withDayMs = DIRS.flatMap(sourceFiles).filter((f) =>
  DAY_IN_MS.test(readFileSync(f, "utf8"))
);

describe("un día en milisegundos se escribe una vez (C3, D107)", () => {
  it("solo lib/time-pure.ts lo define, fuera de las excepciones", () => {
    expect(withDayMs.filter((f) => !EXCEPTIONS.includes(f))).toEqual([ONLY]);
  });

  it("cada excepción todavía hace falta (si ya no lo escribe, se quita de la lista)", () => {
    for (const file of EXCEPTIONS) expect(withDayMs, file).toContain(file);
  });
});
