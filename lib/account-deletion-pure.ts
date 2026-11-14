/**
 * «Eliminar mi cuenta» (LOPDP, Fase 4): lo que la web muestra después de que
 * `delete_my_account` borró la cuenta. Puro, para el panel de la cuenta y sus
 * pruebas.
 */

/** Lo que devuelve `delete_my_account` cuando sale bien, además de `ok`. */
export interface AccountDeletion {
  orders_anonymized?: number;
  reservations_anonymized?: number;
  receipts_queued?: number;
  /** Las facturas electrónicas que se conservan por obligación tributaria. */
  invoices_kept?: number;
  /** El aviso redactado por la base cuando quedan facturas (solo entonces). */
  invoices_notice?: string | null;
}

/**
 * F-369: el aviso de las facturas que se conservan (7 años, por obligación
 * tributaria) tal como lo redactó la base, para mostrarlo sin reescribirlo
 * (C7). Null si la respuesta no salió bien o no trae aviso (sin facturas).
 */
export function deletionNotice(result: unknown): string | null {
  if (!result || typeof result !== "object") return null;
  const r = result as { ok?: unknown; invoices_notice?: unknown };
  if (r.ok !== true || typeof r.invoices_notice !== "string") return null;
  const notice = r.invoices_notice.trim();
  return notice ? notice : null;
}
