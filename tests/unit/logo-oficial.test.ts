import { existsSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import manifest from "@/app/manifest";
import { BRAND_ICONS, BRAND_LOGOS } from "@/lib/brand";
import { THEME_ONLY_CLASS, THEMES, themedSources } from "@/lib/theme-pure";
import { imageSize } from "./medidas-de-imagen";

/**
 * El logo oficial del 4-nov-2026 (docs/07, «El logo oficial»): cada tema
 * elige su versión (la clara en el claro, la oscura en el oscuro), los
 * archivos existen con las medidas que declara `lib/brand.ts` y los íconos
 * del navegador, de la app y de los avisos salen de esos mismos archivos.
 */
const PUBLIC = "public";
const file = (url: string) => join(PUBLIC, url);

describe("cada tema elige su logo", () => {
  it("la versión clara va en el tema claro y la oscura en el oscuro", () => {
    for (const piece of Object.values(BRAND_LOGOS)) {
      expect(piece.light).toMatch(/-claro\.webp$/);
      expect(piece.dark).toMatch(/-oscuro\.webp$/);
    }
  });

  it("las dos versiones salen en orden, cada una con la clase de su tema", () => {
    expect(themedSources(BRAND_LOGOS.emblem)).toEqual([
      { theme: "light", src: BRAND_LOGOS.emblem.light, className: "ojo-solo-claro" },
      { theme: "dark", src: BRAND_LOGOS.emblem.dark, className: "ojo-solo-oscuro" },
    ]);
  });

  it("globals.css esconde la versión del otro tema, fuera de las capas de Tailwind", () => {
    const css = readFileSync("app/globals.css", "utf8");
    const rule = css.match(
      /:root\[data-theme="dark"\] \.([\w-]+),\s*:root:not\(\[data-theme="dark"\]\) \.([\w-]+) \{\s*display: none;\s*\}/
    );
    expect(rule, "la regla «Una imagen por tema»").not.toBeNull();
    expect(rule?.[1]).toBe(THEME_ONLY_CLASS.light);
    expect(rule?.[2]).toBe(THEME_ONLY_CLASS.dark);
    // Dentro de @layer (o de cualquier bloque), `flex` o `block` de Tailwind la pisarían.
    const before = css.slice(0, rule?.index).replace(/\/\*[\s\S]*?\*\//g, "");
    const depth = before.split("{").length - before.split("}").length;
    expect(depth, "la regla va en el nivel de arriba").toBe(0);
  });

  it("hay una clase por tema y ninguna se repite", () => {
    expect(Object.keys(THEME_ONLY_CLASS).sort()).toEqual([...THEMES].sort());
    expect(new Set(Object.values(THEME_ONLY_CLASS)).size).toBe(THEMES.length);
  });
});

describe("los archivos del logo", () => {
  it("existen y miden lo que declara lib/brand.ts, igual en los dos temas", () => {
    for (const piece of Object.values(BRAND_LOGOS)) {
      for (const theme of THEMES) {
        expect(existsSync(file(piece[theme])), piece[theme]).toBe(true);
        expect(imageSize(piece[theme]), piece[theme]).toEqual({
          width: piece.width,
          height: piece.height,
        });
      }
    }
  });

  it("cada ícono existe y mide lo que dice su nombre", () => {
    for (const icon of [
      BRAND_ICONS.apple,
      BRAND_ICONS.appSmall,
      BRAND_ICONS.appLarge,
      BRAND_ICONS.appMaskable,
      BRAND_ICONS.badge,
    ]) {
      expect(imageSize(icon.url), icon.url).toEqual({
        width: icon.size,
        height: icon.size,
      });
    }
    expect(existsSync(file(BRAND_ICONS.favicon.url))).toBe(true);
  });

  it("el favicon SVG trae las dos versiones y sigue el tema del sistema", () => {
    const svg = readFileSync(file(BRAND_ICONS.faviconSvg), "utf8");
    expect(svg.match(/<image /g)).toHaveLength(THEMES.length);
    expect(svg).toContain("prefers-color-scheme:dark");
    // Como favicon, un SVG no puede pedir otros archivos: van adentro.
    expect(svg).not.toMatch(/href="(?!data:image\/png;base64,)/);
  });
});

describe("los íconos de la app y de los avisos", () => {
  it("el manifiesto usa los de lib/brand.ts, con 192, 512 y el «maskable»", () => {
    const icons = manifest().icons ?? [];
    expect(icons.map((i) => [i.src, i.sizes, i.purpose])).toEqual([
      [BRAND_ICONS.appSmall.url, "192x192", "any"],
      [BRAND_ICONS.appLarge.url, "512x512", "any"],
      [BRAND_ICONS.appMaskable.url, "512x512", "maskable"],
    ]);
  });

  it("el service worker de los avisos usa los mismos (no puede importarlos)", () => {
    const sw = readFileSync(join(PUBLIC, "sw.js"), "utf8");
    expect(sw).toContain(`icon: "${BRAND_ICONS.appSmall.url}"`);
    expect(sw).toContain(`badge: "${BRAND_ICONS.badge.url}"`);
  });
});
