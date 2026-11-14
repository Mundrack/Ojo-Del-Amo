import { describe, expect, it } from "vitest";
import { existsSync, readFileSync } from "node:fs";
import es from "@/messages/es.json";
import {
  isLocale,
  isPanelPath,
  LOCALE_NAMES,
  LOCALE_TAGS,
  LOCALES,
  localeTag,
  PANEL_LOCALES,
  servedLocale,
  suggestLocale,
} from "@/i18n/config";
import { PANEL_BLOCKING_REASONS } from "@/i18n/pending";
import { ALLERGEN_LABELS } from "@/lib/allergens";
import { compactTranslations, localizeMenuItem } from "@/lib/menu-i18n";
import { formatDate, formatMoney } from "@/lib/utils";
import type { MenuItem } from "@/lib/types";

function flatten(value: unknown, prefix = "", out: string[] = []): string[] {
  if (value && typeof value === "object") {
    for (const [k, v] of Object.entries(value))
      flatten(v, prefix ? `${prefix}.${k}` : k, out);
  } else {
    out.push(prefix);
  }
  return out;
}

describe("idioma de la interfaz (docs/20)", () => {
  it("reconoce solo los idiomas soportados (el servidor no mira el Accept-Language, H02)", () => {
    expect(isLocale("es")).toBe(true);
    expect(isLocale("en")).toBe(true);
    expect(isLocale("zh")).toBe(true);
    expect(isLocale("ru")).toBe(false);
    expect(isLocale("zh-Hans")).toBe(false);
  });

  it("sugiere el primer idioma soportado del navegador, sin región (H03)", () => {
    expect(suggestLocale(["en-US", "en", "es"])).toBe("en");
    expect(suggestLocale(["pt-BR", "es-EC"])).toBe("pt");
    expect(suggestLocale(["ru-RU", "ko"])).toBeNull();
    expect(suggestLocale([])).toBeNull();
  });

  it("el panel solo se sirve en sus idiomas completos; la web, en todos (F-23 de docs/41)", () => {
    expect(isPanelPath("/admin")).toBe(true);
    expect(isPanelPath("/admin/gerencia/facturacion")).toBe(true);
    expect(isPanelPath("/administracion")).toBe(false);
    expect(isPanelPath("/mis-pedidos")).toBe(false);
    expect(servedLocale("it", false)).toBe("it");
    expect(servedLocale("it", true)).toBe("es");
    expect(servedLocale("zh", true)).toBe("es");
    expect(servedLocale("en", true)).toBe("en");
    expect(servedLocale(undefined, true)).toBe("es");
    expect(servedLocale("ru", false)).toBe("es");
  });

  it("un idioma del panel no tiene textos del panel sin traducir o mal traducidos (Q-B7.5)", () => {
    // B7.6: la traducción automática ya revisada por `npm run i18n:revisar`
    // (auto, auto_ai) se sirve con su aviso; lo que dice error, no.
    for (const locale of PANEL_LOCALES.filter((l) => l !== "es")) {
      expect(LOCALES).toContain(locale);
      const file = `messages/pendientes/${locale}.json`;
      const pending: Record<string, string> = JSON.parse(readFileSync(file, "utf8"));
      const blocked = Object.entries(pending).filter(
        ([key, reason]) => key.startsWith("admin.") && PANEL_BLOCKING_REASONS.has(reason)
      );
      expect(blocked).toEqual([]);
    }
  });

  it("los motivos que frenan un idioma del panel son los que dicen error (Q-B7.5)", () => {
    expect([...PANEL_BLOCKING_REASONS].sort()).toEqual(
      ["copia_en", "empty", "garbled", "icu", "markers"].sort()
    );
    expect(PANEL_BLOCKING_REASONS.has("auto")).toBe(false);
    expect(PANEL_BLOCKING_REASONS.has("auto_ai")).toBe(false);
  });

  it("cada idioma tiene nombre nativo y etiqueta BCP 47; la etiqueta vale para Intl (H10)", () => {
    for (const locale of LOCALES) {
      expect(LOCALE_NAMES[locale]).toBeTruthy();
      expect(LOCALE_TAGS[locale]).toMatch(/^[a-z]{2}-[A-Z][a-z]+$|^[a-z]{2}-[A-Z]{2}$/);
      expect(new Intl.NumberFormat(LOCALE_TAGS[locale]).resolvedOptions().locale).toBe(
        LOCALE_TAGS[locale]
      );
    }
    expect(localeTag("zh")).toBe("zh-Hans");
    expect(localeTag("xx")).toBe("es-EC");
  });

  it("cada messages/<idioma>.json tiene exactamente las mismas claves que es.json", () => {
    const expected = flatten(es).sort();
    for (const locale of LOCALES) {
      if (locale === "es") continue;
      const messages = JSON.parse(readFileSync(`messages/${locale}.json`, "utf8"));
      expect(flatten(messages).sort(), locale).toEqual(expected);
    }
  });

  it("dinero y fechas cambian de formato por idioma, no de moneda ni de zona", () => {
    expect(formatMoney(12.5, "es")).toContain("12,50");
    expect(formatMoney(12.5, "en")).toBe("$12.50");
    // 03:30 UTC del 9 de octubre son las 22:30 del 8 en Ecuador
    expect(formatDate("2026-10-09T03:30:00Z", "en")).toMatch(/Oct 0?8, 2026.*22:30/);
    expect(formatDate("2026-10-09T03:30:00Z", "es")).toMatch(/08.*oct.*2026.*22:30/);
  });
});

