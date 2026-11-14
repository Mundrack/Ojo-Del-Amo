/**
 * Los tipos de una llamada del lote (H22; aparte de `run-step.ts` por su
 * tamaño desde B8.2, que los reexporta): lo que se anota en `ai_runs`, lo que
 * necesita cada paso y el error que lo detiene. Sin `node:` ni Supabase (va al
 * espejo de Deno).
 */
import type { Budget } from "./budget.ts";
import type { AiProvider } from "./provider.ts";
import type { RunIo } from "./run-io.ts";

export interface RunRecord {
  step: string;
  model: string;
  input_tokens: number;
  output_tokens: number;
  cost_usd: number;
  status: "ok" | "fallido" | "tope" | "omitido";
  /** Cuánto tardó la llamada (ms), para medir el tiempo del lote (`ai_runs.duration_ms`). */
  duration_ms?: number;
  /** La reserva de `ai_reserve` que este registro cierra con el costo real. */
  reservation_id?: string;
  /** Por qué se frenó o no sirvió la llamada: va a `ai_runs.note` y a los registros de la función. */
  note?: string;
}

/** Lo que devuelve quien anota la corrida: lo gastado en la semana y en el mes según la base. */
export interface RunLogged {
  spent?: number;
  monthSpent?: number;
}

export interface StepDeps {
  provider: AiProvider;
  budget: Budget;
  onRun?: (run: RunRecord) => Promise<RunLogged | void> | RunLogged | void;
  /**
   * Reserva el peor caso en la base antes de llamar (`ai_reserve`, docs/16
   * §8): ahí se miran el tope semanal y el mensual con lo de todas las
   * invocaciones. Lanza `BudgetExceeded` si no cabe. Sin esto (la evaluación
   * y las pruebas) solo cuenta el presupuesto local.
   */
  reserve?: (hold: {
    step: string;
    model: string;
    usd: number;
    /** El peor caso del crítico que sigue: la base lo suelta al anotar la llamada. */
    followup_usd?: number;
  }) => Promise<{ id: string }>;
  /**
   * Hora límite (ms desde 1970) de la invocación: la fija la Edge Function
   * por su tope de tiempo (`EDGE_RUN_BUDGET_MS`); sin ella no hay límite.
   */
  deadline?: number;
  /** Lo más que puede durar cada llamada (ms), con o sin `deadline` (los scripts de Node lo fijan). */
  callTimeoutMs?: number;
  /**
   * D85 (F-343): guarda lo que se mandó y lo que volvió en cada llamada con
   * reserva, después de anotar su gasto (`ai_save_run_io`; solo la Edge
   * Function). Es lo mejor posible: si falla, el paso sigue.
   */
  onIo?: (io: RunIo) => Promise<void> | void;
}

/** La salida validada de un paso y la corrida que la produjo (B8.2). */
export interface StepOutput {
  output: unknown;
  /**
   * La fila de `ai_runs` del intento que se aceptó (su reserva): así cada
   * propuesta sabe de qué llamada salió. Sin reserva (la evaluación y las
   * pruebas) no hay.
   */
  runId?: string;
}

/**
 * Detiene el paso. `kind`: un tope de gasto («tope»), el registro del gasto
 * en la base que no respondió («registro»: sin anotar no se gasta) u otra
 * causa («fallo»).
 */
export class StopRun extends Error {
  readonly kind: "tope" | "registro" | "fallo";
  constructor(message: string, kind: "tope" | "registro" | "fallo" = "fallo") {
    super(message);
    this.kind = kind;
    this.name = "StopRun";
  }
}
