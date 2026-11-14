import { describe, expect, it } from "vitest";
import es from "@/messages/es.json";
import en from "@/messages/en.json";
import type { AuditRow } from "@/lib/audit-pure";
import {
  auditInvoiceTarget,
  auditTargetKey,
  foldDeletionPhotos,
  lookupIds,
  lookupKey,
} from "@/lib/audit-target-pure";

/**
 * D110 (revisión visual del 3-nov, hallazgos 0 y 1): la columna «Sobre qué»
 * de Gerencia → Bitácora nombra el objetivo (un módulo, una corrida, una
 * factura, una sucursal) y un rol borrado sale una vez, no dos.
 */
const AT = "2026-11-03T17:42:10.123+00:00";
const ROLE = "9b8e1f73-c5a3-4d6d-aee6-f91c18ac89db";

function row(over: Partial<AuditRow>): AuditRow {
  return {
    id: 1,
    created_at: AT,
    actor: null,
    actor_email: null,
    action: "config.setting_changed",
    target_type: null,
    target_id: null,
    detail: {},
    ...over,
  };
}

describe("La foto de lo borrado se junta con la fila de su función", () => {
  const fn = row({
    id: 11,
    action: "staff.role_deleted",
    target_type: "role",
    target_id: ROLE,
  });
  const photo = row({
    id: 10,
    action: "roles.deleted",
    target_type: "roles",
    target_id: ROLE,
    detail: { row: { id: ROLE, name: "Cocina temporal" }, deleted_row: 7 },
  });

  it("un rol borrado sale una vez, con el nombre de su foto", () => {
    expect(foldDeletionPhotos([fn, photo])).toEqual([
      { ...fn, detail: { name: "Cocina temporal" } },
    ]);
  });

  it("una foto sin pareja en la página, u otra hora u otro id, se queda", () => {
    expect(foldDeletionPhotos([photo])).toEqual([photo]);
    const later = { ...fn, created_at: "2026-11-03T17:42:11+00:00" };
    expect(foldDeletionPhotos([later, photo])).toEqual([later, photo]);
    const other = { ...fn, target_id: "00000000-0000-4000-8000-000000000000" };
    expect(foldDeletionPhotos([other, photo])).toEqual([other, photo]);
  });

  it("si la función ya guardó el nombre, se queda con el suyo", () => {
    const named = { ...fn, detail: { name: "Caja 2", branch: "Matriz" } };
    expect(foldDeletionPhotos([named, photo])).toEqual([named]);
  });

  it("una fila de la función que termina en .deleted no es una foto (payroll.deleted)", () => {
    const run = row({
      id: 21,
      action: "payroll.deleted",
      target_type: "payroll_run",
      target_id: ROLE,
      detail: { period: "2026-10-01" },
    });
    const runPhoto = row({
      id: 20,
      action: "payroll_runs.deleted",
      target_type: "payroll_runs",
      target_id: ROLE,
      detail: { deleted_row: 3 },
    });
    expect(foldDeletionPhotos([run, runPhoto])).toEqual([run]);
  });
});

describe("Los objetivos con nombre (módulos, corridas, cuentas del sistema)", () => {
  it("cada uno con su clave del panel, que existe en es y en", () => {
    const cases = [
      [{ target_type: "module", target_id: "module_contabilidad" }, "Contabilidad"],
      [{ target_type: "retention_run", target_id: "596" }, "Corrida n.º {id}"],
      [{ target_type: "ledger_role", target_id: "cash_on_hand" }, "Caja"],
    ] as const;
    for (const [target, text] of cases) {
      const key = auditTargetKey(target);
      expect(key, target.target_type).not.toBeNull();
      const path = `admin.${key?.key}`.split(".");
      const pick = (m: unknown) =>
        path.reduce<unknown>((n, k) => (n as Record<string, unknown>)?.[k], m);
      expect(pick(es)).toBe(text);
      expect(typeof pick(en)).toBe("string");
    }
    expect(
      auditTargetKey({ target_type: "retention_run", target_id: "596" })?.values
    ).toEqual({
      id: "596",
    });
    expect(auditTargetKey({ target_type: "retention_run", target_id: "x" })).toBeNull();
    expect(
      auditTargetKey({ target_type: "app_setting", target_id: "mkt_k_min" })
    ).toBeNull();
    expect(auditTargetKey({ target_type: "module", target_id: null })).toBeNull();
  });
});

describe("Las facturas con su número", () => {
  it("el número del detalle o el de su foto de borrada; nada si no es una factura", () => {
    expect(
      auditInvoiceTarget({
        target_type: "electronic_invoice",
        detail: { number: "001-002-000001203" },
      })
    ).toBe("001-002-000001203");
    expect(
      auditInvoiceTarget({
        target_type: "electronic_invoices",
        detail: {
          row: { establishment_code: "001", emission_point_code: "002", sequential: 77 },
        },
      })
    ).toBe("001-002-000000077");
    expect(
      auditInvoiceTarget({ target_type: "electronic_invoice", detail: {} })
    ).toBeNull();
    expect(
      auditInvoiceTarget({ target_type: "order", detail: { number: "5" } })
    ).toBeNull();
  });

  it("se buscan solo las facturas sin número y las sucursales sin nombre", () => {
    const rows = [
      row({
        id: 1,
        target_type: "electronic_invoice",
        target_id: "a",
        detail: { environment: 1 },
      }),
      row({
        id: 2,
        target_type: "electronic_invoice",
        target_id: "b",
        detail: { number: "001-001-000000001" },
      }),
      row({ id: 3, target_type: "branch", target_id: "c", detail: { region: "sierra" } }),
      row({ id: 4, target_type: "branch", target_id: "d", detail: { name: "Matriz" } }),
      row({
        id: 5,
        target_type: "electronic_invoice",
        target_id: "a",
        detail: { status: "devuelta" },
      }),
    ];
    expect(lookupIds(rows)).toEqual({ electronic_invoice: ["a"], branch: ["c"] });
    expect(lookupKey("branch", "c")).toBe("branch:c");
  });
});