const dish: MenuItem = {
  id: "x",
  name: "Rack de Cordero",
  category: "especialidades",
  description: "Corte tipo francés",
  price: 16.5,
  variants: null,
  combo_extra_price: null,
  combo_description: null,
  weight_grams: null,
  availability_note: "Solo sábados",
  image_url: null,
  target_batch: 0,
  is_active: true,
  is_alcohol: false,
  sort_order: 1,
  created_at: "2026-10-01T00:00:00Z",
  translations: { en: { name: "Rack of Lamb", description: "  " } },
};

/**
 * Los alérgenos que se escriben igual que en español (cognados revisados en
 * la 8.5): «Gluten» en inglés, francés y alemán; «Lácteos» y «Sulfitos» en
 * portugués.
 */
const ALLERGEN_SAME_AS_SPANISH: Readonly<Record<string, readonly string[]>> = {
  en: ["gluten"],
  fr: ["gluten"],
  de: ["gluten"],
  pt: ["lacteos", "sulfitos"],
};

describe("los doce alérgenos en los siete idiomas (F-48, B7)", () => {
  it("cada alérgeno de la base tiene su nombre en cada idioma, revisado y traducido", () => {
    const keys = Object.keys(ALLERGEN_LABELS).sort();
    for (const locale of LOCALES) {
      const { allergens } = JSON.parse(
        readFileSync(`messages/${locale}.json`, "utf8")
      ) as {
        allergens: Record<string, string>;
      };
      expect(Object.keys(allergens).sort(), locale).toEqual(keys);
      if (locale === "es") continue;
      const file = `messages/pendientes/${locale}.json`;
      const pending: Record<string, string> = existsSync(file)
        ? JSON.parse(readFileSync(file, "utf8"))
        : {};
      for (const key of keys) {
        const name = allergens[key].trim();
        expect(name, `${locale}.${key}`).not.toBe("");
        // Revisado a mano (8.5): ninguno espera revisión en pendientes.
        expect(pending[`allergens.${key}`], `${locale}.${key}`).toBeUndefined();
        if (!ALLERGEN_SAME_AS_SPANISH[locale]?.includes(key))
          expect(name, `${locale}.${key}`).not.toBe(
            es.allergens[key as keyof typeof es.allergens]
          );
      }
    }
  });
});

describe("traducciones de la carta (menu_items.translations)", () => {
  it("usa la traducción cuando existe y deja el español cuando falta", () => {
    const en = localizeMenuItem(dish, "en");
    expect(en.name).toBe("Rack of Lamb");
    expect(en.description).toBe("Corte tipo francés");
    expect(en.availability_note).toBe("Solo sábados");
    expect(en.price).toBe(16.5);
    expect(localizeMenuItem(dish, "es")).toBe(dish);
  });

  it("compactTranslations descarta campos vacíos e idiomas sin texto", () => {
    expect(
      compactTranslations({ en: { name: " Lamb ", description: "" }, fr: { name: "  " } })
    ).toEqual({ en: { name: "Lamb" } });
  });
});
