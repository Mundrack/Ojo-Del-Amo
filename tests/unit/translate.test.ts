import { describe, expect, it } from "vitest";
import {
  looksGarbled,
  routeFor,
  splitSentences,
  tidyPiece,
  translateTexts,
  translatableLocales,
} from "@/lib/translate";
import { protect, restore, sameMarkers } from "@/lib/translate/protect";

/** Traducción automática (H10): marcadores protegidos, rutas y pivote, sin modelos. */
describe("protect / restore: los marcadores sobreviven al modelo", () => {
  it("cambia {x} y <x> por fichas y las devuelve", () => {
    const p = protect("Hola {name}, lee la <privacy>política</privacy>.");
    expect(p.hasIcu).toBe(false);
    expect(p.text).not.toContain("{name}");
    expect(p.text).toBe("Hola [0], lee la [1]política[2].");
    expect(p.tokens.size).toBe(3);
    expect(restore(p.text, p.tokens)).toBe(
      "Hola {name}, lee la <privacy>política</privacy>."
    );
  });
  it("un mensaje con plural o select no se traduce (queda para revisar)", () => {
    expect(protect("{count, plural, one {# item} other {# items}}").hasIcu).toBe(true);
  });
  it("si el modelo pierde o duplica una ficha, restore lanza", () => {
    const p = protect("Mesa {n}");
    expect(() => restore("Table", p.tokens)).toThrow();
    expect(() => restore("Table [0] [0]", p.tokens)).toThrow();
    expect(() => restore("Table [0] [7]", p.tokens)).toThrow();
  });
  it("sameMarkers compara los marcadores sin importar el orden", () => {
    expect(sameMarkers("{a} y <b>x</b>", "<b>y</b> {a}")).toBe(true);
    expect(sameMarkers("{a}", "{b}")).toBe(false);
  });
});

describe("oraciones y remates", () => {
  it("parte en oraciones solo ante mayúscula o apertura, y nunca deja vacíos", () => {
    expect(splitSentences("Hola. ¿Cómo estás? Bien… Adiós")).toEqual([
      "Hola.",
      "¿Cómo estás?",
      "Bien…",
      "Adiós",
    ]);
    expect(splitSentences("p. ej. esto")).toEqual(["p. ej. esto"]);
    expect(splitSentences("")).toEqual([""]);
  });
  it("tidyPiece quita la ristra de puntos que agregan los modelos, salvo puntos suspensivos", () => {
    expect(tidyPiece("No es compatible.", "Ce format n'est pas compatible......")).toBe(
      "Ce format n'est pas compatible."
    );
    expect(tidyPiece("Cargando...", "Chargement...")).toBe("Chargement...");
    expect(tidyPiece("Cargando…", "Chargement....")).toBe("Chargement....");
    expect(tidyPiece("Hola", " Bonjour ")).toBe("Bonjour");
  });
});

describe("looksGarbled: lo que el modelo degeneró queda para revisar", () => {
  it("detecta ristras de signos, palabras repetidas y textos tres veces más largos", () => {
    expect(looksGarbled("Cocción lenta", "au feu lent.,,,,,,,,,,,,,,,,")).toBe(true);
    expect(
      looksGarbled(
        "Cortes premium",
        "Tagli premium, a base di frutta, a base di frutta, a base di frutta"
      )
    ).toBe(true);
    expect(
      looksGarbled("Cordero", "Lamm der Kommission der Kommission vom 22. Dezember")
    ).toBe(true);
    expect(looksGarbled("Alergias", "allergie • • • • • • •")).toBe(true);
    expect(
      looksGarbled(
        "Cordero",
        "Lamm der Kommission der Kommission vom 22. Dezember 2008 zur Änderung der Verordnung"
      )
    ).toBe(true);
    expect(
      looksGarbled(
        "Un restaurante donde",
        "Un restaurant où Spain Spain, 'Slaven, 'Slaven, 'Slaven"
      )
    ).toBe(true);
  });
  it("no se asusta con texto normal ni con lo que ya venía así en español", () => {
    expect(
      looksGarbled(
        "Reserva tu mesa para {count} personas.",
        "Réservez votre table pour {count} personnes."
      )
    ).toBe(false);
    expect(looksGarbled("Muy, muy, muy rico", "Très, très, très bon")).toBe(false);
    expect(looksGarbled("Cargando…", "Chargement…")).toBe(false);
    expect(looksGarbled("Sí", "Oui, bien sûr, c'est ça")).toBe(false);
  });
  it("translateTexts lo marca como garbled", async () => {
    const bad = async (texts: string[]) =>
      texts.map(() => "Lamm der Kommission der Kommission");
    const out = await translateTexts(["Cordero"], "de", { runStep: bad });
    expect(out[0]).toEqual({ text: null, reason: "garbled" });
  });
});

