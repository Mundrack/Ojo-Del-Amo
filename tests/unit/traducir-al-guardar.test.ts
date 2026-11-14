import { describe, expect, it, vi } from "vitest";
import {
  MANUAL_MARK,
  applyMenuTranslations,
  failedTranslations,
  fieldState,
  planMenuTranslations,
  sourceFingerprint,
  type MenuSource,
  type TranslationState,
} from "@/lib/translate/menu-batch";
import { decideDishTranslation } from "@/lib/translate/dish-marks";
import {
  MIN_TRANSLATION_CORES,
  MIN_TRANSLATION_MEMORY_GB,
  canTranslateHere,
  readDeviceSignals,
} from "@/lib/translate/device";
import {
  DishQueueError,
  MAX_CONFLICT_RETRIES,
  mergeQueue,
  queueOutcome,
  runDishQueue,
  translateDish,
  type QueueDeps,
  type QueueDish,
} from "@/lib/translate/dish-queue";
import { translatableLocales } from "@/lib/translate";

/**
 * Fila 2.4 del plan del dueño: el plato se traduce al guardar en una
 * computadora, queda pendiente en el celular, el nombre queda en español y
 * lo corregido a mano no se pisa. Todo con un traductor simulado: ningún
 * modelo se descarga.
 */
const LOCALES = translatableLocales();
const fp = sourceFingerprint;

/** El traductor simulado: «[fr] texto», o null para lo que «no pudo». */
function fakeTranslate(fail: string[] = []) {
  return vi.fn(async (texts: string[], locale: string) =>
    texts.map((t) => (fail.includes(t) ? null : `[${locale}] ${t}`))
  );
}

const lamb: MenuSource = {
  id: "lamb",
  name: "Piña Lamb",
  description: "Cordero con piña",
  combo_description: "Con papas y bebida",
  availability_note: null,
};

describe("la huella del español", () => {
  it("es FNV-1a de 32 bits en hexadecimal (vectores conocidos) y cambia con el texto", () => {
    expect(fp("")).toBe("811c9dc5");
    expect(fp("a")).toBe("e40c292c");
    expect(fp("Cordero con piña")).toMatch(/^[0-9a-f]{8}$/);
    expect(fp("Cordero con piña")).toBe(fp("Cordero con piña"));
    expect(fp("Cordero con piña")).not.toBe(fp("Cordero con piña asada"));
  });
});

describe("qué se traduce (planMenuTranslations y fieldState)", () => {
  it("un plato nuevo: la descripción y el combo en los seis idiomas; el nombre nunca", () => {
    const jobs = planMenuTranslations([lamb], LOCALES);
    expect(LOCALES).toHaveLength(6);
    expect(jobs).toHaveLength(12);
    expect(new Set(jobs.map((j) => j.field))).toEqual(
      new Set(["description", "combo_description"])
    );
    expect(jobs.every((j) => j.locale !== "es")).toBe(true);
  });

  it("distingue cada estado de un campo", () => {
    const dish: MenuSource = {
      ...lamb,
      availability_note: "Fines de semana",
      translations: {
        en: { description: "Lamb with pineapple", combo_description: "Fries and drink" },
        fr: { description: "Agneau à l'ananas" },
        it: { description: "Agnello vecchio" },
        de: {},
      },
      translations_auto: {
        en: { description: fp("Cordero con piña"), combo_description: MANUAL_MARK },
        it: { description: fp("Cordero") },
        de: { description: fp("Cordero con piña") },
      },
    };
    expect(fieldState(dish, "en", "description")).toBe("done");
    expect(fieldState(dish, "en", "combo_description")).toBe("manual");
    expect(fieldState(dish, "fr", "description")).toBe("legacy");
    expect(fieldState(dish, "it", "description")).toBe("stale");
    expect(fieldState(dish, "de", "description")).toBe("failed");
    expect(fieldState(dish, "pt", "description")).toBe("missing");
    expect(
      fieldState({ ...dish, availability_note: "" }, "en", "availability_note")
    ).toBe("none");
    const jobs = planMenuTranslations([dish], ["en", "fr", "it", "de"]);
    // Lo manual, lo anterior a 2.4 y lo que el modelo no pudo no se tocan.
    expect(jobs.map((j) => `${j.locale}.${j.field}`).sort()).toEqual([
      "de.availability_note",
      "de.combo_description",
      "en.availability_note",
      "fr.availability_note",
      "fr.combo_description",
      "it.availability_note",
      "it.combo_description",
      "it.description",
    ]);
    // El reintento a pedido sí incluye lo que falló.
    expect(
      planMenuTranslations([dish], ["de"], { retryFailed: true }).some(
        (j) => j.field === "description"
      )
    ).toBe(true);
    expect(failedTranslations(dish, ["es", "en", "de"])).toEqual([
      { locale: "de", field: "description" },
    ]);
  });

  it("si el dueño borra la descripción, se quita la automática y queda la manual", () => {
    const dish: MenuSource = {
      ...lamb,
      description: "",
      translations: {
        en: { description: "Lamb" },
        fr: { description: "Agneau (à moi)" },
      },
      translations_auto: {
        en: { description: fp("Cordero con piña") },
        fr: { description: MANUAL_MARK },
      },
    };
    const state = applyMenuTranslations(dish, [], []);
    expect(state.translations).toEqual({ fr: { description: "Agneau (à moi)" } });
    expect(state.translations_auto).toEqual({ fr: { description: MANUAL_MARK } });
  });
});

