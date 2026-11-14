import { describe, expect, it } from "vitest";
import { detectLanguage } from "@/lib/translate/detect-pure";

/**
 * B7.3: el detector barato del idioma de un texto de la carta. Ante la duda
 * dice «es» (un falso «no es español» dejaría un plato sin traducir); con
 * dos o más palabras de otro idioma, y más que del español, dice ese.
 */
describe("¿en qué idioma está escrito? (detect-pure)", () => {
  it("el español de la carta, con nombres propios o sin pistas, es español", () => {
    for (const text of [
      "Seco de chivo con maduro y aguacate",
      "Cordero con piña",
      "Hamburguesa doble con queso",
      "Combo familiar",
      "Limonada",
      "Hot dog",
      "¿Con o sin ají?",
      "",
    ])
      expect(detectLanguage(text), text).toBe("es");
  });

  it("reconoce inglés, francés, italiano, alemán, portugués y chino", () => {
    expect(detectLanguage("Lamb stew with pineapple")).toBe("en");
    expect(detectLanguage("Grilled chicken with rice and beans")).toBe("en");
    expect(detectLanguage("Poulet rôti avec frites maison")).toBe("fr");
    expect(detectLanguage("Pollo alla griglia con patate")).toBe("it");
    expect(detectLanguage("Hähnchen mit Reis und Bohnen")).toBe("de");
    expect(detectLanguage("Frango com arroz e feijão")).toBe("pt");
    expect(detectLanguage("炖山羊肉配米饭")).toBe("zh");
  });

  it("una sola palabra de otro idioma no alcanza", () => {
    expect(detectLanguage("Chivo with salsa")).toBe("es");
    expect(detectLanguage("Pastel de chocolate and helado")).toBe("es");
  });
});
