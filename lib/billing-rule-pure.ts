import type { BillingType, OrderType, PaymentMethod } from "@/lib/types";
import { roundMoney } from "@/lib/money-pure";
import { isValidCedulaOrRuc } from "@/lib/validation";

/**
 * El tope de consumidor final (filas 3.3 y D-h del bloque 3): a consumidor
 * final se factura hasta el tope de Configuración → Facturación (50 USD por
 * defecto, docs/22 §2.4); por encima, con Facturación encendida, el SRI pide
 * la cédula o el RUC del comprador. La regla vive en la base
 * (`sri_buyer_required`, migración 20261016020000) y mide el importe de la
 * factura. La web y «Nueva orden» la leen con `get_payment_options`
 * (`invoicing_on`, `final_consumer_cap` de la sucursal principal); la tarjeta
 * de un pedido, con `get_charge_rule` (el tope de su sucursal y el importe de
 * su factura). Aquí solo se evita un viaje que la base rechazaría con
 * `billing_required`.
 */
export interface BillingRule {
  invoicingOn: boolean;
  /** USD; 50,00 exactos todavía van a consumidor final. */
  finalConsumerCap: number;
  /** F-136: el % de servicio que se suma en el local (0 o ausente: no hay). */
  serviceChargePct?: number;
}

/**
 * Lee `invoicing_on` y `final_consumer_cap` de la respuesta de
 * `get_payment_options`: null si falta alguno o no tiene la forma esperada
 * (quien llama no bloquea nada y la base decide igual).
 */
export function parseBillingRule(raw: unknown): BillingRule | null {
  if (!raw || typeof raw !== "object") return null;
  const record = raw as Record<string, unknown>;
  const cap = Number(record.final_consumer_cap);
  if (typeof record.invoicing_on !== "boolean" || !Number.isFinite(cap) || cap <= 0)
    return null;
  const pct = Number(record.service_charge_pct);
  return {
    invoicingOn: record.invoicing_on,
    finalConsumerCap: cap,
    serviceChargePct: Number.isFinite(pct) && pct > 0 ? pct : 0,
  };
}

/**
 * D116: la regla de la sucursal elegida. `get_payment_options` da el
 * servicio y el tope de la principal; una sucursal de otra entidad legal
 * tiene los suyos (`get_guided_config` y `my_order_branches` los traen por
 * sucursal). Sin regla o sin los datos de la sucursal, la que había.
 */
export function ruleForBranch(
  rule: BillingRule | null,
  branch: { serviceChargePct: number | null; finalConsumerCap: number | null } | null
): BillingRule | null {
  if (!rule || !branch) return rule;
  return {
    ...rule,
    finalConsumerCap:
      branch.finalConsumerCap !== null && branch.finalConsumerCap > 0
        ? branch.finalConsumerCap
        : rule.finalConsumerCap,
    serviceChargePct: branch.serviceChargePct ?? rule.serviceChargePct,
  };
}

/** F-136: los pedidos que pagan el servicio (comen en el local). */
const SERVICE_ORDER_TYPES: readonly OrderType[] = ["restaurante", "reserva"];

/**
 * F-136: el % de servicio que «Tu pedido» avisa, o null si este pedido no lo
 * paga. Solo se avisa: el monto lo calcula la base al crear el pedido
 * (`order_lines_service`, sobre el precio sin IVA).
 */
export function serviceChargeNotice(
  rule: BillingRule | null,
  orderType: OrderType | null
): number | null {
  const pct = rule?.serviceChargePct ?? 0;
  return pct > 0 && orderType !== null && SERVICE_ORDER_TYPES.includes(orderType)
    ? pct
    : null;
}

/**
 * Espejo de `sri_buyer_required` con el total del carrito: true si esta venta
 * ya no va a consumidor final. Lo usan la web y «Nueva orden», que todavía no
 * tienen pedido; la base mide el importe de la factura (con el recargo de
 * servicio) y, si difiere, responde `billing_required` con su mensaje.
 */
