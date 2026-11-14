#!/usr/bin/env node
/**
 * Crea el par de llaves del respaldo nocturno (R38, docs/08, «Respaldo nocturno»). Se corre una
 * sola vez por restaurante:
 *
 *   npm run respaldo:llave -- <archivo-de-la-llave-privada>
 *
 * Escribe la llave PRIVADA en ese archivo (nunca dentro del repositorio) y
 * muestra la PÚBLICA, que va a la variable RESPALDO_DESTINATARIO de GitHub
 * Actions. La CI solo conoce la pública: con ella cifra, pero no puede abrir.
 * Si la privada se pierde, los respaldos ya hechos no se pueden abrir.
 */
import { existsSync, writeFileSync } from "node:fs";
import { isAbsolute, relative, resolve } from "node:path";
import { generateX25519Identity, identityToRecipient } from "age-encryption";

const target = process.argv[2];
if (!target) {
  console.error("Uso: npm run respaldo:llave -- <archivo-de-la-llave-privada>");
  process.exit(1);
}
const path = resolve(target);
const fromRepo = relative(resolve("."), path);
if (!fromRepo.startsWith("..") && !isAbsolute(fromRepo)) {
  console.error("La llave privada no puede quedar dentro del repositorio.");
  process.exit(1);
}
if (existsSync(path)) {
  console.error(`${path} ya existe: no se sobrescribe una llave.`);
  process.exit(1);
}

const identity = await generateX25519Identity();
const recipient = await identityToRecipient(identity);
writeFileSync(
  path,
  [
    "# LLAVE PRIVADA DEL RESPALDO DE LA BASE (age)",
    `# Creada: ${new Date().toISOString()}`,
    `# Llave pública: ${recipient}`,
    "#",
    "# Sin este archivo los respaldos NO se pueden abrir.",
    "# Guárdalo en dos lugares seguros (gestor de contraseñas y una memoria USB).",
    "# Nunca lo subas al repositorio, al chat ni a un correo.",
    identity,
    "",
  ].join("\n"),
  { mode: 0o600 }
);
console.log(`Llave privada guardada en ${path}`);
console.log(`Llave pública (va a GitHub): ${recipient}`);
console.log(`gh variable set RESPALDO_DESTINATARIO --body ${recipient}`);
