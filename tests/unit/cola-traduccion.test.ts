import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { DEFAULT_LOCALE, LOCALES } from "@/i18n/config";
import { MANUAL_MARK, sourceFingerprint } from "@/lib/translate/menu-batch";
import {
  parseCapInput,
  parseQueueStatus,
  TRANSLATION_CAP_MAX_USD,
} from "@/lib/translation-queue-pure";
import { latestFunctionBody } from "./migraciones";

/**
 * La cola de traducción en el servidor (B7.1) y el traductor del panel
 * tienen que entender las mismas marcas: los idiomas a los que se traduce,
 * la huella del español y la marca «manual». La base no se levanta aquí:
 * se lee la última definición de cada función y las cifras que espera la
 * suite SQL (scripts/sql/verificar-cola-traduccion.sql).
 */
const SUITE = readFileSync("scripts/sql/verificar-cola-traduccion.sql", "utf8");

describe("la cola de traducción y el panel hablan igual (B7.1)", () => {
  it("translation_targets son los idiomas de la web menos el español", () => {
    const body = latestFunctionBody("translation_targets");
    const listed = [
      ...(body.match(/array\[([^\]]+)\]/)?.[1] ?? "").matchAll(/'([a-z]+)'/g),
    ].map((m) => m[1]);
    expect([...listed].sort()).toEqual(
      LOCALES.filter((l) => l !== DEFAULT_LOCALE).sort()
    );
  });

  it("las huellas que espera la suite SQL son las de sourceFingerprint", () => {
    const expected = [
      ...SUITE.matchAll(/translation_fingerprint\('([^']*)'\) <> '([0-9a-f]{8})'/g),
    ];
    expect(expected.length).toBeGreaterThanOrEqual(3);
    for (const [, text, hex] of expected) expect(sourceFingerprint(text), text).toBe(hex);
  });

  it("la marca de lo corregido a mano es la misma", () => {
    expect(latestFunctionBody("translation_field_state")).toContain(`'${MANUAL_MARK}'`);
    expect(latestFunctionBody("translation_apply_dish")).toContain(`'${MANUAL_MARK}'`);
  });
});

describe("la cola vista desde el panel (B7.8)", () => {
  it("el tope máximo del panel es el de la base (ai_translation_cap_max)", () => {
    const body = latestFunctionBody("ai_translation_cap_max");
    expect(Number(/select ([0-9.]+)::numeric/.exec(body)?.[1])).toBe(
      TRANSLATION_CAP_MAX_USD
    );
  });

  it("lee el estado de la cola; sin ok, null; lo que no es número cuenta 0", () => {
    expect(parseQueueStatus({ ok: false, error: "forbidden" })).toBeNull();
    expect(parseQueueStatus(null)).toBeNull();
    expect(
      parseQueueStatus({
        ok: true,
        engine: "ai",
        pending: 3,
        failed: "x",
        done_month: 10,
        last_error: "",
        month_spent: 0.0123,
        month_cap: 0.5,
      })
    ).toEqual({
      engine: "ai",
      pending: 3,
      failed: 0,
      doneMonth: 10,
      lastError: null,
      monthSpent: 0.0123,
      monthCap: 0.5,
    });
    expect(parseQueueStatus({ ok: true, engine: "gpt" })?.engine).toBe("browser_free");
  });

  it("el tope que escribe el dueño va de 0 a 0,50, con coma o punto", () => {
    expect(parseCapInput("0,25")).toBe(0.25);
    expect(parseCapInput(" 0.5 ")).toBe(0.5);
    expect(parseCapInput("0")).toBe(0);
    expect(parseCapInput("0.333")).toBe(0.33);
    expect(parseCapInput("0.51")).toBeNull();
    expect(parseCapInput("-1")).toBeNull();
    expect(parseCapInput("abc")).toBeNull();
    expect(parseCapInput("")).toBeNull();
  });
});
