import { describe, expect, it } from "vitest";
import {
  formatBounds,
  formatDayKey,
  formatMoney,
  formatMoneyShort,
  formatMonthKey,
  formatNumber,
  formatPercent,
  formatQuantity,
  formatShortDate,
} from "@/lib/utils";

/**
 * D109 (revisión visual del 3-nov): números, fechas y montos como se
 * escriben en el idioma del panel, con un solo juego de formateadores
 * (`lib/format.ts` y `lib/format-dates.ts`, que reexporta `lib/utils.ts`).
 * Con el código de antes fallan todos menos el que cuida que el inglés y lo
 * positivo no cambien: el «$-15,00» de es-EC, los porcentajes y las
 * cantidades con punto, el «28-oct» con guion y los meses en clave
 * «2026-06».
 */
const NBSP = "\u00a0";

describe("formatMoney: el signo delante del símbolo (D109)", () => {
  it("en español, «-$15,00» y no «$-15,00» (el patrón de es-EC en CLDR)", () => {
    expect(formatMoney(-15, "es")).toBe("-$15,00");
    expect(formatMoney(-12585.77, "es")).toBe("-$12.585,77");
    expect(formatMoney(-0.49, "es")).toBe("-$0,49");
  });

  it("en inglés no cambia y lo positivo tampoco", () => {
    expect(formatMoney(-16.5, "en")).toBe("-$16.50");
    expect(formatMoney(15, "es")).toBe("$15,00");
    expect(formatMoney(1234.5, "en")).toBe("$1,234.50");
  });

  it("lo que al redondear da cero no lleva signo", () => {
    expect(formatMoney(-0.001, "es")).toBe("$0,00");
    expect(formatMoney(null, "es")).toBe("$0,00");
    expect(formatMoney(Number.NaN, "en")).toBe("$0.00");
  });

  it("con más decimales, el gasto de milésimas", () => {
    expect(formatMoney(0.0034, "es", 4)).toBe("$0,0034");
    expect(formatMoney(0.5, "es", 4)).toBe("$0,50");
  });
});

describe("formatMoneyShort: el eje de los gráficos (D109)", () => {
  it("sin centavos y con separador de miles", () => {
    expect(formatMoneyShort(3000, "es")).toBe("$3.000");
    expect(formatMoneyShort(-1500, "es")).toBe("-$1.500");
    expect(formatMoneyShort(2250, "en")).toBe("$2,250");
  });
});

describe("formatPercent: porcentajes sueltos (D109)", () => {
  it("en español con coma y el signo separado por un espacio que no se corta", () => {
    expect(formatPercent(94, "es")).toBe(`94,0${NBSP}%`);
    expect(formatPercent(72.8, "es")).toBe(`72,8${NBSP}%`);
    expect(formatPercent(-100, "es")).toBe(`-100,0${NBSP}%`);
    expect(formatPercent(5018.8, "es")).toBe(`5.018,8${NBSP}%`);
  });

  it("en inglés con punto y pegado", () => {
    expect(formatPercent(94, "en")).toBe("94.0%");
    expect(formatPercent(57.2, "en")).toBe("57.2%");
  });

  it("una tarifa: sin ceros de relleno", () => {
    expect(formatPercent(15, "es", 2, 0)).toBe(`15${NBSP}%`);
    expect(formatPercent(33.33, "es", 2, 0)).toBe(`33,33${NBSP}%`);
    expect(formatPercent(null, "es")).toBe(`0,0${NBSP}%`);
  });
});

describe("formatQuantity y formatNumber: decimales sueltos (D109)", () => {
  it("el stock con coma y hasta tres decimales, con su unidad", () => {
    expect(formatQuantity(0.381, "es", "kg")).toBe(`0,381${NBSP}kg`);
    expect(formatQuantity(0.009, "es")).toBe("0,009");
    expect(formatQuantity(28.5, "en", "kg")).toBe(`28.5${NBSP}kg`);
    expect(formatQuantity(1250, "es", "g")).toBe(`1.250${NBSP}g`);
  });

  it("el peso del plato separado de su unidad («350 g», no «350g»)", () => {
    expect(formatQuantity(350, "es", "g")).toBe(`350${NBSP}g`);
  });

  it("los movimientos con su signo; la distancia con un decimal fijo", () => {
    expect(formatQuantity(0.03, "es", "litro", { signed: true })).toBe(
      `+0,03${NBSP}litro`
    );
    expect(formatQuantity(-0.25, "es", "kg", { signed: true })).toBe(`-0,25${NBSP}kg`);
    expect(formatQuantity(3, "es", "km", { digits: 1 })).toBe(`3,0${NBSP}km`);
  });

  it("un número suelto con coma en español y punto en inglés", () => {
    expect(formatNumber(1.8, "es")).toBe("1,8");
    expect(formatNumber(43.8, "en")).toBe("43.8");
    expect(formatNumber(1.3, "es", 1, 1)).toBe("1,3");
    expect(formatNumber(2, "es", 1, 1)).toBe("2,0");
    expect(formatNumber(0.04, "es", 2, 2)).toBe("0,04");
  });

  it("los límites de una ayuda («De 0 a 1,5»)", () => {
    expect(formatBounds({ min: 0, max: 1.5 }, "es")).toEqual({ min: "0", max: "1,5" });
    expect(formatBounds({ min: 0, max: 0.5 }, "en")).toEqual({ min: "0", max: "0.5" });
  });
});

describe("Fechas y meses (D109)", () => {
  it("el día y el mes cortos sin el guion de es-EC", () => {
    expect(formatShortDate("2026-10-28T16:25:00Z", "es")).toBe("28 oct");
    expect(formatShortDate("2026-09-05T17:00:00Z", "es")).toBe("05 sept");
    expect(formatShortDate("2026-10-28T16:25:00Z", "en")).toBe("Oct 28");
  });

  it("el mes se lee como fecha, no como clave", () => {
    expect(formatMonthKey("2026-06", "es")).toBe("jun 2026");
    expect(formatMonthKey("2026-11", "es", "long")).toBe("noviembre de 2026");
    expect(formatMonthKey("2026-06-15", "en")).toBe("Jun 2026");
    expect(formatMonthKey("mes", "es")).toBe("mes");
  });

  it("el día de una fila con su día de la semana", () => {
    expect(formatDayKey("2026-10-28", "es", "short")).toBe("mié, 28 oct");
    expect(formatDayKey("2026-10-28", "es")).toBe("miércoles, 28 de octubre");
  });
});
