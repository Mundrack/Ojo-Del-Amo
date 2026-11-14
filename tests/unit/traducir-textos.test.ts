import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { createBudget } from "@/lib/ai/budget";
import { PER_CALL_CAP_USD, STEP_SETTINGS, TRANSLATE_MODEL } from "@/lib/ai/models";
import { runStep, stepWorstCaseUsd } from "@/lib/ai/run-step";
import { simulatedTextTranslator } from "@/lib/ai/simulated";
import {
  parseTextsRequest,
  planTextBatches,
  prepareText,
  TEXT_TARGETS,
  textsCall,
  textsPrompt,
  textsSystem,
  TEXTS_MAX_ITEMS,
  type PreparedText,
  type TextItem,
} from "@/lib/ai/translate-texts";
import {
  parseTextReplies,
  reviewText,
  untranslated,
} from "@/lib/ai/translate-texts-reply";
import { TEXTS_GLOSSARY } from "../../supabase/functions/_shared/ai/translate-glossary";

/**
 * B7.6: los textos de la interfaz traducidos con la IA (`i18n:completar`,
 * acción `texts` de la Edge Function `translate`), sin red ni costo: qué se
 * acepta, cómo viajan las {variables}, cómo se parten las llamadas, cuánto
 * puede costar el panel entero y qué se descarta de lo que vuelve.
 */
const item = (key: string, es: string, en: string): TextItem => ({ key, es, en });
const ready = (t: TextItem) => prepareText(t) as PreparedText;
const reply = (id: string, clave: string, text: (l: string) => string) =>
  Object.fromEntries([
    ["id", id],
    ["clave", clave],
    ...TEXT_TARGETS.map((l) => [l, text(l)]),
  ]);

describe("la petición de texts (entrada externa)", () => {
  const ok = { key: "admin.x", es: "Hola", en: "Hello" };

  it("acepta de 1 a 40 mensajes con clave válida y distinta", () => {
    expect(parseTextsRequest({ items: [ok] })).toEqual({ ok: true, items: [ok] });
    const many = Array.from({ length: TEXTS_MAX_ITEMS + 1 }, (_, i) => ({
      ...ok,
      key: `admin.k${i}`,
    }));
    expect(parseTextsRequest({ items: many }).ok).toBe(false);
    expect(parseTextsRequest({ items: [] }).ok).toBe(false);
    expect(parseTextsRequest(null).ok).toBe(false);
    expect(parseTextsRequest({ items: [ok, ok] }).ok).toBe(false);
    expect(parseTextsRequest({ items: [{ ...ok, key: "a b" }] }).ok).toBe(false);
  });

  it("el español y el inglés van con 1 a 600 caracteres", () => {
    expect(parseTextsRequest({ items: [{ ...ok, en: "" }] }).ok).toBe(false);
    expect(parseTextsRequest({ items: [{ ...ok, es: "x".repeat(601) }] }).ok).toBe(false);
    expect(parseTextsRequest({ items: [{ ...ok, es: 3 }] })).toMatchObject({
      ok: false,
      error: "invalid_input",
    });
  });
});

describe("las {variables} viajan como fichas", () => {
  it("el inglés lleva las mismas fichas que el español, en su lugar", () => {
    const t = ready(
      item("admin.y", "Hola {name}: <b>{n}</b> pedidos", "{n} <b>orders</b> for {name}")
    );
    expect(t.es).toBe("Hola [0]: [1][2][3] pedidos");
    expect(t.en).toBe("[2] [1]orders[3] for [0]");
  });

  it("un plural ICU no se manda (lo traduce una persona)", () => {
    expect(
      prepareText(item("admin.z", "{n, plural, one {# día} other {# días}}", "days"))
    ).toBeNull();
  });
});

describe("las llamadas", () => {
  it("se parten de a 20 mensajes como mucho y bajo el techo del paso", () => {
    const short = Array.from({ length: 45 }, (_, i) =>
      ready(item(`admin.k${i}`, "Guardar cambios", "Save changes"))
    );
    expect(planTextBatches(short).map((b) => b.length)).toEqual([20, 20, 5]);
    const long = Array.from({ length: 12 }, (_, i) =>
      ready(item(`admin.l${i}`, "x ".repeat(290), "y"))
    );
    for (const batch of planTextBatches(long)) {
      expect(textsCall(batch, TEXTS_GLOSSARY).maxTokens).toBeLessThanOrEqual(
        STEP_SETTINGS.translate_texts.maxTokens
      );
    }
  });

  it("van a Haiku 5.5 con esfuerzo bajo, sin respaldo y bajo el tope por llamada", () => {
    const batch = [ready(item("admin.a", "Cerrar", "Close"))];
    const call = textsCall(batch, TEXTS_GLOSSARY);
    expect(call.model).toBe(TRANSLATE_MODEL);
    expect(call.fallback).toBe(false);
    expect(call.effort).toBe("low");
    expect(stepWorstCaseUsd(call)).toBeLessThanOrEqual(PER_CALL_CAP_USD);
  });

  it("el lote va con ids cortos, la clave (la pantalla) y el inglés con las mismas fichas", () => {
    const prompt = textsPrompt([
      ready(item("admin.orders.table", "Mesa {n}", "Table {n}")),
    ]);
    expect(prompt).toContain('"id": "1"');
    expect(prompt).toContain('"clave": "admin.orders.table"');
    expect(prompt).toContain('"es": "Mesa [0]"');
    expect(prompt).toContain('"en": "Table [0]"');
  });

  it("el prompt fijo lleva los términos de la carta revisada y el trato de cada idioma", () => {
    const system = textsSystem(TEXTS_GLOSSARY);
    expect(system).toContain("Pedido = Commande");
    expect(system).toContain("Mostaza = Senf");
    expect(system).toContain("«vous» en francés");
    expect(system).not.toContain("Ojo del Amo");
  });

  it("cada texto del panel cuesta como mucho 0,0002 USD en los cinco idiomas (peor caso)", () => {
    const flat = (tree: object, prefix = "", out = new Map<string, string>()) => {
      for (const [k, v] of Object.entries(tree)) {
        const path = prefix ? `${prefix}.${k}` : k;
        if (typeof v === "string") out.set(path, v);
        else flat(v as object, path, out);
      }
      return out;
    };
    const es = flat(JSON.parse(readFileSync("messages/es.json", "utf8")));
    const en = flat(JSON.parse(readFileSync("messages/en.json", "utf8")));
    const prepared = [...es.keys()]
      .filter((k) => k.startsWith("admin."))
      .map((k) => prepareText(item(k, es.get(k)!, en.get(k)!)))
      .filter((t): t is PreparedText => t !== null);
    const batches = planTextBatches(prepared);
    const worst = batches.reduce(
      (sum, b) => sum + stepWorstCaseUsd(textsCall(b, TEXTS_GLOSSARY)),
      0
    );
    const perText = worst / prepared.length;
    console.log(
      `Panel (admin.*): ${prepared.length} textos en ${batches.length} llamadas; peor caso ${worst.toFixed(3)} USD (${perText.toFixed(5)} por texto, los cinco idiomas)`
    );
    // El peor caso cobra todos los tokens que pide cada llamada (con 2 000 de
    // pensamiento); lo real ronda un tercio (docs/20, «Completar los idiomas»).
    expect(perText).toBeLessThanOrEqual(0.0002);
  });
});

