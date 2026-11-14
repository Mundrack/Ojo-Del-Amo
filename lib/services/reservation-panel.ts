import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import type { IsolatedClient } from "@/lib/services/isolated-auth";
import { authorizedRpc } from "@/lib/services/authorize";
import type { ServiceResult } from "@/lib/services/settings";
import type { Json } from "@/lib/database.types";
import type { CreateOrderItem } from "@/lib/order-payload-pure";
import type { RpcResult } from "@/lib/types";

/**
 * Las acciones del panel sobre una reserva por cuentas (6.1, parte B-3): la
 * base decide todo (permisos, montos y estados) y devuelve su `message`, que
 * el panel muestra tal cual. Los componentes no tocan `supabase`.
 */

const asResult = (data: unknown, error: unknown): ServiceResult => ({
  result: (data as RpcResult | null) ?? null,
  error,
});

/** La primera persona que abre la reserva la marca vista (la pestaña deja de titilar). */
export async function markReservationSeen(reservationId: string): Promise<ServiceResult> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("mark_reservation_seen", {
    p_reservation: reservationId,
  });
  return asResult(data, error);
}

/** Agrega platos a una cuenta: se suman a su pedido o nace el de una cuenta vacía. */
export async function addOrderItems(
  accountId: string,
  items: CreateOrderItem[],
  healthConsent: boolean
): Promise<ServiceResult> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("add_order_items", {
    p: { account_id: accountId, items, health_consent: healthConsent } as unknown as Json,
  });
  return asResult(data, error);
}

/** Dividir al llegar (22-oct): una cuenta nueva, sin platos, en la reserva. */
export async function addReservationAccount(
  reservationId: string,
  name: string
): Promise<ServiceResult> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("add_reservation_account", {
    p: { reservation_id: reservationId, name: name.trim() },
  });
  return asResult(data, error);
}

/** Cambia el nombre de una cuenta sin cobrar (y el de su pedido). */
export async function renameReservationAccount(
  accountId: string,
  name: string
): Promise<ServiceResult> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("rename_reservation_account", {
    p: { account_id: accountId, name: name.trim() },
  });
  return asResult(data, error);
}

/** Pasa un plato, o algunas porciones, a otra cuenta de la misma reserva. */
export async function moveReservationItem(input: {
  itemId: string;
  accountId: string;
  quantity: number;
}): Promise<ServiceResult> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("move_reservation_item", {
    p: { item_id: input.itemId, account_id: input.accountId, quantity: input.quantity },
  });
  return asResult(data, error);
}

/** Un pago hecho en el local («Pagos de la reserva»), verificado al registrarse. */
export async function registerReservationPayment(input: {
  reservationId: string;
  amount: number;
  method: string;
  note: string;
}): Promise<ServiceResult> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("register_reservation_payment", {
    p: {
      reservation_id: input.reservationId,
      amount: input.amount,
      method: input.method,
      note: input.note.trim() || null,
    },
  });
  return asResult(data, error);
}

/** Verifica o rechaza (con el motivo) la transferencia que mandó la web. */
export async function verifyReservationPayment(input: {
  paymentId: string;
  approve: boolean;
  reason: string;
}): Promise<ServiceResult> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("verify_reservation_payment", {
    p: {
      payment_id: input.paymentId,
      approve: input.approve,
      reason: input.reason.trim() || null,
    },
  });
  return asResult(data, error);
}

/**
 * Cancela una reserva sin dinero verificado: con el cliente de QUIEN
 * AUTORIZA (su contraseña de hace menos de 5 minutos, R35), el motivo de la
 * lista y su nota, como cancelar un pedido.
 */
export function cancelReservation(
  client: IsolatedClient,
  input: { reservationId: string; reasonCode: string; note: string }
): Promise<ServiceResult> {
  return authorizedRpc(client, "cancel_reservation", {
    p: {
      reservation_id: input.reservationId,
      reason_code: input.reasonCode,
      note: input.note.trim() || null,
    },
  });
}

/** B6.7: cambia la fecha de una reserva que la cocina no empezó (la base valida la ventana). */
export async function rescheduleReservation(
  reservationId: string,
  reservationAt: string
): Promise<ServiceResult> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("reschedule_reservation", {
    p: { reservation_id: reservationId, reservation_at: reservationAt },
  });
  return asResult(data, error);
}

/**
 * B6.7: cancela una cuenta sola, como cancelar la reserva: con el cliente de
 * QUIEN AUTORIZA (R35), el motivo de la lista y su nota. Su parte del
 * anticipo pasa a las otras cuentas (la base lo reparte o se niega).
 */
export function cancelReservationAccount(
  client: IsolatedClient,
  input: { accountId: string; reasonCode: string; note: string }
): Promise<ServiceResult> {
  return authorizedRpc(client, "cancel_reservation_account", {
    p: {
      account_id: input.accountId,
      reason_code: input.reasonCode,
      note: input.note.trim() || null,
    },
  });
}

/** B6.7: junta una cuenta con otra de la misma reserva (todos sus platos pasan). */
export async function mergeReservationAccounts(
  fromAccountId: string,
  toAccountId: string
): Promise<ServiceResult> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("merge_reservation_accounts", {
    p: { from_account_id: fromAccountId, to_account_id: toAccountId },
  });
  return asResult(data, error);
}
