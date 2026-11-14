import { describe, expect, it } from "vitest";
import { NO_ALLERGENS, parseMyAllergens } from "@/lib/my-allergens-pure";

/**
 * 6.5 (B6.3): la respuesta de `get_my_allergens` se lee con cuidado. La regla
 * de verdad (quién lee, cuándo se guarda y cuándo se borra) la prueba
 * scripts/sql/verificar-alergias-cuenta.sql.
 */
describe("parseMyAllergens", () => {
  it("encendido: las alergias de la lista, sin repetir, y desde cuándo", () => {
    expect(
      parseMyAllergens({
        ok: true,
        allergens: ["gluten", "mani", "gluten", "kryptonita", 3],
        consented_at: "2026-10-24T15:00:00Z",
      })
    ).toEqual({
      enabled: true,
      allergens: ["gluten", "mani"],
      consentedAt: "2026-10-24T15:00:00Z",
      savedWhileOff: false,
    });
  });

  it("encendido y sin nada guardado: la sección vacía", () => {
    expect(parseMyAllergens({ ok: true, allergens: [], consented_at: null })).toEqual({
      enabled: true,
      allergens: [],
      consentedAt: null,
      savedWhileOff: false,
    });
  });

  it("apagado: nada, salvo avisar que hay algo guardado para poder borrarlo", () => {
    expect(
      parseMyAllergens({ ok: false, error: "feature_off", has_saved: false })
    ).toEqual(NO_ALLERGENS);
    expect(
      parseMyAllergens({ ok: false, error: "feature_off", has_saved: true })
    ).toEqual({
      ...NO_ALLERGENS,
      savedWhileOff: true,
    });
  });

  it("sin sesión, un error o cualquier otra cosa: nada", () => {
    for (const raw of [
      null,
      "ok",
      { ok: false, error: "forbidden" },
      { allergens: ["gluten"] },
    ]) {
      expect(parseMyAllergens(raw)).toEqual(NO_ALLERGENS);
    }
  });
});
