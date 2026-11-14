/**
 * Copia el worker de MapLibre a `public/maplibre/` antes de `next build` y de
 * `next dev`. MapLibre 6 calcula la dirección de su worker a partir de su
 * propio archivo (`import.meta.url`); una vez empaquetada la web, ese cálculo
 * sale vacío y el navegador intentaba cargar la página como worker («Worker
 * failed to load»): el mapa aparecía, pero sin calles. Con los dos archivos
 * servidos desde el mismo origen, `lib/maplibre-loader.ts` le dice a MapLibre
 * dónde están. Como `public/ort/` y `public/draco/`, la carpeta está en
 * .gitignore: el repositorio no guarda archivos que ya vienen en `node_modules`.
 */
import { copyFileSync, existsSync, mkdirSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = dirname(dirname(fileURLToPath(import.meta.url)));
const source = join(root, "node_modules", "maplibre-gl", "dist");
const target = join(root, "public", "maplibre");
// El worker importa el código compartido desde su misma carpeta.
const FILES = ["maplibre-gl-worker.mjs", "maplibre-gl-shared.mjs"];

if (!existsSync(source)) {
  console.log("copiar-maplibre: maplibre-gl no está instalado; no se copia nada");
} else {
  mkdirSync(target, { recursive: true });
  let copied = 0;
  for (const file of FILES) {
    const from = join(source, file);
    if (!existsSync(from)) continue;
    copyFileSync(from, join(target, file));
    copied += 1;
  }
  if (copied !== FILES.length) {
    console.error(
      `copiar-maplibre: faltan archivos en ${source} (se copiaron ${copied} de ${FILES.length})`
    );
    process.exit(1);
  }
  console.log(`copiar-maplibre: ${copied} archivo(s) copiado(s) a public/maplibre/`);
}
