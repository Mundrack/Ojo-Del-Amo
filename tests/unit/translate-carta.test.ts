import { describe, expect, it, vi } from "vitest";
import {
  applyMenuTranslations,
  groupByItem,
  planMenuTranslations,
  sourceFingerprint,
  type MenuSource,
} from "@/lib/translate/menu-batch";
import {
  runMenuTranslation,
  type MenuScriptDeps,
  type ScriptDish,
} from "@/lib/translate/menu-script";
import { MANUAL_MARK } from "@/lib/translate/menu-batch";

/**
 * Traducción de la carta (H10, con las reglas de la fila 2.4): qué falta,
 * cómo se guarda y el script local con dobles. Los nombres quedan en español.
 */
const dishes: MenuSource[] = [
  {
    id: "a",
    name: "Oveja Negra",
    description: "Cordero al horno",
    combo_description: "",
    availability_note: null,
    translations: {
      en: { name: "Black Sheep" },
      fr: { name: "Mouton Noir", description: " " },
    },
  },
  { id: "b", name: "Yaguarlocro", description: null, translations: null },
  { id: "c", name: "Locro", description: "Locro de papa", translations: null },
];

describe("planMenuTranslations", () => {
  it("propone la descripción, el combo y el aviso que faltan; nunca el nombre ni el español", () => {
    const jobs = planMenuTranslations(dishes, ["es", "en", "fr"]);
    expect(jobs).toEqual([
      { itemId: "a", locale: "en", field: "description", text: "Cordero al horno" },
      { itemId: "a", locale: "fr", field: "description", text: "Cordero al horno" },
      { itemId: "c", locale: "en", field: "description", text: "Locro de papa" },
      { itemId: "c", locale: "fr", field: "description", text: "Locro de papa" },
    ]);
    expect(jobs.some((j) => (j.field as string) === "name")).toBe(false);
    expect(planMenuTranslations(dishes, ["es"])).toEqual([]);
  });
  it("groupByItem conserva el orden de los platos", () => {
    const groups = groupByItem(planMenuTranslations(dishes, ["en", "fr"]));
    expect([...groups.keys()]).toEqual(["a", "c"]);
    expect(groups.get("a")?.length).toBe(2);
  });
});

describe("applyMenuTranslations", () => {
  it("mezcla lo traducido, deja la huella del español y no escribe lo que quedó para revisar", () => {
    const jobs = planMenuTranslations([dishes[0]], ["en", "fr"]);
    const next = applyMenuTranslations(dishes[0], jobs, ["Roast lamb", null]);
    const mark = sourceFingerprint("Cordero al horno");
    expect(next).toEqual({
      translations: {
        en: { name: "Black Sheep", description: "Roast lamb" },
        fr: { name: "Mouton Noir" },
      },
      translations_auto: { en: { description: mark }, fr: { description: mark } },
    });
    // El objeto original no se modifica.
    expect(dishes[0].translations?.en).toEqual({ name: "Black Sheep" });
  });
});

const VERSION = "2026-10-15T12:00:00+00:00";
const stored: ScriptDish[] = dishes.map((d) => ({ ...d, updated_at: VERSION }));

function fakeDeps(
  overrides: Partial<MenuScriptDeps["auth"]> = {},
  store: Partial<MenuScriptDeps["store"]> = {}
) {
  const update = vi.fn<MenuScriptDeps["store"]["update"]>(async () => "saved");
  const prompt = vi.fn(async () => "123456");
  const verifyCode = vi.fn(async () => {});
  const deps: MenuScriptDeps = {
    auth: {
      signIn: vi.fn(async () => {}),
      hasSecondFactor: async () => true,
      verifyCode,
      isAdmin: async () => true,
      ...overrides,
    },
    store: { list: async () => stored, load: async () => null, update, ...store },
    prompt,
    translate: async (texts) =>
      texts.map((t) => (t === "Locro de papa" ? null : `JA:${t}`)),
    log: () => {},
  };
  return { deps, update, prompt, verifyCode };
}

