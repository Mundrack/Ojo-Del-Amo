import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { DEFAULT_LOCALE, LOCALES } from "@/i18n/config";
import { BudgetExceeded, createBudget } from "@/lib/ai/budget";
import { dbLedger, type LedgerRpc } from "@/lib/ai/ledger";
import {
  costUsd,
  PER_CALL_CAP_USD,
  STEP_SETTINGS,
  TRANSLATE_MODEL,
  worstCaseUsd,
} from "@/lib/ai/models";
import { fakeProvider } from "@/lib/ai/provider";
import { runStep } from "@/lib/ai/run-step";
import { simulatedTranslator } from "@/lib/ai/simulated";
import { requestChars } from "@/lib/ai/step-reply";
import { parseTranslations } from "@/lib/ai/translate-reply";
import {
  callMaxTokens,
  planBatches,
  translateCall,
  translatePrompt,
  translateSystem,
  translationGlossary,
  TRANSLATE_TARGETS,
  type TranslateJob,
} from "@/lib/ai/translate";

/**
 * B7.2: la traducción de la carta con la IA, sin red ni costo. Lo que se pide
 * (prompt, glosario, lotes), cuánto cuesta con Haiku 5.5 y qué se guarda de
 * lo que vuelve: lo que pierde una {variable}, degenera o dice una palabra
 * de los errores graves (F-48) queda en español en vez de mostrarse mal.
 */
const allergens = Object.fromEntries(
  ["es", ...TRANSLATE_TARGETS].map((l) => [
    l,
    (
      JSON.parse(readFileSync(`messages/${l}.json`, "utf8")) as {
        allergens: Record<string, string>;
      }
    ).allergens,
  ])
);
const GLOSSARY = translationGlossary(allergens);

const job = (
  n: number,
  text: string,
  extra: Partial<TranslateJob> = {}
): TranslateJob => ({
  id: `00000000-0000-0000-0000-${String(n).padStart(12, "0")}`,
  entity: "menu_item",
  field: "description",
  text,
  dish: "Seco de chivo",
  ...extra,
});
const fullReply = (id: string, spanish: string, prefix = "") =>
  Object.fromEntries([
    ["id", id],
    ["source_lang", "es"],
    ["spanish", spanish],
    ...TRANSLATE_TARGETS.map((l) => [l, `${prefix}${l}: chivo con naranjilla`]),
  ]);

describe("lo que se le pide a la IA", () => {
  it("traduce a los idiomas de la web menos el español", () => {
    expect([...TRANSLATE_TARGETS].sort()).toEqual(
      LOCALES.filter((l) => l !== DEFAULT_LOCALE).sort()
    );
  });

  it("el prompt lleva ids cortos, qué es cada texto y de qué plato, sin los uuid", () => {
    const prompt = translatePrompt([
      job(1, "Chivo en salsa de naranjilla"),
      job(2, "Grande", { field: "opt_v2" }),
      job(3, "Mote", { entity: "menu_item_component" }),
      job(4, "Bebidas de la casa", { entity: "menu_category", dish: null }),
    ]);
    expect(prompt).toContain('"id": "1"');
    expect(prompt).toContain('"id": "4"');
    expect(prompt).toContain("descripción de un plato");
    expect(prompt).toContain("nombre de una opción");
    expect(prompt).toContain("ingrediente de un plato");
    expect(prompt).toContain("categoría de la carta");
    expect(prompt).toContain('"plato": "Seco de chivo"');
    expect(prompt).not.toContain("00000000-0000");
  });

  it("las instrucciones llevan el glosario de alérgenos de la carta revisada (una sola fuente)", () => {
    const system = translateSystem(GLOSSARY);
    expect(system).toContain(`Mostaza = ${allergens.fr.mostaza}`);
    expect(system).toContain(`Maní = ${allergens.zh.mani}`);
    expect(system).toContain("{variables}");
    // D129: tantos como alérgenos tenga la carta revisada (eran 12; con la piña y el ajo, 14).
    for (const l of TRANSLATE_TARGETS)
      expect(GLOSSARY[l]).toHaveLength(Object.keys(allergens.fr).length);
  });

  it("la llamada va con Haiku 5.5, esfuerzo bajo y sin respaldo ante una negativa", () => {
    const batch = [job(1, "Chivo en salsa de naranjilla")];
    const call = translateCall(batch, GLOSSARY);
    expect(call.model).toBe(TRANSLATE_MODEL);
    expect(TRANSLATE_MODEL).toBe("claude-haiku-5-5");
    expect(call.fallback).toBe(false);
    expect(call.effort).toBe("low");
    expect(call.maxTokens).toBe(callMaxTokens(batch));
  });
});

