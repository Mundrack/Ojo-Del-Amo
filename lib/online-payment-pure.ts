/**
 * 3b: reglas puras de la tarjeta en línea en la web (sin navegador).
 */

/** Minutos sin pago tras los que la base anula un pedido en línea (`cancel_expired_unpaid`, c_online_minutes). */
export const ONLINE_PAYMENT_MINUTES = 20;

/** Lo que el seguimiento sabe de un pedido para ofrecer «Pagar con tarjeta». */
export interface OnlinePayState {
  status: string;
  payment_status: string | null;
  online_payment?: boolean;
  online_status?: string | null;
}

/**
 * ¿El seguimiento ofrece «Pagar con tarjeta»? Un pedido en línea, pendiente,
 * no cancelado y sin un pago aprobado (puede que el anterior se haya
 * cancelado o no se haya terminado).
 */
export function canPayOnline(order: OnlinePayState): boolean {
  return (
    order.online_payment === true &&
    order.payment_status === "pendiente" &&
    order.status !== "cancelada" &&
    order.online_status !== "aprobado"
  );
}

/** Los datos con que PayPhone vuelve a /pago/payphone, o null si faltan o no tienen forma. */
export function payphoneReturn(params: {
  get(name: string): string | null;
}): { id: number; clientTxId: string } | null {
  const id = Number(params.get("id"));
  const clientTxId = params.get("clientTransactionId") ?? "";
  if (!Number.isSafeInteger(id) || id <= 0 || !/^[a-z0-9-]{8,50}$/.test(clientTxId))
    return null;
  return { id, clientTxId };
}
