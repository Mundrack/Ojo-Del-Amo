import { describe, expect, it } from "vitest";
import es from "@/messages/es.json";
import { latestFunctionBody } from "./migraciones";
import type { PayrollLine } from "@/lib/payroll-pure";
import {
  buildPayrollCsv,
  PAYROLL_CSV_COLUMNS,
  PAYROLL_CSV_REASON_MAX,
  PAYROLL_CSV_REASON_MIN,
  payrollCsvFileName,
  type PayrollCsvColumn,
  type PayrollCsvLabels,
  type PayrollCsvSlip,
} from "@/lib/payroll-csv-pure";

/**
 * El rol general para el contador (D54; F-298, N8): las columnas de
 * `excel-del-contador.md` §10.3, los cuatro controles de cada fila, los
 * totales (y uno por RUC), la coma decimal y las celdas a salvo de fórmulas
 * (S17). Los roles son los que devolvió `payroll_run_export` en los ensayos
 * con personas «PRUEBA» (los mismos de `verificar-rol-general.sql`): el SBU
 * de agosto (N-2), el mesero de diciembre (N-1), el D13 acumulado que se
 * paga en noviembre y uno con bono, anticipo y décimos anteriores.
 * D68 (F-278, F-279; docs/09): 55 columnas (la liquidación de cada décimo y
 * las vacaciones gozadas); el rol de noviembre trae su liquidación (ensayo
 * del 30-oct con la migración 20261029270000), el control del costo resta
 * lo gozado, y suman quince días de vacaciones (J, marzo) y quien pasó a
 * mensual con −0,02 de liquidación (E, noviembre).
 */

/** El orden de las columnas de §10.3, escrito aparte del módulo. */
const ORDER = [
  "ruc",
  "branch",
  "status",
  "last_names",
  "first_names",
  "id_type",
  "id_number",
  "position",
  "hired_on",
  "terminated_on",
  "contract_type",
  "hours_per_week",
  "base_salary",
  "paid_days",
  "salary",
  "temporary_surcharge",
  "supplementary_hours",
  "supplementary",
  "late_supplementary_hours",
  "late_supplementary",
  "extraordinary_hours",
  "extraordinary",
  "night_hours",
  "night_surcharge",
  "bonus",
  "gross",
  "d13_monthly",
  "d13_accumulated",
  "d14_monthly",
  "d14_accumulated",
  "reserve_fund_monthly",
  "decimos_prior",
  "income_total",
  "iess_personal",
  "taxable",
  "income_tax",
  "advance",
  "discount",
  "fine",
  "shortfall",
  "deduction_total",
  "net",
  "iess_employer",
  "iece",
  "secap",
  "d13_provision",
  "d13_settlement",
  "d14_provision",
  "d14_settlement",
  "reserve_fund_iess",
  "vacation_provision",
  "vacation_taken",
  "d13_month_cost",
  "d14_month_cost",
  "employer_cost",
];

const csvText = es.admin.hr.payroll.csv;
const LABELS: PayrollCsvLabels = {
  columns: csvText.columns,
  status: es.admin.hr.payroll.status.reviewed,
  contract: es.admin.hr.form.contract,
  idType: { cedula: es.admin.hr.form.cedula, pasaporte: es.admin.hr.form.passport },
  total: csvText.total,
  totalByRuc: csvText.total_by_ruc,
};

/** Un rubro: [concepto, lado, valor, cantidad]. */
type L = [string, PayrollLine["side"], number, number?];

function slip(
  key: string,
  data: {
    last: string;
    hired: string;
    base: number;
    gross: number;
    taxable: number;
    incomeTotal: number;
    deductionTotal: number;
    net: number;
    cost: number;
    /** D13, D14, fondos y vacaciones gozadas (D68) del mes, de month_costs. */
    costs: [number, number, number, number];
    lines: L[];
    ruc?: string;
  }
): PayrollCsvSlip {
  return {
    id: `slip-${key}`,
    run_id: "run",
    employee_id: `emp-${key}`,
    snapshot: {
      first_names: "PRUEBA",
      last_names: data.last,
      id_type: "cedula",
      id_number: `99222001${key}`,
      hired_on: data.hired,
      terminated_on: null,
      base_salary: data.base,
      hours_per_week: 40,
      contract_type: "indefinido",
      labor_scope: "EC-sierra",
      position: null,
      branch: "Matriz PRUEBA",
      employer: "PRUEBA S.A.",
      ruc: data.ruc ?? "PRUEBA-RUC-1",
      legal_entity_id: "le",
    },
    paid_days: 30,
    gross: data.gross,
    taxable: data.taxable,
    income_tax: 0,
    income_total: data.incomeTotal,
    deduction_total: data.deductionTotal,
    net: data.net,
    employer_cost: data.cost,
    warnings: [],
    blockers: [],
    lines: data.lines.map(([concept, side, amount, quantity]) => ({
      concept,
      side,
      amount,
      quantity: quantity ?? null,
      formula: "PRUEBA",
    })),
    month_costs: {
      d13: data.costs[0],
      d14: data.costs[1],
      reserve_fund: data.costs[2],
      vacation_taken: data.costs[3],
    },
  };
}

