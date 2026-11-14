import { describe, expect, it } from "vitest";
import { readFileSync } from "node:fs";
import {
  LITERAL_TERM_LOCALES,
  TERM_KEYS,
  termGlossary,
  termOf,
} from "@/lib/translate/glossary-pure";
import {
  allergenGlossary,
  fold,
  inconsistencies,
  reviewTranslation,
  SAME_ON_PURPOSE,
  type ReviewInput,
} from "@/lib/translate/review-pure";

/**
 * B3.2 del plan de cierre: la revisión automática que detecta, antes de
 * publicar, los errores que ya tuvo la traducción automática (F-48 de
 * docs/41): marcadores cambiados, textos sin traducir, palabras de errores
 * graves conocidos y alérgenos con otro nombre que en la carta.
 */
const GLOSSARY = allergenGlossary(
  { mostaza: "Mostaza", huevo: "Huevo", apio: "Apio" },
  { mostaza: "Moutarde", huevo: "Œufs", apio: "Céleri" }
);

function review(over: Partial<ReviewInput>) {
  return reviewTranslation({
    key: "guided.x",
    locale: "fr",
    source: "Ver la carta",
    english: "See the menu",
    translated: "Voir la carte",
    glossary: GLOSSARY,
    ...over,
  }).map((f) => f.issue);
}

describe("revisar-traducciones", () => {
  it("una traducción bien hecha no tiene hallazgos", () => {
    expect(review({})).toEqual([]);
    expect(
      review({
        source: "Contiene mostaza",
        english: "Contains mustard",
        translated: "Contient de la moutarde",
      })
    ).toEqual([]);
  });

  it("avisa si cambian las {variables} o las <etiquetas>", () => {
    expect(
      review({ source: "Mesa {n}", english: "Table {n}", translated: "Table {num}" })
    ).toContain("markers");
  });

  it("avisa lo que quedó en español o en inglés", () => {
    expect(review({ translated: "Ver la carta" })).toEqual(["copy"]);
    expect(review({ translated: "See the menu" })).toEqual(["copy"]);
  });

  it("en lo ya revisado, una palabra igual no es copia; una frase igual sí", () => {
    expect(
      review({
        source: "Total",
        english: "Total",
        translated: "Total",
        strictCopy: false,
      })
    ).toEqual([]);
    expect(
      review({
        source: "Normal",
        english: "Regular",
        translated: "Normal",
        strictCopy: false,
      })
    ).toEqual([]);
    expect(review({ translated: "Ver la carta", strictCopy: false })).toEqual(["copy"]);
  });

  it("los iguales a propósito no se avisan", () => {
    expect(SAME_ON_PURPOSE.pt).toContain("guided.billing.final_consumer");
    expect(
      review({
        key: "guided.billing.final_consumer",
        locale: "pt",
        source: "Consumidor final",
        english: "Final consumer",
        translated: "Consumidor final",
      })
    ).toEqual([]);
  });

  it("detecta las palabras de los errores graves de F-48", () => {
    expect(
      review({
        locale: "de",
        source: "Mesa 3",
        english: "Table 3",
        translated: "Schreibtisch 3",
      })
    ).toContain("blacklist");
    expect(
      review({
        locale: "pt",
        source: "Tu pedido",
        english: "Your order",
        translated: "Sua ordem",
      })
    ).toContain("blacklist");
    expect(
      review({
        locale: "zh",
        source: "Tu pedido",
        english: "Your order",
        translated: "您的命令",
      })
    ).toContain("blacklist");
    // Una palabra que solo contiene la de la lista no cuenta: «pedido» no es «ordem».
    expect(
      review({
        locale: "pt",
        source: "Tu pedido",
        english: "Your order",
        translated: "Seu pedido",
      })
    ).toEqual([]);
  });

  it("si el español nombra un alérgeno, la traducción lo nombra como la carta", () => {
    expect(
      review({
        source: "Contiene mostaza",
        english: "Contains mustard",
        translated: "Contient des petits pois",
      })
    ).toEqual(["blacklist", "glossary"]);
    // El singular de un nombre en plural también vale («œuf» por «Œufs»).
    expect(
      review({ source: "Sin huevo", english: "No egg", translated: "Sans œuf" })
    ).toEqual([]);
  });

  it("el glosario sale de las claves de alérgenos que existen en los dos idiomas", () => {
    expect(allergenGlossary({ a: "Apio", b: "Maní" }, { a: "Céleri" })).toEqual([
      { es: "Apio", target: "Céleri" },
    ]);
    expect(fold("Sésamo")).toBe("sesamo");
  });
});

