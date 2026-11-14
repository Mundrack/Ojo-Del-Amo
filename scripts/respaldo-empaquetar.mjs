#!/usr/bin/env node
/**
 * Comprueba y cifra el respaldo nocturno (R38, docs/08, «Respaldo nocturno»). Lo corre la CI
 * (`.github/workflows/respaldo.yml`) después de `supabase db dump`:
 *
 *   RESPALDO_DESTINATARIO=age1… npm run respaldo:empaquetar -- <carpeta>
 *
 * En <carpeta> espera roles.sql, schema.sql, data.sql y extras.sql. Falla si falta uno,
 * si está vacío o si el volcado de datos no trae las tablas obligatorias.
 * Deja cada volcado comprimido y cifrado con la llave PÚBLICA del dueño
 * (`*.gz.age`), borra los .sql en claro y escribe manifiesto.json con el
 * tamaño, la huella SHA-256 y las filas por tabla (sin datos personales).
 */
import { createHash } from "node:crypto";
import { appendFileSync, readFileSync, rmSync, statSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { gzipSync } from "node:zlib";
import { Encrypter } from "age-encryption";
import {
  BACKUP_FILES,
  ENCRYPTED_SUFFIX,
  REQUIRED_TABLES,
  countCopyRows,
  isAgeRecipient,
  missingTables,
} from "../lib/backup-pure.ts";

const dir = process.argv[2];
const recipient = (process.env.RESPALDO_DESTINATARIO ?? "").trim();
const fail = (message) => {
  console.error(`::error::${message}`);
  process.exit(1);
};

if (!dir) fail("Uso: npm run respaldo:empaquetar -- <carpeta>");
if (!isAgeRecipient(recipient))
  fail(
    "RESPALDO_DESTINATARIO no es una llave pública de age (age1…). Ver docs/08, «Respaldo nocturno»."
  );

const sizes = {};
for (const file of BACKUP_FILES) {
  let size = 0;
  try {
    size = statSync(join(dir, file)).size;
  } catch {
    fail(`Falta ${file} en ${dir}`);
  }
  if (size === 0) fail(`${file} está vacío`);
  sizes[file] = size;
}

const rows = countCopyRows(readFileSync(join(dir, "data.sql"), "utf8"));
const missing = missingTables(rows);
if (missing.length > 0) fail(`El volcado no trae: ${missing.join(", ")}`);

const encrypter = new Encrypter();
encrypter.addRecipient(recipient);
const files = {};
for (const file of BACKUP_FILES) {
  const plain = readFileSync(join(dir, file));
  const sealed = await encrypter.encrypt(gzipSync(plain, { level: 9 }));
  const name = `${file}${ENCRYPTED_SUFFIX}`;
  writeFileSync(join(dir, name), sealed);
  files[name] = {
    sqlBytes: sizes[file],
    bytes: sealed.length,
    sha256: createHash("sha256").update(sealed).digest("hex"),
  };
  rmSync(join(dir, file));
}

const manifest = {
  createdAt: new Date().toISOString(),
  recipient,
  files,
  rows,
};
writeFileSync(join(dir, "manifiesto.json"), `${JSON.stringify(manifest, null, 2)}\n`);

const total = Object.values(rows).reduce((s, n) => s + n, 0);
const summary = [
  "## Respaldo nocturno",
  "",
  `${Object.keys(rows).length} tablas y ${total} filas, cifradas con la llave del dueño.`,
  "",
  "| Tabla | Filas |",
  "| --- | --- |",
  ...REQUIRED_TABLES.map((t) => `| ${t} | ${rows[t]} |`),
  "",
].join("\n");
console.log(summary);
if (process.env.GITHUB_STEP_SUMMARY)
  appendFileSync(process.env.GITHUB_STEP_SUMMARY, summary);
