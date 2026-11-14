import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import type { IsolatedClient } from "@/lib/services/isolated-auth";
import { authorizedRpc } from "@/lib/services/authorize";
import type { ServiceResult } from "@/lib/services/settings";
import type { RpcResult } from "@/lib/types";

/**
 * El anticipo de una reserva (B11.5): pedir devolverlo (con la sesión del
 * panel), autorizarlo o rechazarlo y cerrar como «No llegó» (con el cliente
 * de quien autoriza, `withAuthorizer`). La base decide todo: la política de
 * las 48 horas, quién autoriza y lo que se cancela.
 */
export type RefundMethod = "transferencia" | "efectivo";

/** Paso 1: quien cobra pide devolver todo el anticipo. */
export async function requestReservationRefund(input: {
  reservationId: string;
  method: RefundMethod;
  reasonCode: string;
  note: string;
}): Promise<ServiceResult> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("request_reservation_refund", {
    p: {
      reservation_id: input.reservationId,
      method: input.method,
      reason_code: input.reasonCode,
      note: input.note.trim() || null,
    },
  });
  return { result: (data as RpcResult | null) ?? null, error };
}

/** Paso 2: otra persona con permiso, o el dueño, la autoriza o la rechaza (con nota). */
export function decideReservationRefund(
  client: IsolatedClient,
  input: { requestId: string; approve: boolean; note: string }
): Promise<ServiceResult> {
  return authorizedRpc(client, "decide_reservation_refund", {
    p: {
      request_id: input.requestId,
      approve: input.approve,
      note: input.note.trim() || null,
    },
  });
}

/** Pasada la hora y sin cuentas cobradas: «No llegó» y el anticipo se retiene. */
export function closeNoShowReservation(
  client: IsolatedClient,
  input: { reservationId: string; note: string }
): Promise<ServiceResult> {
  return authorizedRpc(client, "close_no_show_reservation", {
    p: { reservation_id: input.reservationId, note: input.note.trim() || null },
  });
}
