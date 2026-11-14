/**
 * T6 (B9.4): Lighthouse sobre la app LOCAL (`next start` en 127.0.0.1:3000,
 * con el build de `ci:local`), con el perfil de celular de Lighthouse: la
 * portada, la carta y el pedido. Mide accesibilidad, buenas prácticas, SEO y
 * rendimiento; el rendimiento en la laptop no se compara con el de
 * producción (otra máquina, otra red), los otros tres sí. Guarda el resumen
 * en docs/historial/pruebas/ y falla si accesibilidad o SEO bajan de 90.
 *
 * Usa el Chromium de Playwright y Lighthouse por npx, con la versión fija
 * (sin dependencia nueva). Uso, con la app servida:
 *   node scripts/medir-lighthouse.mjs
 */
import { execFileSync } from "node:child_process";
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { chromium } from "@playwright/test";

const BASE = "http://127.0.0.1:3000";
const PAGES = ["/", "/menu", "/pedido"];
const LIGHTHOUSE = "lighthouse@12.8.2";
const CATEGORIES = ["accessibility", "best-practices", "seo", "performance"];
/** Lo mínimo que se pide en accesibilidad y SEO (el plan: ≥ 90). */
const MIN_SCORE = 90;
const PERCENT = 100;
const HISTORY_DIR = "docs/historial/pruebas";
const IS_WINDOWS = process.platform === "win32";

/** Las notas de una página, de 0 a 100. */
function measure(path, dir) {
  const out = join(dir, `${PAGES.indexOf(path)}.json`);
  execFileSync(
    IS_WINDOWS ? "npx.cmd" : "npx",
    [
      "--yes",
      LIGHTHOUSE,
      `${BASE}${path}`,
      "--quiet",
      "--output=json",
      `--output-path=${out}`,
      `--only-categories=${CATEGORIES.join(",")}`,
      "--chrome-flags=--headless=new",
    ],
    {
      env: { ...process.env, CHROME_PATH: chromium.executablePath() },
      stdio: ["ignore", "ignore", "inherit"],
      shell: IS_WINDOWS,
    }
  );
  const report = JSON.parse(readFileSync(out, "utf8"));
  return Object.fromEntries(
    CATEGORIES.map((c) => [c, Math.round((report.categories[c]?.score ?? 0) * PERCENT)])
  );
}

const dir = mkdtempSync(join(tmpdir(), "lighthouse-"));
try {
  const results = {};
  for (const path of PAGES) {
    results[path] = measure(path, dir);
    console.log(`${path}: ${JSON.stringify(results[path])}`);
  }
  const low = Object.entries(results).flatMap(([path, s]) =>
    ["accessibility", "seo"]
      .filter((c) => s[c] < MIN_SCORE)
      .map((c) => `${path} ${c} ${s[c]}`)
  );
  const at = new Date();
  mkdirSync(HISTORY_DIR, { recursive: true });
  const name = `lighthouse-local-${at.toISOString().slice(0, 10)}.json`;
  writeFileSync(
    join(HISTORY_DIR, name),
    `${JSON.stringify(
      {
        prueba: "Lighthouse en la app local, perfil de celular (T6)",
        fecha: at.toISOString(),
        lighthouse: LIGHTHOUSE,
        nota: "El rendimiento es de la laptop: no se compara con producción.",
        resultados: results,
        bajo_el_minimo: low,
      },
      null,
      2
    )}\n`
  );
  console.log(`Resumen guardado en ${HISTORY_DIR}/${name}.`);
  if (low.length > 0) {
    console.error(`Bajo ${MIN_SCORE}: ${low.join("; ")}`);
    process.exitCode = 1;
  }
} finally {
  rmSync(dir, { recursive: true, force: true });
}
