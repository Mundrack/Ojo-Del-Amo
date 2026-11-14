import { invoiceNumber } from "@/lib/sri-pure";
import type { AuditRow } from "@/lib/audit-pure";

/**
 * Bitácora, columna «Sobre qué» (D110; revisión visual del 3-nov, hallazgos
 * 0 y 1): el objetivo con su nombre y no con su clave o su id. Puro: lo usan
 * `lib/audit.ts`, `AuditTarget` y las pruebas.
 */

/** Los tipos de objetivo que se nombran buscando su fila (con los permisos de quien mira). */
type LookupTarget = "electronic_invoice" | "branch";

/** Clave de un nombre buscado: el tipo y el id (dos tablas no comparten la clave). */
export function lookupKey(type: string, id: string): string {
  return `${type}:${id}`;
}

/**
 * La foto de lo borrado (P4c/F-49): `<tabla>.deleted` sobre la tabla, con la
 * fila en `detail.row` o su referencia en `detail.deleted_row`.
 */
function isDeletionPhoto(row: AuditRow): boolean {
  return (
    row.target_type !== null &&
    row.action === `${row.target_type}.deleted` &&
    !!row.detail &&
    (typeof row.detail.row === "object" || typeof row.detail.deleted_row === "number")
  );
}

/** El nombre que trae la foto: el de la fila (o el número de la factura). */
function photoName(detail: Record<string, unknown>): string | null {
  const r = detail.row;
  if (!r || typeof r !== "object") return null;
  const row = r as Record<string, unknown>;
  if (typeof row.name === "string") return row.name;
  if (typeof row.item_name === "string") return row.item_name;
  return auditInvoiceNumber(detail);
}

/**
 * Lo que se borra con su función (`delete_role`, `delete_cash_register`…)
 * deja dos filas en el mismo instante y sobre el mismo id: la de la función
 * («Borró un rol») y la foto del disparador («roles.deleted»). La pantalla
 * muestra una: la de la función, con el nombre de la foto si ella no lo
 * guardó. La foto sigue en la base (`audit_log` y `deleted_rows`); una foto
 * sin pareja en la página se muestra sola, como siempre. Junta solo dentro
 * de la página: una pareja partida en el borde de dos páginas se ve en dos
 * filas (D110).
 */
export function foldDeletionPhotos(rows: AuditRow[]): AuditRow[] {
  const photos = new Map<string, AuditRow>();
  const pair = (r: AuditRow) => `${r.created_at}|${r.target_id ?? ""}`;
  for (const r of rows) if (r.target_id && isDeletionPhoto(r)) photos.set(pair(r), r);
  const folded = new Set<number>();
  const out: AuditRow[] = [];
  for (const r of rows) {
    const photo = !isDeletionPhoto(r) ? photos.get(pair(r)) : undefined;
    if (!photo) {
      out.push(r);
      continue;
    }
    folded.add(photo.id);
    const detail = r.detail ?? {};
    const name = typeof detail.name === "string" ? null : photoName(photo.detail);
    out.push(name ? { ...r, detail: { ...detail, name } } : r);
  }
  return out.filter((r) => !folded.has(r.id));
}

/**
 * El número de una factura que la base guardó en el detalle: `number`
 * (`sri.invoice_prepared`, la nota de crédito, la reemisión) o, en su foto
 * de borrada, el establecimiento, el punto y el secuencial de la fila.
 */
function auditInvoiceNumber(detail: Record<string, unknown> | null): string | null {
  if (!detail) return null;
  if (typeof detail.number === "string" && detail.number) return detail.number;
  const r = detail.row;
  if (!r || typeof r !== "object") return null;
  const row = r as Record<string, unknown>;
  return typeof row.establishment_code === "string" &&
    typeof row.emission_point_code === "string" &&
    typeof row.sequential === "number"
    ? invoiceNumber(row.establishment_code, row.emission_point_code, row.sequential)
    : null;
}

/** Las filas de una factura: la de su función y la foto de la borrada. */
const INVOICE_TARGETS: ReadonlySet<string> = new Set([
  "electronic_invoice",
  "electronic_invoices",
]);

/** El número de la factura de la fila, si es de una factura y lo trae. */
export function auditInvoiceTarget(
  row: Pick<AuditRow, "target_type" | "detail">
): string | null {
  return INVOICE_TARGETS.has(row.target_type ?? "")
    ? auditInvoiceNumber(row.detail)
    : null;
}

/** Los ids que hay que buscar para nombrar las filas de una página, por tipo. */
export function lookupIds(rows: AuditRow[]): Record<LookupTarget, string[]> {
  const ids: Record<LookupTarget, Set<string>> = {
    electronic_invoice: new Set(),
    branch: new Set(),
  };
  for (const r of rows) {
    if (!r.target_id) continue;
    if (r.target_type === "electronic_invoice" && !auditInvoiceTarget(r)) {
      ids.electronic_invoice.add(r.target_id);
    }
    if (r.target_type === "branch" && typeof r.detail?.name !== "string") {
      ids.branch.add(r.target_id);
    }
  }
  return { electronic_invoice: [...ids.electronic_invoice], branch: [...ids.branch] };
}

/**
 * Un objetivo que se nombra con un texto del panel: la clave (relativa a
 * `admin`) y sus valores. Un módulo con su nombre (`config.modules.keys`),
 * una corrida de la conservación con su número y una cuenta del sistema de
 * Contabilidad con su uso. null si no es de esos (la pantalla decide si la
 * clave existe; si no, pinta el id).
 */
export function auditTargetKey(
  row: Pick<AuditRow, "target_type" | "target_id">
): { key: string; values?: Record<string, string> } | null {
  const id = row.target_id;
  if (!id) return null;
  if (row.target_type === "module") return { key: `config.modules.keys.${id}` };
  if (row.target_type === "retention_run" && /^[0-9]+$/.test(id)) {
    return { key: "management.audit.retention_run", values: { id } };
  }
  if (row.target_type === "ledger_role") return { key: `accounting.roles.keys.${id}` };
  return null;
}
