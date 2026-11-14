import { describe, expect, it } from "vitest";
import es from "@/messages/es.json";
import en from "@/messages/en.json";
import { AUDIT_ACTIONS } from "@/lib/audit-actions-pure";
import { ORDER_REASONS, REASON_NOTE_MAX, reasonChoiceOk } from "@/lib/order-reasons-pure";
import {
  AFTER_KITCHEN_REFUND_REASONS,
  ENTRY_ERROR_REASON,
  UNPAID_REMOVAL_REASONS,
  WRONG_DISH_REASON,
  ownerOnlyAfterKitchen,
} from "@/lib/refund-pure";
import { latestFunctionBody } from "./migraciones";

/**
 * D61 y D62 (F-253, F-254, F-256; respuestas del dueño del 29 y el 30-oct):
 * lo que el panel espeja de la regla del error de registro y del plato que
 * salió y el cliente no se queda. Sin el arreglo falla cada bloque: los
 * motivos no están en anular ni en quitar un plato, R1 no acepta el error de
 * registro, el cuadro de quitar sin cobrar no existe, el aviso de «Revertir
 * pago» manda a un camino que no existe (F-256) y la bitácora no tiene la
 * acción.
 */
describe("el motivo «Error al registrar el pedido» (D61)", () => {
  it("es el mismo código de «Cancelar», también al anular y al quitar un plato, antes de «Otro»", () => {
    expect(ENTRY_ERROR_REASON).toBe("entry_error");
    for (const action of ["cancel", "void", "removal"] as const) {
      const codes = ORDER_REASONS[action].map((r) => r.code);
      expect(codes, action).toContain(ENTRY_ERROR_REASON);
      expect(codes.at(-1), action).toBe("other");
    }
    expect(ORDER_REASONS.void.map((r) => r.code).slice(-2)).toEqual([
      ENTRY_ERROR_REASON,
      "other",
    ]);
    expect(ORDER_REASONS.removal.map((r) => r.code).slice(-3)).toEqual([
      ENTRY_ERROR_REASON,
      WRONG_DISH_REASON,
      "other",
    ]);
    expect(es.admin.orders.reasons.entry_error).toBe("Error al registrar el pedido");
  });

  it("no pide nota, y la nota no pasa de 300 caracteres", () => {
    expect(reasonChoiceOk("void", ENTRY_ERROR_REASON, "")).toBe(true);
    expect(reasonChoiceOk("removal", ENTRY_ERROR_REASON, "")).toBe(true);
    expect(
      reasonChoiceOk("void", ENTRY_ERROR_REASON, "x".repeat(REASON_NOTE_MAX + 1))
    ).toBe(false);
  });

  it("R1 lo acepta con la cocina empezada: la misma lista que request_refund", () => {
    expect(AFTER_KITCHEN_REFUND_REASONS).toContain(ENTRY_ERROR_REASON);
    const list = latestFunctionBody("request_refund").match(
      /v_code not in \(([^)]+)\)/
    )?.[1];
    expect(list?.match(/'([a-z_]+)'/g)?.map((s) => s.slice(1, -1))).toEqual([
      ...AFTER_KITCHEN_REFUND_REASONS,
    ]);
  });

  it("con la cocina empezada lo autoriza solo el dueño (la regla de void_order y decide_refund)", () => {
    expect(ownerOnlyAfterKitchen(ENTRY_ERROR_REASON, true)).toBe(true);
    expect(ownerOnlyAfterKitchen(ENTRY_ERROR_REASON, false)).toBe(false);
    expect(ownerOnlyAfterKitchen("restaurant_error", true)).toBe(false);
    expect(latestFunctionBody("void_order")).toContain(
      "if v_code = 'entry_error' and not public.is_admin() then"
    );
    expect(latestFunctionBody("decide_refund")).toContain(
      "if v_approve and v_req.reason_code = 'entry_error' and public.order_kitchen_started(v_order) then"
    );
    expect(latestFunctionBody("remove_unpaid_item")).toContain(
      "if v_code = 'entry_error' and public.order_kitchen_started(v_order) and not public.is_admin() then"
    );
  });
});

describe("D62: quitar un plato sin cobrar (respuesta del dueño del 30-oct)", () => {
  it("dos motivos: el error de registro y «Salió otro plato» (el de rehacer), los mismos que acepta la base", () => {
    expect(WRONG_DISH_REASON).toBe("wrong_dish");
    expect(UNPAID_REMOVAL_REASONS).toEqual([ENTRY_ERROR_REASON, WRONG_DISH_REASON]);
    const removal = ORDER_REASONS.removal.map((r) => r.code);
    for (const code of UNPAID_REMOVAL_REASONS) expect(removal).toContain(code);
    expect(ORDER_REASONS.remake.map((r) => r.code)).toContain(WRONG_DISH_REASON);
    expect(es.admin.orders.reasons.wrong_dish).toBe("Salió otro plato");
    const list = latestFunctionBody("remove_unpaid_item").match(
      /v_code not in \(([^)]+)\)/
    )?.[1];
    expect(list?.match(/'([a-z_]+)'/g)?.map((s) => s.slice(1, -1))).toEqual([
      ...UNPAID_REMOVAL_REASONS,
    ]);
    for (const code of UNPAID_REMOVAL_REASONS) {
      expect(reasonChoiceOk("removal", code, ""), code).toBe(true);
    }
  });

  it("la bitácora tiene la acción, en el área de Órdenes, con su texto", () => {
    expect(AUDIT_ACTIONS as readonly string[]).toContain("orders.item_removed_unpaid");
    expect(es.admin.management.audit.actions.orders.item_removed_unpaid).toBeTruthy();
    expect(en.admin.management.audit.actions.orders.item_removed_unpaid).toBeTruthy();
  });

  it("el cuadro dice qué pasa con cada motivo y quién lo autoriza, con los nombres del panel", () => {
    for (const m of [es, en]) {
      const unpaid = m.admin.orders.remove_unpaid;
      // Lo que el cliente se queda se cobra; lo que quiere se agrega antes.
      expect(unpaid.hint).toContain(m.admin.orders.append.open);
      // «Salió otro plato» lo autoriza quien anula: el permiso, como se llama en Roles.
      expect(unpaid.wrong_dish_notice).toContain(m.admin.permissions.keys.orders.adjust);
    }
    expect(es.admin.orders.more.remove_unpaid).toBe("Quitar un plato sin cobrar");
    expect(es.admin.orders.remove_unpaid.entry_error_notice).toContain("sin merma");
    expect(es.admin.orders.remove_unpaid.entry_error_notice).toContain("solo el dueño");
    expect(es.admin.orders.remove_unpaid.wrong_dish_notice).toContain("merma");
    expect(es.admin.orders.remove_unpaid.done_waste).toContain("merma");
    expect(es.admin.orders.adjust.entry_error_notice).toContain("sin merma");
  });
});

describe("F-256: el aviso de «Revertir pago» con factura dice el camino que sí existe", () => {
  it("nombra el error de registro y ya no promete que solo procede por duplicado o error del local", () => {
    expect(es.admin.orders.revert.has_invoice).toContain(
      es.admin.orders.reasons.entry_error
    );
    expect(en.admin.orders.revert.has_invoice).toContain(
      en.admin.orders.reasons.entry_error
    );
    expect(es.admin.orders.revert.has_invoice).not.toContain(
      "solo procede por «Pedido duplicado» o «Error del local»"
    );
    expect(en.admin.orders.revert.has_invoice).not.toContain(
      "it only goes ahead for «Duplicate order» or «The restaurant's mistake»"
    );
  });
});