describe("lotes y costo con Haiku 5.5", () => {
  const long = "x".repeat(600);
  const many = Array.from({ length: 45 }, (_, i) =>
    job(i + 1, `Plato ${i} con papas y queso`)
  );

  it("cada lote tiene hasta 20 textos y cabe en el techo del paso; un texto largo solo, también", () => {
    const batches = planBatches([...many, job(99, long)]);
    expect(batches.flat()).toHaveLength(46);
    expect(batches.flat().map((j) => j.id)).toEqual(
      [...many, job(99, long)].map((j) => j.id)
    );
    for (const b of batches) {
      expect(b.length).toBeLessThanOrEqual(20);
      expect(callMaxTokens(b)).toBeLessThanOrEqual(STEP_SETTINGS.translate.maxTokens);
    }
    expect(planBatches([job(1, long)])).toHaveLength(1);
  });

  it("el peor caso de una llamada cabe en el tope por llamada y en el margen del despertador (0,01 USD)", () => {
    for (const batch of planBatches([...many, job(99, long)])) {
      const call = translateCall(batch, GLOSSARY);
      const worst = worstCaseUsd(
        TRANSLATE_MODEL,
        requestChars(call.system, call.prompt, call.tool),
        call.maxTokens
      );
      expect(worst).toBeLessThan(0.01);
      expect(worst).toBeLessThanOrEqual(PER_CALL_CAP_USD);
    }
  });

  // Un plato con descripción, combo y aviso; seis platos van en una sola tanda.
  const dishTexts = (n: number) => [
    job(
      n * 3 + 1,
      "Chivo tierno en salsa de naranjilla y cerveza, con arroz, maduro y aguacate"
    ),
    job(n * 3 + 2, "Con papas fritas y una limonada", { field: "combo_description" }),
    job(n * 3 + 3, "Solo fines de semana", { field: "availability_note" }),
  ];
  const sixDishes = Array.from({ length: 6 }, (_, n) => dishTexts(n)).flat();
  const worstOf = (batch: TranslateJob[]) => {
    const call = translateCall(batch, GLOSSARY);
    return worstCaseUsd(
      TRANSLATE_MODEL,
      requestChars(call.system, call.prompt, call.tool),
      call.maxTokens
    );
  };
  const perDish = worstOf(sixDishes) / 6;
  const alone = worstOf(dishTexts(0));

  it(`un plato cuesta como mucho ${perDish.toFixed(5)} USD en una tanda (≤ 0,001) y ${alone.toFixed(5)} USD solo`, () => {
    expect(planBatches(sixDishes)).toHaveLength(1);
    expect(perDish).toBeLessThanOrEqual(0.001);
    expect(alone).toBeLessThan(0.005);
    // Lo que de verdad cobra una respuesta típica (≈ 300 tokens de salida por texto).
    expect(
      costUsd(TRANSLATE_MODEL, { inputTokens: 1500, outputTokens: 900 })
    ).toBeLessThan(0.001);
  });
});

