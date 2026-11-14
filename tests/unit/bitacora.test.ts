import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import es from "@/messages/es.json";
import { AUDIT_ACTIONS } from "@/lib/audit-actions-pure";
import {
  AUDIT_GROUPS,
  auditAllergenChange,
  auditDetailParts,
  auditPaymentOptionKey,
  auditQuery,
  auditTargetName,
  isKnownAction,
  parseAuditFilters,
} from "@/lib/audit-pure";
import { LOCALES } from "@/i18n/config";

const UUID = "3f1c9a52-1b2c-4d5e-8f90-123456789abc";

describe("Bitácora (G01)", () => {
  it("lee los filtros de la dirección e ignora lo inválido", () => {
    expect(
      parseAuditFilters({
        persona: UUID,
        grupo: "config",
        desde: "2026-10-01",
        hasta: "2026-10-12",
        antes: "120",
      })
    ).toEqual({
      actor: UUID,
      group: "config",
      from: "2026-10-01",
      to: "2026-10-12",
      before: "120",
    });
    expect(
      parseAuditFilters({ persona: "x", grupo: "todo", desde: "ayer", antes: "1;drop" })
    ).toEqual({ actor: null, group: null, from: null, to: null, before: null });
  });

  it("arma el filtro de la RPC con el prefijo de la acción", () => {
    expect(
      auditQuery({
        actor: null,
        group: "data",
        from: null,
        to: "2026-10-12",
        before: null,
      })
    ).toEqual({ action: "data.", to: "2026-10-12" });
  });

  it("cada acción y cada grupo tienen su texto", () => {
    const audit = es.admin.management.audit as unknown as {
      actions: Record<string, Record<string, string>>;
      groups: Record<string, string>;
    };
    for (const action of AUDIT_ACTIONS) {
      const [group, name] = action.split(".");
      expect(audit.actions[group]?.[name], action).toBeTruthy();
      expect(AUDIT_GROUPS as readonly string[]).toContain(group);
    }
    for (const g of AUDIT_GROUPS) expect(audit.groups[g], g).toBeTruthy();
    expect(isKnownAction("config.setting_changed")).toBe(true);
    expect(isKnownAction("config.payment_option_switched")).toBe(true);
    expect(isKnownAction("otra.cosa")).toBe(false);
  });
});

describe("Sobre qué (R6b-2): auditTargetName", () => {
  it("usa el nombre guardado y, en lo borrado, el de la foto de la fila", () => {
    expect(auditTargetName({ name: "Renta" })).toBe("Renta");
    expect(auditTargetName({ row: { id: "x", name: "Oveja Negra" } })).toBe(
      "Oveja Negra"
    );
    expect(auditTargetName({ row: { id: "x", item_name: "Tomate" } })).toBe("Tomate");
    expect(auditTargetName({ row: "no es un objeto" })).toBeNull();
    expect(auditTargetName({})).toBeNull();
  });
});

describe("Los alérgenos de un plato (F-54): auditAllergenChange", () => {
  it("lee el antes y el después solo en su acción y descarta lo que no es texto", () => {
    expect(
      auditAllergenChange("menu_items.allergens_saved", {
        name: "Oveja Negra",
        before: ["gluten", "huevo"],
        after: ["gluten", 7, null],
      })
    ).toEqual({ before: ["gluten", "huevo"], after: ["gluten"] });
    expect(auditAllergenChange("menu_items.allergens_saved", {})).toEqual({
      before: [],
      after: [],
    });
    expect(auditAllergenChange("menu_items.deleted", { before: ["gluten"] })).toBeNull();
  });
});

