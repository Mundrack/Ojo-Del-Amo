import { AUDIT_GROUPS, type AuditGroup } from "@/lib/audit-actions-pure";
import { PAYMENT_OPTION_KEYS } from "@/lib/payment-options-pure";
import { TAX_CATEGORIES } from "@/lib/sri-pure";
import { parseDateKey, parseUuid } from "@/lib/validation";
import {
  ARROW,
  automationParts,
  paymentAccountParts,
  type AuditDetailPart,
  type AuditPiece,
} from "@/lib/audit-parts-pure";

/**
 * Bitácora (G01): las acciones que se registran y los filtros de la pantalla.
 * Puro: lo usan la página, el formulario de filtros y las pruebas. La base
 * vuelve a validar todo (`audit_log_list`).
 */

export { AUDIT_GROUPS, isKnownAction, type AuditGroup } from "@/lib/audit-actions-pure";

export interface AuditFilters {
  actor: string | null;
  group: AuditGroup | null;
  from: string | null;
  to: string | null;
  before: string | null;
}

export interface AuditRow {
  id: number;
  created_at: string;
  actor: string | null;
  actor_email: string | null;
  action: string;
  target_type: string | null;
  target_id: string | null;
  detail: Record<string, unknown>;
}

const CURSOR = /^[0-9]{1,18}$/;

/** Filtros de la dirección (entrada externa, regla S11): lo que no sirve se ignora. */
export function parseAuditFilters(
  params: Record<string, string | string[] | undefined>
): AuditFilters {
  const one = (k: string) => {
    const v = params[k];
    return typeof v === "string" ? v : null;
  };
  const group = one("grupo");
  const before = one("antes");
  return {
    actor: parseUuid(one("persona")),
    group: (AUDIT_GROUPS as readonly string[]).includes(group ?? "")
      ? (group as AuditGroup)
      : null,
    from: parseDateKey(one("desde")),
    to: parseDateKey(one("hasta")),
    before: before && CURSOR.test(before) ? before : null,
  };
}

/** El `p` de `audit_log_list` a partir de los filtros. */
export function auditQuery(f: AuditFilters): Record<string, string> {
  const q: Record<string, string> = {};
  if (f.actor) q.actor = f.actor;
  if (f.group) q.action = `${f.group}.`;
  if (f.from) q.from = f.from;
  if (f.to) q.to = f.to;
  if (f.before) q.before = f.before;
  return q;
}

/**
 * Clave (relativa a `admin.config.payments.options`) del nombre de la forma de
 * pago de la web que tocó la fila (`config.payment_option_switched`, 1.7): la
 * base guarda la clave (`card_on_site`…) y la pantalla muestra su nombre
 * traducido, no el código. null si la fila no es de una forma de pago.
 */
export function auditPaymentOptionKey(
  row: Pick<AuditRow, "target_type" | "target_id">
): string | null {
  const known = (PAYMENT_OPTION_KEYS as readonly string[]).includes(row.target_id ?? "");
  return row.target_type === "payment_option" && known ? `keys.${row.target_id}` : null;
}

/** true si la acción tiene texto propio en messages (si no, se muestra tal cual). */

/**
 * El nombre de lo que tocó la acción: el que la base guardó en `detail` o,
 * en lo borrado (P4c/F-49), el de la foto de la fila (`row.name` o, en una
 * compra, `row.item_name`). Null si no hay.
 */
export function auditTargetName(detail: Record<string, unknown>): string | null {
  if (typeof detail.name === "string") return detail.name;
  const row = detail.row;
  if (row && typeof row === "object") {
    const r = row as Record<string, unknown>;
    if (typeof r.name === "string") return r.name;
    if (typeof r.item_name === "string") return r.item_name;
  }
  return null;
}

// Las piezas del detalle (G02b) y las de la cuenta y las automatizaciones
// viven en audit-parts-pure.ts (C1); los tipos se reexportan aquí.
export type { AuditDetailPart, AuditPiece } from "@/lib/audit-parts-pure";

/**
 * F-373: las acciones que guardan el valor de un ajuste de `app_settings` (el
 * de antes y el de ahora): un número, un sí o no, un texto o un objeto (los
 * tonos del seguimiento, los tramos del envío).
 */
const SETTING_ACTIONS: ReadonlySet<string> = new Set([
  "config.setting_changed",
  "config.sensitive_setting_changed",
]);
/** Lo más largo que se pinta de un valor de un ajuste; lo demás va en «…». */
const SETTING_VALUE_MAX_CHARS = 60;

/** Un valor de un ajuste para la bitácora; null si no hay (una clave nueva no tiene «antes»). */
function settingValue(value: unknown): AuditPiece | null {
  if (value === null || value === undefined) return null;
  if (typeof value === "boolean") return { key: value ? "audit.on" : "audit.off" };
  const text = typeof value === "string" ? value : JSON.stringify(value);
  // «vacío» tiene su clave: audit.empty es el texto de la bitácora sin filas.
  if (text === "") return { key: "audit.empty_value" };
  return {
    text:
      text.length > SETTING_VALUE_MAX_CHARS
        ? `${text.slice(0, SETTING_VALUE_MAX_CHARS)}…`
        : text,
  };
}

/** F-323: lo que guarda `menu_items_audit_changes` en un cambio de visibilidad. */
const VISIBILITY = ["visible", "hidden"] as const;

