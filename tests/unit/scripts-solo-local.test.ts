import { spawnSync } from "node:child_process";
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";

/**
 * Regla B13 (docs/00, F-176): un script que escribe en la base o gasta la IA
 * del servidor se detiene si la base no es la de esta máquina, salvo con
 * --allow-remote. `.env.local` puede apuntar a producción. Se corren de
 * verdad con una URL inventada: así también falla si un script deja de
 * cargar en Node (F-177: un import con el alias `@/lib` rompía
 * `npm run recetas:importar` y Vitest no lo veía).
 */
const REMOTE_ENV = {
  NEXT_PUBLIC_SUPABASE_URL: "https://ejemplo.supabase.co",
  NEXT_PUBLIC_SUPABASE_ANON_KEY: "clave-de-prueba",
};
const SCRIPT_TIMEOUT_MS = 30_000;
const TEST_TIMEOUT_MS = 60_000;

function runAgainstRemote(script: string, args: string[]) {
  const env: NodeJS.ProcessEnv = { ...process.env, ...REMOTE_ENV };
  delete env.ADMIN_EMAIL;
  delete env.ADMIN_PASSWORD;
  return spawnSync(
    process.execPath,
    ["--disable-warning=MODULE_TYPELESS_PACKAGE_JSON", join("scripts", script), ...args],
    { env, input: "", encoding: "utf8", timeout: SCRIPT_TIMEOUT_MS }
  );
}

describe("los scripts que escriben se detienen fuera del Supabase local (B13)", () => {
  const cases: [string, string[]][] = [
    ["traducir-carta.mjs", ["en"]],
    ["importar-recetas.mjs", ["recetas.csv", "--aplicar"]],
    ["completar-i18n.mjs", ["--engine", "ai", "fr", "--limite", "1"]],
  ];
  for (const [script, args] of cases) {
    it(
      `${script} no sigue sin --allow-remote`,
      () => {
        const run = runAgainstRemote(script, args);
        expect(run.stderr, run.stderr).toContain("no es local: agrega --allow-remote");
        expect(run.status).toBe(1);
      },
      TEST_TIMEOUT_MS
    );
  }

  it("todo script que entra a la base tiene la guardia", () => {
    const writers = readdirSync("scripts")
      .filter((f) => f.endsWith(".mjs") && f !== "sesion-admin.mjs")
      .filter((f) =>
        /adminSession\(|createClient\(/.test(readFileSync(join("scripts", f), "utf8"))
      );
    expect(writers.length).toBeGreaterThan(3);
    for (const f of writers)
      expect(readFileSync(join("scripts", f), "utf8"), f).toMatch(
        /assertLocalOrAllowed|allow-remote/
      );
  });
});
