import { describe, expect, it } from "vitest";
import { readFileSync } from "node:fs";
import {
  activeConsents,
  hasAnyConsent,
  isConsentPurpose,
  LOYALTY_DEFAULTS,
  LOYALTY_LIMITS,
  loyaltySettingsFrom,
  NO_CONSENTS,
  parseLoyaltyMember,
  signupOptIns,
} from "@/lib/loyalty-pure";
import {
  EMPTY_REGISTER_FORM,
  registerFormError,
  signupErrorKey,
  signupMetadata,
} from "@/lib/auth/register-pure";
import { buildAdminOrderPayload } from "@/lib/order-payload-pure";
import { initialDetails } from "@/lib/order-flow-pure";

/**
 * Clientes frecuentes (H16): finalidades, casillas del registro, el miembro
 * que devuelve la base, Configuración → Marketing (mismos topes que
 * validate_app_setting) y el registro partido en piezas puras.
 */
const MIGRATION = readFileSync(
  "supabase/migrations/20261011080000_h16_clientes_frecuentes.sql",
  "utf8"
);

describe("finalidades del consentimiento", () => {
  it("son las dos del CHECK de la base, en ese orden", () => {
    expect(MIGRATION).toContain(
      "check (purpose in ('cliente_frecuente', 'contacto_promociones'))"
    );
    expect(isConsentPurpose("cliente_frecuente")).toBe(true);
    expect(isConsentPurpose("contacto_promociones")).toBe(true);
    expect(isConsentPurpose("publicidad")).toBe(false);
  });

  it("solo cuentan las filas sin fecha de retiro, y una finalidad no arrastra a la otra", () => {
    const state = activeConsents([
      { purpose: "cliente_frecuente", withdrawn_at: "2026-10-11T10:00:00Z" },
      { purpose: "contacto_promociones", withdrawn_at: null },
      { purpose: "otra", withdrawn_at: null },
    ]);
    expect(state).toEqual({ cliente_frecuente: false, contacto_promociones: true });
    expect(hasAnyConsent(state)).toBe(true);
    expect(activeConsents(null)).toEqual(NO_CONSENTS);
    expect(hasAnyConsent(NO_CONSENTS)).toBe(false);
  });

  it("el registro solo manda las casillas marcadas", () => {
    expect(signupOptIns(NO_CONSENTS)).toEqual({});
    expect(
      signupOptIns({ cliente_frecuente: true, contacto_promociones: false })
    ).toEqual({
      loyalty_optin: true,
    });
    expect(
      signupOptIns({ cliente_frecuente: false, contacto_promociones: true })
    ).toEqual({
      promotions_optin: true,
    });
  });

  it("la base quita las casillas de los metadatos de Auth", () => {
    expect(MIGRATION).toContain(
      "- 'phone' - 'cedula' - 'loyalty_optin' - 'promotions_optin'"
    );
  });
});

describe("miembro del local", () => {
  it("lee el miembro enmascarado y rechaza respuestas incompletas", () => {
    expect(
      parseLoyaltyMember({
        id: "m1",
        name: "Ana",
        cedula: "*******123",
        promotions: true,
      })
    ).toEqual({ id: "m1", name: "Ana", cedula: "*******123", promotions: true });
    expect(parseLoyaltyMember({ id: "m1", name: "Ana" })).toBeNull();
    expect(parseLoyaltyMember(null)).toBeNull();
  });

  it("la orden del admin manda el miembro (o null); la base decide si lo vincula", () => {
    const details = initialDetails("restaurante", "", "efectivo");
    const linked = buildAdminOrderPayload(
      { ...details, tableNumber: 2 },
      { name: "Ana", phone: "", loyaltyMemberId: "m1" },
      "ref",
      null
    );
    const plain = buildAdminOrderPayload(
      { ...details, tableNumber: 2 },
      { name: "Ana", phone: "" },
      "ref",
      null
    );
    expect(linked.loyalty_member_id).toBe("m1");
    expect(plain.loyalty_member_id).toBeNull();
  });
});

describe("Configuración → Marketing", () => {
  it("los topes son los de validate_app_setting", () => {
    const { loyalty_window_months: w, mkt_k_min: k } = LOYALTY_LIMITS;
    expect(MIGRATION).toContain(`public.try_int(v) between ${w.min} and ${w.max}`);
    expect(MIGRATION).toContain(`public.try_int(v) between ${k.min} and ${k.max}`);
    expect(MIGRATION).toContain(
      `('loyalty_window_months', '${LOYALTY_DEFAULTS.loyalty_window_months}'::jsonb)`
    );
    expect(MIGRATION).toContain(`('mkt_k_min', '${LOYALTY_DEFAULTS.mkt_k_min}'::jsonb)`);
  });

  it("arma el formulario desde app_settings con valores por defecto", () => {
    expect(
      loyaltySettingsFrom([
        { key: "loyalty_consent_version", value: "2026-10-11" },
        { key: "loyalty_window_months", value: 18 },
      ])
    ).toEqual({
      loyalty_consent_version: "2026-10-11",
      loyalty_window_months: "18",
      mkt_k_min: "3",
      mkt_frequent_min_orders: "3",
    });
    expect(
      loyaltySettingsFrom([{ key: "loyalty_consent_version", value: 5 }])
    ).toMatchObject({
      loyalty_consent_version: "",
    });
  });
});

describe("registro de cuenta (registro/page.tsx partido)", () => {
  const ok = {
    ...EMPTY_REGISTER_FORM,
    fullName: "Ana",
    email: "ana@example.com",
    password: "Una-clave-larga-2026",
    consent: true,
  };

  it("valida en orden y deja teléfono y cédula opcionales", () => {
    expect(registerFormError(ok)).toBeNull();
    expect(registerFormError({ ...ok, fullName: " " })).toBe("name_required");
    expect(registerFormError({ ...ok, phone: "12" })).toBe("phone_invalid");
    expect(registerFormError({ ...ok, cedula: "12" })).toBe("cedula_invalid");
    expect(registerFormError({ ...ok, password: "corta" })).toBe("password_short");
    expect(registerFormError({ ...ok, consent: false })).toBe("consent_required");
  });

  it("los metadatos llevan la versión y solo lo que se escribió o marcó", () => {
    expect(signupMetadata(ok, NO_CONSENTS, "2026-10-09")).toEqual({
      full_name: "Ana",
      consent_version: "2026-10-09",
    });
    expect(
      signupMetadata(
        { ...ok, phone: " 0991234567 " },
        { cliente_frecuente: true, contacto_promociones: false },
        "2026-10-09"
      )
    ).toEqual({
      full_name: "Ana",
      phone: "0991234567",
      consent_version: "2026-10-09",
      loyalty_optin: true,
    });
  });

  it("traduce los errores de Auth a claves de auth.register", () => {
    expect(signupErrorKey("", "network")).toBe("network");
    expect(signupErrorKey("", "rate_limited")).toBe("email_rate_limited");
    expect(signupErrorKey("User already registered", null)).toBe("already_registered");
    expect(signupErrorKey("Database error saving new user", null)).toBe("profile_failed");
    expect(signupErrorKey("Password should be at least 6", null)).toBe(
      "password_requirements"
    );
    expect(signupErrorKey("Unable to validate email address", null)).toBe(
      "email_invalid"
    );
    expect(signupErrorKey("otra cosa", null)).toBe("failed");
  });
});