/** N-2: el SBU en agosto, con los décimos y los fondos en el rol. */
const N2 = slip("01", {
  last: "PRUEBA A mensual",
  hired: "2024-01-01",
  base: 482,
  gross: 482,
  taxable: 436.45,
  incomeTotal: 602.49,
  deductionTotal: 45.55,
  net: 556.94,
  cost: 681.13,
  costs: [40.17, 40.17, 40.15, 0],
  lines: [
    ["salary", "income", 482, 30],
    ["iess_personal", "deduction", 45.55],
    ["d13_monthly", "income", 40.17],
    ["d14_monthly", "income", 40.17],
    ["reserve_fund_monthly", "income", 40.15],
    ["iess_employer", "employer", 53.74],
    ["iece", "employer", 2.41],
    ["secap", "employer", 2.41],
    ["vacation_provision", "employer", 20.08],
  ],
});
/**
 * El D13 acumulado se paga en noviembre: el rol no trae su provisión sino su
 * liquidación (D68): 441,83 pagados − 10 × 40,17 provisionados = 40,13.
 */
const ACC = slip("03", {
  last: "PRUEBA C acumulado nuevo",
  hired: "2026-01-01",
  base: 482,
  gross: 482,
  taxable: 436.45,
  incomeTotal: 923.83,
  deductionTotal: 45.55,
  net: 878.28,
  cost: 640.94,
  costs: [40.13, 40.17, 0, 0],
  lines: [
    ["salary", "income", 482, 30],
    ["iess_personal", "deduction", 45.55],
    ["d13_accumulated", "income", 441.83],
    ["d13_settlement", "employer", 40.13],
    ["d14_provision", "employer", 40.17],
    ["iess_employer", "employer", 53.74],
    ["iece", "employer", 2.41],
    ["secap", "employer", 2.41],
    ["vacation_provision", "employer", 20.08],
  ],
});
/** N-1: el mesero de diciembre, con sus horas. */
const N1 = slip("04", {
  last: "PRUEBA D mesero",
  hired: "2024-10-01",
  base: 482,
  gross: 554.3,
  taxable: 501.92,
  incomeTotal: 686.83,
  deductionTotal: 52.38,
  net: 634.45,
  cost: 777.27,
  costs: [46.19, 40.17, 46.17, 0],
  lines: [
    ["salary", "income", 482, 30],
    ["supplementary", "income", 30.13, 10],
    ["extraordinary", "income", 32.13, 8],
    ["night_surcharge", "income", 10.04, 20],
    ["iess_personal", "deduction", 52.38],
    ["d13_monthly", "income", 46.19],
    ["d14_monthly", "income", 40.17],
    ["reserve_fund_monthly", "income", 46.17],
    ["iess_employer", "employer", 61.8],
    ["iece", "employer", 2.77],
    ["secap", "employer", 2.77],
    ["vacation_provision", "employer", 23.1],
  ],
});
/** Con bono, anticipo y décimos de meses anteriores (agosto, 600). */
const ADJ = slip("07", {
  last: "PRUEBA G ajustes",
  hired: "2024-01-01",
  base: 600,
  gross: 650,
  taxable: 588.57,
  incomeTotal: 828.49,
  deductionTotal: 81.43,
  net: 747.06,
  cost: 904.55,
  costs: [54.17, 40.17, 54.15, 0],
  lines: [
    ["salary", "income", 600, 30],
    ["bonus", "income", 50],
    ["iess_personal", "deduction", 61.43],
    ["d13_monthly", "income", 54.17],
    ["d14_monthly", "income", 40.17],
    ["reserve_fund_monthly", "income", 54.15],
    ["advance", "deduction", 20],
    ["decimos_prior", "income", 30],
    ["iess_employer", "employer", 72.48],
    ["iece", "employer", 3.25],
    ["secap", "employer", 3.25],
    ["vacation_provision", "employer", 27.08],
  ],
});

