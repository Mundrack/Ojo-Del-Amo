import { readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";

/**
 * C2 de docs/00 (sin duplicar reglas; D107): la descarga de un CSV del panel
 * vive en un solo botón, `components/admin/CsvButton.tsx`. Había tres copias
 * (Finanzas, Marketing e Inventario) con la misma descarga y estilos
 * distintos. Esta guarda falla si otro componente vuelve a armar un archivo
 * CSV en el navegador.
 */
const DIRS = ["app", "components"];
const ONLY = "components/admin/CsvButton.tsx";
/** Un archivo CSV armado en el navegador (no el `accept` de un campo de archivo). */
const CSV_BLOB = /type:\s*["']text\/csv/;
/**
 * Excepciones, con su porqué. El rol general de la nómina pide un motivo y
 * la base antes de descargar, y lo está cambiando el lote 5 (nómina): quien
 * lo integre puede pasarlo a `CsvButton` y quitar la excepción.
 */
const EXCEPTIONS = ["components/admin/rrhh/PayrollCsvButton.tsx"];

function sourceFiles(dir: string): string[] {
  return readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) return sourceFiles(path);
    return /\.tsx?$/.test(name) ? [path.replace(/\\/g, "/")] : [];
  });
}

const withCsvBlob = DIRS.flatMap(sourceFiles).filter((f) =>
  CSV_BLOB.test(readFileSync(f, "utf8"))
);

describe("un solo botón «Descargar CSV» en el panel (C2, D107)", () => {
  it("solo CsvButton arma un CSV en el navegador, fuera de las excepciones", () => {
    expect(withCsvBlob.filter((f) => !EXCEPTIONS.includes(f))).toEqual([ONLY]);
  });

  it("cada excepción todavía hace falta (si ya no arma su CSV, se quita de la lista)", () => {
    for (const file of EXCEPTIONS) expect(withCsvBlob, file).toContain(file);
  });
});
