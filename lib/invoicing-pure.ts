import { formatDate } from "@/lib/utils";
import { parseDateKey } from "@/lib/validation";

/**
 * Gerencia → Facturación electrónica (fila 3.2, docs/39 P3): los grupos, los
 * filtros de la URL y las filas que devuelve `invoices_list`. Puro, para el
 * servidor, el cliente y las pruebas.
 */

/** Los grupos, en el orden de las pestañas (los de `invoices_list`). */
export const INVOICE_GROUPS = [
  "por_enviar",
  "enviadas",
  "autorizadas",
  "rechazadas",
  "sin_comprobante",
  "notas",
] as const;
export type InvoiceGroup = (typeof INVOICE_GROUPS)[number];

/** Qué tan urgente es una fila (`invoice_urgency` de la base). */
export type UrgencyLevel = "ok" | "info" | "warn" | "danger";
export interface Urgency {
  level: UrgencyLevel;
  /** Devuelta o no autorizada: hasta cuándo se corrige y se reenvía (24 h). */
  deadline_at: string | null;
}

/** El color de cada urgencia, con los tokens de estado (docs/07). */
export const URGENCY_TONE: Record<UrgencyLevel, string> = {
  ok: "text-ojo-ok",
  info: "text-ojo-info",
  warn: "text-ojo-warn",
  danger: "text-ojo-danger",
};

/** Un intento con el SRI: firma, recepción, autorización o correo. */
export interface InvoiceAttempt {
  at: string;
  service: string;
  outcome: string;
  /** cobro, reloj, manual o reintento (3.1). */
  origin: string | null;
}

/** Una factura o nota de crédito de la lista. */
export interface InvoiceRow {
  id: string;
  /** 01 factura o 04 nota de crédito. */
  doc_type: string;
  number: string;
  issue_date: string;
  created_at: string;
  status: string;
  environment: number;
  buyer_name: string;
  /** Una factura a consumidor final (07) no admite nota de crédito (docs/22 §2.4). */
  buyer_id_type: string;
  total: number;
  order_id: string | null;
  xml_path: string | null;
  ride_path: string | null;
  emailed_at: string | null;
  email_note: string | null;
  sri_messages: unknown;
  next_attempt_at: string | null;
  /** Cuándo lo autorizó el SRI (desde la migración 20261028018000). */
  authorized_at: string | null;
  /** El número de autorización: en el esquema offline, la clave de acceso de 49 dígitos (docs/22 §2.6). */
  authorization_number: string | null;
  /**
   * La primera vez que quedó devuelto o no autorizado: no se borra al
   * reenviarlo ni se mueve con otro rechazo (de ahí corren las 24 horas).
   */
  rejected_at: string | null;
  /** La nota de crédito dice qué factura modifica. */
  modified_number: string | null;
  has_credit_note: boolean;
  urgency: Urgency;
  /** Los últimos intentos, del más nuevo al más viejo. */
  attempts: InvoiceAttempt[];
}

/** Los datos de factura que el pedido ya tiene (para emitir su comprobante). */
export interface OrderBilling {
  type: "consumidor_final" | "factura" | null;
  id: string | null;
  name: string | null;
  email: string | null;
  address: string | null;
}

/** Una venta cobrada que no se pudo facturar sola (3.1). */
export interface UninvoicedRow {
  order_id: string;
  order_at: string;
  first_failed_at: string;
  attempts: number;
  error: string;
  /** El mensaje de la base, tal cual. */
  message: string;
  total: number;
  order_type: string;
  customer_name: string;
  branch_name: string | null;
  billing: OrderBilling;
  urgency: Urgency;
}

/** Una solicitud de nota de crédito abierta (H27): el pedido se canceló o se reembolsó. */
export interface CreditNoteRequestRow {
  id: string;
  /**
   * P6b: «item_removed» es un plato quitado; su nota acredita solo eso.
   * D100: «payment_fix» anula por el total una factura que se reemplazó al
   * corregir la forma de pago (a consumidor final llega bloqueada).
   */
  cause: "cancelada" | "reembolsada" | "item_removed" | "payment_fix";
  status: "pendiente" | "bloqueada";
  note: string | null;
  /** P6b: lo que acredita un plato quitado; null = lo que quede de la factura. */
  amount: number | null;
  /**
   * Cuándo se canceló o se reembolsó el pedido, o se aprobó quitar el plato:
   * la base crea la solicitud en ese mismo momento (orders_credit_note_request
   * al cambiar el pedido, order_remove_item al aprobar que se quite).
   */
  created_at: string;
  invoice: InvoiceSriDates & {
    id: string;
    number: string;
    /** La fecha de emisión (AAAA-MM-DD). */
    issue_date: string;
    buyer_name: string;
    buyer_id_type: string;
    total: number;
    environment: number;
    /** Los últimos intentos de la factura con el SRI, como en las filas de facturas. */
    attempts: InvoiceAttempt[];
  };
  urgency: Urgency;
}

