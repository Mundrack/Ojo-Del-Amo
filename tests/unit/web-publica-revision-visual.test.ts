import { readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import es from "@/messages/es.json";
import en from "@/messages/en.json";
import { formatLongDateKey, formatQuantity } from "@/lib/utils";
import { parseKnownOrderType, parseOrderType } from "@/lib/validation";
import {
  CAROUSEL_COPIES,
  CAROUSEL_SECONDS_PER_CARD,
  CAROUSEL_SHIFT,
  HOME_CATEGORIES,
  carouselLapSeconds,
  carouselTrack,
} from "@/lib/home-categories";

/**
 * La revisión visual de la web pública del 3-nov (frente «La web pública»
 * del lote 4): la carta, la portada, el pedido guiado y las páginas legales.
 * Cada bloque falla con el código de antes del arreglo.
 */

const read = (path: string) => readFileSync(join(process.cwd(), path), "utf8");
/** Los espacios que pone `Intl` (normal, duro o fino: `\s` los cubre) como uno normal. */
const plain = (text: string) => text.replace(/\s/g, " ");

/** Los `.tsx` de una carpeta, recursivo. */
function tsxFiles(dir: string): string[] {
  const full = join(process.cwd(), dir);
  return readdirSync(full).flatMap((name) => {
    const path = join(full, name);
    if (statSync(path).isDirectory()) return tsxFiles(join(dir, name));
    return name.endsWith(".tsx") ? [path] : [];
  });
}

describe("la carta: la descripción recortada (hallazgo 95)", () => {
  it("un texto con line-clamp no se estira: si no, se pintan líneas debajo de los «…»", () => {
    const stretched: string[] = [];
    for (const file of [...tsxFiles("components"), ...tsxFiles("app")]) {
      for (const [, classes] of readFileSync(file, "utf8").matchAll(
        /className="([^"]*)"/g
      )) {
        const tokens = classes.split(/\s+/);
        const clamps = tokens.some((c) => /^(?:[a-z]+:)?line-clamp-\d+$/.test(c));
        const grows = tokens.some((c) =>
          /^(?:[a-z]+:)?(?:flex-1|grow|flex-grow|h-full)$/.test(c)
        );
        if (clamps && grows) stretched.push(`${file}: ${classes}`);
      }
    }
    expect(stretched).toEqual([]);
  });

  it("el botón «Ordenar» sigue abajo de la tarjeta: el espacio sobrante va antes de él", () => {
    const card = read("components/public/MenuBrowser.tsx");
    expect(card).toMatch(/<div aria-hidden className="flex-1" \/>\s*<Link/);
  });
});

// Integración del lote 4: el peso sale del formateador de cantidades de D109
// (`formatQuantity` con la unidad «g»), el mismo que p1 puso en la carta y en
// el panel; el `formatGrams` de este frente repetía la regla y se quitó.
describe("la carta: el peso del plato (hallazgo 96)", () => {
  it("se escribe con el símbolo del gramo en minúscula y separado: «350 g»", () => {
    expect(plain(formatQuantity(350, "es", "g"))).toBe("350 g");
    expect(plain(formatQuantity(350, "en", "g"))).toBe("350 g");
  });

  it("la tarjeta y la fila del panel usan el ayudante y no lo pasan a mayúsculas", () => {
    const card = read("components/public/MenuBrowser.tsx");
    const row = read("components/admin/MenuItemRow.tsx");
    for (const source of [card, row]) expect(source).not.toMatch(/weight_grams\}g/);
    const weight = card.match(
      /<p className="([^"]*)">\s*\{quantity\(item\.weight_grams, "g"\)\}/
    );
    expect(weight, "la tarjeta pinta el peso con quantity()").not.toBeNull();
    expect(weight?.[1].split(/\s+/)).not.toContain("uppercase");
    expect(row).toMatch(/formatQuantity\(item\.weight_grams, locale, "g"\)/);
  });
});

/**
 * En un teléfono de 390 px el cuadro mide 358 px y le quedan 290 para el
 * texto (pl-12 y pr-5); a 16 px, unos 8 px por letra: caben unas 36. El
 * texto de antes (37 letras) se cortaba a media letra. Con 30 queda margen
 * para las letras anchas.
 */
const SEARCH_PLACEHOLDER_MAX_CHARS = 30;

describe("la carta: el texto del buscador en el celular (hallazgo 97)", () => {
  it("cabe en el cuadro en español y en inglés", () => {
    for (const text of [es.menu.search_placeholder, en.menu.search_placeholder])
      expect(text.length, text).toBeLessThanOrEqual(SEARCH_PLACEHOLDER_MAX_CHARS);
  });

  it("si un idioma no cabe, el cuadro lo corta con «…» y no a media letra", () => {
    const input = read("components/public/MenuBrowser.tsx").match(
      /placeholder=\{t\("search_placeholder"\)\}\s*className="([^"]*)"/
    );
    expect(input, "el cuadro de búsqueda").not.toBeNull();
    const classes = input?.[1].split(/\s+/) ?? [];
    expect(classes).toContain("text-ellipsis");
    expect(classes).toContain("placeholder:text-ellipsis");
  });
});