export function buyerRequired(rule: BillingRule | null, total: number): boolean {
  return !!rule && rule.invoicingOn && total > rule.finalConsumerCap;
}

/**
 * El tope de un pedido guardado (`get_charge_rule`, revisión de P2): el de la
 * sucursal del pedido, lo que sumaría su factura (base, IVA por línea y
 * recargo de servicio, la cuenta de `prepare_invoice`) y la respuesta de la
 * base. El cuadro «Cobrar» de la tarjeta usa `buyerRequired` de aquí, no el
 * espejo con el total.
 */
export interface ChargeRule extends BillingRule {
  /** USD que sumaría la factura del pedido. */
  invoiceAmount: number;
  /** La base: true si este pedido ya no va a consumidor final. */
  buyerRequired: boolean;
  /** 6.1 B: lo que el anticipo de su reserva ya pagó (0 si no es una cuenta de reserva). */
  advanceApplied: number;
  /** 6.1 B: lo que falta cobrar (el total menos el anticipo), si la base lo dio. */
  amountDue: number | null;
  /** 6.1 B: su reserva tiene una transferencia por verificar: la base no deja cobrar. */
  advancePending: boolean;
}

/** Un monto de la base: número o texto numérico; si no, null. */
function amountOf(raw: unknown): number | null {
  const n =
    typeof raw === "number" || (typeof raw === "string" && raw.trim() !== "")
      ? Number(raw)
      : Number.NaN;
  return Number.isFinite(n) ? n : null;
}

/**
 * Lee la respuesta de `get_charge_rule`: null si no es `ok` o le falta algo
 * (quien llama no bloquea nada y la base decide igual al cobrar).
 */
export function parseChargeRule(raw: unknown): ChargeRule | null {
  const base = parseBillingRule(raw);
  if (!base || !raw || typeof raw !== "object") return null;
  const record = raw as Record<string, unknown>;
  const rawAmount = record.invoice_amount;
  const amount =
    typeof rawAmount === "number" ||
    (typeof rawAmount === "string" && rawAmount.trim() !== "")
      ? Number(rawAmount)
      : Number.NaN;
  if (
    record.ok !== true ||
    typeof record.buyer_required !== "boolean" ||
    !Number.isFinite(amount) ||
    amount < 0
  )
    return null;
  return {
    ...base,
    invoiceAmount: amount,
    buyerRequired: record.buyer_required,
    advanceApplied: Math.max(0, amountOf(record.advance_applied) ?? 0),
    amountDue: amountOf(record.amount_due),
    advancePending: record.advance_pending === true,
  };
}

/**
 * F-262 (D75): lo que falta cobrar con el total que muestra «Cobrar» (el que
 * se congeló al abrir, F-266): ese total menos lo que el anticipo de su
 * reserva ya pagó, según la última lectura de `get_charge_rule`. Es lo que el
 * cuadro muestra y lo que viaja como `expected_due`; la base no cobra si lo
 * que falta ya es otro. null sin la regla (todavía no llegó, o el pedido es
 * de «Nueva orden»): rige solo el total.
 */
export function expectedDueOf(rule: ChargeRule | null, total: number): number | null {
  return rule ? roundMoney(total - rule.advanceApplied) : null;
}

/**
 * F-257 (D74): una línea que cobraría `create_order`, para que la base
 * calcule su servicio (`quote_service_charge`): el plato (por su tarifa de
 * IVA), la cantidad y el subtotal. Cada porción de «Agrégale» va como su
 * propia línea, como las líneas hijas de la base.
 */
export type QuoteLine = { menu_item_id: string; quantity: number; subtotal: number };

/** F-257 (D74): lo que respondió `quote_service_charge`: el servicio y su %. */
export interface ServiceQuote {
  serviceCharge: number;
  serviceChargePct: number;
}

/**
 * Lee la respuesta de `quote_service_charge`: null si no es `ok` o los montos
 * no son números de 0 en adelante (sin servicio confiable no se cobra).
 */
