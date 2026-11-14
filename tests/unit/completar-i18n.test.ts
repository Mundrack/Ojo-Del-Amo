import { describe, expect, it } from "vitest";
import { stepWorstCaseUsd } from "@/lib/ai/run-step";
import { planTextBatches, prepareText, textsCall } from "@/lib/ai/translate-texts";
import { reviewText } from "@/lib/ai/translate-texts-reply";
import {
  applyResult,
  chargedUsd,
  ENGINE_MARK,
  fitsBudget,
  parseArgs,
  requestWorstUsd,
  sanitizeResult,
  selectKeys,
  unionKeys,
} from "../../scripts/completar-i18n-pure.mjs";
import { flatten, rebuild, sortedObject } from "../../scripts/mensajes-pure.mjs";
import { TEXTS_GLOSSARY } from "../../supabase/functions/_shared/ai/translate-glossary";

/**
 * B7.6: `npm run i18n:completar`, sin red ni modelos. Qué opciones acepta,
 * qué claves toma (las que faltan y las `copia_en`, nunca lo revisado) y
 * cómo queda cada idioma con lo que volvió.
 */
describe("las opciones", () => {
  it("el motor es obligatorio: ni gastar en la IA ni cargar los modelos por descuido", () => {
    expect(parseArgs([])).toMatchObject({ ok: false });
    expect(parseArgs(["--engine", "gpt"])).toMatchObject({ ok: false });
  });

  it("por defecto: los cinco idiomas, lo que quedó en inglés y 0,50 USD", () => {
    const r = parseArgs(["--engine", "ai"]);
    expect(r).toMatchObject({
      ok: true,
      options: {
        engine: "ai",
        locales: ["fr", "it", "de", "pt", "zh"],
        reasons: ["copia_en"],
        maxUsd: 0.5,
        dryRun: false,
      },
    });
  });

  it("lee idiomas, motivos, prefijo, límite, tope, carpeta y simulación", () => {
    const r = parseArgs([
      "--engine",
      "local",
      "fr",
      "zh",
      "--motivos",
      "copia_en,garbled",
      "--solo",
      "admin.",
      "--limite",
      "5",
      "--max-usd",
      "0.1",
      "--dir",
      "/tmp/m",
      "--simular",
    ]);
    expect(r).toMatchObject({
      ok: true,
      options: {
        engine: "local",
        locales: ["fr", "zh"],
        reasons: ["copia_en", "garbled"],
        prefix: "admin.",
        limit: 5,
        maxUsd: 0.1,
        dir: "/tmp/m",
        dryRun: true,
      },
    });
  });

  it("rechaza un idioma que no se completa, un motivo raro y valores sin sentido", () => {
    expect(parseArgs(["--engine", "ai", "en"])).toMatchObject({ ok: false });
    expect(parseArgs(["--engine", "ai", "--motivos", "otro"])).toMatchObject({
      ok: false,
    });
    expect(parseArgs(["--engine", "ai", "--limite", "0"])).toMatchObject({ ok: false });
    expect(parseArgs(["--engine", "ai", "--limite", "2.5"])).toMatchObject({ ok: false });
    expect(parseArgs(["--engine", "ai", "--max-usd", "x"])).toMatchObject({ ok: false });
    expect(parseArgs(["--engine", "ai", "--max-usd", "1e999"])).toMatchObject({
      ok: false,
    });
    expect(parseArgs(["--engine", "ai", "--limite"])).toMatchObject({ ok: false });
    expect(parseArgs(["--engine", "ai", "--rapido"])).toMatchObject({ ok: false });
  });
});

describe("qué claves se completan", () => {
  const source = new Map([
    ["a.uno", "Uno"],
    ["admin.dos", "Dos"],
    ["admin.tres", "Tres"],
    ["admin.cuatro", "Cuatro"],
  ]);
  const target = new Map([
    ["a.uno", "One"],
    ["admin.dos", "Deux"],
    ["admin.tres", "Three"],
  ]);
  const pending = { "a.uno": "copia_en", "admin.dos": "auto", "admin.tres": "copia_en" };
  const english = new Map([
    ["a.uno", "One"],
    ["admin.dos", "Two"],
    ["admin.tres", "Three"],
    ["admin.cuatro", "Four"],
  ]);

  it("las que faltan y las anotadas con el motivo pedido; lo revisado o ya automático, no", () => {
    expect(
      selectKeys({ source, target, pending, reasons: ["copia_en"], prefix: "", english })
    ).toEqual(["a.uno", "admin.tres", "admin.cuatro"]);
    expect(
      selectKeys({
        source,
        target,
        pending,
        reasons: ["copia_en"],
        prefix: "admin.",
        english,
      })
    ).toEqual(["admin.tres", "admin.cuatro"]);
  });

  it("una copia_en que ya no es el inglés (alguien la tradujo y no quitó la marca) no se pisa", () => {
    const fixed = new Map([...target, ["admin.tres", "Trois"]]);
    expect(
      selectKeys({
        source,
        target: fixed,
        pending,
        reasons: ["copia_en"],
        prefix: "admin.",
        english,
      })
    ).toEqual(["admin.cuatro"]);
  });

  it("se mandan una vez, en el orden de es.json y hasta el límite", () => {
    const perLocale = { fr: ["admin.tres"], de: ["a.uno", "admin.tres"] };
    expect(unionKeys(source, perLocale, Infinity)).toEqual(["a.uno", "admin.tres"]);
    expect(unionKeys(source, perLocale, 1)).toEqual(["a.uno"]);
  });
});

