import { describe, expect, it } from "vitest";
import { CONFIG_SECTIONS } from "@/lib/config-sections";
import { INTEGRATION_CONSOLES } from "@/lib/integrations-pure";
import {
  parseSpend,
  parseStops,
  SPEND_KEYS,
  spendPercent,
  STOPS_SHOWN,
} from "@/lib/ai-spend-pure";

/**
 * Configuración → IA (B8.5, docs/16 §11): la pestaña en «Sistema», los seis
 * montos del gasto como los devuelve `ai_budget_status`, la barra de cada
 * tope y los frenos de `ai_recent_stops`. Lo que no tiene la forma esperada
 * no se muestra a medias.
 */
const FULL = {
  ok: true,
  cap: 1.5,
  spent: "0.4000",
  month_cap: 6,
  month_spent: "2.1000",
  translation_cap: 0.5,
  translation_spent: "0.0200",
  image_cap: 0.5,
  image_spent: "0.0740",
  video_cap: 0,
  video_spent: "0",
  total_month_spent: "2.1740",
};

describe("Configuración → IA (B8.5)", () => {
  it("es una pestaña de «Sistema», después de Integraciones, y Google tiene su consola", () => {
    const system = CONFIG_SECTIONS.filter((s) => s.group === "system").map((s) => s.slug);
    expect(system.indexOf("ia")).toBe(system.indexOf("integraciones") + 1);
    expect(INTEGRATION_CONSOLES.google).toMatch(/^https:\/\/aistudio\.google\.com\//);
  });

  it("lee los seis montos en su orden, con el total sin tope", () => {
    const lines = parseSpend(FULL);
    expect(lines?.map((l) => l.key)).toEqual([...SPEND_KEYS]);
    expect(lines).toEqual([
      { key: "claude_week", spent: 0.4, cap: 1.5 },
      { key: "claude_month", spent: 2.1, cap: 6 },
      { key: "translation", spent: 0.02, cap: 0.5 },
      { key: "images", spent: 0.074, cap: 0.5 },
      { key: "video", spent: 0, cap: 0 },
      { key: "total", spent: 2.174, cap: null },
    ]);
  });

  it("una respuesta incompleta (la web antes que la migración) o de otro rol no se muestra a medias", () => {
    const { image_cap: _gone, ...old } = FULL;
    expect(parseSpend(old)).toBeNull();
    expect(parseSpend({ ...FULL, video_cap: null })).toBeNull();
    expect(parseSpend({ ok: false, error: "forbidden", message: "…" })).toBeNull();
    expect(parseSpend(null)).toBeNull();
  });

  it("la barra: la parte del tope, con el tope en 0 llena solo si se gastó y sin tope nada", () => {
    expect(spendPercent(0.25, 0.5)).toBe(50);
    expect(spendPercent(0.9, 0.5)).toBe(100);
    expect(spendPercent(0, 0)).toBe(0);
    expect(spendPercent(0.01, 0)).toBe(100);
    expect(spendPercent(3, null)).toBeNull();
  });

  it("los frenos: los que tienen la forma esperada, en su orden; una respuesta rara, null", () => {
    expect(STOPS_SHOWN).toBeLessThanOrEqual(50);
    const stop = {
      at: "2026-10-24T22:00:00Z",
      step: "imagen",
      provider: "google",
      status: "tope",
      note: "Se pasaría el tope semanal de las imágenes.",
    };
    expect(
      parseStops({ ok: true, stops: [stop, { ...stop, provider: "otro" }, "basura"] })
    ).toEqual([stop]);
    expect(parseStops({ ok: true, stops: [] })).toEqual([]);
    expect(parseStops({ ok: false, error: "forbidden" })).toBeNull();
  });
});