export function parseServiceQuote(raw: unknown): ServiceQuote | null {
  if (!raw || typeof raw !== "object") return null;
  const record = raw as Record<string, unknown>;
  const service = amountOf(record.service_charge);
  const pct = amountOf(record.service_charge_pct);
  if (record.ok !== true || service === null || pct === null || service < 0 || pct < 0)
    return null;
  return { serviceCharge: service, serviceChargePct: pct };
}

/**
 * true si el pedido pasa del tope solo por lo que la factura suma de más (el
 * recargo de servicio o los centavos del IVA por línea): su total no pasa y
 * la factura sí. El cuadro lo explica para que el tope no parezca un error.
 */
export function overCapByInvoiceOnly(rule: ChargeRule | null, total: number): boolean {
  return !!rule && rule.buyerRequired && total <= rule.finalConsumerCap;
}

/** Decimales de un tope con centavos (50,50). */
const CAP_DECIMALS = 2;

/**
 * El tope como lo lee la persona, en su idioma: «50» si es entero y «50,50»
 * si tiene centavos (igual que el mensaje de `billing_required_response`).
 */
export function formatCap(cap: number, locale: string): string {
  const decimals = Number.isInteger(cap) ? 0 : CAP_DECIMALS;
  return new Intl.NumberFormat(locale, {
    minimumFractionDigits: decimals,
    maximumFractionDigits: CAP_DECIMALS,
  }).format(cap);
}

/** Lo que se escribe en el cuadro de cobro: el comprobante y, con factura, los datos. */
export interface ChargeBilling {
  type: BillingType;
  id: string;
  name: string;
  email: string;
  address: string;
}

/**
 * Lo que eligió quien cobra en «Cobrar» (el comprobante y la forma de pago) y
 * lo que vio (D75): la tarjeta lo manda a `confirm_payment` y «Nueva orden», a
 * `create_order`.
 */
export interface ChargeChoice {
  billing: ChargeBilling;
  method: Exclude<PaymentMethod, "pendiente">;
  /** F-266: el total que mostró el cuadro, el que se fijó al abrirlo. */
  expectedTotal: number;
  /** F-262: lo que faltaba cobrar con ese total; null si la regla no llegó. */
  expectedDue: number | null;
}

/**
 * Con qué arranca el cuadro de cobro: los datos de factura que ya tiene el
 * pedido (los del checkout o de «Nueva orden») y, si no, el nombre del
 * cliente para la factura.
 */
export function initialChargeBilling(order: {
  customer_name: string;
  billing_type: BillingType | null;
  billing_id: string | null;
  billing_name: string | null;
  billing_email: string | null;
  billing_address: string | null;
}): ChargeBilling {
  return {
    type: order.billing_type === "factura" ? "factura" : "consumidor_final",
    id: order.billing_id ?? "",
    name: order.billing_name ?? order.customer_name,
    email: order.billing_email ?? "",
    address: order.billing_address ?? "",
  };
}

/** Largos de la base (`orders`): nombre 120, correo 254 y dirección 300. */
export const BILLING_NAME_MAX = 120;
export const BILLING_EMAIL_MAX = 254;
export const BILLING_ADDRESS_MAX = 300;

export type ChargeBillingError = "id_invalid" | "name_required" | "email_invalid";

/**
 * Primer motivo por el que los datos de la factura no sirven, o null. Mismas
 * reglas que `confirm_payment` (como `add_billing_to_order`): cédula por
 * algoritmo o RUC por formato, nombre y, si hay correo, con forma de correo.
 * A consumidor final no se revisa nada.
 */
export function chargeBillingError(b: ChargeBilling): ChargeBillingError | null {
  if (b.type !== "factura") return null;
  if (!isValidCedulaOrRuc(b.id.replace(/\D/g, ""))) return "id_invalid";
  if (!b.name.trim()) return "name_required";
  const email = b.email.trim();
  if (email && !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) return "email_invalid";
  return null;
}
