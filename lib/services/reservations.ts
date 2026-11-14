import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import type { CreateOrderError } from "@/lib/types";
import type {
  CreateReservationAccount,
  CreateReservationPayload,
} from "@/lib/reservation-payload-pure";

/**
 * Las llamadas de la reserva por cuentas desde la web (6.1, parte B): crearla
 * con `create_reservation`. Los componentes y los hooks no tocan `supabase`
 * directamente (H06b).
 */

/** El pedido de cada cuenta con platos, en el orden de las cuentas. */
export interface ReservationOrder {
  id: string;
  name: string;
  total: number;
}

/** Respuesta de `create_reservation` (docs/02): la reserva y sus pedidos, o el motivo. */
export type CreateReservationResult =
  | {
      ok: true;
      reservation_id: string;
      orders: ReservationOrder[];
      total: number;
      /** Lo que se paga ahora, ya calculado por la base (todo o la mitad). */
      advance_due: number;
      /** El mismo intento ya había entrado (DR42). */
      duplicate?: boolean;
    }
  | {
      ok: false;
      error: CreateOrderError | "forbidden" | "cash_session_required";
      /** Mensaje ya redactado para mostrarle al cliente. */
      message: string;
      /** La cuenta que falló, si fue el pedido de una cuenta. */
      account?: string;
      item?: string;
      ingredient?: string;
    };

/** `create_reservation`: el error de red/Postgres aparte del rechazo de negocio (regla 5). */
export async function createReservation(
  reservation: CreateReservationPayload,
  accounts: CreateReservationAccount[]
): Promise<{ result: CreateReservationResult | null; error: unknown }> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("create_reservation", {
    p_reservation: reservation,
    p_accounts: accounts,
  });
  return { result: (data as CreateReservationResult | null) ?? null, error };
}