/** D68: J, quince días de vacaciones en marzo: 241,00 salen de la provisión. */
const VAC = slip("10", {
  last: "PRUEBA J vacaciones",
  hired: "2024-01-01",
  base: 482,
  gross: 482,
  taxable: 436.45,
  incomeTotal: 602.49,
  deductionTotal: 45.55,
  net: 556.94,
  cost: 440.13,
  costs: [40.17, 40.17, 40.15, 241],
  lines: [
    ["salary", "income", 482, 30],
    ["iess_personal", "deduction", 45.55],
    ["d13_monthly", "income", 40.17],
    ["d14_monthly", "income", 40.17],
    ["reserve_fund_monthly", "income", 40.15],
    ["iess_employer", "employer", 53.74],
    ["iece", "employer", 2.41],
    ["secap", "employer", 2.41],
    ["vacation_provision", "employer", 20.08],
    ["vacation_taken", "employer", 241, 15],
  ],
});
/**
 * D68: E pasó a mensual en julio; en noviembre cobra lo acumulado de enero a
 * junio (241,00) y su liquidación es −0,02 (lo provisionado fue 6 × 40,17).
 */
const MONTHLY = slip("05", {
  last: "PRUEBA E pasa a mensual",
  hired: "2024-01-01",
  base: 482,
  gross: 482,
  taxable: 436.45,
  incomeTotal: 803.32,
  deductionTotal: 45.55,
  net: 757.77,
  cost: 681.11,
  costs: [40.15, 40.17, 40.15, 0],
  lines: [
    ["salary", "income", 482, 30],
    ["iess_personal", "deduction", 45.55],
    ["d13_monthly", "income", 40.17],
    ["d13_accumulated", "income", 241],
    ["d13_settlement", "employer", -0.02],
    ["d14_provision", "employer", 40.17],
    ["reserve_fund_monthly", "income", 40.15],
    ["iess_employer", "employer", 53.74],
    ["iece", "employer", 2.41],
    ["secap", "employer", 2.41],
    ["vacation_provision", "employer", 20.08],
  ],
});

/** Lee el CSV («;», comillas dobles) en filas de celdas. */
function parse(text: string): string[][] {
  const rows: string[][] = [];
  let row: string[] = [];
  let cell = "";
  let quoted = false;
  for (let i = 0; i < text.length; i++) {
    const ch = text[i];
    if (quoted) {
      if (ch === '"' && text[i + 1] === '"') {
        cell += '"';
        i++;
      } else if (ch === '"') quoted = false;
      else cell += ch;
    } else if (ch === '"') quoted = true;
    else if (ch === ";") {
      row.push(cell);
      cell = "";
    } else if (ch === "\n") {
      row.push(cell);
      rows.push(row);
      row = [];
      cell = "";
    } else cell += ch;
  }
  row.push(cell);
  rows.push(row);
  return rows;
}

/** Las filas como objetos por columna. */
function table(slips: PayrollCsvSlip[]): Record<PayrollCsvColumn, string>[] {
  const [, ...rows] = parse(buildPayrollCsv(slips, LABELS));
  return rows.map(
    (cells) =>
      Object.fromEntries(ORDER.map((k, i) => [k, cells[i]])) as Record<
        PayrollCsvColumn,
        string
      >
  );
}

const num = (cell: string) => Number(cell.replace(",", "."));
const total = (row: Record<PayrollCsvColumn, string>, keys: PayrollCsvColumn[]) =>
  Math.round(keys.reduce((acc, k) => acc + num(row[k]) * 100, 0)) / 100;

const INCOME: PayrollCsvColumn[] = [
  "salary",
  "temporary_surcharge",
  "supplementary",
  "late_supplementary",
  "extraordinary",
  "night_surcharge",
  "bonus",
  "d13_monthly",
  "d13_accumulated",
  "d14_monthly",
  "d14_accumulated",
  "reserve_fund_monthly",
  "decimos_prior",
];
const DEDUCTIONS: PayrollCsvColumn[] = [
  "iess_personal",
  "income_tax",
  "advance",
  "discount",
  "fine",
  "shortfall",
];
/** D68: el costo = estas columnas menos las vacaciones gozadas (salen de la provisión). */
const COST: PayrollCsvColumn[] = [
  "gross",
  "d13_month_cost",
  "d14_month_cost",
  "reserve_fund_monthly",
  "reserve_fund_iess",
  "iess_employer",
  "iece",
  "secap",
  "vacation_provision",
];

