#!/usr/bin/env node
/**
 * Copia el runtime de ONNX (WASM) a `public/ort/` antes de `next build` y
 * `next dev` (H10, docs/20). El motor de traducción del panel lo carga desde
 * el mismo origen: así la CSP del panel no abre ningún CDN de scripts y el
 * repositorio no guarda binarios de 40 MB (`public/ort/` está en .gitignore).
 *
 * Se copian las cuatro variantes del runtime: transformers.js 4 elige la
 * `asyncify` dentro de un Web Worker (sin ella: «no available backend
 * found»), la `jsep` con WebGPU, la `jspi` donde el navegador la soporta y
 * la simple.
 */
import { copyFileSync, existsSync, mkdirSync, statSync } from "node:fs";
import { join } from "node:path";

const SOURCE = join(process.cwd(), "node_modules", "onnxruntime-web", "dist");
const TARGET = join(process.cwd(), "public", "ort");
const FILES = [
  "ort-wasm-simd-threaded.asyncify.mjs",
  "ort-wasm-simd-threaded.asyncify.wasm",
  "ort-wasm-simd-threaded.jsep.mjs",
  "ort-wasm-simd-threaded.jsep.wasm",
  "ort-wasm-simd-threaded.jspi.mjs",
  "ort-wasm-simd-threaded.jspi.wasm",
  "ort-wasm-simd-threaded.mjs",
  "ort-wasm-simd-threaded.wasm",
];

mkdirSync(TARGET, { recursive: true });
let copied = 0;
for (const file of FILES) {
  const from = join(SOURCE, file);
  const to = join(TARGET, file);
  if (!existsSync(from)) {
    console.error(`copiar-ort: falta ${from} (¿npm install?)`);
    process.exit(1);
  }
  const same = existsSync(to) && statSync(to).size === statSync(from).size;
  if (same) continue;
  copyFileSync(from, to);
  copied++;
}
console.log(
  `copiar-ort: ${copied} archivo(s) copiado(s) a public/ort/ (${FILES.length} en total)`
);