describe("looksGarbled en chino", () => {
  it("dos o más caracteres repetidos seguidos son degeneración; uno solo es normal", () => {
    expect(looksGarbled("Carta", "菜单菜单")).toBe(true);
    expect(looksGarbled("Inicio", "內容 內容內容")).toBe(true);
    expect(looksGarbled("Gracias", "谢谢")).toBe(false);
    expect(looksGarbled("Política de privacidad", "隐私政策")).toBe(false);
  });
});

describe("segundo intento como oración para textos cortos", () => {
  it("si una palabra suelta sale degenerada, se reintenta con punto y se quita el punto", async () => {
    const calls: string[][] = [];
    const moody = async (texts: string[]) => {
      calls.push(texts);
      return texts.map((t) =>
        t.endsWith(".") ? "Boissons." : "Boissons Boissons Boissons"
      );
    };
    const out = await translateTexts(["Bebidas"], "fr", { runStep: moody });
    expect(out[0]).toEqual({ text: "Boissons" });
    expect(calls.map((c) => c.join("|"))).toEqual(["Bebidas", "Bebidas."]);
  });
  it("no reintenta textos largos ni los que ya terminan en puntuación", async () => {
    const calls: string[][] = [];
    const bad = async (texts: string[]) => {
      calls.push(texts);
      return texts.map(() => "x x x x");
    };
    await translateTexts(["Ya termina.", "a".repeat(70)], "fr", { runStep: bad });
    expect(calls.length).toBe(1);
  });
});

describe("rutas por idioma (DR15)", () => {
  it("Opus directo para en/fr/it; pivote por inglés para de, zh y pt (con ficha de idioma)", () => {
    expect(routeFor("fr")?.steps.map((s) => s.model)).toEqual(["Xenova/opus-mt-es-fr"]);
    expect(routeFor("de")?.steps.map((s) => s.model)).toEqual([
      "Xenova/opus-mt-es-en",
      "Xenova/opus-mt-en-de",
    ]);
    expect(routeFor("zh")?.steps.map((s) => s.model)).toEqual([
      "Xenova/opus-mt-es-en",
      "Xenova/opus-mt-en-zh",
    ]);
    expect(routeFor("pt")?.steps).toEqual([
      { model: "Xenova/opus-mt-es-en" },
      { model: "Xenova/opus-mt-en-ROMANCE", langToken: ">>pt_BR<<" },
    ]);
    expect(routeFor("ja")).toBeNull();
    expect(routeFor("xx")).toBeNull();
    expect(translatableLocales()).toEqual(["en", "fr", "it", "de", "pt", "zh"]);
  });
  it("todos los idiomas de LOCALES salvo el español tienen ruta", async () => {
    const { LOCALES } = await import("@/i18n/config");
    for (const locale of LOCALES) {
      if (locale !== "es") expect(routeFor(locale), locale).not.toBeNull();
    }
  });
});

describe("translateTexts con un modelo simulado", () => {
  const fake = async (texts: string[], step: { model: string }) =>
    texts.map((t) => `[${step.model.slice(-5)}] ${t}`);

  it("protege, traduce por lotes, pivota y restaura; avisa el avance", async () => {
    const progress: number[] = [];
    const out = await translateTexts(
      ["Hola {name}", "", "{count, plural, one {# item} other {# items}}", "Adiós"],
      "zh",
      { runStep: fake, batchSize: 1, onProgress: (d) => progress.push(d) }
    );
    expect(out[0]).toEqual({ text: "[en-zh] [es-en] Hola {name}" });
    expect(out[1].reason).toBe("empty");
    expect(out[2].reason).toBe("icu");
    expect(out[3].text).toBe("[en-zh] [es-en] Adiós");
    expect(progress).toEqual([1, 2]);
  });
  it("una etiqueta que el modelo dejó vacía también queda para revisar", async () => {
    const outside = async (texts: string[]) =>
      texts.map((t) => t.replace("[0]política[1]", "política [0] [1]"));
    const out = await translateTexts(["Lee la <privacy>política</privacy>."], "fr", {
      runStep: outside,
    });
    expect(out[0]).toEqual({ text: null, reason: "markers" });
  });
  it("una traducción que pierde un marcador queda para revisar", async () => {
    const lossy = async (texts: string[]) => texts.map(() => "sin fichas");
    const out = await translateTexts(["Mesa {n}"], "fr", { runStep: lossy });
    expect(out[0]).toEqual({ text: null, reason: "markers" });
  });
});
