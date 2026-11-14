import { describe, expect, it, vi } from "vitest";
import {
  MANUAL_MARK,
  MAX_TRANSLATIONS_JSON_CHARS,
  MAX_TRANSLATION_CHARS,
  applyMenuTranslations,
  fieldState,
  jsonbTextLength,
  planMenuTranslations,
  sourceFingerprint,
  type MenuSource,
} from "@/lib/translate/menu-batch";
import {
  CHECK_VIOLATION,
  DishQueueError,
  addSummaries,
  emptySummary,
  queueOutcome,
  runDishQueue,
  type QueueDeps,
  type QueueDish,
} from "@/lib/translate/dish-queue";
import { canTranslateHere, readDeviceSignals } from "@/lib/translate/device";
import {
  DISH_TRANSLATION_LOCK,
  runExclusive,
  type TabLocks,
} from "@/lib/translate/tab-lock";
import {
  isNewerVersion,
  menuItemToDraft,
  rebaseDraft,
  threeWay,
  withFreshText,
} from "@/lib/menu-item-draft-pure";
import type { MenuItem } from "@/lib/types";

/**
 * Revisión adversaria de la fila 2.4 (TR-01 a TR-14): lo que la base
 * rechazaría no se manda, un plato que falla no frena la cola, el reintento a
 * pedido, la detección de tabletas, el candado entre pestañas y el borrador
 * que no se pierde cuando el plato cambia con el editor abierto.
 */
const fp = sourceFingerprint;

const pending: QueueDish = {
  id: "lamb",
  name: "Piña Lamb",
  description: "Cordero con piña",
  combo_description: null,
  availability_note: null,
  translations: {},
  translations_auto: {},
  translation_pending: true,
  updated_at: "2026-10-15T12:00:00+00:00",
};

function deps(dishes: Record<string, QueueDish>, overrides: Partial<QueueDeps> = {}) {
  const saved: string[] = [];
  const all: QueueDeps = {
    load: vi.fn(async (id: string) => dishes[id] ?? null),
    save: vi.fn(async (id: string) => {
      saved.push(id);
      return "saved" as const;
    }),
    translate: vi.fn(async (texts: string[], locale: string) =>
      texts.map((t) => `[${locale}] ${t}`)
    ),
    ...overrides,
  };
  return { deps: all, saved };
}

describe("TR-02: lo que la base rechazaría no se guarda", () => {
  it("jsonbTextLength mide como Postgres (`jsonb::text`, con espacios tras : y ,)", () => {
    // select char_length('{"en":{"name":"x","description":"y"}}'::jsonb::text) → 41
    expect(jsonbTextLength({ en: { name: "x", description: "y" } })).toBe(41);
    expect(jsonbTextLength({})).toBe(2);
  });

  it("una traducción de más de 600 letras queda como «no se pudo» (la huella sin texto)", () => {
    const jobs = planMenuTranslations([pending], ["fr"]);
    const long = "a".repeat(MAX_TRANSLATION_CHARS + 1);
    const state = applyMenuTranslations(pending, jobs, [long]);
    expect(state.translations).toEqual({});
    expect(state.translations_auto).toEqual({
      fr: { description: fp("Cordero con piña") },
    });
    expect(fieldState({ ...pending, ...state }, "fr", "description")).toBe("failed");
    const fits = applyMenuTranslations(pending, jobs, [
      "a".repeat(MAX_TRANSLATION_CHARS),
    ]);
    expect(fits.translations.fr?.description).toHaveLength(MAX_TRANSLATION_CHARS);
  });

  it("si la columna entera no cabe, se quitan las automáticas más largas de esta pasada; lo manual queda", () => {
    const near = MAX_TRANSLATION_CHARS - 10;
    const locales = ["en", "fr", "it", "de", "pt", "zh"];
    // Nombres traducidos a mano antes de 2.4 (se respetan): ocupan espacio.
    const legacyName = "N".repeat(MAX_TRANSLATION_CHARS / 2);
    const translations = Object.fromEntries(
      locales.map((l) => [l, { name: legacyName }])
    );
    const dish: MenuSource = {
      id: "big",
      name: "Grande",
      description: "d".repeat(near),
      combo_description: "c".repeat(near),
      availability_note: "Solo sábados",
      translations: {
        ...translations,
        en: { name: legacyName, description: "Mine, by hand" },
      },
      translations_auto: { en: { description: MANUAL_MARK } },
    };
    const jobs = planMenuTranslations([dish], locales);
    const state = applyMenuTranslations(
      dish,
      jobs,
      jobs.map((j) => (j.field === "availability_note" ? "Weekends" : "x".repeat(near)))
    );
    expect(jsonbTextLength(state.translations)).toBeLessThanOrEqual(
      MAX_TRANSLATIONS_JSON_CHARS
    );
    expect(state.translations.en?.description).toBe("Mine, by hand");
    expect(locales.every((l) => state.translations[l]?.name === legacyName)).toBe(true);
    // Las cortas siguen; alguna larga quedó como «no se pudo», con su huella.
    expect(state.translations.fr?.availability_note).toBe("Weekends");
    const dropped = jobs.filter((j) => !state.translations[j.locale]?.[j.field]);
    expect(dropped.length).toBeGreaterThan(0);
    expect(dropped.every((j) => state.translations_auto[j.locale]?.[j.field])).toBe(true);
  });
});

