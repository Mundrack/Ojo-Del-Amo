import { createClient } from "@/lib/supabase/server";
import { logError } from "@/lib/log";
import {
  okData,
  sortSessions,
  type CashContext,
  type CashSessionRow,
  type CashVoidsReport,
  type GrantsOverview,
} from "@/lib/cash-pure";

/** Todo lo de Gerencia → Caja que la persona puede ver (solo servidor). */
export interface CashData {
  context: CashContext | null;
  sessions: CashSessionRow[] | null;
  grants: GrantsOverview | null;
  /** G05b: anulaciones en efectivo y alertas (quien ve las finanzas). */
  voids: CashVoidsReport | null;
  degraded: boolean;
}

/** Días de anulaciones que muestra la pantalla. */
const VOIDS_DAYS = 30;

/**
 * Lee el turno propio, los turnos para revisar y los permisos temporales
 * (G05), cada uno solo si la persona tiene su permiso: la base vuelve a
 * decidir y nunca entrega el esperado antes del conteo.
 */
export async function loadCashData(want: {
  context: boolean;
  sessions: boolean;
  grants: boolean;
  voids: boolean;
}): Promise<CashData> {
  const supabase = await createClient();
  const [context, sessions, grants, voids] = await Promise.all([
    want.context ? supabase.rpc("my_cash_context") : null,
    want.sessions ? supabase.rpc("cash_sessions_overview") : null,
    want.grants ? supabase.rpc("temporary_grants_overview") : null,
    want.voids ? supabase.rpc("cash_voids_report", { p: { days: VOIDS_DAYS } }) : null,
  ]);
  const failed = [context, sessions, grants, voids].filter(
    (r) => r !== null && (r.error || !okData(r.data))
  );
  failed.forEach((r, i) => logError(`gerencia.caja.${i}`, r?.error ?? r?.data));
  const sessionRows = sessions
    ? okData<{ sessions: CashSessionRow[] }>(sessions.data)
    : null;
  return {
    context: context ? okData<CashContext>(context.data) : null,
    sessions: sessionRows ? sortSessions(sessionRows.sessions ?? []) : null,
    grants: grants ? okData<GrantsOverview>(grants.data) : null,
    voids: voids ? okData<CashVoidsReport>(voids.data) : null,
    degraded: failed.length > 0,
  };
}
