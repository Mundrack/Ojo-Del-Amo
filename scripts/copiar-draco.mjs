/**
 * Copia el decodificador Draco de three.js a `public/draco/` antes de
 * `next build` y de `next dev` (H29, docs/14): el visor 3D lo carga desde el
 * mismo origen, sin CDN externo (la CSP no admite scripts ajenos). Como
 * `public/ort/`, la carpeta está en .gitignore: el repositorio no guarda
 * binarios que ya vienen en `node_modules`.
 */
import { copyFileSync, existsSync, mkdirSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = dirname(dirname(fileURLToPath(import.meta.url)));
const source = join(
  root,
  "node_modules",
  "three",
  "examples",
  "jsm",
  "libs",
  "draco",
  "gltf"
);
const target = join(root, "public", "draco");
const FILES = ["draco_decoder.js", "draco_decoder.wasm", "draco_wasm_wrapper.js"];

if (!existsSync(source)) {
  console.log("copiar-draco: three no está instalado; no se copia nada");
} else {
  mkdirSync(target, { recursive: true });
  let copied = 0;
  for (const file of FILES) {
    const from = join(source, file);
    if (!existsSync(from)) continue;
    copyFileSync(from, join(target, file));
    copied += 1;
  }
  console.log(`copiar-draco: ${copied} archivo(s) copiado(s) a public/draco/`);
}
