import { readFileSync } from "node:fs";
import { describe, expect, it, vi } from "vitest";
import es from "@/messages/es.json";
import en from "@/messages/en.json";
import {
  anticipatedPaymentFixCase,
  isPaymentFixCase,
  offersPaymentFix,
  PAYMENT_FIX_CASES,
  paymentFixTargets,
  pendingChipKey,
  reviewFor,
} from "@/lib/payment-fix-pure";
import { CREDIT_NOTE_REASONS } from "@/lib/sri-pure";

/**
 * D100 (F-256): «Corregir el cobro» en la tarjeta. Lo que la pantalla
 * anticipa (el caso de la factura por su etiqueta), qué cuadro abre y con qué
 * texto, la llamada a la base y los textos en los siete idiomas. Lo que la
 * base decide lo prueban `corregir-cobro-sql.test.ts` y
 * `scripts/sql/verificar-corregir-cobro.sql`.
 */
const fake = vi.hoisted(() => ({
  calls: [] as { fn: string; args: unknown }[],
}));
vi.mock("@/lib/supabase/lazy-client", () => ({
  loadBrowserClient: async () => ({
    rpc: async (fn: string, args: unknown) => {
      fake.calls.push({ fn, args });
      return { data: { ok: true, request_id: "r1", kind: "payment_fix" }, error: null };
    },
  }),
}));

import { requestPaymentFix } from "@/lib/services/payment-fix";

/** Un valor de un objeto de mensajes por su ruta con puntos. */
function at(tree: unknown, path: string): unknown {
  return path
    .split(".")
    .reduce<unknown>(
      (node, key) => (node as Record<string, unknown> | undefined)?.[key],
      tree
    );
}

const badge = (status: string) => ({ number: "001-941-000000001", status, doc: "01" });

describe("D100 · el caso que anticipa la tarjeta", () => {
  it("sin factura, por enviar, rechazada, en camino, autorizada con datos y a consumidor final", () => {
    expect(anticipatedPaymentFixCase({ invoice_badge: null, billing_type: null })).toBe(
      "no_invoice"
    );
    expect(
      anticipatedPaymentFixCase({
        invoice_badge: { status: "sin_comprobante" },
        billing_type: "consumidor_final",
      })
    ).toBe("no_invoice");
    expect(
      anticipatedPaymentFixCase({
        invoice_badge: badge("pendiente"),
        billing_type: "factura",
      })
    ).toBe("invoice_pending");
    for (const status of ["devuelta", "no_autorizada"])
      expect(
        anticipatedPaymentFixCase({
          invoice_badge: badge(status),
          billing_type: "factura",
        })
      ).toBe("invoice_rejected");
    for (const status of ["firmada", "recibida"])
      expect(
        anticipatedPaymentFixCase({
          invoice_badge: badge(status),
          billing_type: "factura",
        })
      ).toBe("invoice_in_flight");
    expect(
      anticipatedPaymentFixCase({
        invoice_badge: badge("autorizada"),
        billing_type: "factura",
      })
    ).toBe("invoice_authorized");
    expect(
      anticipatedPaymentFixCase({
        invoice_badge: badge("autorizada"),
        billing_type: "consumidor_final",
      })
    ).toBe("invoice_final_consumer");
  });

  it("las formas a las que se pasa son las otras dos; un caso que no existe no se acepta", () => {
    expect(paymentFixTargets("efectivo")).toEqual(["tarjeta", "transferencia"]);
    expect(paymentFixTargets("transferencia")).toEqual(["efectivo", "tarjeta"]);
    expect(paymentFixTargets("pendiente")).toEqual([
      "efectivo",
      "tarjeta",
      "transferencia",
    ]);
    expect(isPaymentFixCase("invoice_unchanged")).toBe(true);
    expect(isPaymentFixCase("otra_cosa")).toBe(false);
  });

  it("se ofrece cobrado, con dinero, sin cancelar, sin pago en línea y sin otra solicitud, a quien cobra o devuelve", () => {
    const base = {
      status: "entregado",
      total: 10,
      online_payment: false,
      paid: true,
      pending: false,
      canRequest: true,
    };
    expect(offersPaymentFix(base)).toBe(true);
    expect(offersPaymentFix({ ...base, paid: false })).toBe(false);
    expect(offersPaymentFix({ ...base, status: "cancelada" })).toBe(false);
    expect(offersPaymentFix({ ...base, total: 0 })).toBe(false);
    expect(offersPaymentFix({ ...base, online_payment: true })).toBe(false);
    expect(offersPaymentFix({ ...base, pending: true })).toBe(false);
    expect(offersPaymentFix({ ...base, canRequest: false })).toBe(false);
  });

  it("«Revisar…» de una corrección abre su cuadro, con su texto y su etiqueta", () => {
    expect(reviewFor("payment_fix").dialog).toBe("payment_fix");
    expect(reviewFor("revert").dialog).toBe("revert");
    expect(reviewFor("cancel").dialog).toBe("refund");
    for (const kind of ["payment_fix", "revert", "cancel", "removal"] as const) {
      for (const tree of [es, en]) {
        expect(at(tree.admin.orders, reviewFor(kind).label), kind).toEqual(
          expect.any(String)
        );
        expect(at(tree.admin.orders, pendingChipKey(kind)), kind).toEqual(
          expect.any(String)
        );
      }
    }
    expect(pendingChipKey("payment_fix")).toBe("payment_fix.chip");
  });
});

