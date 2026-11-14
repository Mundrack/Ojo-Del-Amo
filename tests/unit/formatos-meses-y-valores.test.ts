import { describe, expect, it } from "vitest";
import { formatLegalValue } from "@/lib/legal-value-pure";
import { formatPeriod } from "@/lib/payroll-pure";
import { monthName } from "@/lib/expense-schedule-pure";
import { reservationInstant } from "@/lib/reservation-window-pure";
import {
  formatDate,
  formatDayMoment,
  formatMonthKey,
  formatWeekdayName,
} from "@/lib/utils";
import { formatMonthName } from "@/lib/format-dates";

/**
 * D109, lo que pidió la verificación del frente: los formateadores que
 * quedaban en `lib/` (los meses de la nómina y de los gastos, los valores
 * legales) y los días de cuatro componentes salen de `lib/format.ts` (las
 * fechas, de `lib/format-dates.ts`). Con el código de antes fallan: la
 * nómina escribía «Octubre de 2026» (y dentro de una frase, «Nómina de
 * Octubre de 2026») mientras Finanzas escribía
 * «octubre de 2026»; un valor legal salía con «es-EC» fijo y «4 filas» en el
 * panel en inglés.
 */
const NBSP = "\u00a0";

describe("Un solo formateador de meses (D109)", () => {
  it("la nómina y los periodos escriben el mes como Finanzas y Activos", () => {
    expect(formatPeriod("2026-10-01", "es")).toBe("octubre de 2026");
    expect(formatPeriod("2026-10-01", "es")).toBe(
      formatMonthKey("2026-10", "es", "long")
    );
    expect(formatPeriod("2026-10-01", "en")).toBe("October 2026");
  });

  it("el mes no se corre con la zona: el primero y el último día son del mismo mes", () => {
    expect(formatPeriod("2026-01-01", "es")).toBe("enero de 2026");
    expect(formatPeriod("2026-12-31", "es")).toBe("diciembre de 2026");
  });

  it("el nombre suelto de un mes, con la etiqueta del idioma", () => {
    expect(monthName(3, "es")).toBe(formatMonthName(3, "es"));
    expect(formatMonthName(9, "es")).toBe("septiembre");
    expect(formatMonthName(9, "en")).toBe("September");
    expect(formatMonthName(13, "es")).toBe("");
  });
});

describe("Los días de la semana y las reservas (D109)", () => {
  it("el nombre de un día (0 = domingo), largo o corto", () => {
    expect(formatWeekdayName(1, "es")).toBe("lunes");
    expect(formatWeekdayName(6, "es", "short")).toBe("sáb");
    expect(formatWeekdayName(0, "en", "short")).toBe("Sun");
  });

  it("una reserva del panel: día, fecha y hora de Ecuador", () => {
    expect(formatDayMoment("2026-10-23T18:00:00Z", "es")).toBe("vie, 23 oct, 13:00");
    expect(formatDayMoment("no es fecha", "es")).toBe("");
  });

  it("la reserva del pedido guiado se lee en hora de Ecuador, como se tecleó", () => {
    const at = reservationInstant("2026-11-05T13:00");
    expect(at && formatDate(at.toISOString(), "es")).toBe("05 nov 2026, 13:00");
  });
});

describe("Un valor legal en el idioma del panel (D109)", () => {
  const count = (kind: "table" | "dates", n: number) => `${kind}:${n}`;

  it("los porcentajes con formatPercent", () => {
    expect(formatLegalValue("percent", 9.45, "%", "es", count)).toBe(`9,45${NBSP}%`);
    expect(formatLegalValue("percent", 9.45, "%", "en", count)).toBe("9.45%");
  });

  it("los números con su unidad y el separador del idioma", () => {
    expect(formatLegalValue("money", 12208, "USD/año", "es", count)).toBe(
      `12.208${NBSP}USD/año`
    );
    expect(formatLegalValue("money", 12208, "USD/año", "en", count)).toBe(
      `12,208${NBSP}USD/año`
    );
    expect(formatLegalValue("number", 1.803, null, "es", count)).toBe("1,803");
  });

  it("el tamaño de una tabla o de una lista de fechas lo nombra la pantalla", () => {
    expect(formatLegalValue("table", [{}, {}, {}, {}], "%", "en", count)).toBe("table:4");
    expect(formatLegalValue("dates", ["2026-01-01"], null, "en", count)).toBe("dates:1");
    expect(formatLegalValue("table", null, null, "en", count)).toBe("—");
  });
});
