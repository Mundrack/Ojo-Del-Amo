import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";

/**
 * Regla S12 (docs/00, H06c): `scripts/funciones-publicas.json` es la lista
 * blanca de qué función de `public` ejecuta cada rol por la API. Esta prueba
 * no necesita base: lee las migraciones y comprueba que la lista cubre toda
 * función que no sea trigger, y que la matriz rol × función del script de
 * verificación (§4b) tiene una fila por cada una. Los privilegios reales los
 * compara `scripts/verificar-privilegios.mjs` en la CI (hallazgo
 * seguridad-bd-9 / pruebas-4 de docs/26).
 */
const MIGRATIONS = "supabase/migrations";
const whitelist = JSON.parse(readFileSync("scripts/funciones-publicas.json", "utf8")) as {
  funciones: Record<string, { roles: string[]; por_que: string }>;
};
const script = readFileSync("scripts/verificar-esquema.mjs", "utf8");

/** Funciones de `public` que existen al final de todas las migraciones, sin las de trigger. */
function functionsFromMigrations(): Set<string> {
  const sql = readdirSync(MIGRATIONS)
    .filter((f) => f.endsWith(".sql"))
    .sort()
    .map((f) => readFileSync(join(MIGRATIONS, f), "utf8"))
    .join("\n");
  const alive = new Map<string, boolean>(); // nombre → es trigger
  const re =
    /\b(create\s+(?:or\s+replace\s+)?function|drop\s+function(?:\s+if\s+exists)?)\s+public\.(\w+)/gi;
  for (const m of sql.matchAll(re)) {
    const name = m[2];
    if (/^drop/i.test(m[1])) {
      alive.delete(name);
      continue;
    }
    // Solo la cabecera de esta función (hasta su cuerpo): una función corta
    // no hereda el «returns trigger» de la que viene detrás (F-140).
    const head = sql.slice(m.index ?? 0, (m.index ?? 0) + 600).split(/\bas\s+\$/i)[0];
    alive.set(name, /\)\s*returns\s+trigger\b/i.test(head));
  }
  return new Set([...alive].filter(([, isTrigger]) => !isTrigger).map(([n]) => n));
}

const listed = new Map(
  Object.keys(whitelist.funciones).map((sig) => [sig.replace(/\(.*$/, ""), sig])
);

describe("lista blanca de funciones (S12)", () => {
  it("cubre toda función de public que no es trigger, y nada más", () => {
    const inMigrations = [...functionsFromMigrations()].sort();
    const inList = [...listed.keys()].sort();
    expect(inList).toEqual(inMigrations);
  });

  it("cada fila dice quién la ejecuta y por qué, con roles válidos", () => {
    for (const [sig, row] of Object.entries(whitelist.funciones)) {
      expect(row.por_que, sig).toBeTruthy();
      for (const role of row.roles)
        expect(["anon", "authenticated"], sig).toContain(role);
    }
  });

  it("la matriz rol × función del script de verificación tiene una fila por función", () => {
    const matrix = script.slice(
      script.indexOf("const MATRIX = ["),
      script.indexOf("];", script.indexOf("const MATRIX = ["))
    );
    expect(matrix.length).toBeGreaterThan(0);
    for (const name of listed.keys()) {
      // Prettier parte las filas largas en varias líneas: `[\n "nombre",`.
      expect(matrix, `falta ["${name}", …] en la matriz §4b`).toMatch(
        new RegExp(`\\[\\s*"${name}",`)
      );
    }
  });
});
