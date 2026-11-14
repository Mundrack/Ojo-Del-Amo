import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import {
  groupByDueMonth,
  provisionalDate,
  regimeIn,
  urgencyOf,
  type ComplianceEntity,
  type Obligation,
} from "@/lib/compliance-pure";
import {
  KIND_LABELS,
  longDate,
  reminderText,
  type ReminderItem,
} from "@/supabase/functions/compliance-reminders/text";

const MIGRATION =
  "supabase/migrations/20261013080000_g14a_calendario_y_declaraciones.sql";
/**
 * Las migraciones que llenan el catálogo de obligaciones. Cambió con D67
 * (docs/09, F-296): la compensación del salario digno entró al catálogo con
 * 20261029258000, así que el catálogo ya no es solo el de G14a. Y con D115
 * (docs/09): el formulario 107 de quien sale entró con 20261104105000.
 */
const CATALOG_MIGRATIONS = [
  MIGRATION,
  "supabase/migrations/20261029258000_plazo_salario_digno_en_el_calendario.sql",
  "supabase/migrations/20261104105000_formulario_107_de_salida.sql",
];

/** Una obligación de prueba con lo mínimo que piden los ayudantes. */
function obligation(over: Partial<Obligation>): Obligation {
  return {
    id: "o1",
    kind: "iess_contributions",
    authority: "iess",
    receipt_required: true,
    has_filing: true,
    legal_basis: "LSS art. 73",
    legal_entity_id: "e1",
    legal_name: "El Ojo del Amo",
    region: null,
    employee_id: null,
    employee_name: null,
    period_start: "2026-10-01",
    period_end: "2026-10-31",
    opens_on: null,
    nominal_due_on: "2026-11-15",
    due_on: "2026-11-16",
    rule: {},
    status: "pending",
    done_on: null,
    reference: null,
    note: null,
    days_left: 34,
    threshold: null,
    overdue: false,
    receipt: null,
    receipts: [],
    filing: null,
    ...over,
  };
}

describe("Declaraciones (G14a): la pantalla del calendario", () => {
  it("agrupa por el mes del vencimiento, en el orden en que llegan", () => {
    const groups = groupByDueMonth([
      obligation({ id: "a", due_on: "2026-11-10" }),
      obligation({ id: "b", due_on: "2026-11-16" }),
      obligation({ id: "c", due_on: "2026-12-10" }),
    ]);
    expect(groups.map(([m, items]) => [m, items.map((o) => o.id)])).toEqual([
      ["2026-11", ["a", "b"]],
      ["2026-12", ["c"]],
    ]);
  });

  it("la urgencia sale de lo que dice la base (atrasada o dentro de un umbral)", () => {
    expect(urgencyOf(obligation({ overdue: true, days_left: -2 }))).toBe("overdue");
    expect(urgencyOf(obligation({ threshold: 3, days_left: 2 }))).toBe("soon");
    expect(urgencyOf(obligation({ threshold: null }))).toBeNull();
    // Hecha o «no aplica» ya no es urgente aunque la fecha haya pasado.
    expect(urgencyOf(obligation({ status: "done", overdue: true }))).toBeNull();
  });

  it("una fecha es provisional si el valor lo es o faltan los feriados del año", () => {
    expect(provisionalDate({ provisional: true })).toBe(true);
    expect(provisionalDate({ holidays_loaded: false })).toBe(true);
    expect(provisionalDate({ provisional: false, holidays_loaded: true })).toBe(false);
  });

  it("el 103 se rotula con el régimen del ejercicio, no con el de hoy (critic-7)", () => {
    const entity = {
      regime: "general",
      tax_years: { "2025": { regime: "rimpe_emprendedor", keeps_books: false } },
    } as unknown as ComplianceEntity;
    expect(regimeIn(entity, 2025)).toBe("rimpe_emprendedor");
    expect(regimeIn(entity, 2026)).toBe("general");
  });
});

describe("Declaraciones (G14a): el correo de recordatorio (D37)", () => {
  const items: ReminderItem[] = [
    {
      obligation_id: "1",
      kind: "iess_exit",
      legal_name: "El Ojo del Amo",
      due_on: "2026-10-14",
      days_left: 1,
      threshold: 1,
      per_person: true,
    },
    {
      obligation_id: "2",
      kind: "iess_exit",
      legal_name: "El Ojo del Amo",
      due_on: "2026-10-14",
      days_left: 1,
      threshold: 1,
      per_person: true,
    },
    {
      obligation_id: "3",
      kind: "iess_contributions",
      legal_name: "El Ojo del Amo",
      due_on: "2026-10-15",
      days_left: 2,
      threshold: 3,
      per_person: false,
    },
  ];

  it("agrupa lo que vence el mismo día y cuenta personas, sin nombres", () => {
    const { subject, text } = reminderText("El Ojo del Amo", items);
    expect(subject).toBe("Obligaciones por vencer · El Ojo del Amo");
    expect(text).toContain(
      "• Aviso de salida al IESS · 2 personas — 14 de octubre de 2026 (vence mañana) · El Ojo del Amo"
    );
    expect(text).toContain(
      "• Planilla de aportes del IESS — 15 de octubre de 2026 (vence en 2 días) · El Ojo del Amo"
    );
    expect(text).toContain("RRHH → Declaraciones");
  });

  it("escribe la fecha larga sin correr el día por la zona horaria", () => {
    expect(longDate("2026-01-01")).toBe("1 de enero de 2026");
    expect(longDate("2026-12-31")).toBe("31 de diciembre de 2026");
  });

  it("cada obligación del catálogo tiene su nombre, igual al del panel en español", () => {
    const sql = CATALOG_MIGRATIONS.map((file) => readFileSync(file, "utf8")).join("\n");
    const codes = [
      ...sql.matchAll(
        /^\s+\('([a-z0-9_]+)', '(?:sri|iess|mdt|employer)', '(?:monthly|annual|event)'/gm
      ),
    ].map((m) => m[1]);
    expect(codes.length).toBeGreaterThan(10);
    expect(Object.keys(KIND_LABELS).sort()).toEqual([...codes].sort());
    const es = JSON.parse(readFileSync("messages/es.json", "utf8"));
    for (const code of codes) {
      expect(KIND_LABELS[code]).toBe(es.admin.hr.filings.kinds[code]);
    }
  });
});