describe("D100 · la llamada y los textos", () => {
  it("requestPaymentFix manda el pedido, la forma correcta y la nota sin espacios de más", async () => {
    const r = await requestPaymentFix({
      orderId: "o1",
      newMethod: "tarjeta",
      note: "  pagó con tarjeta ",
    });
    expect(fake.calls).toEqual([
      {
        fn: "request_payment_fix",
        args: { p: { order_id: "o1", new_method: "tarjeta", note: "pagó con tarjeta" } },
      },
    ]);
    expect(r.error).toBeNull();
    expect(r.result?.ok).toBe(true);
  });

  it("cada caso tiene su texto en español y en inglés, y la acción está en «Más»", () => {
    for (const fixCase of PAYMENT_FIX_CASES) {
      expect(at(es.admin.orders.payment_fix, `case_${fixCase}`), fixCase).toEqual(
        expect.any(String)
      );
      expect(at(en.admin.orders.payment_fix, `case_${fixCase}`), fixCase).toEqual(
        expect.any(String)
      );
    }
    expect(es.admin.orders.more.fix_payment).toBe("Corregir el cobro");
    expect(en.admin.orders.more.fix_payment).toBe("Correct the payment");
    // A consumidor final, el texto dice que la ley no deja anularla (Res. 25-14, art. 3).
    expect(es.admin.orders.payment_fix.case_invoice_final_consumer).toContain(
      "consumidor final"
    );
    expect(es.admin.orders.payment_fix.law_hint).toContain("NAC-DGERCGC25-00000014");
    expect(es.admin.orders.payment_fix.law_hint).toContain("NAC-DGERCGC18-00000233");
  });

  it("el aviso de la factura nombra «Corregir el cobro» y sigue nombrando el error de registro", () => {
    expect(es.admin.orders.revert.has_invoice).toContain(
      es.admin.orders.more.fix_payment
    );
    expect(en.admin.orders.revert.has_invoice).toContain(
      en.admin.orders.more.fix_payment
    );
    expect(es.admin.orders.revert.has_invoice).toContain(
      es.admin.orders.reasons.entry_error
    );
    expect(en.admin.orders.revert.has_invoice).toContain(
      en.admin.orders.reasons.entry_error
    );
    expect(es.admin.orders.revert.has_invoice).not.toContain("no se corrige aquí");
  });

  it("la nota de crédito de una forma de pago corregida tiene su motivo, su causa y su fecha; el intento, su servicio", () => {
    expect(CREDIT_NOTE_REASONS.payment_fix).toContain("forma de pago");
    for (const tree of [es, en]) {
      expect(tree.admin.config.invoicing.credit_cause_payment_fix).toEqual(
        expect.any(String)
      );
      expect(tree.admin.invoicing.request.when.payment_fix).toContain("{time}");
      expect(tree.admin.invoicing.attempts.services.correccion).toEqual(
        expect.any(String)
      );
      expect(tree.admin.management.audit.actions.orders.payment_fix_requested).toEqual(
        expect.any(String)
      );
      expect(tree.admin.management.audit.actions.orders.payment_fixed).toEqual(
        expect.any(String)
      );
    }
  });

  it("de, fr, it, pt y zh llevan el inglés marcado como copia (como F-247)", () => {
    for (const locale of ["de", "fr", "it", "pt", "zh"]) {
      const pending = JSON.parse(
        readFileSync(`messages/pendientes/${locale}.json`, "utf8")
      );
      const tree = JSON.parse(readFileSync(`messages/${locale}.json`, "utf8"));
      for (const key of [
        "admin.orders.more.fix_payment",
        "admin.orders.payment_fix.title_request",
        "admin.orders.payment_fix.case_invoice_authorized",
        "admin.management.audit.actions.orders.payment_fixed",
        "admin.invoicing.attempts.services.correccion",
      ]) {
        expect(pending[key], `${locale}: ${key}`).toBe("copia_en");
        expect(at(tree, key), `${locale}: ${key}`).toBe(at(en, key));
      }
    }
  });
});
