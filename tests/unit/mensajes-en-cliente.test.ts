import { readdirSync, readFileSync, statSync } from "node:fs";
import { join, relative } from "node:path";
import { describe, expect, it } from "vitest";
import { LOCALES } from "@/i18n/config";
import copy from "@/lib/i18n/client-messages.json";
import { clientMessages } from "../../scripts/extraer-mensajes-cliente.mjs";

/**
 * H33: el código de la app no importa `messages/*.json` enteros (meterían
 * todas las traducciones en el JavaScript de cada página). El servidor los
 * carga en `i18n/request.ts`; el cliente que no tiene proveedor usa la copia
 * pequeña `lib/i18n/client-messages.json`, que tiene que seguir igual a la
 * fuente.
 */
const ROOTS = ["app", "components", "lib"];
const IMPORTS_MESSAGES = /from\s+["'](@\/|(\.\.\/)+)messages\//;

function files(dir: string): string[] {
  return readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) return files(path);
    return /\.(ts|tsx)$/.test(name) ? [path] : [];
  });
}

describe("mensajes en el cliente", () => {
  it("la copia pequeña es igual a messages/*.json (si no: npm run i18n:cliente)", () => {
    const byLocale = Object.fromEntries(
      LOCALES.map((l) => [l, JSON.parse(readFileSync(`messages/${l}.json`, "utf8"))])
    );
    expect(copy).toEqual(clientMessages(byLocale));
  });

  it("app/, components/ y lib/ no importan messages/*.json enteros", () => {
    const offenders = ROOTS.flatMap(files)
      .filter((file) => IMPORTS_MESSAGES.test(readFileSync(file, "utf8")))
      .map((file) => relative(".", file));
    expect(offenders).toEqual([]);
  });
});
