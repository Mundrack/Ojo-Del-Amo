import { describe, expect, it } from "vitest";
import {
  ecuadorLocalToUTC,
  formatMoney,
  formatShortDate,
  startOfDay,
  startOfMonth,
  startOfWeek,
  toEcuadorDateKey,
} from "@/lib/utils";

describe("fechas en zona Ecuador (docs/05 · la zona horaria es el detalle más delicado)", () => {
  it("toEcuadorDateKey usa el día de Ecuador, no el de UTC", () => {
    // 03:30 UTC del 9 de octubre son las 22:30 del 8 en Ecuador (UTC-5)
    expect(toEcuadorDateKey("2026-10-09T03:30:00Z")).toBe("2026-10-08");
    expect(toEcuadorDateKey("2026-10-09T05:00:00Z")).toBe("2026-10-09");
  });

  it("startOfDay devuelve las 00:00 de Ecuador (05:00 UTC)", () => {
    const d = startOfDay(new Date("2026-10-09T03:30:00Z"));
    expect(d.toISOString()).toBe("2026-10-08T05:00:00.000Z");
  });

  it("startOfMonth apunta al día 1 a las 00:00 de Ecuador", () => {
    const d = startOfMonth(new Date("2026-10-20T12:00:00Z"));
    expect(d.toISOString()).toBe("2026-10-01T05:00:00.000Z");
  });

  it("startOfWeek cae en lunes (ISO) y en un domingo retrocede seis días", () => {
    // Jueves 8 de octubre de 2026 → lunes 5
    expect(toEcuadorDateKey(startOfWeek(new Date("2026-10-08T15:00:00Z")))).toBe(
      "2026-10-05"
    );
    // Domingo 11 de octubre de 2026 → lunes 5
    expect(toEcuadorDateKey(startOfWeek(new Date("2026-10-11T15:00:00Z")))).toBe(
      "2026-10-05"
    );
  });

  it("ecuadorLocalToUTC interpreta el valor del input como hora de Ecuador", () => {
    expect(ecuadorLocalToUTC("2026-10-08T19:30")).toBe("2026-10-09T00:30:00.000Z");
  });
});

describe("formatShortDate con un día suelto (D110, hallazgo 41)", () => {
  it("un día YYYY-MM-DD es ese día de Ecuador, no la medianoche UTC", () => {
    // Marketing → «Sugerencia de preparación para el miércoles 03-nov»: la base
    // manda 2026-11-04 (mañana en Ecuador, miércoles) y la pantalla decía 03.
    // Lo que se prueba es el día. El separador entre día y mes no: lo decide
    // D109 (frente p1 del lote 4: «04 nov» en vez del «04-nov» de es-EC).
    expect(formatShortDate("2026-11-04", "es")).toMatch(/^04\Wnov$/);
    expect(formatShortDate("2026-11-04", "en")).toBe("Nov 04");
    // Un instante sigue en hora de Ecuador: 03:30 UTC del 9 es el 8 en Quito.
    expect(formatShortDate("2026-10-09T03:30:00Z", "es")).toMatch(/^08\Woct$/);
    // Lo que ya pasaba el mediodía a mano no cambia.
    expect(formatShortDate("2026-11-04T12:00:00-05:00", "es")).toBe(
      formatShortDate("2026-11-04", "es")
    );
  });
});

describe("formatMoney", () => {
  it("formatea en dólares con dos decimales y coma decimal (es-EC)", () => {
    // D109: el idioma ya no tiene valor por omisión; la prueba pide el español.
    expect(formatMoney(12.5, "es")).toContain("12,50");
    expect(formatMoney(null, "es")).toContain("0,00");
  });
});
