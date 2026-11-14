import { createClient } from "@/lib/supabase/server";
import { logError } from "@/lib/log";
import { auditQuery, type AuditFilters, type AuditRow } from "@/lib/audit-pure";
import { foldDeletionPhotos, lookupIds, lookupKey } from "@/lib/audit-target-pure";
import { invoiceNumber } from "@/lib/sri-pure";

/** Una página de la bitácora (solo servidor) y la gente que puede aparecer en ella. */
export interface AuditPage {
  rows: AuditRow[];
  nextCursor: string | null;
  people: { id: string; email: string | null }[];
  /** D110: el nombre de una factura o una sucursal, por `lookupKey(tipo, id)`. */
  labels: Record<string, string>;
  degraded: boolean;
}

type Client = Awaited<ReturnType<typeof createClient>>;

/**
 * D110: el número de las facturas y el nombre de las sucursales de la
 * página, leídos con los permisos de quien mira (lo que no puede leer se
 * queda con su id). Un fallo deja la página con los ids, sin degradarla.
 */
async function loadLabels(
  supabase: Client,
  rows: AuditRow[]
): Promise<Record<string, string>> {
  const ids = lookupIds(rows);
  const labels: Record<string, string> = {};
  const [invoices, branches] = await Promise.all([
    ids.electronic_invoice.length
      ? supabase
          .from("electronic_invoices")
          .select("id, establishment_code, emission_point_code, sequential")
          .in("id", ids.electronic_invoice)
      : null,
    ids.branch.length
      ? supabase.from("branches").select("id, name").in("id", ids.branch)
      : null,
  ]);
  if (invoices?.error) logError("gerencia.bitacora.facturas", invoices.error);
  if (branches?.error) logError("gerencia.bitacora.sucursales", branches.error);
  for (const i of invoices?.data ?? []) {
    labels[lookupKey("electronic_invoice", i.id)] = invoiceNumber(
      i.establishment_code,
      i.emission_point_code,
      i.sequential
    );
  }
  for (const b of branches?.data ?? []) labels[lookupKey("branch", b.id)] = b.name;
  return labels;
}

/**
 * Lee la bitácora con `audit_log_list` (G01): la base decide quién la ve y
 * valida los filtros. Un fallo deja `degraded` y una lista vacía (regla C11).
 * D110: la foto de lo borrado se junta con la fila de su función y los
 * objetivos que se pueden nombrar llevan su nombre.
 */
export async function loadAuditLog(filters: AuditFilters): Promise<AuditPage> {
  const supabase = await createClient();
  const [list, people] = await Promise.all([
    supabase.rpc("audit_log_list", { p: auditQuery(filters) }),
    supabase.from("profiles").select("id, email").eq("role", "admin").order("email"),
  ]);
  const result = list.data as
    | { ok: true; rows: AuditRow[]; next_cursor: string | null }
    | { ok: false; error: string }
    | null;
  if (list.error) logError("gerencia.bitacora", list.error);
  if (people.error) logError("gerencia.bitacora.personas", people.error);
  const ok = !list.error && result?.ok === true;
  const rows = ok ? foldDeletionPhotos(result.rows) : [];
  return {
    rows,
    nextCursor: ok ? result.next_cursor : null,
    people: people.data ?? [],
    labels: rows.length ? await loadLabels(supabase, rows) : {},
    degraded: !ok || !!people.error,
  };
}
