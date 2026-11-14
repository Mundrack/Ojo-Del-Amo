import { existsSync, readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import exceptions from "@/scripts/excepciones-max-lines.json";

/**
 * La lista de archivos que pueden pasar de 300 líneas solo se achica (H04):
 * si una fase parte un archivo y lo deja bajo el límite, tiene que quitarlo
 * de `scripts/excepciones-max-lines.json`. ESLint (`max-lines`) se encarga de
 * que ningún archivo nuevo pase el límite.
 */
const MAX_LINES = 300;

function lineCount(path: string): number {
  const text = readFileSync(path, "utf8");
  return text.endsWith("\n") ? text.split("\n").length - 1 : text.split("\n").length;
}

describe("límite de 300 líneas", () => {
  it("cada excepción existe y todavía la necesita", () => {
    for (const file of exceptions.files) {
      expect(existsSync(file), `${file} ya no existe: quítalo de la lista`).toBe(true);
      expect(
        lineCount(file),
        `${file} ya bajó de ${MAX_LINES}: quítalo de la lista`
      ).toBeGreaterThan(MAX_LINES);
    }
  });

  it("la lista no tiene duplicados", () => {
    expect(new Set(exceptions.files).size).toBe(exceptions.files.length);
  });
});
