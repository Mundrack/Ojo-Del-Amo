import { readdirSync, readFileSync, statSync } from "node:fs";
import { join, relative } from "node:path";
import { describe, expect, it } from "vitest";
import { BRAND, BRAND_COLORS } from "@/lib/brand";

/**
 * Plantilla (DR31, docs/34): el nombre, el lema, el dominio y los colores de
 * la marca viven solo en `lib/brand.ts`. Si alguien los escribe sueltos en el
 * código, la copia para otro restaurante tendría que buscarlos a mano.
 * Textos visibles: `messages/`; datos del negocio: la base.
 */
const ROOTS = ["app", "components", "lib"];
const ALLOWED = new Set(["lib/brand.ts"]);
const CODE = /\.(ts|tsx)$/;

function files(dir: string): string[] {
  return readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) return files(path);
    return CODE.test(name) ? [path] : [];
  });
}

const sources = ROOTS.flatMap(files)
  .map((path) => ({
    path: relative(".", path).replaceAll("\\", "/"),
    text: readFileSync(path, "utf8"),
  }))
  .filter((f) => !ALLOWED.has(f.path));

const hits = (needle: string) =>
  sources
    .filter((f) => f.text.toLowerCase().includes(needle.toLowerCase()))
    .map((f) => f.path);

describe("La marca vive en lib/brand.ts", () => {
  it("el nombre, el lema y el dominio no se repiten en el código", () => {
    for (const value of [
      BRAND.name,
      BRAND.slogan,
      BRAND.adminEmailDomain,
      BRAND.publishedUrl,
      BRAND.googleSiteVerification,
    ]) {
      expect(hits(value), value).toEqual([]);
    }
  });

  it("los colores fijos de la marca solo salen de BRAND_COLORS", () => {
    const brandHex = new Set([
      BRAND_COLORS.gold,
      BRAND_COLORS.goldSoft,
      BRAND_COLORS.expense,
    ]);
    for (const hex of brandHex) expect(hits(hex), hex).toEqual([]);
  });
});
