// Pone el módulo en el reporte JUnit de Vitest. Jenkins agrupa las pruebas por
// «paquete» (lo que va antes del último punto de classname): así cada módulo
// sale como un grupo, con sus pruebas, fallas y tiempo.
// Uso: node junit-modulo.mjs <reporte.xml> <módulo>
import { existsSync, readFileSync, writeFileSync } from "node:fs";

const [archivo, modulo] = process.argv.slice(2);
const clase = (ruta) =>
  ruta
    .replace(/^.*\//, "")
    .replace(/\.test\.tsx?$/, "")
    .replaceAll(".", "-");

if (archivo && modulo && existsSync(archivo)) {
  const xml = readFileSync(archivo, "utf8")
    .replace(/classname="([^"]*)"/g, (_, ruta) => `classname="${modulo}.${clase(ruta)}"`)
    .replace(/<testsuites name="[^"]*"/, `<testsuites name="${modulo}"`);
  writeFileSync(archivo, xml);
}
