import { describe, expect, it } from "vitest";
import {
  changelogKey,
  consentNeed,
  parseRememberedConsent,
  rememberedNow,
  type ConsentContext,
} from "@/lib/legal-consent-pure";

/** 6.6 (B6.2): los términos una vez, también sin cuenta. */
const NOW = new Date("2026-10-24T15:00:00.000Z");
const CURRENT = "2026-10-09";

function ctx(partial: Partial<ConsentContext> = {}): ConsentContext {
  return {
    current: CURRENT,
    signedIn: false,
    profileVersion: null,
    profileAt: null,
    remembered: null,
    ...partial,
  };
}

describe("parseRememberedConsent: lo que guarda el teléfono es entrada no confiable", () => {
  it("acepta {version, at} con su forma", () => {
    expect(
      parseRememberedConsent({ version: CURRENT, at: "2026-10-20T10:00:00Z" }, NOW)
    ).toEqual({
      version: CURRENT,
      at: "2026-10-20T10:00:00.000Z",
    });
  });

  it("descarta lo que no tiene forma: sin versión, fecha rota o del futuro", () => {
    for (const raw of [
      null,
      "2026-10-09",
      { version: "9-oct", at: "2026-10-20T10:00:00Z" },
      { version: CURRENT },
      { version: CURRENT, at: "ayer" },
      { version: CURRENT, at: "2026-12-01T00:00:00Z" },
    ]) {
      expect(parseRememberedConsent(raw, NOW)).toBeNull();
    }
  });

  it("rememberedNow guarda la versión y la hora", () => {
    expect(rememberedNow(CURRENT, NOW)).toEqual({
      version: CURRENT,
      at: NOW.toISOString(),
    });
  });
});

describe("consentNeed: casilla o «Aceptaste los términos»", () => {
  it("sin cuenta y sin nada recordado, pide la casilla sin «Qué cambió»", () => {
    expect(consentNeed(ctx())).toEqual({ kind: "ask", previous: null });
  });

  it("sin cuenta, la versión vigente recordada no vuelve a pedirla", () => {
    const remembered = { version: CURRENT, at: "2026-10-20T10:00:00.000Z" };
    expect(consentNeed(ctx({ remembered }))).toEqual({
      kind: "accepted",
      version: CURRENT,
      at: remembered.at,
    });
  });

  it("si la versión cambió, la pide otra vez y dice cuál aceptó (para «Qué cambió»)", () => {
    const remembered = { version: "2026-09-01", at: "2026-09-02T10:00:00.000Z" };
    expect(consentNeed(ctx({ remembered }))).toEqual({
      kind: "ask",
      previous: "2026-09-01",
    });
  });

  it("con cuenta manda el perfil, no lo que recuerda el teléfono", () => {
    const remembered = { version: CURRENT, at: "2026-10-20T10:00:00.000Z" };
    expect(
      consentNeed(ctx({ signedIn: true, remembered, profileVersion: null }))
    ).toEqual({ kind: "ask", previous: null });
    expect(
      consentNeed(
        ctx({
          signedIn: true,
          profileVersion: CURRENT,
          profileAt: "2026-10-10T08:00:00Z",
        })
      )
    ).toEqual({ kind: "accepted", version: CURRENT, at: "2026-10-10T08:00:00Z" });
    expect(consentNeed(ctx({ signedIn: true, profileVersion: "2026-09-01" }))).toEqual({
      kind: "ask",
      previous: "2026-09-01",
    });
  });

  it("una versión rara o más nueva que la vigente no se ofrece como «anterior»", () => {
    expect(consentNeed(ctx({ signedIn: true, profileVersion: "2027-01-01" }))).toEqual({
      kind: "ask",
      previous: null,
    });
  });

  it("la clave del cambio de cada versión no lleva guiones", () => {
    expect(changelogKey("2026-10-09")).toBe("v2026_10_09");
  });
});
