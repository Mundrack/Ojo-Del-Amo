#!/usr/bin/env node
/**
 * Regenera lib/database.types.ts desde el esquema (H01, docs/21).
 *
 *   npm run types:gen                    # contra el Supabase local (Docker)
 *   npm run types:gen -- --db-url "$URL" # contra otra base (con permiso)
 *
 * Escribe el archivo en UTF-8 sin BOM y con finales LF, igual que la CI.
 * Redirigir con `>` en PowerShell 5.1 agrega BOM y CRLF, y el paso de la CI
 * que compara los tipos fallaría. El archivo generado no se formatea: ni
 * Prettier ni oxfmt (está en .prettierignore).
 */
import { execSync } from "node:child_process";
import { writeFileSync } from "node:fs";

const CLI_VERSION = "2.120.0"; // la misma que fija la CI
const TARGET = "lib/database.types.ts";

const extra = process.argv.slice(2);
const source = extra.includes("--db-url") ? extra : ["--local", ...extra];
const command = [
  "npx",
  "--yes",
  `supabase@${CLI_VERSION}`,
  "gen",
  "types",
  "typescript",
  "--schema",
  "public",
  ...source.map((arg) => (/\s/.test(arg) ? JSON.stringify(arg) : arg)),
].join(" ");

const out = execSync(command, {
  encoding: "utf8",
  stdio: ["ignore", "pipe", "inherit"],
  maxBuffer: 32 * 1024 * 1024,
});
const normalized = out.replace(/^﻿/, "").replace(/\r\n/g, "\n");
writeFileSync(TARGET, normalized, "utf8");
console.log(`Tipos regenerados en ${TARGET} (${normalized.length} caracteres).`);