describe("el rol general CSV (D54)", () => {
  it("tiene las 55 columnas de §10.3 (D68), en orden y con los textos de es.json", () => {
    expect([...PAYROLL_CSV_COLUMNS]).toEqual(ORDER);
    expect(Object.keys(csvText.columns).sort()).toEqual([...ORDER].sort());
    const [header] = parse(buildPayrollCsv([N2], LABELS));
    expect(header).toHaveLength(55);
    expect(header).toEqual(ORDER.map((k) => csvText.columns[k as PayrollCsvColumn]));
  });

  it("N-2 (el SBU de agosto): cada cifra, con coma decimal", () => {
    const [row] = table([N2]);
    expect(row).toMatchObject({
      ruc: "PRUEBA-RUC-1",
      branch: "Matriz PRUEBA",
      status: "Revisada por RRHH",
      last_names: "PRUEBA A mensual",
      first_names: "PRUEBA",
      id_type: "Cédula",
      id_number: "9922200101",
      position: "",
      hired_on: "2024-01-01",
      terminated_on: "",
      contract_type: "Indefinido",
      hours_per_week: "40,00",
      base_salary: "482,00",
      paid_days: "30,00",
      salary: "482,00",
      gross: "482,00",
      d13_monthly: "40,17",
      d14_monthly: "40,17",
      reserve_fund_monthly: "40,15",
      income_total: "602,49",
      iess_personal: "45,55",
      taxable: "436,45",
      income_tax: "0,00",
      deduction_total: "45,55",
      net: "556,94",
      iess_employer: "53,74",
      iece: "2,41",
      secap: "2,41",
      d13_provision: "0,00",
      vacation_provision: "20,08",
      d13_month_cost: "40,17",
      d14_month_cost: "40,17",
      employer_cost: "681,13",
    });
  });

  it("N-1 (el mesero de diciembre): las horas y su valor", () => {
    const [row] = table([N1]);
    expect(row).toMatchObject({
      supplementary_hours: "10,00",
      supplementary: "30,13",
      late_supplementary_hours: "0,00",
      late_supplementary: "0,00",
      extraordinary_hours: "8,00",
      extraordinary: "32,13",
      night_hours: "20,00",
      night_surcharge: "10,04",
      gross: "554,30",
      d13_monthly: "46,19",
      reserve_fund_monthly: "46,17",
      income_total: "686,83",
      taxable: "501,92",
      net: "634,45",
      iess_employer: "61,80",
      vacation_provision: "23,10",
      d13_month_cost: "46,19",
      employer_cost: "777,27",
    });
  });

  it("F-298 y D68: el mes del pago del D13 acumulado trae lo pagado, su liquidación y el gasto del mes de la base", () => {
    const [row] = table([ACC]);
    expect(row).toMatchObject({
      d13_monthly: "0,00",
      d13_accumulated: "441,83",
      d13_provision: "0,00",
      d13_settlement: "40,13",
      d14_provision: "40,17",
      d14_settlement: "0,00",
      reserve_fund_iess: "0,00",
      vacation_taken: "0,00",
      income_total: "923,83",
      net: "878,28",
      d13_month_cost: "40,13",
      d14_month_cost: "40,17",
      employer_cost: "640,94",
    });
  });

  it("D68: las vacaciones gozadas van en su columna y no son costo del mes", () => {
    const [row] = table([VAC]);
    expect(row).toMatchObject({
      salary: "482,00",
      vacation_provision: "20,08",
      vacation_taken: "241,00",
      employer_cost: "440,13",
    });
    // Sin restarlas, la suma de las demás piezas da 681,13 y no el costo.
    expect(total(row, COST)).toBe(681.13);
  });

  it("D68: una liquidación negativa (quien pasó a mensual) sale con su signo", () => {
    const [row] = table([MONTHLY]);
    expect(row).toMatchObject({
      d13_monthly: "40,17",
      d13_accumulated: "241,00",
      d13_settlement: "-0,02",
      d13_month_cost: "40,15",
      employer_cost: "681,11",
    });
  });

  it("cada fila cumple los cuatro controles (ingresos, descuentos, neto y costo)", () => {
    for (const row of table([N2, ACC, N1, ADJ, VAC, MONTHLY]).slice(0, 6)) {
      expect(total(row, INCOME), row.last_names).toBe(num(row.income_total));
      expect(total(row, DEDUCTIONS), row.last_names).toBe(num(row.deduction_total));
      expect(
        num(row.income_total) - num(row.deduction_total),
        row.last_names
      ).toBeCloseTo(num(row.net), 2);
      // D68: el costo no lleva lo gozado (salió de la provisión).
      expect(
        Math.round((total(row, COST) - num(row.vacation_taken)) * 100) / 100,
        row.last_names
      ).toBe(num(row.employer_cost));
    }
  });

  it("la fila TOTAL suma los montos y las horas; los datos de la ficha quedan vacíos", () => {
    const rows = table([N2, N1, ADJ]);
    expect(rows).toHaveLength(4);
    expect(rows[3]).toMatchObject({
      ruc: "",
      status: "Revisada por RRHH",
      last_names: "TOTAL",
      first_names: "",
      id_number: "",
      hours_per_week: "",
      base_salary: "",
      paid_days: "",
      supplementary_hours: "10,00",
      bonus: "50,00",
      gross: "1686,30",
      decimos_prior: "30,00",
      income_total: "2117,81",
      advance: "20,00",
      net: "1938,45",
      d13_month_cost: "140,53",
      employer_cost: "2362,95",
    });
  });

  it("con dos RUC, una fila de total por RUC (en orden) antes de la del total", () => {
    const other = { ...N1, snapshot: { ...N1.snapshot, ruc: "PRUEBA-RUC-0" } };
    const rows = table([N2, other, ADJ]);
    expect(rows.map((r) => `${r.ruc}|${r.last_names}`).slice(3)).toEqual([
      "PRUEBA-RUC-0|Total del RUC",
      "PRUEBA-RUC-1|Total del RUC",
      "|TOTAL",
    ]);
    expect(rows[3].employer_cost).toBe("777,27");
    expect(rows[4].employer_cost).toBe("1585,68");
    expect(rows[5].employer_cost).toBe("2362,95");
  });

  it("los montos van con coma decimal, sin punto", () => {
    const amounts = ORDER.slice(ORDER.indexOf("hours_per_week")) as PayrollCsvColumn[];
    // D68: la liquidación de un décimo puede ser negativa (−0,02): con su signo.
    for (const row of table([N2, ACC, N1, ADJ, VAC, MONTHLY]).slice(0, 6))
      for (const k of amounts) expect(row[k], k).toMatch(/^-?\d+,\d{2}$/);
  });

  it("un texto que empieza como fórmula sale con «'» y uno con «;» va entre comillas (S17)", () => {
    const risky = {
      ...N2,
      snapshot: {
        ...N2.snapshot,
        first_names: '=HYPERLINK("http://x")',
        last_names: "PRUEBA; con punto y coma",
      },
    };
    const text = buildPayrollCsv([risky], LABELS);
    expect(text).toContain('"PRUEBA; con punto y coma"');
    expect(text).not.toContain(";=HYPERLINK");
    const [row] = table([risky]);
    expect(row.first_names).toBe('\'=HYPERLINK("http://x")');
    expect(row.last_names).toBe("PRUEBA; con punto y coma");
  });

  it("un contrato o un documento sin texto sale con su código", () => {
    const odd = {
      ...N2,
      snapshot: { ...N2.snapshot, contract_type: "otro", id_type: "otro_doc" },
    };
    const [row] = table([odd]);
    expect(row.contract_type).toBe("otro");
    expect(row.id_type).toBe("otro_doc");
  });

  it("el motivo que pide el panel es el que valida payroll_run_export", () => {
    const fn = latestFunctionBody("payroll_run_export");
    expect(fn).toContain(`c_reason_min constant int := ${PAYROLL_CSV_REASON_MIN};`);
    expect(fn).toContain(`c_reason_max constant int := ${PAYROLL_CSV_REASON_MAX};`);
  });

  it("el archivo se llama con el mes y el estado", () => {
    expect(payrollCsvFileName(csvText.file_prefix, "2026-08-01", "revisada")).toBe(
      "rol-general-2026-08-revisada.csv"
    );
    expect(csvText.file_status).toEqual({
      draft: "borrador",
      reviewed: "revisada",
      approved: "aprobada",
      closed: "cerrada",
    });
  });
});
