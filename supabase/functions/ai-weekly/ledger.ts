// El gasto de la IA en la base para la Edge Function (docs/16 §8): la
// reserva y el registro de cada llamada son los de `_shared/ai/ledger.ts`
// (los mismos que usa `npm run ai:week`), con el cliente de service_role: la
// misma sesión abre y cierra cada reserva, como exige la base. Además, la
// duración de cada llamada queda en los registros de la función (y en
// `ai_runs.duration_ms`), con el motivo si se frenó o no sirvió (también en
// `ai_runs.note`, fila 1.8): así un reintento que no cupo no se lee como un
// problema de tiempo. Desde D85 (F-343), lo que se mandó y lo que volvió en
// cada llamada se guarda en `ai_run_io` (`ai_save_run_io`, solo
// service_role); si no se puede, queda en los registros y el paso sigue.
import type { SupabaseClient } from "jsr:@supabase/supabase-js@2.117.3";
import { dbLedger, dbRunIo } from "../_shared/ai/ledger.ts";
import type { RunIo } from "../_shared/ai/run-io.ts";
import type { RunRecord, StepDeps } from "../_shared/ai/run-step.ts";

/** Reservar antes de llamar, anotar después y guardar la copia, con la semana a la que se anota el gasto. */
export function ledgerFor(
  admin: SupabaseClient,
  week: string
): Required<Pick<StepDeps, "onRun" | "reserve" | "onIo">> {
  const rpc = (fn: string, params: { p: Record<string, unknown> }) =>
    admin.rpc(fn, params);
  const db = dbLedger(rpc, week);
  const io = dbRunIo(rpc);
  return {
    reserve: db.reserve,
    onRun(run: RunRecord) {
      if (run.duration_ms !== undefined)
        console.log(
          JSON.stringify({
            ai_run: run.step,
            model: run.model,
            status: run.status,
            ms: run.duration_ms,
            ...(run.note ? { note: run.note } : {}),
          })
        );
      return db.onRun(run);
    },
    async onIo(copy: RunIo) {
      try {
        await io.onIo(copy);
      } catch (err) {
        // Sin el contenido: solo la corrida y el motivo de la base.
        console.error(
          JSON.stringify({ ai_run_io: copy.runId, error: (err as Error).message })
        );
      }
    },
  };
}
