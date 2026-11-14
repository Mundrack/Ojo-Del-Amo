import { describe, expect, it } from "vitest";
import { businessDaysBetween } from "@/lib/legal-params-pure";

/**
 * F-354 (D107): la consola de la plataforma marca atrasada una fuente del
 * vigilante legal con `businessDaysBetween` (`LegalSourcesHealth.tsx`), y no
 * tenía ninguna prueba. Cuenta los días de lunes a viernes después de la
 * primera fecha, hasta la segunda incluida.
 */
describe("businessDaysBetween (días hábiles del vigilante)", () => {
  it("el mismo día no cuenta", () => {
    expect(businessDaysBetween("2026-11-04", "2026-11-04")).toBe(0);
  });

  it("del viernes al lunes hay un día hábil y el fin de semana no cuenta", () => {
    expect(businessDaysBetween("2026-11-06", "2026-11-09")).toBe(1);
    expect(businessDaysBetween("2026-11-07", "2026-11-08")).toBe(0);
  });

  it("de lunes a lunes, cinco", () => {
    expect(businessDaysBetween("2026-11-09", "2026-11-16")).toBe(5);
  });

  it("al revés, cero", () => {
    expect(businessDaysBetween("2026-11-16", "2026-11-09")).toBe(0);
  });
});
