import { readFileSync } from "node:fs";
import { describe, expect, it, vi } from "vitest";
import { allowedPayments } from "@/lib/order-flow-pure";
import { buildOrderPayload } from "@/lib/order-payload-pure";
import { DEFAULT_PAYMENT_OPTIONS, parsePaymentOptions } from "@/lib/payment-options-pure";
import {
  canPayOnline,
  ONLINE_PAYMENT_MINUTES,
  payphoneReturn,
} from "@/lib/online-payment-pure";
import { paymentStatusKey } from "@/lib/order-tracking";
import type { OrderDetails } from "@/lib/order-flow-pure";
import type { CheckoutForm } from "@/lib/order-payload-pure";
import { decideRefund } from "@/lib/services/order-adjust";
import type { IsolatedClient } from "@/lib/services/isolated-auth";

const ON = { ...DEFAULT_PAYMENT_OPTIONS, card_online: true };
const MIGRATION = "supabase/migrations/20261016160000_tarjeta_en_linea.sql";

describe("la tarjeta en línea en la web (3b.2)", () => {
  it("se ofrece solo en domicilio y para llevar, y solo con el interruptor", () => {
    expect(allowedPayments("para_llevar", ON)).toContain("tarjeta_en_linea");
    expect(allowedPayments("domicilio", ON)).toContain("tarjeta_en_linea");
    expect(allowedPayments("restaurante", ON)).not.toContain("tarjeta_en_linea");
    expect(allowedPayments("reserva", ON)).not.toContain("tarjeta_en_linea");
    expect(allowedPayments("para_llevar", DEFAULT_PAYMENT_OPTIONS)).not.toContain(
      "tarjeta_en_linea"
    );
  });

  it("lee card_online de la base y tolera una base anterior que no la manda", () => {
    expect(
      parsePaymentOptions({
        card_on_site: true,
        cash_on_pickup: false,
        cash_on_delivery: false,
        card_online: true,
      })?.card_online
    ).toBe(true);
    expect(
      parsePaymentOptions({
        card_on_site: true,
        cash_on_pickup: false,
        cash_on_delivery: false,
      })?.card_online
    ).toBe(false);
  });

  it("viaja a create_order como «tarjeta» con online_payment", () => {
    const details = {
      orderType: "para_llevar",
      payment: "tarjeta_en_linea",
      notes: "",
      address: "",
      reference: "",
      allergyNotes: "",
      healthConsent: false,
    } as unknown as OrderDetails;
    const form = {
      name: "Cliente",
      phone: "0999999999",
      billingType: "consumidor_final",
      billingId: "",
      email: "",
      billingAddr: "",
    } as unknown as CheckoutForm;
    const payload = buildOrderPayload(details, form, "ref", null, "2026-10-01");
    expect(payload.payment_method).toBe("tarjeta");
    expect(payload.online_payment).toBe(true);
  });

  it("el seguimiento ofrece pagar solo si sigue pendiente y sin un pago aprobado", () => {
    const base = { status: "nueva", payment_status: "pendiente", online_payment: true };
    expect(canPayOnline(base)).toBe(true);
    expect(canPayOnline({ ...base, online_status: "cancelado" })).toBe(true);
    expect(canPayOnline({ ...base, online_status: "aprobado" })).toBe(false);
    expect(canPayOnline({ ...base, payment_status: "pagada" })).toBe(false);
    expect(canPayOnline({ ...base, status: "cancelada" })).toBe(false);
    expect(canPayOnline({ ...base, online_payment: false })).toBe(false);
    expect(paymentStatusKey("pendiente", "tarjeta", true)).toBe("pay_online");
    expect(paymentStatusKey("pendiente", "tarjeta")).toBe("pay_on_site");
  });

  it("lee la vuelta de PayPhone y descarta lo que no tiene forma", () => {
    const of = (q: string) => payphoneReturn(new URLSearchParams(q));
    expect(of("id=17003&clientTransactionId=oda-0123456789abcdef")).toEqual({
      id: 17003,
      clientTxId: "oda-0123456789abcdef",
    });
    expect(of("id=abc&clientTransactionId=oda-0123456789abcdef")).toBeNull();
    expect(of("id=17003&clientTransactionId=<script>")).toBeNull();
    expect(of("")).toBeNull();
  });

  it("los minutos del aviso son los de la base", () => {
    const sql = readFileSync(MIGRATION, "utf8");
    expect(sql).toContain(`c_online_minutes constant int := ${ONLINE_PAYMENT_MINUTES};`);
  });
});

describe("anular el cobro en línea al autorizar la devolución (3b.3)", () => {
  const ANNULLED =
    "Cobro anulado en PayPhone: el dinero vuelve a la tarjeta del cliente.";
  /** El cliente de quien autoriza, de mentira: la base y la Edge Function responden lo pedido. */
  function authorizer(
    decision: Record<string, unknown>,
    reverse: unknown = { ok: true, message: ANNULLED }
  ) {
    const rpc = vi.fn().mockResolvedValue({ data: decision, error: null });
    const invoke = vi.fn().mockResolvedValue({ data: reverse, error: null });
    return {
      client: { rpc, functions: { invoke } } as unknown as IsolatedClient,
      invoke,
    };
  }
  const input = { requestId: "req-1", approve: true, note: "" };

  it("autorizada y pagada en línea: la anula con la sesión de quien autorizó", async () => {
    const a = authorizer({ ok: true, approved: true });
    const r = await decideRefund(a.client, { ...input, online: true });
    expect(a.invoke).toHaveBeenCalledWith("payphone", {
      body: { action: "reverse", request_id: "req-1" },
    });
    expect(r.reversal).toEqual({ ok: true, message: ANNULLED });
    expect(r.result).toEqual({ ok: true, approved: true });
  });

  it("no la anula si se rechaza, si no se pagó en línea o si la base no la autorizó", async () => {
    const cases = [
      [
        { ok: true, approved: false },
        { approve: false, online: true },
      ],
      [{ ok: true, approved: true }, { online: false }],
      [
        { ok: false, error: "invalid_state", message: "Esa devolución ya se resolvió." },
        { online: true },
      ],
    ] as const;
    for (const [decision, extra] of cases) {
      const a = authorizer(decision);
      const r = await decideRefund(a.client, { ...input, ...extra });
      expect(a.invoke).not.toHaveBeenCalled();
      expect(r.reversal).toBeNull();
    }
  });

  it("sin respuesta de la Edge Function, el panel no inventa el resultado", async () => {
    const a = authorizer({ ok: true, approved: true }, null);
    const r = await decideRefund(a.client, { ...input, online: true });
    expect(r.reversal).toEqual({ ok: false, message: null });
  });
});
