import {
  BACK_OFFICE_AUDIT_ACTIONS,
  BACK_OFFICE_AUDIT_GROUPS,
} from "@/lib/audit-actions-back-office-pure";

/**
 * Bitácora (G01): las acciones que se registran y sus grupos, aparte de
 * `lib/audit-pure` por su tamaño; ese módulo las reexporta. Cada acción tiene
 * su texto en `admin.management.audit.actions` (lo vigila bitacora.test.ts) y,
 * desde D110, toda acción que escribe una migración está aquí o en
 * `audit-actions-back-office-pure` (lo vigila bitacora-acciones-de-la-base.test.ts).
 */

/** Acciones del local; cada fase suma las suyas (y su texto en messages). */
const STORE_AUDIT_ACTIONS = [
  "profile.role_changed",
  "config.module_switched",
  "config.setting_changed",
  // B9.1 (S15): un plazo de conservación o un tope de la IA, con el antes, el después y el motivo.
  "config.sensitive_setting_changed",
  "config.business_updated",
  "config.payment_updated",
  "config.payment_option_switched",
  // D56: la cuenta para transferencias cambió, con el motivo y el antes y el después enmascarados.
  "config.payment_account_changed",
  // D110: el RUC o la razón social, con reautenticación fuerte (S15).
  "config.legal_identity_changed",
  // D125: la decisión de un feriado (abrimos, cerramos o como los demás), con el antes.
  "config.holiday_hours_saved",
  "data.anonymize_manual",
  // F-373: los comprobantes de la cola marcados como borrados del bucket (mark_receipts_removed).
  "data.receipts_removed",
  "branch.saved",
  "branch.status_changed",
  "branch.legal_entity_saved",
  "branch.org_kind_created",
  "branch.org_unit_saved",
  "branch.org_unit_deleted",
  "branch.cash_register_saved",
  "branch.permit_saved",
  "branch.permit_deleted",
  "branch.cash_register_created",
  "branch.cash_register_deleted",
  "branch.org_unit_created",
  "branch.org_unit_moved",
  "branch.moved",
  // D110: la ubicación en el mapa (domicilio) y el régimen de un año.
  "branch.location",
  "branch.tax_history_saved",
  "staff.role_saved",
  "staff.role_deleted",
  "staff.role_assigned",
  "staff.role_revoked",
  "staff.temporary_granted",
  "staff.temporary_revoked",
  "staff.account_created",
  "staff.account_suspended",
  "staff.account_reactivated",
  "staff.account_terminated",
  "staff.password_reset",
  "staff.password_changed",
  "staff.member_updated",
  // D110: los roles de quien sale (termination_lock_account).
  "staff.roles_ended",
  "cash.session_opened",
  "cash.movement_registered",
  "cash.movement_decided",
  "cash.session_closed",
  "cash.session_forced",
  "cash.session_reviewed",
  // D110: la alerta de faltantes o anulaciones (la escribe el sistema) y su revisión.
  "cash.alert",
  "cash.alert_reviewed",
  "sri.issuer_saved",
  "sri.establishment_saved",
  "sri.emission_point_saved",
  "sri.tax_period_saved",
  "sri.invoice_prepared",
  "sri.test_invoice_deleted",
  "sri.certificate_loaded",
  "sri.certificate_removed",
  "sri.invoice_authorized",
  "sri.invoice_rejected",
  "sri.tax_period_deleted",
  "sri.billing_added",
  // 28-oct (F-245): la consulta de los datos de factura por la cédula al cobrar.
  "sri.billing_lookup",
  "sri.production_enabled",
  "sri.invoice_purged",
  // D110: notas de crédito, ventas sin comprobante, reemisión y apagado en producción.
  "sri.credit_note_prepared",
  "sri.credit_note_dismissed",
  "sri.uninvoiced_prepared",
  "sri.uninvoiced_dismissed",
  "sri.invoice_reissued",
  "sri.billing_switched_off",
  "customers.record_opened",
  // D110 (F-186): la búsqueda, sin el texto buscado.
  "customers.searched",
  "authority.request_registered",
  "authority.request_updated",
  "authority.request_approved",
  "authority.request_rejected",
  "authority.exported",
  "authority.delivered",
  "authority.file_uploaded",
  "authority.file_rejected",
  "authority.file_released",
  "authority.file_opened",
  // Fila 2.5: pausar, reanudar o cambiar la hora de una tarea de pg_cron.
  "automation.updated",
  // Fila 2.5 (revisión SA-2): el código SRI o la categoría de IVA de un plato.
  "sri.dish_tax_saved",
  // Fila 3.4 (R35): revertir un cobro, con el motivo de la lista y quién lo pidió.
  "orders.payment_reverted",
  // D110: cancelar, anular, las devoluciones en dos pasos, corregir y la cortesía.
  "orders.cancelled",
  "orders.voided",
  "orders.revert_requested",
  "orders.refund_requested",
  "orders.refund_rejected",
  "orders.refund_withdrawn",
  "orders.refund_expired",
  "orders.item_removal_requested",
  "orders.item_removed",
  "orders.item_remade",
  "orders.courtesy_added",
  // R6b-2: un gasto se termina o se anula; una compra se anula (nada se borra).
  "expenses.voided",
  "expenses.ended",
  "purchases.voided",
  // F-214 y D60 (F-315): el rubro de un gasto, en el área de finanzas (antes
  // `expense.category_changed`, en singular, caía en la del dueño).
  "expenses.category_changed",
  // D60: como la anotaba set_expense_category v1, en singular (filas viejas).
  "expense.category_changed",
  // P4c/F-49 (R6): lo que se borró igual (mantenimiento) deja su foto completa.
  "expenses.deleted",
  "purchases.deleted",
  "menu_items.deleted",
  "inventory_items.deleted",
  "competitors.deleted",
  "mkt_saved_queries.deleted",
  // D110: las demás tablas con el disparador de la foto (20261016049500).
  "menu_categories.deleted",
  "menu_item_models.deleted",
  "roles.deleted",
  "cash_registers.deleted",
  "org_units.deleted",
  "branch_permits.deleted",
  "electronic_invoices.deleted",
  "tax_rate_periods.deleted",
  // F-54 (8.2): los alérgenos de un plato, con el antes y el después.
  "menu_items.allergens_saved",
  // F-323 (D89, D90): el alta de una compra (con su scope: el hogar solo lo
  // ve el dueño, D60) y la receta de un plato, en el área de Inventario.
  "purchases.registered",
  "inventory_items.recipe_saved",
  // F-323 (migración 20261030045000): lo que cambia de un plato (el objetivo
  // de producción es del inventario, D90) y el alta de un gasto, con su scope.
  "menu_items.price_changed",
  "menu_items.variants_changed",
  "menu_items.combo_price_changed",
  "menu_items.visibility_changed",
  "inventory_items.target_changed",
  // D117: el traslado de stock entre dos sucursales y el mínimo propio de una.
  "inventory_items.transferred",
  "inventory_items.branch_minimum_set",
  "expenses.created",
  // B7.3: la cola de traducción pasó a español un texto escrito en otro idioma.
  "menu_items.translation_normalized",
  // B6.6: volver a la cocina con motivo (F-46) y cerrar como «No retirado» (R1).
  "orders.reopened",
  "orders.not_picked_up",
  // 28-oct (F-247): platos agregados a un ticket sin cobrar, en la mesa o para
  // llevar (`append_order_items`), con cuántos y por cuánto. `orders.*`, como
  // las demás: la bitácora la pone en el área de Órdenes.
  "orders.items_added",
  // D62 (F-254): el dueño quitó sin cobrar un plato registrado por error
  // (`remove_unpaid_item`), con cuánto bajó y el total antes y después.
  "orders.item_removed_unpaid",
  // D94 (F-268): el despacho de un domicilio (el motorizado por su id y el
  // costo, sin su alias) y el pago al motorizado, marcado o desmarcado.
  "orders.dispatched",
  "orders.driver_paid",
  "orders.driver_unpaid",
  // D100 (F-256): la caja pidió corregir la forma de pago de un cobro y otra
  // persona (o el dueño) la corrigió, con el caso de la factura.
  "orders.payment_fix_requested",
  "orders.payment_fixed",
  // F-52 (B6.6): los borradores que se borran dejan su foto en deleted_rows
  // (la bitácora solo trae la referencia).
  "journal_entries.deleted",
  "payroll_runs.deleted",
  "profit_sharing_runs.deleted",
  "payroll_adjustments.deleted",
  "employee_termination_lines.deleted",
  "employee_leaves.deleted",
  "work_shifts.deleted",
  "journal_source_accounts.deleted",
  "integration_secrets.deleted",
  // 6.1 B y B6.7: las reservas por cuentas.
  "reservation.created",
  "reservation.cancelled",
  "reservation.receipt_attached",
  "reservation.payment_registered",
  "reservation.account_added",
  "reservation.account_renamed",
  "reservation.items_added",
  "reservation.item_moved",
  "reservation.rescheduled",
  "reservation.account_cancelled",
  "reservation.accounts_merged",
  // D110: el anticipo (verificar, devolver) y el cierre de los días pasados.
  "reservation.payment_verified",
  "reservation.payment_rejected",
  "reservation.refund_requested",
  "reservation.refund_approved",
  "reservation.refund_rejected",
  "reservation.no_show",
  "reservation.leftover_retained",
  // B8.2: el dueño corrige una propuesta de la IA o su guion (cada cambio, una versión).
  "marketing.proposal_edited",
  "marketing.script_edited",
  // B8.6: las imágenes con IA (pedir, «se ve igual al real», descartar) y la etiqueta.
  "marketing.media_requested",
  // D88: la subida del video hecho (la reserva y el archivo, mirado en el almacén).
  "marketing.video_requested",
  "marketing.media_uploaded",
  "marketing.media_confirmed",
  "marketing.media_discarded",
  "marketing.label_confirmed",
  // D87 (F-344): el perfil de marca, con el motivo y los campos que cambiaron.
  "marketing.profile_updated",
  // D87: la ficha de un competidor, con los campos que cambiaron.
  "marketing.competitor_profile_saved",
] as const;