describe("TR-02: un plato que no se puede guardar no frena la cola", () => {
  it("el check de la base deja ese plato en failed y la cola sigue con los demás", async () => {
    const other = { ...pending, id: "other", name: "Otro" };
    const save = vi.fn<QueueDeps["save"]>(async (id) => {
      if (id === "lamb") throw { code: CHECK_VIOLATION, message: "check" };
      return "saved";
    });
    const { deps: d } = deps({ lamb: pending, other }, { save });
    const summary = await runDishQueue(["lamb", "other"], ["en"], d);
    expect(summary.saved).toBe(1);
    expect(summary.failed).toEqual([
      { id: "lamb", dish: "Piña Lamb", code: CHECK_VIOLATION },
    ]);
    expect(queueOutcome(summary)).toEqual({
      phase: "failed",
      dish: "Piña Lamb",
      more: 0,
      tooLong: true,
      retry: ["lamb"],
    });
  });

  it("un plato que no se puede leer tampoco; el motor caído sí corta la cola", async () => {
    const load = vi.fn<QueueDeps["load"]>(async (id) => {
      if (id === "gone") throw new Error("red");
      return id === "lamb" ? pending : null;
    });
    const { deps: d } = deps({}, { load });
    const summary = await runDishQueue(["gone", "lamb"], ["en"], d);
    expect(summary.failed).toEqual([{ id: "gone", dish: "", code: null }]);
    expect(summary.saved).toBe(1);
    const broken = deps(
      { lamb: pending },
      { translate: vi.fn(async () => Promise.reject(new Error("worker"))) }
    );
    await expect(runDishQueue(["lamb"], ["en"], broken.deps)).rejects.toBeInstanceOf(
      DishQueueError
    );
  });

  it("queueOutcome: los conflictos se avisan (TR-12) y sin nada que hacer queda en reposo", () => {
    const base = emptySummary();
    expect(queueOutcome(base)).toEqual({ phase: "idle" });
    const mixed = addSummaries(
      { ...base, saved: 2 },
      { ...base, conflicts: 1, skipped: 3 }
    );
    expect(queueOutcome(mixed)).toEqual({
      phase: "done",
      count: 2,
      conflicts: 1,
      foreign: 0,
    });
    const twice = addSummaries(
      { ...base, failed: [{ id: "a", dish: "A", code: null }] },
      {
        ...base,
        failed: [
          { id: "a", dish: "A", code: null },
          { id: "b", dish: "B", code: null },
        ],
      }
    );
    expect(queueOutcome(twice)).toMatchObject({
      more: 1,
      tooLong: false,
      retry: ["a", "b"],
    });
  });
});

describe("TR-07: el reintento a pedido de lo que el modelo no pudo", () => {
  const failed: QueueDish = {
    ...pending,
    translation_pending: false,
    translations_auto: { en: { description: fp("Cordero con piña") } },
  };

  it("la pasada sola no lo repite; pedido a propósito (por id) sí", async () => {
    const quiet = deps({ lamb: failed, other: { ...failed, id: "other" } });
    await runDishQueue(["lamb", "other"], ["en"], quiet.deps);
    expect(quiet.deps.translate).not.toHaveBeenCalled();
    const asked = deps({ lamb: failed, other: { ...failed, id: "other" } });
    await runDishQueue(["lamb", "other"], ["en"], asked.deps, {
      retryFailed: new Set(["lamb"]),
    });
    expect(asked.deps.translate).toHaveBeenCalledTimes(1);
    expect(asked.saved).toEqual(["lamb"]);
  });
});