describe("lo que vuelve de la IA", () => {
  const t = ready(item("admin.greet", "Hola {name}", "Hello {name}"));

  it("vale con sus fichas en su lugar y vuelve con los marcadores", () => {
    const [r] = parseTextReplies(
      { items: [reply("1", "admin.greet", (l) => `(${l}) Salut [0]`)] },
      [t]
    );
    expect(r.translations.fr).toBe("(fr) Salut {name}");
    expect(r.failed).toEqual({});
  });

  it("dos respuestas cruzadas se descartan: la clave que devuelve la IA no es la suya", () => {
    const save = ready(item("admin.save", "Guardar cambios", "Save changes"));
    const del = ready(item("admin.delete", "Eliminar pedido", "Delete order"));
    const results = parseTextReplies(
      {
        items: [
          reply("1", "admin.delete", (l) => `(${l}) Supprimer la commande`),
          reply("2", "admin.save", (l) => `(${l}) Enregistrer`),
        ],
      },
      [save, del]
    );
    expect(results.map((r) => r.translations)).toEqual([{}, {}]);
    expect(results[0].failed.fr).toBe("mismatch");
  });

  it("el apóstrofo recto pegado a una {variable} pasa al tipográfico (ICU lo rompería)", () => {
    const code = ready(item("admin.code", "Código de {name}", "Code of {name}"));
    const [r] = parseTextReplies(
      {
        items: [
          reply("1", "admin.code", (l) => (l === "fr" ? "Code d'[0]" : `(${l}) [0]`)),
        ],
      },
      [code]
    );
    expect(r.translations.fr).toBe("Code d\u2019{name}");
    // Escrito a mano con el recto, la revisión lo marca.
    expect(reviewText(code.source, "fr", "Code d'{name}")).toBe("markers");
    expect(reviewText(code.source, "it", "L'ordine di {name}")).toBeNull();
  });

  it("una ficha perdida, vacía o basura vuelve con su motivo", () => {
    const [r] = parseTextReplies(
      {
        items: [
          {
            id: "1",
            clave: "admin.greet",
            fr: "Salut",
            it: "",
            de: "Hallo Hallo Hallo [0]",
            pt: "Olá [0]",
            zh: "你好 [0]",
          },
        ],
      },
      [t]
    );
    expect(r.failed).toEqual({ fr: "markers", it: "empty", de: "garbled" });
    expect(r.translations).toEqual({ pt: "Olá {name}", zh: "你好 {name}" });
  });

  it("la copia del inglés de varias palabras y la lista negra (F-48) no pasan", () => {
    const save = ready(item("admin.save", "Guardar los cambios", "Save the changes"));
    expect(reviewText(save.source, "fr", "Save the changes")).toBe("review");
    const mustard = item("admin.m", "Contiene mostaza", "Contains mustard");
    expect(reviewText(mustard, "fr", "Contient des petits pois")).toBe("review");
    // Una palabra igual al inglés sí puede ser correcta («Notes»).
    expect(reviewText(item("admin.n", "Notas", "Notes"), "fr", "Notes")).toBeNull();
  });

  it("un mensaje que no vino queda «missing» en los cinco idiomas", () => {
    const [r] = parseTextReplies({ items: [] }, [t]);
    expect(r).toEqual(untranslated("admin.greet", "missing"));
    expect(r.failed).toEqual(Object.fromEntries(TEXT_TARGETS.map((l) => [l, "missing"])));
    expect(untranslated("admin.p", "icu").translations).toEqual({});
  });

  it("con el simulado, runStep valida la herramienta y vuelve «(fr) …»", async () => {
    const batch = [t, ready(item("admin.close", "Cerrar", "Close"))];
    const input = await runStep(
      { provider: simulatedTextTranslator(batch), budget: createBudget(1, 0) },
      "translate_texts",
      textsCall(batch, TEXTS_GLOSSARY)
    );
    const results = parseTextReplies(input, batch);
    expect(results.map((r) => r.translations.de)).toEqual([
      "(de) Hola {name}",
      "(de) Cerrar",
    ]);
  });
});