describe("Bitácora con nombres (G02b): auditDetailParts", () => {
  const arrow = { text: "→" };

  it("una caja guardada: activa/desactivada, el nombre anterior y la sucursal, sin name", () => {
    expect(
      auditDetailParts("branch.cash_register_saved", {
        name: "Caja 2 b",
        branch: "Matriz",
        active: false,
        renamed_from: "Caja 2",
      })
    ).toEqual([
      [{ key: "audit.active_off" }],
      [{ key: "audit.renamed_from", values: { name: "Caja 2" } }],
      [{ key: "audit.in_branch", values: { branch: "Matriz" } }],
    ]);
    expect(
      auditDetailParts("branch.cash_register_deleted", {
        name: "Prueba",
        branch: "Matriz",
      })
    ).toEqual([[{ key: "audit.in_branch", values: { branch: "Matriz" } }]]);
  });

  it("el estado de una sucursal se traduce con branches.statuses.*", () => {
    expect(
      auditDetailParts("branch.status_changed", {
        name: "Norte",
        from: "active",
        to: "temporarily_closed",
      })
    ).toEqual([
      [
        { key: "branches.statuses.active" },
        arrow,
        { key: "branches.statuses.temporarily_closed" },
      ],
    ]);
  });

  it("al mover, null es «arriba de todo» para un nivel y «sin nivel» para una sucursal", () => {
    expect(
      auditDetailParts("branch.org_unit_moved", {
        name: "Quito",
        from: null,
        to: "Ecuador",
      })
    ).toEqual([[{ key: "audit.top_level" }, arrow, { text: "Ecuador" }]]);
    expect(
      auditDetailParts("branch.moved", { name: "Norte", from: "Quito", to: null })
    ).toEqual([[{ text: "Quito" }, arrow, { key: "audit.no_level" }]]);
  });

  it("un nivel creado lleva su tipo y de qué cuelga", () => {
    expect(
      auditDetailParts("branch.org_unit_created", {
        name: "Quito",
        kind: "Ciudad",
        parent: null,
      })
    ).toEqual([[{ text: "Ciudad" }], [{ key: "audit.top_level" }]]);
    expect(
      auditDetailParts("branch.org_unit_deleted", {
        name: "Norte",
        kind: "Zona",
        parent: "Quito",
      })
    ).toEqual([
      [{ text: "Zona" }],
      [{ key: "audit.under_level", values: { parent: "Quito" } }],
    ]);
  });

  it("el código `kind` de otras acciones no se pinta: solo el tipo de un nivel", () => {
    expect(auditDetailParts("branch.permit_saved", { kind: "luae" })).toEqual([]);
    expect(auditDetailParts("cash.movement_registered", { kind: "withdrawal" })).toEqual(
      []
    );
  });

  it("un «hasta» vacío solo dice algo al mover: una tarifa sin fecha fin no pinta nada", () => {
    expect(
      auditDetailParts("sri.tax_period_saved", { from: "2026-01-01", to: null })
    ).toEqual([]);
  });

  it("un interruptor sigue diciendo encendido/apagado, y sin detalle no hay partes", () => {
    expect(auditDetailParts("config.module_switched", { enabled: true })).toEqual([
      [{ key: "audit.on" }],
    ]);
    expect(auditDetailParts("branch.saved", { name: "Matriz" })).toEqual([]);
    expect(auditDetailParts("branch.permit_deleted", {})).toEqual([]);
  });
});

