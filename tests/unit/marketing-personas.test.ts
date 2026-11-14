import { describe, expect, it } from "vitest";
import { EXPLORER_DIMENSIONS, parseExplorerQuery } from "@/lib/explorer-pure";
import {
  LOYALTY_DEFAULTS,
  LOYALTY_LIMITS,
  LOYALTY_NUMBER_KEYS,
  loyaltySettingsFrom,
} from "@/lib/loyalty-pure";
import {
  parseMarketingFilters,
  personOption,
  toRpcFilters,
  toSearchParams,
} from "@/lib/marketing-pure";

const NOW = new Date("2026-10-13T12:00:00-05:00");
const PERSON = "p:0b5d8f7e-5c3b-4a42-9e2f-1d2c3b4a5f60";

describe("Marketing II (H19): la persona en los filtros y el Explorador", () => {
  it("lee el filtro «person» de la dirección solo con su forma (p: o m: y un uuid) y lo manda a la base", () => {
    const f = parseMarketingFilters({ person: PERSON.toUpperCase() }, NOW);
    expect(f.person).toBe(PERSON);
    expect(toRpcFilters(f).person).toBe(PERSON);
    expect(toSearchParams(f).get("person")).toBe(PERSON);
    const bad = parseMarketingFilters({ person: "x:1234" }, NOW);
    expect(bad.person).toBeUndefined();
    expect(toRpcFilters(bad).person).toBeUndefined();
  });

  it("la persona como opción de un filtro: su nombre y, de la cédula, a lo sumo los últimos 3 dígitos", () => {
    expect(personOption({ person: PERSON, name: "Ana", tag: null })).toEqual({
      value: PERSON,
      label: "Ana",
    });
    expect(personOption({ person: "m:x", name: "Luis", tag: "123" }).label).toBe(
      "Luis (…123)"
    );
    // Aunque llegara la cédula entera (la base solo guarda 3 dígitos), no se muestra.
    const whole = ["17", "1234", "5678"].join("");
    const label = personOption({ person: "m:y", name: "Eva", tag: whole }).label;
    expect(label).toBe(`Eva (…${whole.slice(-3)})`);
    expect(label).not.toContain(whole.slice(0, 4));
  });

  it("el Explorador conoce la dimensión «person» (la base solo la acepta con consentimiento y módulo encendido)", () => {
    expect(EXPLORER_DIMENSIONS).toContain("person");
    const q = parseExplorerQuery({ dims: "person,item", metrics: "orders" });
    expect(q.dimensions).toEqual(["person", "item"]);
  });

  it("Configuración → Marketing lleva el umbral de cliente frecuente con sus topes", () => {
    expect(LOYALTY_NUMBER_KEYS).toContain("mkt_frequent_min_orders");
    expect(LOYALTY_LIMITS.mkt_frequent_min_orders).toEqual({ min: 2, max: 50 });
    expect(LOYALTY_DEFAULTS.mkt_frequent_min_orders).toBe(3);
    const s = loyaltySettingsFrom([{ key: "mkt_frequent_min_orders", value: 5 }]);
    expect(s.mkt_frequent_min_orders).toBe("5");
    expect(loyaltySettingsFrom([]).mkt_frequent_min_orders).toBe("3");
  });
});
