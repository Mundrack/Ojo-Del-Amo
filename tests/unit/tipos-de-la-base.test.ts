import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";

/**
 * Los tipos de la base (`lib/database.types.ts`) se regeneran con
 * `npm run types:gen` cada vez que cambia el esquema (docs/00, docs/08); el
 * paso «tipos» de `ci:local` y la revisión pesada de la CI los comparan con
 * los que genera la base, pero solo corren contra un Supabase local. Esta
 * prueba no necesita base: el generador lista toda función de `public` que
 * no es trigger, también las internas sin EXECUTE para la API, así que el
 * archivo nombra las mismas funciones que la lista blanca
 * (`scripts/funciones-publicas.json`), que `funciones-publicas.test.ts` ya
 * compara con las migraciones. Nació con F-85: la migración sumó
 * `receipt_claim` y `receipt_in_use` y los tipos no las tenían. Solo mira
 * los nombres; los argumentos y lo que devuelve cada una los sigue
 * comparando el paso «tipos».
 */
const types = readFileSync("lib/database.types.ts", "utf8");
const whitelist = JSON.parse(readFileSync("scripts/funciones-publicas.json", "utf8")) as {
  funciones: Record<string, unknown>;
};

describe("tipos de la base (lib/database.types.ts)", () => {
  it("nombran las mismas funciones de public que la lista blanca", () => {
    const start = types.indexOf("Functions: {");
    const end = types.indexOf("Enums: {", start);
    expect(start, "falta la sección Functions").toBeGreaterThan(-1);
    expect(end, "falta la sección Enums después de Functions").toBeGreaterThan(start);
    // El generador escribe cada función como `"nombre":` sola en su línea.
    const inTypes = [...types.slice(start, end).matchAll(/^\s*"(\w+)":$/gm)]
      .map((m) => m[1])
      .sort();
    const listed = [
      ...new Set(Object.keys(whitelist.funciones).map((sig) => sig.replace(/\(.*$/, ""))),
    ].sort();
    expect(inTypes).toEqual(listed);
  });
});
