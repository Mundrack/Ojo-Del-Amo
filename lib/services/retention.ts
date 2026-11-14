import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import { rpcFailure } from "@/lib/errors";
import type { QueuedReceipt, RetentionRunCounts } from "@/lib/retention-pure";
import type { RpcResult } from "@/lib/types";

/**
 * Acciones de la política de conservación desde el panel (H31b). Supabase no
 * deja borrar objetos de Storage desde SQL, así que la cola de comprobantes la
 * procesa el admin con la API; la anonimización la decide la base con sus
 * plazos (`anonymize_old_orders` sin argumentos). Desde F-373 la cola se
 * marca solo con `mark_receipts_removed` (la base lo deja en la bitácora):
 * nadie la escribe por la API.
 */
const RECEIPTS_BUCKET = "payment-receipts";
const DELETE_BATCH = 50;

export interface ReceiptsCleanup {
  removed: number;
  /** Dónde falló: al borrar del bucket o al marcar la cola. */
  failedAt: "storage" | "queue" | null;
  error: unknown;
}

/**
 * Borra los comprobantes en tandas de 50 y marca cada tanda como procesada.
 * Si la base no la marca, `error` lleva su `message` como error de negocio
 * (`rpcFailure`), para mostrarlo tal cual.
 */
export async function deleteQueuedReceipts(
  queue: QueuedReceipt[]
): Promise<ReceiptsCleanup> {
  const supabase = await loadBrowserClient();
  let removed = 0;
  for (let i = 0; i < queue.length; i += DELETE_BATCH) {
    const batch = queue.slice(i, i + DELETE_BATCH);
    const { error } = await supabase.storage
      .from(RECEIPTS_BUCKET)
      .remove(batch.map((q) => q.path));
    if (error) return { removed, failedAt: "storage", error };
    const { data, error: markError } = await supabase.rpc("mark_receipts_removed", {
      p_ids: batch.map((q) => q.id),
    });
    if (markError) return { removed, failedAt: "queue", error: markError };
    const marked = (data as RpcResult<{ marked: number }> | null) ?? null;
    if (!marked?.ok) return { removed, failedAt: "queue", error: rpcFailure(marked) };
    removed += batch.length;
  }
  return { removed, failedAt: null, error: null };
}

/** Aplica la conservación ahora, con los plazos de Configuración. */
export async function runRetentionNow(): Promise<{
  result: RpcResult<RetentionRunCounts> | null;
  error: unknown;
}> {
  const supabase = await loadBrowserClient();
  const { data, error } = await supabase.rpc("anonymize_old_orders");
  return { result: (data as RpcResult<RetentionRunCounts> | null) ?? null, error };
}