describe("La cuenta para transferencias (D56, F-335): auditDetailParts", () => {
  const arrow = { text: "→" };

  it("dice la cuenta de antes y la de ahora enmascaradas, si cambió la cédula y el motivo", () => {
    expect(
      auditDetailParts("config.payment_account_changed", {
        reason: "Cambiamos de banco",
        from: {
          bank: "Banco A",
          account_type: "Ahorros",
          holder_name: "Titular",
          account_last4: "2345",
        },
        to: {
          bank: "Banco B",
          account_type: "Corriente",
          holder_name: "Titular",
          account_last4: "9999",
        },
        holder_id_changed: true,
      })
    ).toEqual([
      [
        { text: "Banco A, Ahorros, Titular" },
        { key: "audit.account_ending", values: { last4: "2345" } },
        arrow,
        { text: "Banco B, Corriente, Titular" },
        { key: "audit.account_ending", values: { last4: "9999" } },
      ],
      [{ key: "audit.holder_id_changed" }],
      [{ key: "audit.reason", values: { reason: "Cambiamos de banco" } }],
    ]);
  });

  it("D97: la primera cuenta lo dice, sin «antes» y sin «otra cédula»", () => {
    expect(
      auditDetailParts("config.payment_account_changed", {
        reason: "Primera cuenta",
        first: true,
        from: null,
        to: {
          bank: "Banco A",
          account_type: "Ahorros",
          holder_name: "Titular",
          account_last4: "2345",
        },
        holder_id_changed: false,
      })
    ).toEqual([
      [{ key: "audit.first_account" }],
      [
        { text: "Banco A, Ahorros, Titular" },
        { key: "audit.account_ending", values: { last4: "2345" } },
      ],
      [{ key: "audit.reason", values: { reason: "Primera cuenta" } }],
    ]);
    // Un cambio de una cuenta ya guardada lleva first: false y no lo dice.
    expect(
      auditDetailParts("config.payment_account_changed", { first: false, to: null })
    ).toEqual([]);
  });

  it("sin la cédula cambiada no lo dice, y un lado que no es objeto no se pinta", () => {
    expect(
      auditDetailParts("config.payment_account_changed", {
        reason: "Otro titular",
        from: "no es un objeto",
        to: { bank: "Banco B", account_type: "", account_last4: "9999" },
        holder_id_changed: false,
      })
    ).toEqual([
      [{ text: "Banco B" }, { key: "audit.account_ending", values: { last4: "9999" } }],
      [{ key: "audit.reason", values: { reason: "Otro titular" } }],
    ]);
  });
});

describe("Los ajustes con su antes y su después (F-373)", () => {
  const arrow = { text: "→" };

  it("un número, un sí o no, una clave nueva y un vacío se pintan", () => {
    expect(auditDetailParts("config.setting_changed", { from: 7, to: 8 })).toEqual([
      [{ text: "7" }, arrow, { text: "8" }],
    ]);
    expect(auditDetailParts("config.setting_changed", { from: true, to: false })).toEqual(
      [[{ key: "audit.on" }, arrow, { key: "audit.off" }]]
    );
    // Una clave nueva no tiene «antes».
    expect(auditDetailParts("config.setting_changed", { from: null, to: 3 })).toEqual([
      [arrow, { text: "3" }],
    ]);
    // El correo de avisos enmascarado y vaciado.
    expect(auditDetailParts("config.setting_changed", { from: "***", to: "" })).toEqual([
      [{ text: "***" }, arrow, { key: "audit.empty_value" }],
    ]);
  });

  it("un objeto se resume, y lo largo se corta", () => {
    const tones = { tones: { paid: "campana" }, voice: true };
    expect(auditDetailParts("config.setting_changed", { from: null, to: tones })).toEqual(
      [[arrow, { text: JSON.stringify(tones) }]]
    );
    const [[, , long]] = auditDetailParts("config.setting_changed", {
      from: "x",
      to: "y".repeat(200),
    });
    expect(long).toEqual({ text: `${"y".repeat(60)}…` });
  });

  it("el ajuste sensible pinta también su antes y su después, con el motivo", () => {
    expect(
      auditDetailParts("config.sensitive_setting_changed", {
        key: "contact_retention_days",
        from: 90,
        to: 120,
        reason: "Lo pidió el abogado",
      })
    ).toEqual([
      [{ text: "90" }, arrow, { text: "120" }],
      [{ key: "audit.reason", values: { reason: "Lo pidió el abogado" } }],
    ]);
  });

  it("el valor vacío tiene su clave y no pisa el texto de la bitácora sin filas", () => {
    // Gerencia → Bitácora pinta audit.empty cuando no hay filas: tiene que
    // seguir siendo esa frase, no la palabra «vacío» del detalle de un ajuste.
    for (const l of LOCALES) {
      const messages = JSON.parse(readFileSync(`messages/${l}.json`, "utf8")) as {
        admin: { management: { audit: { empty: string; empty_value: string } } };
      };
      const audit = messages.admin.management.audit;
      expect(audit.empty_value, l).toBeTruthy();
      expect(audit.empty, l).not.toBe(audit.empty_value);
    }
    expect(es.admin.management.audit.empty).toBe("Todavía no hay acciones registradas.");
    expect(es.admin.management.audit.empty_value).toBe("vacío");
  });

  it("los comprobantes marcados como borrados dicen cuántos", () => {
    expect(auditDetailParts("data.receipts_removed", { count: 2, ids: [5, 6] })).toEqual([
      [{ key: "audit.receipts_count", values: { count: "2" } }],
    ]);
  });
});