/**
 * Un extremo de «de → a»: estado o categoría de IVA traducidos, el valor de
 * un ajuste o un nombre tal cual. El vacío solo dice algo al mover (sin nivel
 * / arriba de todo); en el resto (una tarifa de IVA sin fecha fin) no se pinta.
 */
function endpoint(action: string, value: unknown): AuditPiece | null {
  if (SETTING_ACTIONS.has(action)) return settingValue(value);
  if (value === null) {
    if (action === "branch.moved") return { key: "audit.no_level" };
    if (action === "branch.org_unit_moved") return { key: "audit.top_level" };
    return null;
  }
  if (typeof value !== "string") return null;
  if (action === "branch.status_changed") return { key: `branches.statuses.${value}` };
  // F-323: la base guarda `visible`/`hidden`; la pantalla dice «visible» u «oculto».
  if (
    action === "menu_items.visibility_changed" &&
    (VISIBILITY as readonly string[]).includes(value)
  ) {
    return { key: `audit.visibility_${value}` };
  }
  if (
    action === "sri.dish_tax_saved" &&
    (TAX_CATEGORIES as readonly string[]).includes(value)
  ) {
    return { key: `audit.tax_categories.${value}` };
  }
  return { text: value };
}

/**
 * Trozos del detalle de una fila de la bitácora: cada parte se une con « · »,
 * sus piezas con un espacio. `name` no entra: lo pinta la columna «Sobre qué».
 */
export function auditDetailParts(
  action: string,
  detail: Record<string, unknown>
): AuditDetailPart[] {
  const parts: AuditDetailPart[] = [];
  if (typeof detail.enabled === "boolean") {
    parts.push([{ key: detail.enabled ? "audit.on" : "audit.off" }]);
  }
  if (typeof detail.active === "boolean") {
    parts.push([{ key: detail.active ? "audit.active_on" : "audit.active_off" }]);
  }
  if (typeof detail.renamed_from === "string") {
    parts.push([{ key: "audit.renamed_from", values: { name: detail.renamed_from } }]);
  }
  if (typeof detail.branch === "string") {
    parts.push([{ key: "audit.in_branch", values: { branch: detail.branch } }]);
  }
  // `kind` es un nombre solo en los niveles (la base lo lee de org_unit_kinds);
  // en permisos, movimientos de caja, etc. es un código y no se pinta.
  if (typeof detail.kind === "string" && action.startsWith("branch.org_unit_")) {
    parts.push([{ text: detail.kind }]);
  }
  if (typeof detail.parent === "string") {
    parts.push([{ key: "audit.under_level", values: { parent: detail.parent } }]);
  } else if (detail.parent === null && action.startsWith("branch.org_unit_")) {
    parts.push([{ key: "audit.top_level" }]);
  }
  if (action === "config.payment_account_changed") {
    parts.push(...paymentAccountParts(detail));
  } else if ("to" in detail) {
    const from = endpoint(action, detail.from);
    const to = endpoint(action, detail.to);
    if (to) parts.push([...(from ? [from] : []), { text: ARROW }, to]);
  }
  if (action === "automation.updated") parts.push(...automationParts(detail));
  // D93 (F-259): el cierre de un turno dice cuántos pedidos sin cobrar pasaron
  // al turno siguiente (los anota `cash_close` v4).
  if (
    (action === "cash.session_closed" || action === "cash.session_forced") &&
    typeof detail.open_tabs === "number" &&
    detail.open_tabs > 0
  ) {
    parts.push([
      { key: "audit.tabs_carried_over", values: { count: String(detail.open_tabs) } },
    ]);
  }
  // F-373: cuántos comprobantes de la cola se marcaron como borrados.
  if (action === "data.receipts_removed" && typeof detail.count === "number") {
    parts.push([
      { key: "audit.receipts_count", values: { count: String(detail.count) } },
    ]);
  }
  // Fila 2.5: un cambio con reautenticación fuerte guarda su motivo.
  if (typeof detail.reason === "string" && detail.reason.trim()) {
    parts.push([{ key: "audit.reason", values: { reason: detail.reason } }]);
  }
  return parts;
}

/**
 * F-54: el antes y el después de los alérgenos de un plato
 * (`menu_items.allergens_saved`), o null si la fila es de otra acción.
 */
export function auditAllergenChange(
  action: string,
  detail: Record<string, unknown>
): { before: string[]; after: string[] } | null {
  if (action !== "menu_items.allergens_saved") return null;
  const codes = (v: unknown) =>
    Array.isArray(v) ? v.filter((x): x is string => typeof x === "string") : [];
  return { before: codes(detail.before), after: codes(detail.after) };
}

/**
 * F-323: los permisos que se agregaron y quitaron de un rol
 * (`staff.role_saved` desde `save_role` v4), o null si la fila es de otra
 * acción o no los trae (las de antes, o un rol tan grande que la base guardó
 * solo los conteos).
 */
export function auditPermissionChange(
  action: string,
  detail: Record<string, unknown>
): { added: string[]; removed: string[] } | null {
  if (action !== "staff.role_saved") return null;
  if (!Array.isArray(detail.added) && !Array.isArray(detail.removed)) return null;
  const keys = (v: unknown) =>
    Array.isArray(v) ? v.filter((x): x is string => typeof x === "string") : [];
  return { added: keys(detail.added), removed: keys(detail.removed) };
}