describe("lo que guarda el editor (decideDishTranslation)", () => {
  const saved: MenuSource = {
    ...lamb,
    translations: { en: { name: "Black Sheep", description: "Lamb with pineapple" } },
    translations_auto: { en: { description: fp("Cordero con piña") } },
  };

  it("cambiar solo el precio no manda traducciones ni deja nada pendiente", () => {
    const upToDate = applyMenuTranslations(
      saved,
      planMenuTranslations([saved], LOCALES),
      planMenuTranslations([saved], LOCALES).map((j) => `[${j.locale}] ${j.text}`)
    );
    const original = { ...saved, ...upToDate };
    const decision = decideDishTranslation(original, { ...original }, LOCALES);
    expect(decision.patch).toEqual({});
    expect(decision.needsTranslation).toBe(false);
  });

  it("sin tocar el plegable no se mandan traducciones (no pisa al traductor) y el español nuevo queda pendiente", () => {
    const decision = decideDishTranslation(
      saved,
      { ...saved, description: "Cordero asado con piña" },
      LOCALES
    );
    expect(decision.patch.translations).toBeUndefined();
    expect(decision.patch.translation_pending).toBe(true);
    expect(decision.needsTranslation).toBe(true);
  });

  it("una corrección a mano queda «manual» y la siguiente traducción automática no la pisa", async () => {
    const edited = {
      ...saved,
      description: "Cordero asado con piña",
      translations: {
        en: { name: "Black Sheep", description: "Roast lamb with pineapple (mine)" },
      },
    };
    const decision = decideDishTranslation(saved, edited, LOCALES);
    expect(decision.patch.translations?.en?.description).toBe(
      "Roast lamb with pineapple (mine)"
    );
    expect(decision.patch.translations_auto?.en?.description).toBe(MANUAL_MARK);
    const stored: MenuSource = { ...edited, ...decision.patch };
    const translate = fakeTranslate();
    const state = await translateDish(stored, LOCALES, { translate });
    expect(state?.translations.en).toEqual({
      name: "Black Sheep",
      description: "Roast lamb with pineapple (mine)",
      combo_description: "[en] Con papas y bebida",
    });
    expect(state?.translations.fr?.description).toBe("[fr] Cordero asado con piña");
    // Los nombres quedan en español: el traductor nunca recibe «Piña Lamb».
    expect(translate.mock.calls.flatMap(([texts]) => texts)).not.toContain("Piña Lamb");
  });

  it("vaciar un campo lo devuelve al traductor", () => {
    const manual: MenuSource = {
      ...saved,
      translations_auto: { en: { description: MANUAL_MARK } },
    };
    const decision = decideDishTranslation(
      manual,
      { ...manual, translations: { en: { name: "Black Sheep", description: "" } } },
      ["en"]
    );
    expect(decision.patch.translations_auto).toEqual({});
    expect(decision.patch.translation_pending).toBe(true);
  });

  it("una traducción anterior a 2.4 se respeta, salvo que su español cambie: entonces se rehace", () => {
    const legacy: MenuSource = {
      ...lamb,
      combo_description: null,
      translations: { fr: { description: "Agneau à l'ananas" } },
    };
    const same = decideDishTranslation(legacy, { ...legacy, name: "Piña Lamb XL" }, [
      "fr",
    ]);
    expect(same.patch).toEqual({});
    const changed = decideDishTranslation(
      legacy,
      { ...legacy, description: "Cordero asado con piña" },
      ["fr"]
    );
    expect(changed.patch.translations).toBeUndefined();
    expect(changed.patch.translations_auto).toEqual({
      fr: { description: fp("Cordero con piña") },
    });
    const stored = { ...legacy, description: "Cordero asado con piña", ...changed.patch };
    expect(fieldState(stored, "fr", "description")).toBe("stale");
  });

  it("un plato nuevo con descripción nace pendiente; sin textos, no", () => {
    expect(decideDishTranslation(null, lamb, LOCALES).patch.translation_pending).toBe(
      true
    );
    const plain = decideDishTranslation(
      null,
      { id: "x", name: "Agua", description: null, translations: {} },
      LOCALES
    );
    expect(plain.patch).toEqual({});
    expect(plain.needsTranslation).toBe(false);
  });
});