/** Acciones que existen hoy: las del local y las de la trastienda. */
export const AUDIT_ACTIONS = [
  ...STORE_AUDIT_ACTIONS,
  ...BACK_OFFICE_AUDIT_ACTIONS,
] as const;

/** Grupos para filtrar (prefijo de la acción). */
const STORE_AUDIT_GROUPS = [
  "profile",
  "config",
  "data",
  "branch",
  "staff",
  "cash",
  "sri",
  "customers",
  "authority",
  "automation",
  "orders",
  "expenses",
  "purchases",
  "menu_items",
  "inventory_items",
  "competitors",
  "mkt_saved_queries",
  "journal_entries",
  "payroll_runs",
  "profit_sharing_runs",
  "payroll_adjustments",
  "employee_termination_lines",
  "employee_leaves",
  "work_shifts",
  "journal_source_accounts",
  "integration_secrets",
  "reservation",
  "marketing",
  // D110: el rubro viejo en singular y las fotos de lo borrado que faltaban.
  "expense",
  "menu_categories",
  "menu_item_models",
  "roles",
  "cash_registers",
  "org_units",
  "branch_permits",
  "electronic_invoices",
  "tax_rate_periods",
] as const;
export const AUDIT_GROUPS = [...STORE_AUDIT_GROUPS, ...BACK_OFFICE_AUDIT_GROUPS] as const;
export type AuditGroup = (typeof AUDIT_GROUPS)[number];

/** ¿Es una acción de la lista (con su texto)? Las demás se pintan tal cual. */
export function isKnownAction(action: string): action is (typeof AUDIT_ACTIONS)[number] {
  return (AUDIT_ACTIONS as readonly string[]).includes(action);
}