describe("el pedido guiado con un ?tipo= que no existe (hallazgo 98, D112)", () => {
  it("parseKnownOrderType da el tipo real o null, sin lanzar", () => {
    expect(parseKnownOrderType("domicilio")).toBe("domicilio");
    expect(parseKnownOrderType("reserva")).toBe("reserva");
    for (const bad of ["delivery", "foo", "", null, undefined])
      expect(parseKnownOrderType(bad)).toBeNull();
  });

  it("parseOrderType conserva su respaldo (rutas-errores-9) para los demás usos", () => {
    expect(parseOrderType("delivery")).toBe("restaurante");
    expect(parseOrderType("para_llevar")).toBe("para_llevar");
  });

  it("el pedido guiado salta la elección del tipo solo con un tipo real", () => {
    const guided = read("components/public/guided/GuidedOrder.tsx");
    expect(guided).toMatch(
      /useGuidedOrder\(parseKnownOrderType\(params\.get\("tipo"\)\)/
    );
    expect(guided).not.toMatch(/\bparseOrderType\b/);
  });
});

describe("la portada: el carrusel de categorías (hallazgo 99)", () => {
  it("la pista lleva la lista dos veces, igual", () => {
    const track = carouselTrack(HOME_CATEGORIES);
    expect(CAROUSEL_COPIES).toBe(2);
    expect(track).toHaveLength(HOME_CATEGORIES.length * CAROUSEL_COPIES);
    expect(track.slice(HOME_CATEGORIES.length)).toEqual(
      track.slice(0, HOME_CATEGORIES.length)
    );
  });

  it("una vuelta mueve exactamente una copia: el regreso al inicio cae en la misma imagen", () => {
    expect(CAROUSEL_SHIFT).toBe(`-${100 / CAROUSEL_COPIES}%`);
    expect(carouselLapSeconds(HOME_CATEGORIES.length)).toBe(
      HOME_CATEGORIES.length * CAROUSEL_SECONDS_PER_CARD
    );
  });

  it("la pista no tiene relleno ni hueco final: cada tarjeta lleva su margen", () => {
    const source = read("components/public/Categories.tsx");
    expect(source).toMatch(/animate=\{\{ x: \["0%", CAROUSEL_SHIFT\] \}\}/);
    const track = source.match(/className="(flex[^"]*w-max[^"]*)"/);
    expect(track, "la pista del carrusel").not.toBeNull();
    expect(track?.[1]).not.toMatch(/\b(?:gap|px|pl|pr)-/);
    expect(source).toMatch(/className="group flex-none w-56 h-40 mr-4 /);
  });
});

/** Un párrafo de los términos por el título de su sección, en un idioma. */
function termsSection(messages: typeof es, title: RegExp): string[] {
  const section = messages.legal.terms.sections.find((s) => title.test(s.title));
  expect(section, String(title)).toBeDefined();
  return section?.paragraphs ?? [];
}

describe("los términos dicen cómo se cobra el envío (hallazgo 93, F-337)", () => {
  it("con el mapa la web lo muestra y lo suma al total; si no lo muestra, se acuerda por WhatsApp", () => {
    const [esFee] = termsSection(es, /domicilio/i);
    expect(esFee).toMatch(/se calcula por la distancia y se suma al total/);
    expect(esFee).toMatch(/si no lo muestra[^.]*WhatsApp/i);
    const [enFee] = termsSection(en, /delivery/i);
    expect(enFee).toMatch(/calculated by distance and added to the total/);
    expect(enFee).toMatch(/if it does not show it[^.]*WhatsApp/i);
  });
});

describe("los términos sin «pre-ordenas» (hallazgo 101)", () => {
  it("el prefijo va unido o se dice «por adelantado»", () => {
    const [reservas] = termsSection(es, /^Reservas$/);
    expect(reservas).not.toMatch(/pre-orden/i);
    expect(reservas).toMatch(/platos por adelantado/);
  });
});

describe("la versión de las páginas legales, con su fecha escrita (hallazgo 100)", () => {
  it("formatLongDateKey escribe el día largo en el idioma, en hora de Ecuador", () => {
    expect(formatLongDateKey("2026-10-09", "es")).toBe("9 de octubre de 2026");
    expect(formatLongDateKey("2026-10-09", "en")).toBe("October 9, 2026");
    expect(formatLongDateKey("no-es-fecha", "es")).toBe("no-es-fecha");
  });

  it("LegalDocument pasa la fecha escrita, no el identificador AAAA-MM-DD", () => {
    const source = read("components/public/LegalDocument.tsx");
    expect(source).toMatch(/version: formatLongDateKey\(PRIVACY_VERSION, locale\)/);
  });

  it("los textos dicen «del» antes de la fecha", () => {
    expect(es.legal.privacy.version).toBe("Versión del {version}");
    expect(es.legal.terms.version).toBe("Versión del {version}");
    expect(en.legal.privacy.version).toBe("Version dated {version}");
    expect(en.legal.terms.version).toBe("Version dated {version}");
  });
});

describe("la razón social del responsable (revisión g8, «Persona Natural»)", () => {
  it("el campo explica qué va: el nombre del RUC y, para una persona natural, su nombre", () => {
    const hint = es.admin.config.business.hints.legal_name;
    expect(hint).toMatch(/RUC/);
    expect(hint).toMatch(/persona natural/i);
    expect(en.admin.config.business.hints.legal_name).toMatch(/individual/i);
    expect(read("components/admin/config/BusinessProfileForm.tsx")).toMatch(
      /hint=\{f\.hint \? t\(`hints\.\$\{f\.key\}`\) : undefined\}/
    );
  });
});
