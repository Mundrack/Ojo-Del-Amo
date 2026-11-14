import { readdirSync, readFileSync, statSync } from "node:fs";
import { join, relative } from "node:path";
import { describe, expect, it } from "vitest";

/**
 * JSDoc en `lib/` (H31b, docs/21): toda función exportada lleva un comentario
 * `/** … *\/` justo encima que dice qué hace. Los tipos generados
 * (`database.types.ts`) no cuentan.
 */
const EXPORTED_FUNCTION =
  /^export (async )?function |^export const [A-Za-z_]+ = (async )?\(/;

function files(dir: string): string[] {
  return readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) return files(path);
    const generated = name === "database.types.ts" || name.endsWith(".d.ts");
    return /\.(ts|tsx)$/.test(name) && !generated ? [path] : [];
  });
}

describe("JSDoc en lib/", () => {
  it("toda función exportada tiene un comentario /** … */ encima", () => {
    const missing: string[] = [];
    for (const file of files("lib")) {
      const lines = readFileSync(file, "utf8").split("\n");
      lines.forEach((line, i) => {
        if (!EXPORTED_FUNCTION.test(line)) return;
        let j = i - 1;
        while (j >= 0 && lines[j].trim() === "") j--;
        if (j < 0 || !lines[j].trim().endsWith("*/")) {
          missing.push(`${relative(".", file)}:${i + 1}`);
        }
      });
    }
    expect(missing).toEqual([]);
  });
});