describe("TR-06: una pantalla táctil sin ratón no descarga el modelo", () => {
  const desktop = {
    userAgent: "Mozilla/5.0 (X11; Linux x86_64) Chrome/141.0",
    webdriver: false,
    hardwareConcurrency: 8,
    deviceMemory: 8,
    maxTouchPoints: 0,
    userAgentData: { mobile: false },
  };
  function scope(matches: Record<string, boolean>) {
    return {
      Worker: function Worker() {},
      WebAssembly: {},
      matchMedia: (query: string) => ({ matches: matches[query] ?? false }),
    };
  }
  const mouse = scope({ "(any-pointer: fine)": true });
  const touch = scope({ "(pointer: coarse)": true });

  it("una tableta Android en «Sitio de escritorio» (agente de escritorio, 8 núcleos y 8 GB) no", () => {
    expect(canTranslateHere(readDeviceSignals(desktop, mouse))).toBe(true);
    expect(
      canTranslateHere(readDeviceSignals({ ...desktop, maxTouchPoints: 5 }, touch))
    ).toBe(false);
  });

  it("una laptop con pantalla táctil y panel táctil sí; ahorro de datos no; sin matchMedia se usa el resto", () => {
    const laptop = scope({ "(pointer: coarse)": true, "(any-pointer: fine)": true });
    expect(
      canTranslateHere(readDeviceSignals({ ...desktop, maxTouchPoints: 10 }, laptop))
    ).toBe(true);
    expect(
      canTranslateHere(
        readDeviceSignals({ ...desktop, connection: { saveData: true } }, mouse)
      )
    ).toBe(false);
    const broken = {
      ...mouse,
      matchMedia: () => {
        throw new Error("sin medios");
      },
    };
    expect(canTranslateHere(readDeviceSignals(desktop, broken))).toBe(true);
    expect(
      canTranslateHere(
        readDeviceSignals(desktop, { Worker: mouse.Worker, WebAssembly: {} })
      )
    ).toBe(true);
  });
});

describe("TR-14: una sola pestaña traduce por vez", () => {
  /** Un `navigator.locks` de mentira: el candado está tomado o libre. */
  function locks(held: boolean): TabLocks {
    return {
      request: async (_name, options, callback) =>
        callback(held && options.ifAvailable ? null : { name: DISH_TRANSLATION_LOCK }),
    };
  }

  it("la pasada sola no corre si otra pestaña tiene el candado; lo pedido espera su turno y corre", async () => {
    const task = vi.fn(async () => {});
    expect(
      await runExclusive(locks(true), DISH_TRANSLATION_LOCK, { ifAvailable: true }, task)
    ).toBe(false);
    expect(task).not.toHaveBeenCalled();
    expect(await runExclusive(locks(true), DISH_TRANSLATION_LOCK, {}, task)).toBe(true);
    expect(
      await runExclusive(undefined, DISH_TRANSLATION_LOCK, { ifAvailable: true }, task)
    ).toBe(true);
    expect(task).toHaveBeenCalledTimes(2);
    await expect(
      runExclusive(locks(false), DISH_TRANSLATION_LOCK, {}, async () => {
        throw new Error("motor");
      })
    ).rejects.toThrow("motor");
  });
});

describe("TR-01 y TR-03: el borrador no se pierde si el plato cambia con el editor abierto", () => {
  const opened: MenuItem = {
    id: "lamb",
    name: "Piña Lamb",
    category: "especialidades",
    description: "Cordero con piña",
    price: 9.5,
    variants: null,
    combo_extra_price: null,
    combo_description: null,
    weight_grams: null,
    availability_note: null,
    image_url: null,
    target_batch: 0,
    is_active: true,
    is_alcohol: false,
    allergens: [],
    translations: { en: { name: "Black Sheep" } },
    translations_auto: {},
    translation_pending: true,
    sort_order: 1,
    created_at: "2026-10-01T00:00:00+00:00",
    updated_at: "2026-10-15T12:00:00+00:00",
  };
  // El traductor guardó mientras tanto: inglés y francés, y desmarcó el plato.
  const translated = withFreshText(opened, {
    name: opened.name,
    description: opened.description,
    translations: {
      en: { name: "Black Sheep", description: "Lamb with pineapple" },
      fr: { description: "Agneau à l'ananas" },
    },
    translations_auto: {
      en: { description: fp("Cordero con piña") },
      fr: { description: fp("Cordero con piña") },
    },
    translation_pending: false,
    updated_at: "2026-10-15T12:03:00+00:00",
  });

  it("lo que el dueño no tocó toma lo nuevo; lo que escribió se conserva", () => {
    const base = menuItemToDraft(opened);
    const mine = {
      ...base,
      price: "11",
      translations: { en: { name: "Black Sheep", description: "Lamb, mine" } },
    };
    const merged = rebaseDraft(mine, base, menuItemToDraft(translated));
    expect(merged.price).toBe("11");
    expect(merged.description).toBe("Cordero con piña");
    expect(merged.translations).toEqual({
      en: { name: "Black Sheep", description: "Lamb, mine" },
      fr: { description: "Agneau à l'ananas" },
    });
    // Sin cambios del dueño, queda exactamente la versión nueva.
    expect(rebaseDraft(base, base, menuItemToDraft(translated))).toEqual(
      menuItemToDraft(translated)
    );
  });

  it("solo una versión más nueva del mismo plato se mezcla; threeWay elige por contenido", () => {
    expect(isNewerVersion(opened, translated)).toBe(true);
    expect(isNewerVersion(translated, opened)).toBe(false);
    expect(isNewerVersion(opened, { ...translated, id: "other" })).toBe(false);
    expect(threeWay([1], [1], [2])).toEqual([2]);
    expect(threeWay([3], [1], [2])).toEqual([3]);
    expect(translated.translation_pending).toBe(false);
    expect(translated.price).toBe(opened.price);
  });
});
