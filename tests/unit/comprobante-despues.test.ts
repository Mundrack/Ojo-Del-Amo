import { describe, expect, it } from "vitest";
import type { TrackedOrder, TrackedReservation } from "@/lib/order-tracking";
import {
  ownOrderNeedsReceipt,
  receiptAsk,
  receiptDeadline,
} from "@/lib/receipt-later-pure";

/**
 * 6.4 (B6.1): cuándo el seguimiento y «Mis pedidos» piden la captura de la
 * transferencia. La regla de verdad está en la base
 * (scripts/sql/verificar-comprobante-despues.sql); esto prueba lo que se muestra.
 */
const DEADLINE = "2026-10-24T17:00:00.000Z";

function order(partial: Partial<TrackedOrder> = {}): TrackedOrder {
  return {
    id: "8f9b6a52-0000-4000-8000-000000000001",
    created_at: "2026-10-24T15:00:00.000Z",
    order_type: "para_llevar",
    status: "nueva",
    payment_status: "pendiente",
    payment_method: "transferencia",
    payment_verified_at: null,
    total: 12.5,
    table_number: null,
    reservation_at: null,
    people_count: null,
    customer_name: "Ana",
    items: [],
    has_receipt: false,
    receipt_deadline_at: DEADLINE,
    ...partial,
  };
}

function reservation(partial: Partial<TrackedReservation> = {}): TrackedReservation {
  return {
    account: "Ana",
    accounts: 2,
    status: "abierta",
    advance: "pendiente",
    paid: 0,
    due: 20,
    advance_online: true,
    receipt_deadline_at: DEADLINE,
    ...partial,
  };
}

describe("receiptAsk: la captura que pide el seguimiento", () => {
  it("una transferencia de la web sin captura y con plazo la pide", () => {
    expect(receiptAsk(order())).toBe("order");
    expect(receiptDeadline(order())).toBe(DEADLINE);
  });

  it("con captura, cobrada, cancelada, sin plazo (del personal) o en efectivo, no", () => {
    expect(receiptAsk(order({ has_receipt: true }))).toBeNull();
    expect(receiptAsk(order({ payment_status: "pagada" }))).toBeNull();
    expect(receiptAsk(order({ status: "cancelada" }))).toBeNull();
    expect(receiptAsk(order({ receipt_deadline_at: null }))).toBeNull();
    expect(receiptAsk(order({ payment_method: "efectivo" }))).toBeNull();
    // Una base sin 6.4 no manda has_receipt: no se pide nada.
    expect(receiptAsk(order({ has_receipt: undefined }))).toBeNull();
  });

  it("la cuenta de una reserva de la web pide la del anticipo pendiente o rechazado", () => {
    const pending = order({ payment_method: "pendiente", reservation: reservation() });
    expect(receiptAsk(pending)).toBe("advance");
    expect(receiptDeadline(pending)).toBe(DEADLINE);
    expect(
      receiptAsk(order({ reservation: reservation({ advance: "rechazado" }) }))
    ).toBe("advance");
  });

  it("la reserva con el anticipo por verificar o verificado, cerrada o del local, no", () => {
    for (const r of [
      reservation({ advance: "por_verificar" }),
      reservation({ advance: "verificado" }),
      reservation({ status: "cancelada" }),
      reservation({ advance_online: false }),
    ]) {
      expect(receiptAsk(order({ reservation: r }))).toBeNull();
    }
    expect(
      receiptAsk(order({ status: "cancelada", reservation: reservation() }))
    ).toBeNull();
  });
});

describe("ownOrderNeedsReceipt: «Mis pedidos» con cuenta", () => {
  const row = {
    status: "nueva",
    payment_method: "transferencia",
    payment_status: "pendiente",
    payment_receipt_url: null,
    receipt_deadline_at: DEADLINE,
    reservation_account_id: null,
  };

  it("pide la captura de su transferencia de la web sin captura", () => {
    expect(ownOrderNeedsReceipt(row)).toBe(true);
  });

  it("no la pide con captura, cobrada, cancelada, sin plazo ni en la cuenta de una reserva", () => {
    expect(ownOrderNeedsReceipt({ ...row, payment_receipt_url: "https://x/y.png" })).toBe(
      false
    );
    expect(ownOrderNeedsReceipt({ ...row, payment_status: "pagada" })).toBe(false);
    expect(ownOrderNeedsReceipt({ ...row, status: "cancelada" })).toBe(false);
    expect(ownOrderNeedsReceipt({ ...row, receipt_deadline_at: null })).toBe(false);
    expect(ownOrderNeedsReceipt({ ...row, reservation_account_id: "r-1" })).toBe(false);
  });
});
