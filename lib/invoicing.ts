import { createClient } from "@/lib/supabase/server";
import { logError } from "@/lib/log";
import {
  INVOICE_GROUPS,
  type CreditNoteRequestRow,
  type InvoiceCounts,
  type InvoiceRow,
  type InvoicesFilters,
  type UninvoicedRow,
} from "@/lib/invoicing-pure";

/** Una página de Gerencia → Facturación: solo se llena la lista del grupo pedido. */
export interface InvoicesPage {
  invoices: InvoiceRow[];
  uninvoiced: UninvoicedRow[];
  requests: CreditNoteRequestRow[];
  counts: InvoiceCounts;
  nextCursor: string | null;
  degraded: boolean;
}

const NO_COUNTS = Object.fromEntries(INVOICE_GROUPS.map((g) => [g, 0])) as InvoiceCounts;

/**
 * La lista de Gerencia → Facturación (3.2) con `invoices_list`: la base
 * decide quién la ve (el dueño o invoices.view), filtra, pagina de 50 en 50
 * y calcula la urgencia de cada fila. Un fallo deja `degraded` (regla C11).
 */
export async function loadInvoicesPage(f: InvoicesFilters): Promise<InvoicesPage> {
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("invoices_list", {
    p: {
      group: f.group,
      from: f.from,
      to: f.to,
      q: f.q,
      environment: f.environment,
      cursor: f.cursor,
    },
  });
  const r = data as {
    ok?: boolean;
    error?: string;
    rows?: unknown[];
    counts?: InvoiceCounts;
    next_cursor?: string | null;
  } | null;
  const empty: InvoicesPage = {
    invoices: [],
    uninvoiced: [],
    requests: [],
    counts: NO_COUNTS,
    nextCursor: null,
    degraded: true,
  };
  if (error || !r?.ok) {
    logError("gerencia.facturacion", error ?? { message: r?.error ?? "sin respuesta" });
    return empty;
  }
  const rows = r.rows ?? [];
  return {
    ...empty,
    invoices:
      f.group !== "sin_comprobante" && f.group !== "notas"
        ? (rows as InvoiceRow[]).map((i) => ({ ...i, total: Number(i.total) }))
        : [],
    uninvoiced:
      f.group === "sin_comprobante"
        ? (rows as UninvoicedRow[]).map((u) => ({ ...u, total: Number(u.total) }))
        : [],
    requests:
      f.group === "notas"
        ? (rows as CreditNoteRequestRow[]).map((q) => ({
            ...q,
            amount: q.amount == null ? null : Number(q.amount),
            invoice: {
              ...q.invoice,
              total: Number(q.invoice.total),
              // Una base sin la migración 20261028018000 no manda los intentos.
              attempts: q.invoice.attempts ?? [],
            },
          }))
        : [],
    counts: { ...NO_COUNTS, ...r.counts },
    nextCursor: r.next_cursor ?? null,
    degraded: false,
  };
}
