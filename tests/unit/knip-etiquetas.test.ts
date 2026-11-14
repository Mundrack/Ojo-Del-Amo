import { readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";

/**
 * D107.4: `knip --production` (en `npm run dead-code`) falla con una
 * exportación que solo usan las pruebas. Las excepciones se marcan con JSDoc
 * y son una lista cerrada: `@internal` (knip no las cuenta en producción) y
 * `@public` (las usa un camino que knip no sigue). Agregar otra pide enmendar
 * D107; esta prueba falla si aparece una etiqueta fuera de la lista o si una
 * de la lista ya no está. También fija lo que hace útil al modo producción en
 * `knip.json` (D107.6).
 */
const DIRS = ["app", "components", "lib", "i18n"];
const TAG = /@(internal|public)\b/g;
/** Una etiqueta dentro del JSDoc que va justo antes de una exportación. */
const TAGGED_EXPORT =
  /\/\*\*((?:(?!\*\/)[\s\S])*)\*\/\s*export\s+(?:async\s+)?(?:function|const|class|let|type|interface|enum)\s+(\w+)/g;

/** La lista cerrada de D107.4: etiqueta, archivo y exportación. */
const ALLOWED = [
  "@internal i18n/pending.ts PANEL_BLOCKING_REASONS",
  "@internal lib/cart-store.ts getCart",
  "@internal lib/legal-watch-rules.ts detectOnPage",
  "@public lib/translate/dish-queue.ts addSummaries",
  "@public lib/translate/dish-queue.ts queueOutcome",
  "@public lib/translate/dish-queue.ts runDishQueue",
];

function sourceFiles(dir: string): string[] {
  return readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) return sourceFiles(path);
    return /\.tsx?$/.test(name) ? [path.replace(/\\/g, "/")] : [];
  });
}

function tags(): { tagged: string[]; total: number } {
  const tagged: string[] = [];
  let total = 0;
  for (const file of DIRS.flatMap(sourceFiles)) {
    const text = readFileSync(file, "utf8");
    total += [...text.matchAll(TAG)].length;
    for (const m of text.matchAll(TAGGED_EXPORT)) {
      for (const t of m[1].matchAll(TAG)) tagged.push(`@${t[1]} ${file} ${m[2]}`);
    }
  }
  return { tagged: tagged.sort(), total };
}

describe("las excepciones de knip son la lista cerrada de D107.4", () => {
  it("las etiquetas @internal y @public son exactamente las de la lista", () => {
    const { tagged, total } = tags();
    expect(tagged).toEqual([...ALLOWED].sort());
    // Una etiqueta suelta (no en el JSDoc de una exportación) tampoco vale.
    expect(total).toBe(ALLOWED.length);
  });
});

describe("knip.json analiza la producción (D107.6)", () => {
  const knip = JSON.parse(readFileSync("knip.json", "utf8")) as {
    entry: string[];
    project: string[];
    exclude?: string[];
    ignoreExportsUsedInFile?: boolean;
  };

  it("las entradas y el proyecto de la app llevan «!»; las pruebas, no", () => {
    for (const pattern of knip.entry.filter((p) => !p.startsWith("tests/"))) {
      expect(pattern.endsWith("!"), pattern).toBe(true);
    }
    expect(knip.entry).toContain("tests/**/*.ts");
    for (const pattern of knip.project) expect(pattern.endsWith("!"), pattern).toBe(true);
  });

  it("los espejos de la IA son entrada y lib/demo queda fuera de producción", () => {
    expect(knip.entry).toContain("lib/ai/*.ts!");
    expect(knip.project).toContain("!lib/demo/**!");
    expect(knip.project).toContain("i18n/**/*.ts!");
  });

  it("no apaga los tipos y npm run dead-code corre los dos modos", () => {
    expect(knip.exclude ?? []).not.toContain("types");
    expect(knip.ignoreExportsUsedInFile).toBe(true);
    const pkg = JSON.parse(readFileSync("package.json", "utf8")) as {
      scripts: Record<string, string>;
    };
    expect(pkg.scripts["dead-code"]).toBe("knip && knip --production");
    expect(pkg.scripts.check).toContain("npm run dead-code");
  });
});