/** {a: {b: "x"}} → Map { "a.b" → "x" } */
function flatten(tree: object, base = "", out = new Map<string, string>()) {
  for (const [k, v] of Object.entries(tree)) {
    const key = base ? `${base}.${k}` : k;
    if (v && typeof v === "object") flatten(v, key, out);
    else if (typeof v === "string") out.set(key, v);
  }
  return out;
}
const messages = (l: string) =>
  flatten(JSON.parse(readFileSync(`messages/${l}.json`, "utf8")) as object);

describe("B7.5: el glosario de términos y la consistencia", () => {
  it("los términos salen de claves revisadas, sin {variables} ni artículo", () => {
    expect(termOf("Mesa {n}", "es")).toBe("Mesa");
    expect(termOf("{n} 号桌", "zh")).toBe("号桌");
    expect(termOf("La carte", "fr")).toBe("carte");
    expect(termOf("L'adresse", "fr")).toBe("adresse");
    expect(termOf("Il menù", "it")).toBe("menù");
    const es = messages("es");
    const fr = messages("fr");
    const glossary = termGlossary(es, fr, {}, "fr");
    expect(glossary).toHaveLength(TERM_KEYS.length);
    expect(glossary).toContainEqual({ es: "Pedido", target: "Commande" });
    expect(glossary).toContainEqual({ es: "Mesa", target: "Table" });
    expect(glossary).toContainEqual({ es: "Carta", target: "carte" });
    // Lo que todavía no se revisó en ese idioma no da término.
    expect(termGlossary(es, fr, { "tracking.type.unknown": "auto" }, "fr")).toHaveLength(
      TERM_KEYS.length - 1
    );
    expect([...LITERAL_TERM_LOCALES].sort()).toEqual(["fr", "it", "pt"]);
  });

  it("el español nombra el término como palabra entera; la traducción vale por su raíz", () => {
    const terms = [
      { es: "Factura", target: "Fattura" },
      { es: "Platos", target: "Piatti" },
    ];
    const check = (source: string, translated: string) =>
      review({ source, english: "", translated, glossary: terms, locale: "it" });
    // «facturación» no nombra «Factura».
    expect(check("Datos de facturación", "Dati di fatturazione")).toEqual([]);
    expect(check("La factura llega al correo", "La ricevuta arriva")).toEqual([
      "glossary",
    ]);
    // El singular de un plural de otra forma («piatto» por «Piatti») vale.
    expect(check("Todavía sin platos", "Ancora nessun piatto")).toEqual([]);
  });

  it("lo nuevo que dice distinto que lo ya revisado con el mismo español se avisa", () => {
    const found = inconsistencies([
      { key: "a", source: "Cerrar", translated: "Fermer", reviewed: true },
      { key: "b", source: "Cerrar", translated: "Clôturer", reviewed: false },
      { key: "c", source: "Cerrar", translated: "Fermer", reviewed: false },
      { key: "d", source: "Total", translated: "Total", reviewed: true },
      { key: "e", source: "Total", translated: "Montant", reviewed: true },
      { key: "f", source: "Total", translated: "Somme", reviewed: false },
    ]);
    expect(found.map((f) => [f.key, f.issue])).toEqual([["b", "inconsistent"]]);
    expect(found[0].detail).toContain("Fermer");
  });
});
