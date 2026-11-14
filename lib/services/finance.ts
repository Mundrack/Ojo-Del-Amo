import type { SupabaseClient } from "@supabase/supabase-js";
import type { Database } from "@/lib/database.types";
import { friendlyError } from "@/lib/errors";
import {
  parseDayDetail,
  parseRangeBreakdown,
  type DayDetail,
  type RangeBreakdown,
} from "@/lib/finance-modal-pure";

/**
 * Lecturas de los modales de Finanzas (H31a). Postgres agrega los pedidos y
 * las compras (`finance_range_breakdown`, `finance_day_detail`), así un rango
 * largo no se corta en el tope de filas de PostgREST. Reciben el cliente de
 * quien llama, igual que `lib/services/expenses.ts`.
 *
 * Quien llama revisa `ok`: con `false`, `message` es el del servidor tal cual
 * o, si falló la red, el mensaje amable de `friendlyError`.
 */
type Client = SupabaseClient<Database>;

export type FinanceRead<T> = { ok: true; data: T } | { ok: false; message: string };

function unwrap<T>(
  data: unknown,
  error: unknown,
  parse: (raw: unknown) => T | null
): FinanceRead<T> {
  if (error) return { ok: false, message: friendlyError(error) };
  const parsed = parse(data);
  if (parsed) return { ok: true, data: parsed };
  const message = (data as { message?: unknown } | null)?.message;
  return {
    ok: false,
    message: typeof message === "string" ? message : friendlyError(null),
  };
}

/** Ingresos, reparto y compras de stock entre dos fechas de Ecuador (ambas incluidas). */
export async function fetchRangeBreakdown(
  supabase: Client,
  fromKey: string,
  toKey: string
): Promise<FinanceRead<RangeBreakdown>> {
  const { data, error } = await supabase.rpc("finance_range_breakdown", {
    p_from: fromKey,
    p_to: toKey,
  });
  return unwrap(data, error, parseRangeBreakdown);
}

/** Todos los pedidos no cancelados y las compras del restaurante de un día de Ecuador. */
export async function fetchDayDetail(
  supabase: Client,
  dayKey: string
): Promise<FinanceRead<DayDetail>> {
  const { data, error } = await supabase.rpc("finance_day_detail", { p_day: dayKey });
  return unwrap(data, error, parseDayDetail);
}
