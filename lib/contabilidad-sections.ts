import { can, type PanelAccess } from "@/lib/panel-sections-pure";

/**
 * Pestañas de Contabilidad (G16a y G16b, docs/36): todas piden ver los
 * libros (accounting.view); lo que se hace adentro lo vuelve a decidir la
 * base con su propio permiso. Una pestaña de una fase futura diría «Se
 * activa en …» (hoy no hay ninguna).
 */
export interface AccountingSection {
  /** Clave de `admin.accounting.nav.*`. */
  key: string;
  /** Segmento de la URL; vacío = `/admin/contabilidad`. */
  slug: string;
  /** Fase que la activa; sin fase = ya existe. */
  phase?: string;
}

const VIEW = "accounting.view";

export const ACCOUNTING_SECTIONS: AccountingSection[] = [
  { key: "summary", slug: "" },
  { key: "entries", slug: "asientos" },
  { key: "journal", slug: "libro-diario" },
  { key: "ledger", slug: "mayor" },
  { key: "trial_balance", slug: "balance" },
  { key: "statements", slug: "estados" },
  { key: "reconciliations", slug: "conciliaciones" },
  { key: "chart", slug: "plan-de-cuentas" },
  { key: "periods", slug: "periodos" },
];

/** true si la pestaña se abre para esta persona (el dueño, siempre). */
export function accountingTabOpens(access: PanelAccess): boolean {
  return access.admin || can(access, VIEW);
}

/** Pestaña por su segmento, o `null`. */
export function accountingSection(slug: string): AccountingSection | null {
  return ACCOUNTING_SECTIONS.find((s) => s.slug === slug) ?? null;
}

/** Pestaña futura por su segmento, o `null` (→ 404 del panel). */
export function pendingAccountingSection(slug: string): AccountingSection | null {
  return ACCOUNTING_SECTIONS.find((s) => s.slug === slug && s.phase) ?? null;
}
