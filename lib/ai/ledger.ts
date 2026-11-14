/**
 * El gasto de la IA en la base (docs/16 §8, arreglo del 2026-10-15): antes
 * de cada llamada, `ai_reserve` reserva su peor caso bajo un candado por
 * negocio y solo si cabe en el tope semanal y en el mensual (fila 1.8),
 * contando lo de todas las invocaciones (el cron del lunes y los botones del
 * dueño); después, `ai_log_run` cierra la reserva con el costo real y
 * devuelve lo gastado en la semana y en el mes. La variante y la reescritura
 * apartan aparte el peor caso de su crítico (`followup_usd`), que la base
 * suelta al cerrar la reserva. Si la base no responde, el paso se detiene:
 * sin anotar no se gasta. La base solo deja cerrar una reserva a quien la
 * abrió, así que la reserva y su cierre van siempre con la misma sesión. Lo
 * comparten la Edge Function `ai-weekly` (con service_role) y `npm run
 * ai:week` (con la sesión del dueño): cada una dice cómo llamar a una RPC.
 * Aquí no hay `node:` ni Supabase (va al espejo de Deno).
 */
import { BudgetExceeded, type BudgetKind } from "./budget.ts";
import type { RunIo } from "./run-io.ts";
import { StopRun, type RunLogged, type RunRecord, type StepDeps } from "./run-step.ts";
import { fitText } from "./schemas.ts";

/**
 * El largo de la nota en la base (`ai_runs.note`, `ai_runs_note_check` y
 * `ai_log_run`): lo que se pasa se recorta aquí, contado como `char_length`,
 * para que una nota larga nunca impida anotar el gasto.
 */
export const RUN_NOTE_MAX_CHARS = 300;

/** Las RPC del gasto y, desde D85, la de la copia de lo enviado y lo recibido. */
type LedgerFn = "ai_reserve" | "ai_log_run" | "ai_save_run_io";

/** Cómo se llama a una RPC del gasto, con la forma de supabase-js: lo que responde y el error, si hubo. */
export type LedgerRpc = (
  fn: LedgerFn,
  params: { p: Record<string, unknown> }
) => PromiseLike<{ data: unknown; error: { message: string } | null }>;

/** El `cap` de `ai_reserve` cuando frena, como lo nombra el presupuesto local. */
const CAP_KINDS: Readonly<Record<string, BudgetKind>> = {
  mensual: "monthly",
  semanal: "weekly",
  traduccion: "translation",
};

type Answer =
  | { ok: true; id?: string; spent: number; monthSpent?: number }
  | { ok: false; error: string; message: string; cap?: string };

/** La RPC como `{ok, …}`: un error de red o de SQL, o una respuesta sin forma, es `{ok:false}` con el motivo. */
async function call(
  rpc: LedgerRpc,
  fn: LedgerFn,
  p: Record<string, unknown>
): Promise<Answer> {
  let res: Awaited<ReturnType<LedgerRpc>>;
  try {
    res = await rpc(fn, { p });
  } catch (err) {
    return {
      ok: false,
      error: "server_error",
      message: `${fn}: ${(err as Error).message}`,
    };
  }
  if (res.error)
    return { ok: false, error: "server_error", message: `${fn}: ${res.error.message}` };
  const data = res.data as Record<string, unknown> | null;
  if (!data || typeof data !== "object")
    return { ok: false, error: "server_error", message: `${fn}: sin respuesta.` };
  if (data.ok === true)
    return {
      ok: true,
      id: typeof data.id === "string" ? data.id : undefined,
      spent: Number(data.week_spent),
      // Una base sin la migración del mensual no lo manda: entonces no se sincroniza.
      ...(data.month_spent === undefined ? {} : { monthSpent: Number(data.month_spent) }),
    };
  return {
    ok: false,
    error: typeof data.error === "string" ? data.error : "server_error",
    message: typeof data.message === "string" ? data.message : `${fn}: sin motivo.`,
    ...(typeof data.cap === "string" ? { cap: data.cap } : {}),
  };
}

/** Reservar antes de llamar y anotar después, con la semana a la que se anota el gasto. */
export function dbLedger(
  rpc: LedgerRpc,
  week: string
): Required<Pick<StepDeps, "onRun" | "reserve">> {
  return {
    async reserve(hold) {
      const r = await call(rpc, "ai_reserve", { week_start: week, ...hold });
      if (r.ok && r.id) return { id: r.id };
      // El tope de la base es un tope, no un fallo: el panel lo muestra así,
      // con cuál frenó (`cap`; «traduccion» desde B7.1).
      if (!r.ok && r.error === "tope")
        throw new BudgetExceeded(CAP_KINDS[r.cap ?? ""] ?? "weekly", r.message);
      throw new Error(r.ok ? "ai_reserve: no devolvió la reserva." : r.message);
    },
    async onRun(run: RunRecord): Promise<RunLogged> {
      // La nota (por qué se frenó o no sirvió) queda en ai_runs.note, recortada a su largo.
      const { note, ...row } = run;
      const r = await call(rpc, "ai_log_run", {
        week_start: week,
        ...row,
        ...(note ? { note: fitText(note, RUN_NOTE_MAX_CHARS) } : {}),
      });
      if (!r.ok)
        throw new StopRun(
          `No se pudo anotar el gasto de la IA: ${r.message}`,
          "registro"
        );
      return {
        spent: r.spent,
        ...(r.monthSpent === undefined ? {} : { monthSpent: r.monthSpent }),
      };
    },
  };
}

/**
 * D85 (F-343): guarda lo que se mandó a la IA y lo que volvió en cada corrida
 * (`ai_save_run_io`, solo service_role: la Edge Function `ai-weekly`; `npm
 * run ai:week`, con la sesión del dueño, no la usa). Si la base no la
 * guarda, lanza con su motivo y `run-step.ts` sigue con el paso.
 */
export function dbRunIo(rpc: LedgerRpc): Required<Pick<StepDeps, "onIo">> {
  return {
    async onIo(io: RunIo) {
      const r = await call(rpc, "ai_save_run_io", {
        run_id: io.runId,
        payload: io.payload,
        response: io.response,
      });
      if (!r.ok) throw new Error(r.message);
    },
  };
}