/** El estado y lo que el SRI respondió de un comprobante (desde la migración 20261028018000). */
export type InvoiceSriDates = Pick<
  InvoiceRow,
  "status" | "authorized_at" | "authorization_number" | "rejected_at"
>;

/**
 * Lo que se muestra de la respuesta del SRI: la autorización, el rechazo o
 * nada todavía. En el rechazo, `status` es el estado de hoy y `at` la PRIMERA
 * vez que el SRI lo devolvió o no lo autorizó (`rejected_at`), que puede ser
 * del otro tipo: la pantalla no los junta en una sola frase.
 */
export type SriAnswer =
  | { kind: "authorized"; at: string; number: string | null }
  | { kind: "rejected"; status: "devuelta" | "no_autorizada"; at: string }
  | { kind: "none" };

/**
 * La respuesta del SRI de un comprobante, para tenerla a la vista (pedido del
 * dueño del 28-oct). Autorizado: cuándo y con qué número (también si después
 * se anuló). Rechazado: la primera vez que lo devolvió o no lo autorizó, solo
 * mientras siga devuelto o no autorizado, porque `rejected_at` queda al
 * reenviarlo. Tampoco se mueve con un segundo rechazo (record_invoice_result
 * usa coalesce): es la base del plazo de 24 h, y la respuesta más nueva está
 * en los intentos. Lo que la base no mande (una base sin la migración
 * 20261028018000) cuenta como que no hay respuesta.
 */
export function sriAnswer(i: Partial<InvoiceSriDates>): SriAnswer {
  if (i.authorized_at) {
    return {
      kind: "authorized",
      at: i.authorized_at,
      number: i.authorization_number ?? null,
    };
  }
  if ((i.status === "devuelta" || i.status === "no_autorizada") && i.rejected_at) {
    return { kind: "rejected", status: i.status, at: i.rejected_at };
  }
  return { kind: "none" };
}

/**
 * El día y la hora de Ecuador con el año, como el resto del panel: «28 oct
 * 2026, 14:30». Antes, «28-oct 14:30» junto a «emitida el 28 oct 2026» en la
 * misma línea (revisión visual del 3-nov, D109).
 */
export function invoiceMoment(iso: string, locale: string): string {
  return formatDate(iso, locale);
}

export type InvoiceCounts = Record<InvoiceGroup, number>;

/** Los filtros de la pantalla, como vienen de la URL. */
export interface InvoicesFilters {
  group: InvoiceGroup;
  from: string | null;
  to: string | null;
  q: string | null;
  /** 1 pruebas, 2 producción; null = los dos. */
  environment: 1 | 2 | null;
  cursor: string | null;
}

export const INVOICING_PATH = "/admin/gerencia/facturacion";
/** Lo más largo que se busca (`c_q_max` de invoices_list). */
export const INVOICES_QUERY_MAX = 100;
/** El cursor de la base: `<instante>_<uuid>`. */
const CURSOR = /^[0-9T:.+\- ]{10,40}_[0-9a-f-]{36}$/i;

/** Los filtros de la URL (`?grupo=&desde=&hasta=&buscar=&ambiente=&despues=`), con lo inválido fuera. */
export function parseInvoicesFilters(
  params: Record<string, string | string[] | undefined>
): InvoicesFilters {
  const one = (key: string) => {
    const v = params[key];
    return typeof v === "string" ? v : null;
  };
  const group = one("grupo");
  let from = parseDateKey(one("desde"));
  let to = parseDateKey(one("hasta"));
  if (from && to && from > to) {
    from = null;
    to = null;
  }
  const q = (one("buscar") ?? "").trim().slice(0, INVOICES_QUERY_MAX);
  const env = one("ambiente");
  const cursor = one("despues");
  return {
    group: INVOICE_GROUPS.includes(group as InvoiceGroup)
      ? (group as InvoiceGroup)
      : "por_enviar",
    from,
    to,
    q: q || null,
    environment: env === "1" ? 1 : env === "2" ? 2 : null,
    cursor: cursor && CURSOR.test(cursor) ? cursor : null,
  };
}

/** El enlace de la pantalla con estos filtros. */
export function invoicesHref(f: InvoicesFilters): string {
  const entries: [string, string | null][] = [
    ["grupo", f.group === "por_enviar" ? null : f.group],
    ["desde", f.from],
    ["hasta", f.to],
    ["buscar", f.q],
    ["ambiente", f.environment ? String(f.environment) : null],
    ["despues", f.cursor],
  ];
  const query = new URLSearchParams(
    entries.filter((e): e is [string, string] => !!e[1])
  ).toString();
  return query ? `${INVOICING_PATH}?${query}` : INVOICING_PATH;
}
