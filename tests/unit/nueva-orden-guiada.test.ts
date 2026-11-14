import { describe, expect, it } from "vitest";
import type { CartLine } from "@/lib/cart-store";
import { DEFAULT_PLAN } from "@/lib/guided-reservation-pure";
import { initialDetails } from "@/lib/order-flow-pure";
import {
  buildStaffReservationPayload,
  firstBlockingStep,
  panelStepError,
  panelSteps,
  staffAdvanceAmount,
  staffAdvanceOf,
  type PanelContext,
} from "@/lib/panel-order-pure";

/**
 * «Nueva orden» del panel con el pedido guiado (6.1, parte C): los pasos de
 * cada tipo, cuándo se puede seguir, el anticipo de una reserva por teléfono
 * y lo que viaja a `create_reservation`.
 */
const UUID = "11111111-1111-4111-8111-111111111111";

function line(partial: Partial<CartLine> = {}): CartLine {
  return {
    id: "p1",
    menu_item_id: UUID,
    name: "Rack de Cordero",
    variant_label: null,
    unit_price: 16.5,
    combo_extra_price: 0,
    quantity: 1,
    combo: false,
    notes: null,
    modifiers: [],
    addons: [],
    allergens: [],
    ...partial,
  };
}

function ctx(partial: Partial<PanelContext> = {}): PanelContext {
  return {
    orderType: "para_llevar",
    details: initialDetails("para_llevar", "2026-10-25T13:00", "efectivo"),
    customer: { name: "Ana", phone: "" },
    lines: [line()],
    plan: DEFAULT_PLAN,
    tables: 9,
    advance: "total",
    payment: { paidNow: false, method: null },
    ...partial,
  };
}

describe("los pasos de «Nueva orden»", () => {
  it("la reserva suma las cuentas; sin tipo, solo el primero", () => {
    expect(panelSteps(null)).toEqual(["tipo"]);
    expect(panelSteps("restaurante")).toEqual([
      "tipo",
      "datos",
      "carta",
      "pedido",
      "cobro",
    ]);
    expect(panelSteps("reserva")).toContain("cuentas");
  });

  it("los datos: el nombre siempre; el teléfono, si se escribe, válido; la mesa de su local", () => {
    expect(panelStepError("datos", ctx({ customer: { name: " ", phone: "" } }))).toBe(
      "name_required"
    );
    expect(panelStepError("datos", ctx({ customer: { name: "Ana", phone: "12" } }))).toBe(
      "phone_invalid"
    );
    expect(panelStepError("datos", ctx())).toBeNull();
    const table = ctx({
      orderType: "restaurante",
      details: { ...initialDetails("restaurante", ""), tableNumber: 12 },
    });
    expect(panelStepError("datos", table)).toBe("table_required");
    expect(panelStepError("datos", { ...table, tables: 12 })).toBeNull();
  });

  it("a domicilio, la dirección y una tarifa a mano válida", () => {
    const home = initialDetails("domicilio", "");
    expect(panelStepError("datos", ctx({ orderType: "domicilio", details: home }))).toBe(
      "address_required"
    );
    expect(
      panelStepError(
        "datos",
        ctx({
          orderType: "domicilio",
          details: { ...home, address: "Av. Siempre Viva", manualDeliveryFee: "500" },
        })
      )
    ).toBe("delivery_fee_invalid");
  });

  it("sin platos no se sigue, salvo la reserva por teléfono (solo la mesa)", () => {
    expect(panelStepError("carta", ctx({ lines: [] }))).toBe("empty_cart");
    expect(panelStepError("carta", ctx({ orderType: "reserva", lines: [] }))).toBeNull();
  });

  it("la reserva pagada ahora pide cómo; antes de guardar se vuelve al paso pendiente", () => {
    const paid = ctx({
      orderType: "reserva",
      details: initialDetails("reserva", "2026-10-25T13:00"),
      payment: { paidNow: true, method: null },
    });
    expect(panelStepError("cobro", paid)).toBe("method_required");
    expect(
      panelStepError("cobro", { ...paid, payment: { paidNow: true, method: "efectivo" } })
    ).toBeNull();
    expect(firstBlockingStep({ ...paid, customer: { name: "", phone: "" } })).toEqual({
      step: "datos",
      error: "name_required",
    });
  });
});

describe("el anticipo de la reserva por teléfono", () => {
  it("sin platos no hay anticipo; la mitad redondea como la base", () => {
    expect(staffAdvanceOf("mitad", [])).toBe("ninguno");
    expect(staffAdvanceOf("mitad", [line()])).toBe("mitad");
    expect(staffAdvanceAmount(10.25, "mitad")).toBe(5.13);
    expect(staffAdvanceAmount(10.25, "ninguno")).toBe(0);
  });

  it("viaja el plan y, si ya pagó, cómo; sin precios ni montos", () => {
    const details = { ...initialDetails("reserva", "2026-10-25T13:00"), peopleCount: 8 };
    const p = buildStaffReservationPayload(
      details,
      { name: " Ana ", phone: "0991234567" },
      "mitad",
      { paidNow: true, method: "efectivo" },
      UUID
    );
    expect(p).toMatchObject({
      client_ref: UUID,
      customer_name: "Ana",
      people_count: 8,
      advance_plan: "mitad",
      paid_now: true,
      payment_method: "efectivo",
      reservation_at: "2026-10-25T18:00:00.000Z",
    });
    const notPaid = buildStaffReservationPayload(
      details,
      { name: "Ana", phone: "" },
      "ninguno",
      { paidNow: true, method: "efectivo" },
      UUID
    );
    expect(notPaid).toMatchObject({
      paid_now: false,
      payment_method: null,
      customer_phone: null,
    });
  });
});
