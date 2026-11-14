import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { AI_SETTINGS_LIMITS } from "@/lib/ai-settings-pure";
import {
  OPERATION_DEFAULTS,
  OPERATION_LIMITS,
  PURCHASE_KEYS,
} from "@/lib/operation-pure";
import { latestFunctionBody, migrationText } from "./migraciones";

/**
 * D98 (docs/09, F-340; pregunta 54 del dueño): los días de la compra
 * sugerida (`purchase_lead_days`, `purchase_safety_days`) se editan en
 * Configuración → Operación, con los topes de `validate_app_setting` (B12) y
 * los valores que sembró su migración; Configuración → IA ya no los muestra y
 * Marketing → Compras enlaza a Operación. La base no cambia: las mismas claves
 * de `app_settings`.
 */
const VALIDATE = latestFunctionBody("validate_app_setting");
const SEED = migrationText("20261011120000_h21_ia_datos.sql");
const COMPRAS = readFileSync("app/admin/(panel)/marketing/compras/page.tsx", "utf8");
const OPERACION = readFileSync(
  "app/admin/(panel)/configuracion/operacion/page.tsx",
  "utf8"
);
const LOCALES = ["es", "en", "de", "fr", "it", "pt", "zh"] as const;
type Tree = { [key: string]: Tree | string };
const messages = Object.fromEntries(
  LOCALES.map((l) => [l, JSON.parse(readFileSync(`messages/${l}.json`, "utf8")) as Tree])
);
/** Un texto (o un grupo) de messages por su ruta, o undefined. */
const at = (tree: Tree, path: string): Tree | string | undefined =>
  path
    .split(".")
    .reduce<Tree | string | undefined>(
      (node, part) => (node && typeof node === "object" ? node[part] : undefined),
      tree
    );

describe("los días de la compra sugerida en Configuración → Operación (D98, F-340)", () => {
  it.each(PURCHASE_KEYS.map((key) => [key]))("%s: el rango de la base", (key) => {
    const branch = new RegExp(
      `p_key = '${key}' then\\s+if public\\.try_int\\(v\\) between (\\d+) and (\\d+)`
    ).exec(VALIDATE);
    expect(branch, key).not.toBeNull();
    expect(OPERATION_LIMITS[key]).toEqual({
      min: Number(branch?.[1]),
      max: Number(branch?.[2]),
    });
  });

  it.each(PURCHASE_KEYS.map((key) => [key]))(
    "%s: el valor de fábrica es el que sembró su migración",
    (key) => {
      expect(SEED).toContain(`('${key}', '${OPERATION_DEFAULTS[key]}'::jsonb)`);
    }
  );

  it("Configuración → IA ya no los lleva, y Operación los lee y los muestra en su tarjeta", () => {
    for (const key of PURCHASE_KEYS)
      expect(Object.keys(AI_SETTINGS_LIMITS)).not.toContain(key);
    expect(OPERACION).toContain("...PURCHASE_KEYS");
    expect(OPERACION).toContain('section="purchases"');
  });

  it("Marketing → Compras enlaza a Operación, no a Marketing", () => {
    expect(COMPRAS).toContain('href="/admin/configuracion/operacion"');
    expect(COMPRAS).not.toContain('href="/admin/configuracion/marketing"');
    expect(at(messages.es, "admin.coverage.hint")).toContain("Configuración → Operación");
    expect(at(messages.en, "admin.coverage.hint")).toContain("Settings → Operations");
  });

  it("los 7 idiomas tienen sus textos en admin.config.purchases y ya no en la IA", () => {
    for (const l of LOCALES) {
      for (const key of PURCHASE_KEYS) {
        expect(
          at(messages[l], `admin.config.purchases.fields.${key}`),
          `${l} ${key}`
        ).toBeTruthy();
        expect(
          at(messages[l], `admin.config.marketing.ai.fields.${key}`),
          `${l} ${key}`
        ).toBe(undefined);
      }
    }
  });

  it("su botón no se confunde con el de la sugerencia de preparación (las e2e buscan «Guardar cambios»)", () => {
    for (const l of ["es", "en"] as const) {
      const purchases = String(at(messages[l], "admin.config.purchases.save"));
      const operations = String(at(messages[l], "admin.config.operations.save"));
      expect(purchases.toLowerCase()).not.toContain(operations.toLowerCase());
    }
  });
});
