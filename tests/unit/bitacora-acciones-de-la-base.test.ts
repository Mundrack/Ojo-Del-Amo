import { describe, expect, it } from "vitest";
import es from "@/messages/es.json";
import en from "@/messages/en.json";
import { AUDIT_ACTIONS } from "@/lib/audit-actions-pure";
import { AUDIT_GROUPS } from "@/lib/audit-pure";
import { auditActionsInMigrations } from "./acciones-de-la-bitacora";

/**
 * D110 (revisión visual del 3-nov, hallazgo 0): toda acción que la base
 * escribe en la bitácora tiene su texto. Gerencia → Bitácora pintaba el
 * código («hr.branch_region_set», «roles.deleted»…) de 76 acciones que la
 * lista del panel no conocía (2 013 filas de la base del dueño); nada
 * obligaba a sumarlas, porque bitacora.test.ts solo mira la lista → el texto.
 * Esta prueba lee las migraciones y falla si aparece una acción sin texto.
 */
const { actions, unreadable } = auditActionsInMigrations();
const known = new Set<string>(AUDIT_ACTIONS);

/** El texto de una acción en un idioma, siguiendo sus puntos (las de tres niveles, anidadas). */
function text(messages: unknown, action: string): unknown {
  const audit = (messages as { admin: { management: { audit: { actions: unknown } } } })
    .admin.management.audit.actions;
  return action
    .split(".")
    .reduce<unknown>(
      (node, k) => (node as Record<string, unknown> | undefined)?.[k],
      audit
    );
}

describe("Las acciones que escriben las migraciones (D110)", () => {
  it("la lectura del SQL entiende cada forma en que se arma una acción", () => {
    // Si una migración arma la acción de otra manera, se agrega aquí su forma
    // (tests/unit/acciones-de-la-bitacora.ts) en vez de dejarla sin texto.
    expect(unreadable).toEqual([]);
  });

  it("encuentra las que no son un literal: prefijo + variable, `:=` y las fotos de lo borrado", () => {
    // advance_payroll_run ('payroll.' || v_action), staff_account_* (v_action :=)
    // y audit_row_delete (tg_table_name || '.deleted', con las tablas del disparador).
    for (const a of [
      "payroll.review",
      "hr.termination_pay",
      "payroll.filing.file",
      "staff.account_created",
      "roles.deleted",
      "journal_entries.deleted",
      "menu_categories.deleted",
    ]) {
      expect(actions.has(a), a).toBe(true);
    }
  });

  it("cada acción de la base está en la lista del panel, con su grupo", () => {
    const missing = [...actions.keys()].filter((a) => !known.has(a));
    expect(missing).toEqual([]);
    for (const a of actions.keys()) {
      expect(AUDIT_GROUPS as readonly string[], a).toContain(a.split(".")[0]);
    }
  });

  it("cada acción de la base tiene su texto en español y en inglés", () => {
    for (const a of actions.keys()) {
      expect(typeof text(es, a), `es: ${a}`).toBe("string");
      expect(typeof text(en, a), `en: ${a}`).toBe("string");
    }
  });

  it("la lista del panel no guarda acciones que ninguna migración escribe", () => {
    expect(AUDIT_ACTIONS.filter((a) => !actions.has(a))).toEqual([]);
  });
});