describe("Bitácora de las automatizaciones y los valores legales (2.5)", () => {
  const arrow = { text: "→" };

  it("cambiar la hora dice antes y después en hora de Quito, y el motivo", () => {
    expect(
      auditDetailParts("automation.updated", {
        action: "schedule",
        before: { schedule: "0 9 * * *", active: true },
        after: { schedule: "7 10 * * *", active: true },
        reason: "Después del cierre",
      })
    ).toEqual([
      [{ key: "audit.automation.schedule" }],
      [
        { key: "audit.automation.daily", values: { time: "04:00" } },
        arrow,
        { key: "audit.automation.daily", values: { time: "05:07" } },
      ],
      [{ key: "audit.reason", values: { reason: "Después del cierre" } }],
    ]);
  });

  it("semanal y mensual con su día; un cron raro se muestra tal cual (UTC)", () => {
    expect(
      auditDetailParts("automation.updated", {
        action: "schedule",
        before: { schedule: "0 11 * * 1", active: true },
        after: { schedule: "30 2 * * 2", active: true },
        reason: "Lunes por la noche",
      })[1]
    ).toEqual([
      { key: "audit.automation.weekly", values: { weekday: "mon", time: "06:00" } },
      arrow,
      { key: "audit.automation.weekly", values: { weekday: "mon", time: "21:30" } },
    ]);
    expect(
      auditDetailParts("automation.updated", {
        action: "schedule",
        before: { schedule: "0 8 1 * *", active: true },
        after: { schedule: "*/5 * * * *", active: true },
        reason: "raro",
      })[1]
    ).toEqual([
      { key: "audit.automation.monthly", values: { day: "1", time: "03:00" } },
      arrow,
      { key: "audit.automation.raw", values: { cron: "*/5 * * * *" } },
    ]);
  });

  it("pausar y reanudar dicen solo eso (y el motivo)", () => {
    expect(
      auditDetailParts("automation.updated", {
        action: "pause",
        before: { schedule: "0 9 * * *", active: true },
        after: { schedule: "0 9 * * *", active: false },
        reason: "Temporada baja",
      })
    ).toEqual([
      [{ key: "audit.automation.pause" }],
      [{ key: "audit.reason", values: { reason: "Temporada baja" } }],
    ]);
  });

  it("la tarifa de IVA y la consola también muestran su motivo", () => {
    expect(
      auditDetailParts("sri.tax_period_saved", {
        rate: 8,
        from: "2026-11-02",
        to: "2026-11-03",
        reason: "Decreto de feriado",
      })
    ).toEqual([
      [{ text: "2026-11-02" }, arrow, { text: "2026-11-03" }],
      [{ key: "audit.reason", values: { reason: "Decreto de feriado" } }],
    ]);
    expect(auditDetailParts("legal.param_approved", { reason: "  " })).toEqual([]);
  });
});

describe("Bitácora de las formas de pago (1.7, revisión aud-1)", () => {
  it("la forma de pago se nombra con su texto traducido, no con la clave", () => {
    expect(
      auditPaymentOptionKey({ target_type: "payment_option", target_id: "card_on_site" })
    ).toBe("keys.card_on_site");
    expect(
      auditPaymentOptionKey({ target_type: "payment_option", target_id: "bitcoin" })
    ).toBeNull();
    expect(
      auditPaymentOptionKey({ target_type: "module", target_id: "cash_on_pickup" })
    ).toBeNull();
    expect(
      auditPaymentOptionKey({ target_type: "payment_settings", target_id: null })
    ).toBeNull();
  });

  it("el detalle {enabled} dice encendido o apagado", () => {
    expect(
      auditDetailParts("config.payment_option_switched", { enabled: false })
    ).toEqual([[{ key: "audit.off" }]]);
  });
});
