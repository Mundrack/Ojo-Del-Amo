import { createHash } from "node:crypto";
import { describe, expect, it } from "vitest";
import {
  daysUntil,
  exportFileName,
  parseSubjects,
  requestAbilities,
  sha256Hex,
  subjectsToText,
  type AuthorityRequest,
} from "@/lib/customers-pure";

/**
 * Gerencia → Clientes (G06): lo puro de los requerimientos de autoridad.
 * La base vuelve a validar todo (authority_subjects_error, customers_guard).
 */
const base: AuthorityRequest = {
  id: "11111111-1111-4111-8111-111111111111",
  authority: "Fiscalía",
  reference: "OF-2026-001",
  legal_basis: "COIP art. 476",
  requested_on: "2026-10-01",
  due_on: null,
  scope: "Pedidos del titular",
  subjects: [{ kind: "email", value: "x@y.ec" }],
  period_from: null,
  period_to: null,
  status: "registered",
  approved_by: null,
  approved_at: null,
  decision_note: null,
  file_name: null,
  file_mime: null,
  file_size: null,
  file_sha256: null,
  file_status: "none",
  file_note: null,
  last_export_sha256: null,
  last_exported_at: null,
  last_export_found: null,
  last_export_orders: null,
  notes: null,
  created_at: "2026-10-01T12:00:00Z",
  disclosures: [],
};

describe("parseSubjects", () => {
  it("deduce la clase de cada línea y admite prefijos", () => {
    const { subjects, invalid } = parseSubjects(
      [
        "ana@correo.ec",
        "cédula: 991234567-8",
        "099 123 4567",
        "cuenta: 11111111-1111-4111-8111-111111111111",
        "",
        "9912345678",
      ].join("\n")
    );
    expect(invalid).toEqual([]);
    expect(subjects).toEqual([
      { kind: "email", value: "ana@correo.ec" },
      { kind: "cedula", value: "9912345678" },
      { kind: "phone", value: "0991234567" },
      { kind: "account", value: "11111111-1111-4111-8111-111111111111" },
      { kind: "cedula", value: "9912345678" },
    ]);
  });

  it("devuelve las líneas que no entiende sin inventar una clase", () => {
    const { subjects, invalid } = parseSubjects("Juan Pérez\ncorreo: sin-arroba\n12345");
    expect(subjects).toEqual([]);
    expect(invalid).toEqual(["Juan Pérez", "correo: sin-arroba", "12345"]);
  });

  it("subjectsToText vuelve al formulario con prefijos y parseSubjects lo lee igual", () => {
    const text = subjectsToText([
      { kind: "phone", value: "0991234567" },
      { kind: "email", value: "a@b.ec" },
    ]);
    expect(text).toBe("tel: 0991234567\ncorreo: a@b.ec");
    expect(parseSubjects(text).subjects).toEqual([
      { kind: "phone", value: "0991234567" },
      { kind: "email", value: "a@b.ec" },
    ]);
  });
});

describe("sha256Hex", () => {
  it("coincide con el vector conocido (la base usa el mismo UTF-8)", async () => {
    expect(await sha256Hex("a")).toBe(
      "ca978112ca1bbdcafac231b39a23dc4da786eff8147c4e72b9807785afee48bb"
    );
    for (const text of ["ñ", '{"a":1}', ""]) {
      expect(await sha256Hex(text)).toBe(
        createHash("sha256").update(text, "utf8").digest("hex")
      );
    }
  });
});

describe("exportFileName y daysUntil", () => {
  it("arma un nombre sin caracteres raros y con el día", () => {
    expect(exportFileName("OF. Nº 12/2026", "2026-10-13T15:00:00Z")).toBe(
      "requerimiento-of-n-12-2026-2026-10-13.json"
    );
    expect(exportFileName("", "2026-10-13")).toBe("requerimiento-oficio-2026-10-13.json");
  });

  it("cuenta los días hasta el plazo", () => {
    expect(daysUntil("2026-10-20", "2026-10-13")).toBe(7);
    expect(daysUntil("2026-10-10", "2026-10-13")).toBe(-3);
    expect(daysUntil(null, "2026-10-13")).toBeNull();
  });
});

describe("requestAbilities", () => {
  it("sin customers.export solo se abre el oficio liberado", () => {
    const a = requestAbilities({ ...base, file_status: "clean" }, false);
    expect(a).toEqual({
      edit: false,
      decide: false,
      export: false,
      deliver: false,
      upload: false,
      open: true,
    });
  });

  it("registrado: editar y decidir; aprobado: exportar, y entregar solo con exportación", () => {
    expect(requestAbilities(base, true)).toMatchObject({
      edit: true,
      decide: true,
      export: false,
      deliver: false,
      upload: true,
    });
    const approved = { ...base, status: "approved" as const };
    expect(requestAbilities(approved, true)).toMatchObject({
      edit: false,
      decide: false,
      export: true,
      deliver: false,
    });
    expect(
      requestAbilities({ ...approved, last_export_sha256: "a".repeat(64) }, true).deliver
    ).toBe(true);
    expect(requestAbilities({ ...base, status: "rejected" }, true)).toMatchObject({
      decide: false,
      export: false,
    });
  });
});