describe("cómo queda cada idioma", () => {
  const setup = () => ({
    maps: {
      fr: new Map([["admin.x", "Close"]]),
      de: new Map([["admin.x", "Schließen"]]),
    },
    pending: { fr: { "admin.x": "copia_en" } as Record<string, string>, de: {} },
    tally: { done: 0, failed: {} as Record<string, number> },
  });

  it("lo traducido entra con la marca del motor; un idioma que no lo pidió no se toca", () => {
    const { maps, pending, tally } = setup();
    applyResult({
      result: { key: "admin.x", translations: { fr: "Fermer", de: "Zu" }, failed: {} },
      wanted: ["fr"],
      maps,
      pending,
      english: "Close",
      mark: ENGINE_MARK.ai,
      tally,
    });
    expect(maps.fr.get("admin.x")).toBe("Fermer");
    expect(pending.fr["admin.x"]).toBe("auto_ai");
    expect(maps.de.get("admin.x")).toBe("Schließen");
    expect(tally.done).toBe(1);
  });

  it("lo que no pasó sigue como estaba y se cuenta por motivo", () => {
    const { maps, pending, tally } = setup();
    applyResult({
      result: { key: "admin.x", translations: {}, failed: { fr: "markers" } },
      wanted: ["fr"],
      maps,
      pending,
      english: "Close",
      mark: ENGINE_MARK.local,
      tally,
    });
    expect(maps.fr.get("admin.x")).toBe("Close");
    expect(pending.fr["admin.x"]).toBe("copia_en");
    expect(tally.failed).toEqual({ markers: 1 });
  });

  it("una clave que faltaba y no se tradujo entra en inglés como copia_en", () => {
    const { maps, pending, tally } = setup();
    applyResult({
      result: { key: "admin.nueva", translations: {}, failed: { de: "icu" } },
      wanted: ["de"],
      maps,
      pending,
      english: "New",
      mark: ENGINE_MARK.ai,
      tally,
    });
    expect(maps.de.get("admin.nueva")).toBe("New");
    expect(pending.de).toEqual({ "admin.nueva": "copia_en" });
  });
});

describe("el gasto", () => {
  it("una petición no empieza si su peor caso pasaría el tope de la corrida", () => {
    expect(fitsBudget(0.49, 0.005, 0.5)).toBe(true);
    expect(fitsBudget(0.498, 0.005, 0.5)).toBe(false);
  });

  it("el peor caso cuenta el reintento de cada llamada", () => {
    const items = [{ key: "admin.a", es: "Guardar", en: "Save" }];
    const [batch] = planTextBatches(items.map((i) => prepareText(i)!));
    expect(requestWorstUsd(items, TEXTS_GLOSSARY)).toBeCloseTo(
      2 * stepWorstCaseUsd(textsCall(batch, TEXTS_GLOSSARY)),
      10
    );
  });

  it("un gasto que no es un monto válido cuenta como el peor caso", () => {
    expect(chargedUsd(0.003, 0.02)).toBe(0.003);
    for (const bad of [null, undefined, "0.003", -1, Number.NaN, Infinity])
      expect(chargedUsd(bad, 0.02)).toBe(0.02);
  });

  it("el peor caso de una petición no cuenta los plurales ICU, que no se mandan", () => {
    const plain = { key: "admin.a", es: "Guardar", en: "Save" };
    const icu = {
      key: "admin.b",
      es: "{n, plural, one {# día} other {# días}}",
      en: "days",
    };
    expect(requestWorstUsd([plain], TEXTS_GLOSSARY)).toBeGreaterThan(0);
    expect(requestWorstUsd([icu], TEXTS_GLOSSARY)).toBe(0);
  });
});

describe("lo que vuelve del servidor se revisa otra vez", () => {
  const items = new Map([
    ["admin.x", { key: "admin.x", es: "Cerrar {n}", en: "Close {n}" }],
  ]);

  it("solo textos de mensajes pedidos, en los idiomas que se completan y que pasan la revisión", () => {
    expect(sanitizeResult(null, items, reviewText)).toBeNull();
    expect(
      sanitizeResult({ key: "admin.otro", translations: {} }, items, reviewText)
    ).toBeNull();
    const clean = sanitizeResult(
      {
        key: "admin.x",
        translations: {
          fr: "Fermer {n}",
          it: { evil: true },
          de: "Schließen",
          en: "Close {n}",
        },
        failed: { pt: "markers" },
      },
      items,
      reviewText
    );
    expect(clean).toEqual({
      key: "admin.x",
      translations: { fr: "Fermer {n}" },
      failed: { pt: "markers", it: "empty", de: "markers" },
    });
  });
});

describe("los archivos de messages", () => {
  it("se reescriben con la forma y el orden de es.json; los pendientes, en orden alfabético", () => {
    const tree = { b: { y: "Y", x: "X" }, a: ["uno", "dos"] };
    const flat = flatten(tree);
    expect([...flat.keys()]).toEqual(["b.y", "b.x", "a.0", "a.1"]);
    flat.set("b.x", "equis");
    expect(rebuild(tree, flat)).toEqual({ b: { y: "Y", x: "equis" }, a: ["uno", "dos"] });
    expect(Object.keys(sortedObject({ z: 1, a: 2 }))).toEqual(["a", "z"]);
  });
});
