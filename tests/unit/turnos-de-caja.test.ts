import { readFileSync, readdirSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import {
  TEMPORARY_PERMISSIONS,
  localInputValue,
  okData,
  signedAmount,
  sortSessions,
  type CashSessionRow,
} from "@/lib/cash-pure";

const migration = (suffix: string) => {
  const dir = join(process.cwd(), "supabase/migrations");
  const file = readdirSync(dir).find((f) => f.endsWith(suffix));
  return readFileSync(join(dir, file ?? ""), "utf8");
};
const G05 = migration("_g05_turnos_de_caja.sql");
const G03 = migration("_g03_roles_y_permisos.sql");

/** El cuerpo de una función de la migración, hasta su `end $$;`. */
function body(sql: string, name: string): string {
  const start = sql.indexOf(`create or replace function public.${name}(`);
  return sql.slice(start, sql.indexOf("end $$;", start));
}

describe("Turnos de caja (G05)", () => {
  it("las entradas suman y el resto resta", () => {
    expect(signedAmount({ kind: "in", amount: 10 })).toBe(10);
    expect(signedAmount({ kind: "out", amount: 10 })).toBe(-10);
    expect(signedAmount({ kind: "withdrawal", amount: 3 })).toBe(-3);
    expect(signedAmount({ kind: "refund", amount: 2 })).toBe(-2);
  });

  it("los turnos por revisar van primero; después, los más recientes", () => {
    const row = (id: string, opened: string, needs: boolean, reviewed: string | null) =>
      ({
        id,
        opened_at: opened,
        needs_review: needs,
        reviewed_at: reviewed,
      }) as CashSessionRow;
    const sorted = sortSessions([
      row("a", "2026-10-10T10:00:00Z", false, null),
      row("b", "2026-10-11T10:00:00Z", true, "2026-10-11T12:00:00Z"),
      row("c", "2026-10-09T10:00:00Z", true, null),
    ]).map((r) => r.id);
    expect(sorted).toEqual(["c", "b", "a"]);
  });

  it("una respuesta que no es ok queda como fallo", () => {
    expect(okData(null)).toBeNull();
    expect(okData({ ok: false, error: "forbidden" })).toBeNull();
    expect(okData<{ n: number }>({ ok: true, n: 1 })?.n).toBe(1);
  });

  it("el valor del campo de fecha y hora", () => {
    expect(localInputValue(new Date(2026, 9, 12, 8, 5))).toBe("2026-10-12T08:05");
  });

  it("los permisos temporales de la pantalla son los que acepta la base", () => {
    const check = G03.match(/check \(permission_key in \(([^)]+)\)\)/)?.[1] ?? "";
    const inDb = [...check.matchAll(/'([a-z_.]+)'/g)].map((m) => m[1]).sort();
    expect([...TEMPORARY_PERMISSIONS].sort()).toEqual(inDb);
  });
});

describe("La base de los turnos (G05)", () => {
  it("el esperado es interno y la pantalla del cajero no lo trae", () => {
    expect(G05).toMatch(
      /revoke all on function public\.cash_expected\(uuid\) from public, anon, authenticated;/
    );
    expect(body(G05, "my_cash_context")).not.toMatch(/expected/);
  });

  it("una sola sesión abierta por caja y por persona", () => {
    expect(G05).toMatch(
      /cash_sessions_one_open_per_register[\s\S]+where status = 'open'/
    );
    expect(G05).toMatch(/cash_sessions_one_open_per_person[\s\S]+where status = 'open'/);
  });

  it("el cobro en efectivo del personal pide su turno abierto", () => {
    expect(body(G05, "create_order")).toContain("cash_session_required");
    expect(body(G05, "orders_cash_session")).toContain("antes de cobrar en efectivo");
  });

  it("los faltantes no se descuentan del sueldo: no hay nada que toque la nómina", () => {
    expect(G05).not.toMatch(/payroll|salary|sueldo\s*=/i);
  });
});
