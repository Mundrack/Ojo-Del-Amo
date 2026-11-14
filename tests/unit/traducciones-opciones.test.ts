import { describe, expect, it } from "vitest";
import { compactTranslations, localizeMenuItem } from "@/lib/menu-i18n";
import { cartToItems } from "@/lib/order-payload-pure";
import { pickerCartLine } from "@/lib/order-flow-pure";
import { optionField, sourceFingerprint } from "@/lib/translate/fingerprint";
import type { MenuItem } from "@/lib/types";

/**
 * B7.4: las opciones de un plato (su título y el nombre de cada una) y el
 * nombre común también se traducen. La traducción de una opción va en
 * `opt_<clave>` (o la huella de la clave), el editor y el traductor del
 * panel ya no la borran al guardar, y el carrito manda la clave de la opción:
 * la etiqueta que ve el cliente puede estar traducida y la base resuelve la
 * opción por la clave.
 */
const dish = {
  id: "11111111-1111-1111-1111-111111111111",
  name: "Hamburguesa",
  category: "especialidades",
  description: "Con papas",
  price: null,
  variant_title: "Tamaño",
  variants: [
    { key: "normal", label: "Normal", price: 5 },
    { key: "papas-fritas", label: "Con papas fritas", price: 6 },
  ],
  combo_extra_price: null,
  translations: {
    en: {
      description: "With fries",
      variant_title: "Size",
      opt_normal: "Regular",
      [optionField("papas-fritas")]: "With french fries",
    },
  },
} as unknown as MenuItem;

describe("las opciones traducidas (B7.4)", () => {
  it("el campo de una opción es opt_<clave> o la huella de una clave con guiones", () => {
    expect(optionField("v2")).toBe("opt_v2");
    expect(optionField("papas-fritas")).toBe(`opt_${sourceFingerprint("papas-fritas")}`);
    expect(optionField("Grande")).toBe(`opt_${sourceFingerprint("Grande")}`);
  });

  it("la carta en inglés muestra el título y cada opción traducidos; sin traducción, el español", () => {
    const en = localizeMenuItem(dish, "en");
    expect(en.variant_title).toBe("Size");
    expect(en.variants?.map((v) => v.label)).toEqual(["Regular", "With french fries"]);
    expect(en.variants?.map((v) => v.key)).toEqual(["normal", "papas-fritas"]);
    const fr = localizeMenuItem(dish, "fr");
    expect(fr.variant_title).toBe("Tamaño");
    expect(fr.variants?.map((v) => v.label)).toEqual(["Normal", "Con papas fritas"]);
    expect(localizeMenuItem(dish, "es")).toBe(dish);
  });

  it("guardar no borra las opciones ni su título (antes compactTranslations solo dejaba cuatro campos)", () => {
    const kept = compactTranslations({
      en: { ...dish.translations!.en, description: "  With fries  " },
      fr: { opt_normal: "   " },
    });
    expect(kept).toEqual({
      en: {
        description: "With fries",
        variant_title: "Size",
        opt_normal: "Regular",
        [optionField("papas-fritas")]: "With french fries",
      },
    });
    expect(
      compactTranslations({ en: { otra_cosa: "x" } as unknown as Record<string, string> })
    ).toEqual({});
  });

  it("el carrito manda la clave de la opción aunque la etiqueta esté traducida", () => {
    const en = localizeMenuItem(dish, "en");
    const line = pickerCartLine(en, en.variants![1], false, 1, "");
    expect(line.variant_label).toBe("With french fries");
    expect(line.variant_key).toBe("papas-fritas");
    const [item] = cartToItems([{ id: "l1", ...line }]);
    expect(item.variant_key).toBe("papas-fritas");
  });
});