describe("runMenuTranslation (script local)", () => {
  it("pide el código, sube la sesión y guarda plato por plato con sus marcas; lo que no se tradujo queda marcado como intento", async () => {
    const { deps, update, prompt, verifyCode } = fakeDeps();
    const summary = await runMenuTranslation(deps, {
      locale: "ja",
      email: "a@b.c",
      password: "x",
    });
    expect(prompt).toHaveBeenCalledTimes(1);
    expect(verifyCode).toHaveBeenCalledWith("123456");
    expect(update).toHaveBeenCalledTimes(2);
    expect(update).toHaveBeenCalledWith(
      "a",
      {
        translations: {
          en: { name: "Black Sheep" },
          fr: { name: "Mouton Noir" },
          ja: { description: "JA:Cordero al horno" },
        },
        translations_auto: { ja: { description: sourceFingerprint("Cordero al horno") } },
      },
      VERSION
    );
    // El nombre no se tradujo; el intento fallido deja la huella y ningún texto.
    expect(update).toHaveBeenCalledWith(
      "c",
      {
        translations: {},
        translations_auto: { ja: { description: sourceFingerprint("Locro de papa") } },
      },
      VERSION
    );
    expect(summary).toEqual({ updated: 2, review: 1, texts: 1, conflicts: 0 });
  });

  it("si el dueño corrigió el plato mientras el script traducía, relee y no pisa su corrección (TR-05)", async () => {
    // Mientras el script traducía, el dueño escribió a mano la descripción
    // japonesa de «a» y otra pestaña tradujo «c».
    const fresh: Record<string, ScriptDish> = {
      a: {
        ...stored[0],
        translations: { ...stored[0].translations, ja: { description: "Mía" } },
        translations_auto: { ja: { description: MANUAL_MARK } },
        updated_at: "2026-10-15T12:05:00+00:00",
      },
      c: {
        ...stored[2],
        translations: { ja: { description: "Otra pestaña" } },
        translations_auto: { ja: { description: sourceFingerprint("Locro de papa") } },
        updated_at: "2026-10-15T12:06:00+00:00",
      },
    };
    const update = vi.fn<MenuScriptDeps["store"]["update"]>(async (_id, _state, at) =>
      at === VERSION ? "conflict" : "saved"
    );
    const translate = vi.fn(async (texts: string[]) => texts.map((t) => `JA:${t}`));
    const { deps } = fakeDeps({}, { update, load: async (id) => fresh[id] ?? null });
    const summary = await runMenuTranslation(
      { ...deps, translate },
      { locale: "ja", email: "a@b.c", password: "x" }
    );
    // Cada plato chocó una vez, se releyó y ya no quedaba nada por hacer: su
    // corrección y la traducción de la otra pestaña quedan intactas.
    expect(update).toHaveBeenCalledTimes(2);
    expect(update.mock.calls.every(([, , at]) => at === VERSION)).toBe(true);
    expect(translate).toHaveBeenCalledTimes(1);
    expect(summary).toEqual({ updated: 0, review: 0, texts: 0, conflicts: 0 });
  });

  it("si el plato sigue cambiando, lo deja sin tocar después de los reintentos", async () => {
    const update = vi.fn<MenuScriptDeps["store"]["update"]>(async () => "conflict");
    const { deps } = fakeDeps(
      {},
      { update, load: async (id) => stored.find((d) => d.id === id) ?? null }
    );
    const summary = await runMenuTranslation(deps, {
      locale: "ja",
      email: "a@b.c",
      password: "x",
    });
    expect(summary.conflicts).toBe(2);
    expect(summary.updated).toBe(0);
  });

  it("si la base no reconoce la sesión como admin (aal1 con la exigencia encendida) no escribe nada", async () => {
    const { deps, update } = fakeDeps({ isAdmin: async () => false });
    await expect(
      runMenuTranslation(deps, { locale: "ja", email: "a@b.c", password: "x" })
    ).rejects.toThrow(/admin/);
    expect(update).not.toHaveBeenCalled();
  });

  it("sin app autenticadora no pide código", async () => {
    const { deps, prompt, verifyCode } = fakeDeps({ hasSecondFactor: async () => false });
    await runMenuTranslation(deps, { locale: "ja", email: "a@b.c", password: "x" });
    expect(prompt).not.toHaveBeenCalled();
    expect(verifyCode).not.toHaveBeenCalled();
  });
});
