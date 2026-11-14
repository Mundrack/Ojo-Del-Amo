#!/usr/bin/env node
/**
 * Escaneo de secretos y datos personales antes de commitear (docs/00, regla G5).
 *
 *   node scripts/escanear-secretos.mjs            # todo el repositorio versionado
 *   node scripts/escanear-secretos.mjs a.ts b.md  # solo esos archivos (lint-staged)
 *
 * Falla (exit 1) si encuentra claves de Supabase, JWT, URLs de base con
 * contraseña, claves privadas, contraseñas o claves en texto plano, claves de
 * Anthropic, Google, GitHub y Resend, tokens de Telegram, la llave de age de
 * los respaldos, certificados de firma (.p12/.pfx) o cédulas junto a la
 * palabra "cédula". Los patrones viven en scripts/escanear-secretos-pure.mjs.
 * No reemplaza la revisión humana: la complementa.
 */
import { readFileSync, statSync } from "node:fs";
import { execSync } from "node:child_process";
import { scanFile } from "./escanear-secretos-pure.mjs";

function targetFiles() {
  const args = process.argv.slice(2);
  if (args.length > 0) return args;
  return execSync("git ls-files", { encoding: "utf8" })
    .split("\n")
    .map((f) => f.trim())
    .filter(Boolean);
}

/** El texto de un archivo, o null si no existe o no es un archivo. */
function readText(file) {
  try {
    if (!statSync(file).isFile()) return null;
    return readFileSync(file, "utf8");
  } catch {
    return null;
  }
}

const findings = targetFiles().flatMap((file) =>
  scanFile(file.replace(/\\/g, "/"), () => readText(file))
);

if (findings.length > 0) {
  console.error("Escaneo de secretos: se encontraron posibles datos sensibles:");
  for (const f of findings) console.error("  - " + f);
  console.error(
    "Si es un falso positivo, cambia el texto o documenta la excepción en docs/00."
  );
  process.exit(1);
}
console.log("Escaneo de secretos: sin hallazgos.");