describe("lo que vuelve de la IA", () => {
  const batch = [
    job(1, "Chivo con {n} acompañados"),
    job(2, "Pan con mostaza"),
    job(3, "Cordero con piña"),
  ];

  it("cada respuesta vuelve a su trabajo por el id corto; lo que no vino, a la cola", () => {
    const out = parseTranslations(
      { items: [fullReply("3", batch[2].text), fullReply("9", batch[0].text)] },
      batch
    );
    expect(out.items.map((i) => i.job_id)).toEqual([batch[2].id]);
    expect(out.missing).toEqual([batch[0].id, batch[1].id]);
    expect(out.items[0].source_lang).toBe("es");
    expect(out.items[0]).not.toHaveProperty("spanish");
    expect(Object.keys(out.items[0].translations).sort()).toEqual(
      [...TRANSLATE_TARGETS].sort()
    );
  });

  it("una traducción que pierde la {variable}, degenera o dice «guisantes» queda en español", () => {
    const reply1 = {
      ...fullReply("1", batch[0].text),
      en: "Goat with {n} sides",
      fr: "Chèvre avec accompagnements",
    };
    const reply2 = {
      ...fullReply("2", batch[1].text),
      de: "Brot mit Erbsen",
      it: "Pane pane pane pane con senape",
      pt: "Pão com mostarda",
    };
    const out = parseTranslations({ items: [reply1, reply2] }, batch);
    const [one, two] = out.items;
    expect(one.translations.en).toBe("Goat with {n} sides");
    expect(one.translations.fr).toBeUndefined();
    expect(two.translations.de).toBeUndefined();
    expect(two.translations.it).toBeUndefined();
    expect(two.translations.pt).toBe("Pão com mostarda");
  });

  it("escrito en inglés: viene el español, y un idioma raro cuenta como español", () => {
    const english = [job(1, "Lamb stew with pineapple")];
    const out = parseTranslations(
      {
        items: [
          {
            ...fullReply("1", "Estofado de cordero con piña"),
            source_lang: "EN",
          },
        ],
      },
      english
    );
    expect(out.items[0].source_lang).toBe("en");
    expect(out.items[0].spanish).toBe("Estofado de cordero con piña");
    // Un idioma raro cuenta como español: tiene que repetir el texto igual.
    const odd = parseTranslations(
      { items: [{ ...fullReply("1", english[0].text), source_lang: "123" }] },
      english
    );
    expect(odd.items[0].source_lang).toBe("es");
    expect(odd.items[0]).not.toHaveProperty("spanish");
  });

  it("dos respuestas cruzadas vuelven a la cola: el eco del español no es el de su plato", () => {
    const out = parseTranslations(
      {
        items: [
          fullReply("1", batch[0].text),
          fullReply("2", batch[2].text),
          fullReply("3", batch[1].text),
        ],
      },
      batch
    );
    expect(out.items.map((i) => i.job_id)).toEqual([batch[0].id]);
    expect(out.missing).toEqual([batch[1].id, batch[2].id]);
    // Mayúsculas, tildes y espacios no cuentan.
    const loose = parseTranslations(
      { items: [fullReply("1", "  chivo con {n}  ACOMPANADOS ")] },
      [batch[0]]
    );
    expect(loose.items).toHaveLength(1);
  });

  it("el traductor simulado pasa por el paso entero (esquema estricto incluido) y detecta el inglés", async () => {
    const mixed = [
      job(1, "Seco de chivo con maduro"),
      job(2, "Grilled chicken with rice and beans"),
    ];
    const input = await runStep(
      { provider: simulatedTranslator(mixed), budget: createBudget(1, 0) },
      "translate",
      translateCall(mixed, GLOSSARY)
    );
    const out = parseTranslations(input, mixed);
    expect(out.missing).toEqual([]);
    expect(out.items[0].translations.fr).toBe("(fr) Seco de chivo con maduro");
    expect(out.items[1].source_lang).toBe("en");
    expect(out.items[1].spanish).toBe("(es) Grilled chicken with rice and beans");
  });

  it("una negativa no se repite en el modelo de respaldo (la traducción no paga Opus)", async () => {
    const calls: string[] = [];
    const refusing = {
      async complete(request: { model: string }) {
        calls.push(request.model);
        return {
          outcome: { kind: "refusal" as const, category: null },
          model: request.model,
          attempts: [
            { model: request.model, usage: { inputTokens: 10, outputTokens: 0 } },
          ],
        };
      },
    };
    await expect(
      runStep(
        { provider: refusing as never, budget: createBudget(1, 0) },
        "translate",
        translateCall([job(1, "Chivo")], GLOSSARY)
      )
    ).rejects.toThrow(/no quiso responder/);
    expect(calls).toEqual([TRANSLATE_MODEL]);
    expect(fakeProvider(() => null).calls).toEqual([]);
  });

  it("el tope de la traducción de la base frena como tope (no como fallo)", async () => {
    const rpc: LedgerRpc = async () => ({
      data: {
        ok: false,
        error: "tope",
        cap: "traduccion",
        message: "Se pasaría el tope mensual de la traducción",
      },
      error: null,
    });
    const err = await dbLedger(rpc, "2026-10-19")
      .reserve({ step: "translate", model: TRANSLATE_MODEL, usd: 0.004 })
      .catch((e: unknown) => e);
    expect(err).toBeInstanceOf(BudgetExceeded);
    expect((err as BudgetExceeded).kind).toBe("translation");
  });
});
