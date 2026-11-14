import { readdirSync, readFileSync, statSync } from "node:fs";
import { join, relative } from "node:path";
import { describe, expect, it } from "vitest";

/**
 * Criterio de H31b (cierre de la Fase 5, docs/21): ningún componente ni página
 * llama a Supabase. Las lecturas van en módulos de servidor de `lib/` y las
 * escrituras del navegador en `lib/services/`. Esta prueba falla si una
 * llamada `.from(` o `.rpc(` vuelve a aparecer en `components/` o `app/`
 * (`Array.from(` no cuenta).
 */
const ROOTS = ["components", "app"];
const CALL = /\.(from|rpc)\(/;
const NOT_SUPABASE = /Array\.from\(/g;

function files(dir: string): string[] {
  return readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) return files(path);
    return /\.(ts|tsx)$/.test(name) ? [path] : [];
  });
}

describe("sin llamadas a Supabase en componentes y páginas", () => {
  it("components/ y app/ no llaman a .from( ni a .rpc(", () => {
    const offenders: string[] = [];
    for (const root of ROOTS) {
      for (const file of files(root)) {
        readFileSync(file, "utf8")
          .split("\n")
          .forEach((line, i) => {
            if (CALL.test(line.replace(NOT_SUPABASE, "")))
              offenders.push(`${relative(".", file)}:${i + 1}`);
          });
      }
    }
    expect(offenders).toEqual([]);
  });
});
