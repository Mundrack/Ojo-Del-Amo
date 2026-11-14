import type { ReservationRow } from "@/lib/admin-reservations-pure";

/**
 * La devolución del anticipo y «No llegó» en el panel (B11.5): solo lo que la
 * pantalla necesita para ofrecerlos. La base lo vuelve a mirar todo
 * (`request_reservation_refund`, `decide_reservation_refund`,
 * `close_no_show_reservation`).
 */

/** Una devolución del anticipo, pedida o decidida. */
export interface ReservationRefund {
  id: string;
  amount: number;
  method: "efectivo" | "transferencia";
  status: "pendiente" | "autorizada" | "rechazada" | "vencida";
  reason_code: string;
  requested_at: string;
}

/** La devolución del anticipo que espera que la autoricen, si hay. */
export function pendingRefund(r: ReservationRow): ReservationRefund | null {
  return (r.refunds ?? []).find((q) => q.status === "pendiente") ?? null;
}

/**
 * F-189: lo que queda del anticipo para devolver o retener (lo calcula la
 * base, `advance_unused`); sin ese dato, lo verificado.
 */
export function advanceLeft(r: ReservationRow, verified: number): number {
  return r.advance_unused == null ? verified : Number(r.advance_unused);
}

/**
 * ¿Se ofrecen la devolución y «No llegó»? En una reserva abierta, o en una
 * cerrada a la que le quedó anticipo sin usar (F-189).
 */
export function canSettleAdvance(r: ReservationRow, verified: number): boolean {
  return (
    r.status === "abierta" || (r.status === "cerrada" && advanceLeft(r, verified) > 0)
  );
}

/**
 * ¿Se ofrece «No llegó»? Ya pasó la hora y ninguna cuenta sin cobrar está en
 * la cocina; las cobradas se quedan (F-189). En una reserva cerrada, solo si
 * le queda anticipo (la base lo vuelve a mirar).
 */
export function canMarkNoShow(
  r: ReservationRow,
  verified: number,
  now: Date = new Date()
): boolean {
  if (new Date(r.reserved_at).getTime() >= now.getTime()) return false;
  if (r.status === "cerrada") return advanceLeft(r, verified) > 0;
  return (
    r.status === "abierta" &&
    r.accounts.every((a) => {
      const o = a.orders[0];
      return (
        !o ||
        o.status === "cancelada" ||
        o.payment_status !== "pendiente" ||
        o.status === "nueva"
      );
    })
  );
}

/** F-192: cómo se pagó el anticipo (lo verificado, por forma de pago). */
export function advancePaidWith(r: ReservationRow): { method: string; amount: number }[] {
  const by = new Map<string, number>();
  for (const p of r.payments) {
    if (p.status === "verificado")
      by.set(p.method, (by.get(p.method) ?? 0) + Number(p.amount));
  }
  return [...by].map(([method, amount]) => ({ method, amount }));
}

/** F-192: la forma de devolver que se propone: en efectivo solo si se pagó todo en efectivo. */
export function suggestedRefundMethod(r: ReservationRow): "efectivo" | "transferencia" {
  const paid = advancePaidWith(r);
  return paid.length > 0 && paid.every((p) => p.method === "efectivo")
    ? "efectivo"
    : "transferencia";
}
