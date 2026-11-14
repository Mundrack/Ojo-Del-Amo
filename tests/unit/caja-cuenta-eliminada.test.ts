import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { personText } from "@/lib/cash-pure";

/**
 * Caja: la persona de una cuenta que ya no existe (revisión visual del
 * 3-nov, lote 4; migración 20261103126000). La base ya no escribe «—»:
 * manda la persona en null y si la cuenta se borró, y el panel lo dice en
 * su idioma. Lo que hace la base lo prueba
 * scripts/sql/verificar-caja-cuenta-eliminada.sql.
 */
const LABELS = { deleted: "Cuenta eliminada", none: "Sin persona registrada" };

describe("personText", () => {
  it("el nombre o el correo, tal cual", () => {
    expect(personText({ person: "Ana" }, LABELS)).toBe("Ana");
    expect(personText({ person: "ana@ejemplo.com", person_deleted: false }, LABELS)).toBe(
      "ana@ejemplo.com"
    );
  });

  it("sin perfil: «Cuenta eliminada» (la columna de la persona es obligatoria)", () => {
    expect(personText({ person: null }, LABELS)).toBe("Cuenta eliminada");
    expect(personText({ person: null, person_deleted: true }, LABELS)).toBe(
      "Cuenta eliminada"
    );
  });

  it("sin persona en la fila (una devolución sin quien la pidió): lo dice", () => {
    expect(personText({ person: null, person_deleted: false }, LABELS)).toBe(
      "Sin persona registrada"
    );
  });
});

describe("las tres pantallas de Caja usan el ayudante, no un texto fijo", () => {
  for (const file of [
    "components/admin/cash/SessionsPanel.tsx",
    "components/admin/cash/CashAlertsPanel.tsx",
    "components/admin/cash/CashVoidsPanel.tsx",
  ])
    it(file, () => {
      const src = readFileSync(file, "utf8");
      expect(src).toContain("personText(");
      expect(src).not.toMatch(/opened_by \?\? ""/);
    });

  it("la base ya no escribe «—» en el reporte", () => {
    const sql = readFileSync(
      "supabase/migrations/20261103126000_caja_cuenta_eliminada.sql",
      "utf8"
    );
    expect(sql).not.toMatch(/pr\.email, '—'\)/);
    expect(sql.match(/'person_deleted'/g)).toHaveLength(3);
  });
});
