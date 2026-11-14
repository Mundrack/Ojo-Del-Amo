import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import {
  activeTrackedIds,
  getNotifBaseline,
  isFinalStatus,
  kitchenStatusKey,
  orderTypeKey,
  paymentStatusKey,
  rememberOrder,
  shortCode,
  showsPaymentBadge,
  trackedOrderIds,
} from "@/lib/order-tracking";

/** uuid sintético y estable para las pruebas (solo ids reales pasan el saneado). */
function uuidN(n: number): string {
  return `00000000-0000-4000-8000-${String(n).padStart(12, "0")}`;
}

/** localStorage mínimo en memoria para simular el navegador. */
function fakeStorage() {
  const map = new Map<string, string>();
  return {
    getItem: (k: string) => map.get(k) ?? null,
    setItem: (k: string, v: string) => void map.set(k, v),
    removeItem: (k: string) => void map.delete(k),
    clear: () => map.clear(),
  };
}

describe("claves de seguimiento (docs/03 · el recorrido del cliente; docs/20 · i18n)", () => {
  it("shortCode usa los últimos 6 caracteres del uuid en mayúsculas", () => {
    expect(shortCode("123e4567-e89b-12d3-a456-426614174abc")).toBe("174ABC");
  });

  it("kitchenStatusKey distingue reserva completada de pedido entregado", () => {
    expect(kitchenStatusKey("entregado", "reserva")).toBe("completed");
    expect(kitchenStatusKey("entregado", "domicilio")).toBe("delivered");
    expect(kitchenStatusKey("retirada")).toBe("ready_for_pickup");
    expect(kitchenStatusKey("nueva")).toBe("received");
    expect(kitchenStatusKey("algo-raro")).toBe("unknown");
  });

  it("kitchenStatusKey dice «No retirado» solo de un pedido cerrado con la marca (B6.6)", () => {
    expect(kitchenStatusKey("entregado", "para_llevar", true)).toBe("not_picked_up");
    expect(kitchenStatusKey("entregado", "para_llevar", false)).toBe("delivered");
    expect(kitchenStatusKey("entregado", "para_llevar", null)).toBe("delivered");
    // La marca sin el cierre (otro estado) no cambia nada.
    expect(kitchenStatusKey("retirada", "para_llevar", true)).toBe("ready_for_pickup");
  });

  it("paymentStatusKey prioriza el estado del pago sobre el método", () => {
    expect(paymentStatusKey("pagada", "transferencia")).toBe("paid");
    expect(paymentStatusKey("pendiente", "transferencia")).toBe("verifying");
    expect(paymentStatusKey("pendiente", "efectivo")).toBe("pay_on_delivery");
    // 1.7: la tarjeta se cobra con el datáfono del local.
    expect(paymentStatusKey("pendiente", "tarjeta")).toBe("pay_on_site");
    expect(paymentStatusKey("pagada", "tarjeta")).toBe("paid");
    expect(paymentStatusKey(null, null)).toBe("pending");
  });

  it("la etiqueta del pago: nunca si se canceló; en la reserva, si se paga por transferencia o ya se cerró (1.7)", () => {
    const order = (o: Partial<Parameters<typeof showsPaymentBadge>[0]>) => ({
      status: "nueva",
      order_type: "reserva",
      payment_status: "pendiente",
      payment_method: "transferencia",
      ...o,
    });
    expect(showsPaymentBadge(order({}))).toBe(true);
    expect(showsPaymentBadge(order({ status: "cancelada" }))).toBe(false);
    // Reservas de antes de 1.7 o del panel: «pendiente» no dice nada.
    expect(showsPaymentBadge(order({ payment_method: "pendiente" }))).toBe(false);
    expect(showsPaymentBadge(order({ payment_method: "tarjeta" }))).toBe(false);
    expect(
      showsPaymentBadge(order({ payment_method: "tarjeta", payment_status: "pagada" }))
    ).toBe(true);
    expect(
      showsPaymentBadge(order({ payment_method: null, payment_status: "reembolsada" }))
    ).toBe(true);
    for (const type of ["restaurante", "para_llevar", "domicilio"])
      expect(
        showsPaymentBadge(order({ order_type: type, payment_method: "efectivo" }))
      ).toBe(true);
  });

  it("isFinalStatus y orderTypeKey", () => {
    expect(isFinalStatus("entregado")).toBe(true);
    expect(isFinalStatus("preparando")).toBe(false);
    expect(orderTypeKey("para_llevar")).toBe("takeaway");
    expect(orderTypeKey("otro")).toBe("unknown");
  });
});

describe("pedidos recordados en el dispositivo", () => {
  beforeEach(() => {
    vi.stubGlobal("window", { localStorage: fakeStorage() });
  });
  afterEach(() => {
    vi.unstubAllGlobals();
  });

  it("rememberOrder guarda el más nuevo primero, sin duplicar y con tope de 20", () => {
    for (let i = 0; i < 25; i++) rememberOrder(uuidN(i));
    rememberOrder(uuidN(24));
    const ids = trackedOrderIds();
    expect(ids).toHaveLength(20);
    expect(ids[0]).toBe(uuidN(24));
    expect(new Set(ids).size).toBe(20);
  });

  it("deja la línea base de notificaciones en nueva/pendiente", () => {
    const id = uuidN(1);
    rememberOrder(id);
    expect(getNotifBaseline()[id]).toEqual({ s: "nueva", p: "pendiente" });
    expect(activeTrackedIds()).toContain(id);
  });

  it("lo guardado en el dispositivo se sanea: solo uuids vigentes, sin basura ni duplicados (rutas-errores-14)", () => {
    const now = new Date().toISOString();
    const raw = [
      { id: "basura", at: now },
      { id: uuidN(1).toUpperCase(), at: now },
      { id: uuidN(1), at: now },
      { id: uuidN(2), at: "no-es-fecha" },
      { id: uuidN(3), at: "2000-01-01T00:00:00Z" },
      "texto suelto",
      null,
      ...Array.from({ length: 30 }, (_, i) => ({ id: uuidN(100 + i), at: now })),
    ];
    window.localStorage.setItem("ojo_tracked_orders", JSON.stringify(raw));
    const ids = trackedOrderIds();
    expect(ids).toHaveLength(20);
    expect(ids[0]).toBe(uuidN(1));
    expect(ids).not.toContain("basura");
    expect(ids).not.toContain(uuidN(2));
    expect(ids).not.toContain(uuidN(3));
    window.localStorage.setItem("ojo_tracked_orders", "{no es una lista}");
    expect(trackedOrderIds()).toEqual([]);
  });
});
