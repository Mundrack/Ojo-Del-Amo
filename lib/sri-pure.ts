/**
 * Facturación electrónica del SRI (H25, docs/22): lo puro que el panel
 * muestra. La base manda: numera, calcula y arma la clave en
 * `prepare_invoice`. Los gemelos de la clave de acceso y de los montos, con
 * los que las pruebas comprueban a la base, están en
 * `tests/unit/oraculos-sri.ts` (D107.2). Las de Configuración → Facturación
 * (D77, D78) están en `sri-config-pure.ts`.
 */
import type { RegisterPoints } from "@/lib/sri-config-pure";
import { DAY_MS } from "@/lib/time-pure";

/** Número visible del comprobante: `estab-ptoEmi-secuencial`. */
export function invoiceNumber(estab: string, point: string, sequential: number): string {
  return `${estab}-${point}-${String(sequential).padStart(9, "0")}`;
}

/**
 * La etiqueta de la factura de un pedido (`order_invoice_badge`, 3.2): el
 * número y el estado de su factura de venta, o «sin comprobante», sin datos
 * del comprador. La ve todo el personal que ve el pedido.
 */
export type OrderInvoiceBadge =
  | { number: string; status: string; doc: string }
  | { status: "sin_comprobante"; number?: undefined; doc?: undefined };

/** Un pedido con su etiqueta, como lo trae Órdenes (el campo falta en las demás lecturas). */
export type WithInvoiceBadge = { invoice_badge?: OrderInvoiceBadge | null };

/** ¿El pedido ya tiene su factura de venta? Con ella el cobro no se revierte. */
export function hasSalesInvoice(order: WithInvoiceBadge): boolean {
  return !!order.invoice_badge?.number;
}

/** Categorías de IVA de un plato (el porcentaje sale de la fecha). */
export const TAX_CATEGORIES = ["general", "zero", "not_subject", "exempt"] as const;
export type TaxCategory = (typeof TAX_CATEGORIES)[number];

/** Una entidad legal del negocio, para elegir cuál se configura. */
export interface BillingEntity {
  id: string;
  name: string;
  isDefault: boolean;
}

/** Datos de Configuración → Facturación (de la base). */
export interface BillingIssuer {
  legal_entity_id: string;
  /** La principal: la única que pasa a producción desde aquí (enable_sri_production). */
  is_default: boolean;
  ruc: string | null;
  legal_name: string;
  regime: string | null;
  keeps_books: boolean;
  settings: {
    trade_name: string | null;
    head_office_address: string;
    special_taxpayer: string | null;
    withholding_agent: string | null;
    environment: number;
    tourism_registry: boolean;
    luaf_until: string | null;
    service_charge_pct: number;
    final_consumer_cap: number;
    card_payment_code: "16" | "19";
    provider_ruc: string | null;
    /** D77: el remitente de respaldo (si Integraciones no tiene uno). */
    sender_email: string | null;
    /** D77: la copia oculta de cada comprobante al correo del restaurante. */
    copy_email: string | null;
    cert_warning_days: number;
  } | null;
}

export interface BillingBranch {
  id: string;
  name: string;
  establishment: { code: string; address: string } | null;
  registers: ({ id: string; name: string; kind: "pos" | "web" } & RegisterPoints)[];
}

export interface TaxPeriod {
  id: string;
  starts_on: string;
  ends_on: string | null;
  rate: number;
  sri_code: string;
  tourism_only: boolean;
  decree: string | null;
}

export interface SigningCertificate {
  subject: string | null;
  expires_on: string;
  loaded_at: string;
  ruc_in_cert: string | null;
}

/** La lista de control para pasar a producción (docs/22 §5.3), en orden. */
export const PRODUCTION_CHECKLIST = [
  "accountant",
  "issuer_authorized",
  "web_point",
  "signature",
  "test_invoices",
  "email",
  "backup_plan",
  "terms_v3",
  "first_supervised",
] as const;

/** Estados en los que todavía se puede (re)enviar al SRI. */
export const SENDABLE_STATUSES = [
  "pendiente",
  "firmada",
  "recibida",
  "devuelta",
  "no_autorizada",
];

/** El primer mensaje del SRI, legible: «35 · ARCHIVO NO CUMPLE…». */
export function firstSriMessage(messages: unknown): string | null {
  const m = Array.isArray(messages)
    ? (messages[0] as { identificador?: string; mensaje?: string })
    : null;
  if (!m?.mensaje) return null;
  return m.identificador ? `${m.identificador} · ${m.mensaje}` : m.mensaje;
}

/** Días que faltan para que venza la firma (negativo si venció). */
export function daysUntil(dateKey: string, todayKey: string): number {
  const ms = Date.parse(`${dateKey}T00:00:00Z`) - Date.parse(`${todayKey}T00:00:00Z`);
  return Math.round(ms / DAY_MS);
}

/**
 * Motivo sugerido de la nota de crédito según lo que pasó con el pedido
 * (H27). Es contenido del comprobante, que va al SRI en español; no es texto
 * de la interfaz, por eso no está en messages/.
 */
export const CREDIT_NOTE_REASONS: Record<
  "cancelada" | "reembolsada" | "item_removed" | "payment_fix",
  string
> = {
  cancelada: "Anulación de la venta: pedido cancelado",
  reembolsada: "Devolución del valor pagado del pedido",
  // P6b: la nota parcial de un plato quitado del pedido.
  item_removed: "Devolución de un plato quitado del pedido",
  // D100: la factura se emitió con la forma de pago equivocada y la reemplaza otra.
  payment_fix: "Anulación de la factura emitida con error en la forma de pago",
};