describe("¿este equipo traduce? (canTranslateHere)", () => {
  const scope = { Worker: function Worker() {}, WebAssembly: {} };
  const desktop = {
    userAgent: "Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/141.0",
    webdriver: false,
    hardwareConcurrency: 8,
    deviceMemory: 8,
    maxTouchPoints: 0,
  };
  const can = (nav: Parameters<typeof readDeviceSignals>[0], s = scope) =>
    canTranslateHere(readDeviceSignals(nav, s));

  it("una computadora sí; sin memoria informada (Safari, Firefox) también", () => {
    expect(can(desktop)).toBe(true);
    expect(can({ ...desktop, deviceMemory: undefined })).toBe(true);
  });

  it("el celular, el iPad, un navegador automatizado o un equipo chico no", () => {
    expect(can({ ...desktop, userAgent: "Mozilla/5.0 (Linux; Android 14) Mobile" })).toBe(
      false
    );
    expect(can({ ...desktop, userAgentData: { mobile: true } })).toBe(false);
    expect(
      can({ ...desktop, userAgent: "Mozilla/5.0 (Macintosh; Intel)", maxTouchPoints: 5 })
    ).toBe(false);
    expect(can({ ...desktop, webdriver: true })).toBe(false);
    expect(can({ ...desktop, hardwareConcurrency: MIN_TRANSLATION_CORES - 1 })).toBe(
      false
    );
    expect(can({ ...desktop, deviceMemory: MIN_TRANSLATION_MEMORY_GB / 2 })).toBe(false);
    expect(can(desktop, { WebAssembly: {} } as typeof scope)).toBe(false);
  });
});

