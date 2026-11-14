#!/usr/bin/env node
/**
 * Revisa una copia de la plantilla (DR31, docs/34): lista dónde quedan huellas
 * del restaurante original (nombre, lema, dominio, proyecto de Supabase,
 * dirección, platos, paleta) y qué imágenes siguen siendo las suyas. Las
 * huellas están en `scripts/plantilla-origen.json`.
 *
 *   npm run plantilla:revisar              informe (sale con 0)
 *   npm run plantilla:revisar -- --estricto sale con 1 si queda algo fuera de docs/
 *
 * En el repositorio original el informe nunca queda vacío: sirve en la copia.
 */
import { createHash } from "node:crypto";
import { existsSync, readdirSync, readFileSync, statSync } from "node:fs";
import { join, relative } from "node:path";

const strict = process.argv.includes("--estricto");
const origin = JSON.parse(readFileSync("scripts/plantilla-origen.json", "utf8"));
const SKIP = new Set([
  ".git",
  ".next",
  "node_modules",
  "test-results",
  "playwright-report",
  "ort",
]);
const TEXT = /\.(ts|tsx|mjs|js|json|sql|md|css|toml|yml|yaml|html)$/;
const SELF = new Set(["scripts/plantilla-origen.json", "scripts/plantilla-revisar.mjs"]);

/** Grupo de cada archivo en el informe: lo que cambia la copia y lo informativo. */
function groupOf(path) {
  if (path.startsWith("docs/") || path.endsWith(".md"))
    return "Documentación (informativo)";
  if (path.startsWith("messages/")) return "Textos de la web (messages/)";
  if (path.startsWith("supabase/")) return "Base de datos (migraciones y seed)";
  if (path.startsWith("tests/")) return "Pruebas";
  if (path.startsWith("ai/")) return "Perfil para la IA (ai/)";
  return "Código y configuración";
}

function walk(dir) {
  return readdirSync(dir).flatMap((name) => {
    if (SKIP.has(name)) return [];
    const path = join(dir, name);
    if (statSync(path).isDirectory()) return walk(path);
    return TEXT.test(name) ? [relative(".", path).replaceAll("\\", "/")] : [];
  });
}

const groups = new Map();
const add = (group, line) => {
  if (!groups.has(group)) groups.set(group, []);
  groups.get(group).push(line);
};

for (const path of walk(".")) {
  if (SELF.has(path)) continue;
  const lines = readFileSync(path, "utf8").split(/\r?\n/);
  for (const { texto, que_es } of origin.textos) {
    const needle = texto.toLowerCase();
    const at = lines.findIndex((l) => l.toLowerCase().includes(needle));
    if (at === -1) continue;
    const count = lines.filter((l) => l.toLowerCase().includes(needle)).length;
    add(
      groupOf(path),
      `${path}:${at + 1} · ${que_es} («${texto}»${count > 1 ? `, ${count} líneas` : ""})`
    );
  }
}

for (const { archivo, sha256, que_es } of origin.imagenes) {
  if (!existsSync(archivo)) continue;
  const hash = createHash("sha256").update(readFileSync(archivo)).digest("hex");
  if (hash.startsWith(sha256))
    add("Imágenes", `${archivo} · sigue siendo la ${que_es} del original`);
}

const ORDER = [
  "Código y configuración",
  "Textos de la web (messages/)",
  "Base de datos (migraciones y seed)",
  "Imágenes",
  "Perfil para la IA (ai/)",
  "Pruebas",
  "Documentación (informativo)",
];
let pending = 0;
for (const group of ORDER) {
  const lines = groups.get(group) ?? [];
  if (lines.length === 0) continue;
  if (!group.endsWith("(informativo)")) pending += lines.length;
  console.log(`\n${group}: ${lines.length}`);
  for (const line of lines.slice(0, 40)) console.log(`  · ${line}`);
  if (lines.length > 40) console.log(`  … y ${lines.length - 40} más`);
}
console.log(
  pending === 0
    ? "\nNo quedan huellas del restaurante original fuera de la documentación."
    : `\nQuedan ${pending} lugares por revisar (guía completa en docs/34).`
);
if (strict && pending > 0) process.exit(1);
