#!/usr/bin/env node
/**
 * Abre un respaldo nocturno (R38, docs/08, «Respaldo nocturno»): comprueba la huella de cada
 * archivo contra manifiesto.json, lo descifra con la llave PRIVADA del dueño,
 * lo descomprime y vuelve a contar las filas del volcado de datos.
 *
 *   npm run respaldo:abrir -- <carpeta-del-respaldo> <archivo-de-la-llave> [salida]
 *
 * <carpeta-del-respaldo> es el artefacto descargado de GitHub (por ejemplo con
 * `gh run download`). Deja roles.sql, schema.sql, data.sql y extras.sql en [salida]
 * (por defecto <carpeta>/abierto) y, con los cuatro, restaurar.sql: el script
 * único para cargar el respaldo en una base nueva con
 * `psql -1 -v ON_ERROR_STOP=1 -f restaurar.sql`. Esos archivos tienen datos
 * personales en claro: se borran al terminar.
 */
import { createHash } from "node:crypto";
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { gunzipSync } from "node:zlib";
import { Decrypter } from "age-encryption";
import {
  BACKUP_FILES,
  ENCRYPTED_SUFFIX,
  buildRestoreScript,
  compareCounts,
  countCopyRows,
  parseAgeIdentity,
} from "../lib/backup-pure.ts";

const [dir, keyFile, outArg] = process.argv.slice(2);
const fail = (message) => {
  console.error(message);
  process.exit(1);
};

if (!dir || !keyFile)
  fail(
    "Uso: npm run respaldo:abrir -- <carpeta-del-respaldo> <archivo-de-la-llave> [salida]"
  );
const identity = parseAgeIdentity(readFileSync(keyFile, "utf8"));
if (!identity) fail(`${keyFile} no contiene una llave privada de age (AGE-SECRET-KEY-…)`);

const manifest = JSON.parse(readFileSync(join(dir, "manifiesto.json"), "utf8"));
const out = outArg ?? join(dir, "abierto");
mkdirSync(out, { recursive: true });

const decrypter = new Decrypter();
decrypter.addIdentity(identity);
const dumps = {};
for (const file of BACKUP_FILES) {
  const name = `${file}${ENCRYPTED_SUFFIX}`;
  const sealed = readFileSync(join(dir, name));
  const sha256 = createHash("sha256").update(sealed).digest("hex");
  if (sha256 !== manifest.files?.[name]?.sha256)
    fail(
      `${name} no coincide con el manifiesto: el archivo está dañado o no es de este respaldo`
    );
  dumps[file] = gunzipSync(await decrypter.decrypt(sealed)).toString("utf8");
  writeFileSync(join(out, file), dumps[file]);
}

const rows = countCopyRows(dumps["data.sql"]);
const diff = compareCounts(manifest.rows, rows);
if (diff.length > 0) fail(`Las filas no cuadran con el manifiesto:\n${diff.join("\n")}`);

writeFileSync(join(out, "restaurar.sql"), buildRestoreScript(dumps));

const total = Object.values(rows).reduce((s, n) => s + n, 0);
console.log(`Respaldo del ${manifest.createdAt} abierto en ${out}`);
console.log(
  `${Object.keys(rows).length} tablas y ${total} filas, iguales al manifiesto.`
);
console.log("Ojo: esos .sql tienen datos personales en claro. Bórralos al terminar.");
