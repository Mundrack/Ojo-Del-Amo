import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import en from "@/messages/en.json";
import es from "@/messages/es.json";
import { latestFunctionBody } from "./migraciones";
import { PAYROLL_CSV_COLUMNS } from "@/lib/payroll-csv-pure";
import {
  HOUR_CONCEPTS,
  lineHours,
  PAYROLL_TABLE_TOTALS,
  slipTotals,
} from "@/lib/payroll-view-pure";

/**
 * F-299 y F-301 (D99, docs/09): la tabla de la nómina y el rol impreso
 * muestran lo que el rol general CSV (D54) ya trae, de la misma fuente
 * (`payroll_slip_json`). Las cifras son las de los roles de los ensayos de
 * D54 y D68, las mismas de `rol-general-csv.test.ts`: N-2, el SBU de agosto
 * con los décimos y los fondos en el rol (`verificar-rol-general.sql` §1);
 * N-1, el mesero de diciembre con 10 h suplementarias, 8 h de descanso y
 * 20 h nocturnas (`verificar-rrhh.sql` §4a), y J, el SBU con quince días de
 * vacaciones en marzo (D68, `verificar-rol-general.sql` §1).
 * vitest corre en node sin React: los componentes se vigilan leyendo su
 * código, como `celular-tableta.test.ts`, y su vista la cubre `rrhh.spec.ts`.
 */
const N2 = {
  gross: 482,
  income_total: 602.49,
  deduction_total: 45.55,
  net: 556.94,
  employer_cost: 681.13,
};
const N1 = {
  gross: 554.3,
  income_total: 686.83,
  deduction_total: 52.38,
  net: 634.45,
  employer_cost: 777.27,
};
const J = { ...N2, employer_cost: 440.13 };
const cents = (n: number) => Math.round(n * 100);
const source = (file: string) => readFileSync(file, "utf8");

describe("F-299: «Total de ingresos» en la tabla de la nómina", () => {
  it("los totales suman en centavos cada cifra, también el total de ingresos", () => {
    // Con los decimales de JavaScript, 602,49 + 686,83 da 1289,3200000000002, y
    // los netos de los tres sumados como centavos sin redondear, 1748,3300000000004.
    expect(slipTotals([N2, N1, J])).toEqual({
      gross: 1518.3,
      income_total: 1891.81,
      deduction_total: 143.48,
      net: 1748.33,
      employer_cost: 1898.53,
    });
    expect(slipTotals([])).toEqual({
      gross: 0,
      income_total: 0,
      deduction_total: 0,
      net: 0,
      employer_cost: 0,
    });
  });

  it("total de ingresos − descuentos da el neto; ganado − descuentos no (es la base del IR)", () => {
    expect(cents(N2.gross - N2.deduction_total)).toBe(43645);
    expect(cents(N2.gross - N2.deduction_total)).not.toBe(cents(N2.net));
    const t = slipTotals([N2, N1, J]);
    expect(cents(t.income_total) - cents(t.deduction_total)).toBe(cents(t.net));
    expect(cents(t.gross) - cents(t.deduction_total)).not.toBe(cents(t.net));
  });

  it("las columnas de dinero van en el orden del rol general, con el total de ingresos entre lo ganado y los descuentos", () => {
    expect(PAYROLL_TABLE_TOTALS).toEqual([
      "gross",
      "income_total",
      "deduction_total",
      "net",
      "employer_cost",
    ]);
    const inCsv = PAYROLL_TABLE_TOTALS.map((k) =>
      (PAYROLL_CSV_COLUMNS as readonly string[]).indexOf(k)
    );
    expect(inCsv.every((i) => i >= 0)).toBe(true);
    expect([...inCsv].sort((a, b) => a - b)).toEqual(inCsv);
  });

  it("la tabla muestra la columna, la suma con slipTotals y no fija el ancho de la fila abierta", () => {
    const table = source("components/admin/rrhh/PayrollSlipsTable.tsx");
    const headers = ['t("gross")', 't("income_total")', 't("deductions")', 't("net")'];
    const at = headers.map((h) => table.indexOf(h));
    expect(at.every((i) => i >= 0)).toBe(true);
    expect([...at].sort((a, b) => a - b)).toEqual(at);
    expect(table).toContain("money(s.income_total)");
    expect(table).toContain("slipTotals(");
    expect(table).toContain("PAYROLL_TABLE_TOTALS.length");
    expect(table).not.toContain("colSpan={6}");
  });

  it("la cifra viene de la base: payroll_slip_json lleva el rol entero (income_total) y la cantidad de cada rubro", () => {
    const fn = latestFunctionBody("payroll_slip_json");
    expect(fn).toContain("to_jsonb(s)");
    expect(fn).toContain("'quantity', l.quantity");
  });
});

describe("F-301: las horas de cada rubro en el rol impreso", () => {
  it("lineHours da las horas de los cuatro rubros de horas", () => {
    expect(lineHours({ concept: "supplementary", quantity: 10 })).toBe(10);
    expect(lineHours({ concept: "night_surcharge", quantity: 20 })).toBe(20);
    expect(lineHours({ concept: "extraordinary", quantity: 8 })).toBe(8);
    expect(lineHours({ concept: "late_supplementary", quantity: 2.5 })).toBe(2.5);
  });

  it("no da horas a lo que lleva días ni a lo que no trae cantidad", () => {
    // El sueldo y las vacaciones gozadas guardan días, no horas.
    expect(lineHours({ concept: "salary", quantity: 30 })).toBeNull();
    expect(lineHours({ concept: "vacation_taken", quantity: 15 })).toBeNull();
    expect(lineHours({ concept: "bonus", quantity: null })).toBeNull();
    expect(lineHours({ concept: "supplementary", quantity: null })).toBeNull();
  });

  it("los rubros de horas son los del bucle de payroll_calculate_slip (night se guarda como night_surcharge)", () => {
    expect([...HOUR_CONCEPTS].sort()).toEqual(
      ["extraordinary", "late_supplementary", "night_surcharge", "supplementary"].sort()
    );
    const fn = latestFunctionBody("payroll_calculate_slip");
    expect(fn).toContain(
      "array['supplementary', 'late_supplementary', 'extraordinary', 'night']"
    );
    expect(fn).toContain("case v_k when 'night' then 'night_surcharge' else v_k end");
    expect(fn).toContain("'quantity', round(v_qty, 2)");
  });

  it("el rol impreso muestra las horas con su texto de messages", () => {
    const sheet = source("components/admin/rrhh/PayslipSheet.tsx");
    expect(sheet).toContain("lineHours(");
    expect(sheet).toContain('t("hours"');
    expect(es.admin.hr.payroll.hours).toBe("{n} h");
    expect(en.admin.hr.payroll.hours).toBe("{n} h");
  });
});
