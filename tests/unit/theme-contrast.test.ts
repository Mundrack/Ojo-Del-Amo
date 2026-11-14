import { readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { BRAND_COLORS } from "@/lib/brand";

/**
 * Regla F1 (docs/00) y hallazgo i18n-a11y-perf-1 de docs/26 (H06d): los
 * colores de estado son tokens del tema con contraste de texto ≥ 4,5:1
 * (WCAG 2.1 AA) sobre las dos superficies, en los dos temas; y ningún
 * componente usa colores fijos de Tailwind para texto, fondos o bordes.
 */
const css = readFileSync("app/globals.css", "utf8");
const MIN_CONTRAST = 4.5;
/** Tokens que se usan como texto sobre --ojo-black y --ojo-charcoal. */
const TEXT_TOKENS = ["ok", "warn", "danger", "info", "ember", "muted"];
const SURFACES = ["black", "charcoal"];

function block(selector: string): Record<string, string> {
  const start = css.indexOf(selector);
  expect(start, selector).toBeGreaterThan(-1);
  const body = css.slice(start, css.indexOf("}", start));
  const out: Record<string, string> = {};
  for (const m of body.matchAll(/--ojo-([a-z-]+):\s*(#[0-9a-fA-F]{6})/g))
    out[m[1]] = m[2];
  return out;
}

function luminance(hex: string): number {
  const channel = (c: number) => {
    const s = c / 255;
    return s <= 0.03928 ? s / 12.92 : Math.pow((s + 0.055) / 1.055, 2.4);
  };
  const r = parseInt(hex.slice(1, 3), 16);
  const g = parseInt(hex.slice(3, 5), 16);
  const b = parseInt(hex.slice(5, 7), 16);
  return 0.2126 * channel(r) + 0.7152 * channel(g) + 0.0722 * channel(b);
}

export function contrast(a: string, b: string): number {
  const la = luminance(a);
  const lb = luminance(b);
  return (Math.max(la, lb) + 0.05) / (Math.min(la, lb) + 0.05);
}

describe("tokens de estado legibles en los dos temas", () => {
  const themes = { claro: block(":root {"), oscuro: block(':root[data-theme="dark"]') };
  for (const [theme, tokens] of Object.entries(themes)) {
    for (const token of TEXT_TOKENS) {
      for (const surface of SURFACES) {
        it(`${theme}: --ojo-${token} sobre --ojo-${surface} ≥ ${MIN_CONTRAST}:1`, () => {
          expect(tokens[token], token).toBeDefined();
          expect(tokens[surface], surface).toBeDefined();
          const ratio = contrast(tokens[token], tokens[surface]);
          expect(
            ratio,
            `${tokens[token]} sobre ${tokens[surface]} = ${ratio.toFixed(2)}`
          ).toBeGreaterThanOrEqual(MIN_CONTRAST);
        });
      }
    }
  }
});

/** Los archivos de `dir` (y sus carpetas) cuyo nombre cumple `ext`. */
function walk(dir: string, ext: RegExp = /\.tsx$/, out: string[] = []): string[] {
  for (const name of readdirSync(dir)) {
    const p = join(dir, name);
    if (statSync(p).isDirectory()) walk(p, ext, out);
    else if (ext.test(p)) out.push(p);
  }
  return out;
}

describe("sin colores fijos de Tailwind en la interfaz (F1)", () => {
  const FIXED =
    /\b(text|bg|border|from|to|ring)-(emerald|green|yellow|amber|orange|red|rose|blue|cyan|sky|slate|gray|zinc|neutral|stone|indigo|purple|violet|pink|lime|teal)-\d{2,3}\b/g;
  it("app/ y components/ solo usan tokens del tema", () => {
    const offenders: string[] = [];
    for (const file of [...walk("app"), ...walk("components")]) {
      const text = readFileSync(file, "utf8");
      for (const m of text.matchAll(FIXED)) offenders.push(`${file}: ${m[0]}`);
    }
    expect(offenders).toEqual([]);
  });
});

/**
 * F-485 (4-nov-2026): el dueño veía el tema claro «medio café». El claro
 * tiene que ser claro de verdad, el texto principal y el dorado legibles en
 * los dos temas (también el dorado suave, que era 2,4:1 sobre blanco), y los
 * brillos (`--ojo-glow`) no se usan como texto legible.
 */
describe("el tema claro es claro y su texto se lee (F-485)", () => {
  const themes = { claro: block(":root {"), oscuro: block(':root[data-theme="dark"]') };
  const claro = themes.claro;
  /** Luminancia mínima del fondo y de las superficies del claro (0 negro, 1 blanco). */
  const LIGHT_MIN = { black: 0.93, charcoal: 0.93, graphite: 0.85 };

  for (const [surface, min] of Object.entries(LIGHT_MIN)) {
    it(`claro: --ojo-${surface} tiene luminancia ≥ ${min}`, () => {
      expect(luminance(claro[surface]), claro[surface]).toBeGreaterThanOrEqual(min);
    });
  }

  for (const [theme, tokens] of Object.entries(themes)) {
    for (const token of ["cream", "bone", "gold", "gold-soft"]) {
      for (const surface of SURFACES) {
        it(`${theme}: --ojo-${token} sobre --ojo-${surface} ≥ ${MIN_CONTRAST}:1`, () => {
          const ratio = contrast(tokens[token], tokens[surface]);
          expect(
            ratio,
            `${tokens[token]} sobre ${tokens[surface]}`
          ).toBeGreaterThanOrEqual(MIN_CONTRAST);
        });
      }
    }
    // El botón principal: el color del fondo sobre el dorado, también al pasar el ratón.
    for (const button of ["gold", "gold-soft"]) {
      it(`${theme}: el texto del botón sobre --ojo-${button} ≥ ${MIN_CONTRAST}:1`, () => {
        expect(contrast(tokens.black, tokens[button])).toBeGreaterThanOrEqual(
          MIN_CONTRAST
        );
      });
    }
  }

  it("la barra del navegador tiene el fondo de cada tema", () => {
    expect(BRAND_COLORS.barLight).toBe(claro.black);
    expect(BRAND_COLORS.barDark).toBe(themes.oscuro.black);
  });

  it("los brillos no son texto: --ojo-glow solo como tinte de adorno (/20 o menos)", () => {
    const READABLE_GLOW = /\btext-ojo-glow(?:-ember)?(?![-\w]|\/(?:5|10|15|20)\b)/g;
    const offenders: string[] = [];
    for (const dir of ["app", "components", "lib"]) {
      for (const file of walk(dir, /\.tsx?$/)) {
        for (const m of readFileSync(file, "utf8").matchAll(READABLE_GLOW))
          offenders.push(`${file}: ${m[0]}`);
      }
    }
    expect(offenders).toEqual([]);
  });
});
