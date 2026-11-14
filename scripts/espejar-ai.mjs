#!/usr/bin/env node
/**
 * Espejo de `lib/ai` para la Edge Function `ai-weekly` (H23b, docs/16 §8):
 * copia los módulos puros a supabase/functions/_shared/ai/ y empaqueta los
 * textos de ai/ en skills-text.ts, porque la función corre en Deno sin ver
 * el resto del repo. Se corre después de tocar lib/ai o ai/:
 *
 *   npm run ai:espejo            escribe lo que falte o cambió
 *   npm run ai:espejo -- --check solo compara (sale con 1 si difiere)
 *
 * tests/unit/ai-espejo.test.ts hace la misma comparación en `npm run check`.
 */
import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { mirrorFiles } from "../lib/ai/mirror.ts";

const root = process.cwd();
const check = process.argv.includes("--check");
let stale = 0;
for (const file of mirrorFiles(root)) {
  const target = join(root, file.path);
  const current = existsSync(target) ? readFileSync(target, "utf8") : null;
  if (current === file.content) continue;
  stale += 1;
  if (check) {
    console.log(`desactualizado: ${file.path}`);
    continue;
  }
  mkdirSync(dirname(target), { recursive: true });
  writeFileSync(target, file.content);
  console.log(`escrito: ${file.path}`);
}
if (check && stale > 0) {
  console.error(`${stale} archivo(s) del espejo difieren: corre npm run ai:espejo.`);
  process.exit(1);
}
console.log(stale === 0 ? "El espejo está al día." : `${stale} archivo(s) actualizados.`);
