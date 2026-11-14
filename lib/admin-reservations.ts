import { createClient } from "@/lib/supabase/server";
import { logError } from "@/lib/log";
import { rowsOrDegraded } from "@/lib/query-result";
import {
  RESERVATION_DETAIL_SELECT,
  RESERVATION_LIST_SELECT,
  RESERVATIONS_PAGE_SIZE,
  type ReservationRow,
} from "@/lib/admin-reservations-pure";

/**
 * Lectura de Panel → Órdenes → Reservas (6.1, parte B-3; solo servidor). La
 * base filtra por la sucursal de quien mira (RLS de `reservations`, la misma
 * regla de Órdenes: sin el historial, solo lo vigente). Un fallo deja
 * `degraded` (regla C11).
 */

/** Cuántas abiertas de días anteriores se muestran (las que alguien tiene que resolver). */
const EARLIER_PAGE_SIZE = 30;

export interface ReservationsLists {
  /** Las de hoy en adelante, de la más próxima a la más lejana. */
  upcoming: ReservationRow[];
  /** Las de días anteriores que siguen abiertas, de la más reciente a la más vieja. */
  earlier: ReservationRow[];
  /** F-220: las cerradas a las que les quedó anticipo sin usar (devolverlo o retenerlo). */
  leftover: ReservationRow[];
  degraded: boolean;
}

/**
 * Las reservas abiertas, en dos listas (revisión de B, #4): las de hoy en
 * adelante y, aparte, las de días anteriores que siguen abiertas. Así una
 * vieja sin resolver no empuja fuera de la lista a las que vienen.
 */
export async function loadReservations(dayStart: string): Promise<ReservationsLists> {
  const supabase = await createClient();
  const open = () =>
    supabase.from("reservations").select(RESERVATION_LIST_SELECT).eq("status", "abierta");
  const [next, past, rest] = await Promise.all([
    open()
      .gte("reserved_at", dayStart)
      .order("reserved_at", { ascending: true })
      .limit(RESERVATIONS_PAGE_SIZE),
    open()
      .lt("reserved_at", dayStart)
      .order("reserved_at", { ascending: false })
      .limit(EARLIER_PAGE_SIZE),
    // F-220: el saldo lo calcula la base (advance_unused, null a quien no cobra).
    supabase
      .from("reservations")
      .select(RESERVATION_LIST_SELECT)
      .eq("status", "cerrada")
      .gt("advance_unused", 0)
      .order("reserved_at", { ascending: false })
      .limit(EARLIER_PAGE_SIZE),
  ]);
  const upcoming = rowsOrDegraded<ReservationRow>("reservas", {
    data: next.data as ReservationRow[] | null,
    error: next.error,
  });
  const earlier = rowsOrDegraded<ReservationRow>("reservas.anteriores", {
    data: past.data as ReservationRow[] | null,
    error: past.error,
  });
  const leftover = rowsOrDegraded<ReservationRow>("reservas.saldo", {
    data: rest.data as ReservationRow[] | null,
    error: rest.error,
  });
  return {
    upcoming: upcoming.rows,
    earlier: earlier.rows,
    leftover: leftover.rows,
    degraded: upcoming.degraded || earlier.degraded || leftover.degraded,
  };
}

/** Una reserva con sus cuentas, sus platos y sus pagos; null si no existe o no se ve. */
export async function loadReservation(
  id: string
): Promise<{ reservation: ReservationRow | null; degraded: boolean }> {
  const supabase = await createClient();
  const { data, error } = await supabase
    .from("reservations")
    .select(RESERVATION_DETAIL_SELECT)
    .eq("id", id)
    .maybeSingle();
  if (error) logError("reservas.detalle", error);
  return { reservation: (data as ReservationRow | null) ?? null, degraded: !!error };
}

/** Cuántas reservas abiertas nadie abrió todavía (la pestaña titila). */
export async function countUnseenReservations(): Promise<number> {
  const supabase = await createClient();
  const { count, error } = await supabase
    .from("reservations")
    .select("id", { count: "exact", head: true })
    .eq("status", "abierta")
    .is("seen_at", null);
  if (error) logError("reservas.sin_ver", error);
  return count ?? 0;
}