describe("la cola de pendientes (runDishQueue)", () => {
  function queueDeps(
    dishes: Record<string, QueueDish>,
    overrides: Partial<QueueDeps> = {}
  ) {
    const saves: { id: string; state: unknown }[] = [];
    const deps: QueueDeps = {
      load: vi.fn(async (id: string) => dishes[id] ?? null),
      save: vi.fn(async (id, state) => {
        saves.push({ id, state });
        return "saved" as const;
      }),
      translate: fakeTranslate(),
      onProgress: vi.fn(),
      ...overrides,
    };
    return { deps, saves };
  }
  const pending: QueueDish = {
    ...lamb,
    combo_description: null,
    translations: {},
    translations_auto: {},
    translation_pending: true,
    updated_at: "2026-10-15T12:00:00+00:00",
  };

  it("traduce idioma por idioma con aviso de avance y guarda con la condición del plato", async () => {
    const { deps, saves } = queueDeps({ lamb: pending });
    const summary = await runDishQueue(["lamb", "lamb"], LOCALES, deps);
    expect(summary).toEqual({
      saved: 1,
      skipped: 0,
      conflicts: 0,
      failed: [],
      foreign: [],
    });
    expect(deps.save).toHaveBeenCalledWith(
      "lamb",
      expect.anything(),
      pending.updated_at,
      false
    );
    const progress = vi.mocked(deps.onProgress!).mock.calls.map(([p]) => p.locale);
    expect(progress).toEqual([null, ...LOCALES]);
    const state = saves[0].state as { translations: Record<string, { name?: string }> };
    expect(Object.keys(state.translations)).toEqual(LOCALES);
    expect(Object.values(state.translations).every((t) => t.name === undefined)).toBe(
      true
    );
  });

  it("un plato pendiente sin nada que traducir se desmarca; uno al día y sin marca se salta", async () => {
    const plain = { ...pending, id: "plain", description: null };
    const quiet = { ...plain, id: "quiet", translation_pending: false };
    const { deps, saves } = queueDeps({ plain, quiet });
    const summary = await runDishQueue(["plain", "quiet", "missing"], LOCALES, deps);
    expect(summary).toEqual({
      saved: 1,
      skipped: 2,
      conflicts: 0,
      failed: [],
      foreign: [],
    });
    expect(saves.map((s) => s.id)).toEqual(["plain"]);
    expect(deps.translate).not.toHaveBeenCalled();
  });

  it("B7.3: lo que no parece español no se traduce y el plato queda pendiente", async () => {
    const english = {
      ...pending,
      id: "english",
      name: "SONDA inglés",
      description: "Lamb stew with pineapple and rice",
    };
    const mixed = {
      ...pending,
      id: "mixed",
      name: "SONDA mezcla",
      description: "Cordero con piña",
      availability_note: "Only on weekends with the family",
    };
    const { deps, saves } = queueDeps({ english, mixed });
    const summary = await runDishQueue(["english", "mixed"], LOCALES, deps);
    expect(summary.foreign).toEqual(["SONDA inglés", "SONDA mezcla"]);
    // El de inglés no tiene nada que traducir: no se guarda y sigue pendiente.
    expect(saves.map((s) => s.id)).toEqual(["mixed"]);
    expect(deps.save).toHaveBeenCalledWith(
      "mixed",
      expect.anything(),
      mixed.updated_at,
      true
    );
    const texts = vi.mocked(deps.translate).mock.calls.flatMap(([t]) => t);
    expect(texts).toContain("Cordero con piña");
    expect(texts).not.toContain("Only on weekends with the family");
    expect(queueOutcome(summary)).toMatchObject({ phase: "done", foreign: 2 });
  });

  it("si el plato cambió mientras se traducía, lo vuelve a leer; con el tope, lo deja pendiente", async () => {
    const save = vi
      .fn<QueueDeps["save"]>()
      .mockResolvedValueOnce("conflict")
      .mockResolvedValueOnce("saved");
    const first = queueDeps({ lamb: pending }, { save });
    expect(await runDishQueue(["lamb"], ["en"], first.deps)).toEqual({
      saved: 1,
      skipped: 0,
      conflicts: 0,
      failed: [],
      foreign: [],
    });
    expect(first.deps.load).toHaveBeenCalledTimes(2);
    const always = queueDeps(
      { lamb: pending },
      { save: vi.fn(async () => "conflict" as const) }
    );
    expect(await runDishQueue(["lamb"], ["en"], always.deps)).toEqual({
      saved: 0,
      skipped: 0,
      conflicts: 1,
      failed: [],
      foreign: [],
    });
    expect(always.deps.load).toHaveBeenCalledTimes(MAX_CONFLICT_RETRIES + 1);
  });

  it("si el motor falla, corta con el plato y lo que falta para reintentar, sin guardar", async () => {
    const other = { ...pending, id: "other", name: "Otro" };
    const { deps, saves } = queueDeps(
      { lamb: pending, other },
      { translate: vi.fn(async () => Promise.reject(new Error("sin red"))) }
    );
    const error = await runDishQueue(["lamb", "other"], LOCALES, deps).catch((e) => e);
    expect(error).toBeInstanceOf(DishQueueError);
    expect(error.dish).toBe("Piña Lamb");
    expect(error.remaining).toEqual(["lamb", "other"]);
    expect(saves).toEqual([]);
  });

  it("lo que el modelo no pudo queda en español con la huella del intento (no se reintenta solo)", async () => {
    const { deps, saves } = queueDeps(
      { lamb: pending },
      { translate: fakeTranslate(["Cordero con piña"]) }
    );
    await runDishQueue(["lamb"], ["en"], deps);
    const state = saves[0].state as TranslationState;
    expect(state.translations).toEqual({});
    expect(state.translations_auto).toEqual({
      en: { description: fp("Cordero con piña") },
    });
    const stored = { ...pending, ...state, translation_pending: false };
    expect(planMenuTranslations([stored], ["en"])).toEqual([]);
  });

  it("mergeQueue no repite platos y respeta el orden", () => {
    expect(mergeQueue(["a", "b"], ["b", "c", "a"])).toEqual(["a", "b", "c"]);
  });
});
