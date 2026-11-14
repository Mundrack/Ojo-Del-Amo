import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { ALLERGEN_LABELS } from "@/lib/allergens";
import { latestFunctionBody, migrationFiles, migrationText } from "./migraciones";

/**
 * D129 (5-nov, la dueña): la piña y el ajo entran a la lista de alérgenos; la
 * mostaza se queda (la salsa honey mustard la lleva). Migración
 * 20261105130000: los dos valores del tipo `allergen` y el tope de alergias
 * por línea (`create_order` v33) y por cuenta (`save_my_allergens` v2), que
 * era 12 fijo y pasa a los que tenga el tipo. Contra la base lo prueba
 * verificar-personalizacion.sql §7.
 */
const FILE = "20261105130000_alergenos_pina_y_ajo.sql";
const LOCALES = ["es", "en", "de", "fr", "it", "pt", "zh"];
const sql = migrationText(FILE);

/** El código sin las líneas que son solo comentario y con los espacios juntos. */
function code(text: string): string {
  return text
    .split("\n")
    .filter((line) => !/^\s*--/.test(line))
    .join("\n")
    .replace(/\s+/g, " ")
    .trim();
}

/** El cuerpo de una función en una migración (hasta su primer revoke). */
function bodyIn(file: string, name: string): string {
  const text = migrationText(file);
  const start = text.lastIndexOf(`create or replace function public.${name}(`);
  const end = text.indexOf("\nrevoke", start);
  return text.slice(start, end);
}

describe("D129: la piña y el ajo", () => {
  it("el tipo suma los dos sin usarlos en la misma migración", () => {
    expect(sql).toContain("alter type public.allergen add value if not exists 'pina';");
    expect(sql).toContain("alter type public.allergen add value if not exists 'ajo';");
    // Un valor nuevo de un enum no se usa en la transacción que lo agrega.
    const rest = sql.slice(sql.indexOf("add value if not exists 'ajo';") + 30);
    expect(rest).not.toMatch(/'pina'|'ajo'/);
  });

  it("la carta, el panel y los siete idiomas los nombran; la mostaza se queda", () => {
    expect(ALLERGEN_LABELS.pina).toBe("Piña");
    expect(ALLERGEN_LABELS.ajo).toBe("Ajo");
    expect(ALLERGEN_LABELS.mostaza).toBe("Mostaza");
    for (const locale of LOCALES) {
      const messages = JSON.parse(readFileSync(`messages/${locale}.json`, "utf8"));
      expect(messages.allergens.pina, locale).toBeTruthy();
      expect(messages.allergens.ajo, locale).toBeTruthy();
      expect(messages.allergens.mostaza, locale).toBeTruthy();
    }
  });

  it("el tope de alergias es el del tipo, no 12 fijo, y nada más cambia", () => {
    const cap = "cardinality(enum_range(null::public.allergen))";
    for (const [name, before, from] of [
      [
        "create_order",
        "20261105110000_platos_por_dia_y_cambios_sin_costo.sql",
        "jsonb_array_length(it->'allergens') > 12",
      ],
      [
        "save_my_allergens",
        "20261024030000_alergias_en_cuenta.sql",
        "jsonb_array_length(p->'allergens') > 12",
      ],
    ] as const) {
      const chain = migrationFiles.filter((f) =>
        migrationText(f).includes(`create or replace function public.${name}(`)
      );
      expect(chain.slice(-2), name).toEqual([before, FILE]);
      const latest = code(latestFunctionBody(name));
      expect(latest).toBe(code(bodyIn(FILE, name)));
      expect(latest).not.toContain(from);
      const to = from.replace("12", cap);
      expect(latest.replace(to, from), name).toBe(code(bodyIn(before, name)));
    }
  });
});
