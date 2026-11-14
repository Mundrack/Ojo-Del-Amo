import { describe, expect, it } from "vitest";
import {
  fallbackBusiness,
  groupHours,
  invalidHourPart,
  isValidBusinessPhone,
  parseBusiness,
  type BusinessHour,
} from "@/lib/business-pure";
import { BUSINESS } from "@/lib/legal";

/** D107.3: la envoltura de una línea salió de lib/; la regla es invalidHourPart. */
const isValidBusinessHour = (h: BusinessHour) => invalidHourPart(h) === null;

/** Un horario de prueba: el lunes de 18:00 a 22:00 y de martes a domingo de 12:00 a 22:00. */
const WEEK = Array.from({ length: 7 }, (_, weekday) =>
  weekday === 1
    ? { weekday, opens: "18:00", closes: "22:00", closed: false }
    : { weekday, opens: "12:00", closes: "22:00", closed: false }
);

/** Datos del negocio (H07): respaldo, lectura de la RPC y agrupación del horario. */
describe("fallbackBusiness: el respaldo mínimo y fijo (DR43)", () => {
  const fb = fallbackBusiness();
  it("solo el nombre comercial y el WhatsApp; lo demás falta y no se inventa", () => {
    expect(fb.tradeName).toBe(BUSINESS.name);
    expect(fb.whatsapp).toBe(BUSINESS.whatsapp);
    expect(fb.hours).toEqual([]);
    expect(fb.hoursConfirmed).toBe(false);
    expect(fb.phones).toEqual([]);
    expect(Object.values(fb.address).every((v) => v === null)).toBe(true);
    expect(fb.socials).toEqual({ facebook: null, instagram: null });
    expect([fb.legalName, fb.ruc, fb.privacyEmail, fb.foundedYear]).toEqual([
      null,
      null,
      null,
      null,
    ]);
  });
});

describe("parseBusiness: la RPC manda, lo que falte cae al respaldo", () => {
  it("convierte la forma de get_public_business_profile()", () => {
    const b = parseBusiness({
      trade_name: "Otro nombre",
      legal_name: "Razón Social S.A.",
      ruc: "1790000000001",
      address: {
        line1: "Calle 1",
        city: "Quito",
        country: "Ecuador",
        country_code: "EC",
      },
      phones: ["0991234567"],
      whatsapp: null,
      founded_year: 2015,
      socials: { facebook: null, instagram: "https://instagram.com/x" },
      location: { lat: "-0.1", lng: -78.5 },
      hours_confirmed: true,
      hours: Array.from({ length: 7 }, (_, weekday) => ({
        weekday,
        opens: "10:00",
        closes: "20:00",
        closed: weekday === 0,
      })),
      retention: { contact_days: 120, billing_years: 7 },
      privacy_version: "2026-10-09",
    });
    expect(b.tradeName).toBe("Otro nombre");
    expect(b.foundedYear).toBe(2015);
    expect(b.location).toEqual({ lat: -0.1, lng: -78.5 });
    expect(b.hoursConfirmed).toBe(true);
    expect(b.hours[0].closed).toBe(true);
    expect(b.retention.contactDays).toBe(120);
    expect(b.address.neighborhood).toBeNull();
  });
  it("con basura o nada, devuelve el respaldo sin undefined", () => {
    expect(parseBusiness(null)).toEqual(fallbackBusiness());
    const partial = parseBusiness({ phones: [], hours: [{ weekday: 1 }] });
    expect(partial.phones).toEqual([]);
    // Un horario incompleto no se completa con uno inventado (DR43).
    expect(partial.hours).toEqual([]);
    expect(partial.address.line1).toBeNull();
    expect(partial.tradeName).toBe(BUSINESS.name);
  });
});

describe("groupHours agrupa días seguidos con el mismo horario, de lunes a domingo", () => {
  it("sin horario no hay grupos", () => {
    expect(groupHours([])).toEqual([]);
  });
  it("lunes solo y martes a domingo juntos", () => {
    const groups = groupHours(WEEK);
    expect(groups).toHaveLength(2);
    expect(groups[0]).toEqual({ days: ["Monday"], opens: "18:00", closes: "22:00" });
    expect(groups[1].days).toEqual([
      "Tuesday",
      "Wednesday",
      "Thursday",
      "Friday",
      "Saturday",
      "Sunday",
    ]);
  });
  it("un día cerrado parte el grupo y no aparece", () => {
    const hours = WEEK.map((h) =>
      h.weekday === 4 ? { ...h, closed: true, opens: null, closes: null } : h
    );
    const groups = groupHours(hours);
    expect(groups.map((g) => g.days)).toEqual([
      ["Monday"],
      ["Tuesday", "Wednesday"],
      ["Friday", "Saturday", "Sunday"],
    ]);
  });
});

describe("validadores del formulario (misma regla que update_business_profile)", () => {
  it("teléfonos de 7 a 15 dígitos con el formato que sea", () => {
    expect(isValidBusinessPhone("+593 98 620 4760")).toBe(true);
    expect(isValidBusinessPhone("096 752 4227")).toBe(true);
    expect(isValidBusinessPhone("abc")).toBe(false);
    expect(isValidBusinessPhone("12345")).toBe(false);
  });
  it("un día está completo si está cerrado o tiene las dos horas HH:MM", () => {
    expect(
      isValidBusinessHour({ weekday: 1, closed: true, opens: null, closes: null })
    ).toBe(true);
    expect(
      isValidBusinessHour({ weekday: 1, closed: false, opens: "12:00", closes: "22:00" })
    ).toBe(true);
    expect(
      isValidBusinessHour({ weekday: 1, closed: false, opens: "9am", closes: "22:00" })
    ).toBe(false);
    expect(
      isValidBusinessHour({ weekday: 1, closed: false, opens: null, closes: "22:00" })
    ).toBe(false);
  });
});
