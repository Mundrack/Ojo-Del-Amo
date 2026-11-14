import type { BillingType, PaymentMethod } from "@/lib/types";
import type { ChargeBilling } from "@/lib/billing-rule-pure";
import type { CartLine } from "@/lib/cart-store";
import { ecuadorLocalToUTC } from "@/lib/utils";
import {
  paymentMethodOf,
  type DeliveryLocation,
  type OrderDetails,
} from "@/lib/order-flow-pure";
import { parseManualFee } from "@/lib/delivery-fee-pure";
import { toOrderModifiers, type OrderModifier } from "@/lib/customization-pure";
import { moneyText } from "@/lib/money-pure";
import type { Allergen } from "@/lib/types";

/**
 * Lo que viaja a `create_order` (H13a, docs/03): el formulario del checkout,
 * la carga exacta de `p_order` y `p_items` de la web y la del pedido que
 * registra el admin. Sus reglas (cuándo se puede seguir) viven en
 * `guided-order-pure.ts`. Sin React ni Supabase.
 */
/** Lo que escribe la persona en el checkout (invitado o cuenta). */
export interface CheckoutForm {
  billingType: BillingType;
  name: string;
  phone: string;
  email: string;
  /** Cédula o RUC (solo factura). */
  billingId: string;
  billingAddr: string;
  consentChecked: boolean;
}

export const EMPTY_CHECKOUT_FORM: CheckoutForm = {
  billingType: "consumidor_final",
  name: "",
  phone: "",
  email: "",
  billingId: "",
  billingAddr: "",
  consentChecked: false,
};

/** `p_order` de `create_order` tal como lo manda la web pública (docs/03). */
export type CreateOrderPayload = Record<
  string,
  string | number | boolean | null | DeliveryLocation
>;

/** La ubicación solo viaja en domicilio (la base la ignora en otro tipo o con el mapa apagado). */
function locationFor(details: OrderDetails): DeliveryLocation | null {
  return details.orderType === "domicilio" ? details.location : null;
}
/** La tarifa escrita a mano por el admin, solo en domicilio y si es un monto válido. */
function manualFeeFor(details: OrderDetails): number | null {
  const fee = parseManualFee(details.manualDeliveryFee);
  return details.orderType === "domicilio" && typeof fee === "number" ? fee : null;
}
/** 6.1: lo de «Agrégale» de una línea; la base fija su precio y la une al plato. */
export type OrderAddon = { menu_item_id: string; quantity: number };

export interface CreateOrderItem {
  [key: string]:
    string | number | boolean | null | OrderModifier[] | OrderAddon[] | Allergen[];
  menu_item_id: string | null;
  variant_label: string | null;
  /** B7.4: la clave de la opción; la base la prefiere a la etiqueta (que puede venir traducida). */
  variant_key: string | null;
  quantity: number;
  combo: boolean;
  notes: string | null;
  /** H28: los cambios de ingredientes; la base los valida y recalcula el precio. */
  modifiers: OrderModifier[];
  /** 6.1: lo agregado de Extras y Porciones, por unidad del plato. */
  addons: OrderAddon[];
  /** 6.5: las alergias de quien come este plato (con `health_consent`). */
  allergens: Allergen[];
}

/** El `p_order` de `create_order` a partir de los datos del pedido y del formulario. */
export function buildOrderPayload(
  details: OrderDetails,
  form: CheckoutForm,
  clientRef: string,
  receiptUrl: string | null,
  privacyVersion: string
): CreateOrderPayload {
  const invoice = form.billingType === "factura";
  return {
    client_ref: clientRef,
    customer_name: form.name.trim(),
    customer_phone: form.phone.trim(),
    order_type: details.orderType,
    // 3b: la tarjeta en línea es «tarjeta» con online_payment; la confirma PayPhone.
    payment_method: paymentMethodOf(details.payment),
    online_payment: details.payment === "tarjeta_en_linea",
    notes: details.notes.trim() || null,
    address: details.orderType === "domicilio" ? details.address.trim() : null,
    delivery_reference:
      details.orderType === "domicilio" ? details.reference.trim() : null,
    people_count: details.orderType === "reserva" ? details.peopleCount : null,
    reservation_at:
      details.orderType === "reserva" ? ecuadorLocalToUTC(details.reservationAt) : null,
    table_number: details.orderType === "restaurante" ? details.tableNumber : null,
    billing_type: form.billingType,
    billing_name: form.name.trim(),
    billing_id: invoice ? form.billingId.trim() : null,
    // El correo solo se pide (y se guarda) para la factura: minimización.
    billing_email: invoice ? form.email.trim() || null : null,
    billing_address: invoice ? form.billingAddr.trim() : null,
    payment_receipt_url: receiptUrl,
    // LOPDP: versión de la política aceptada y alergias solo con autorización.
    consent_version: privacyVersion,
    allergy_notes: details.allergyNotes.trim() || null,
    health_consent: details.healthConsent,
    location: locationFor(details),
    // 6.1: el local que eligió la persona (sin elegir, la base usa el
    // principal). A domicilio no se elige: la base toma el más cercano al
    // punto del mapa (22-oct).
    branch_id: details.orderType === "domicilio" ? null : details.branchId,
  };
}

/** Las líneas del carrito como ítems de `create_order`, sin precios: los fija el servidor. */
export function cartToItems(cart: CartLine[]): CreateOrderItem[] {
  return cart.map((l) => ({
    menu_item_id: l.menu_item_id,
    variant_label: l.variant_label,
    variant_key: l.variant_key ?? null,
    quantity: l.quantity,
    combo: l.combo,
    notes: l.notes ?? null,
    modifiers: toOrderModifiers(l.modifiers ?? []),
    addons: (l.addons ?? []).map((a) => ({
      menu_item_id: a.menu_item_id,
      quantity: a.quantity,
    })),
    allergens: l.allergens ?? [],
  }));
}

/**
 * Lo que se eligió al cobrar en caja (3.3): el comprobante y la forma de
 * pago del cuadro «Cobrar». null = se guarda sin cobrar.
 */
export interface AdminCharge {
  billing: ChargeBilling;
  method: Exclude<PaymentMethod, "pendiente">;
  /**
   * F-257 (D74): el total que mostró «Cobrar», con el servicio que calculó la
   * base (`quote_service_charge`); si `create_order` suma otra cosa, no crea
   * el pedido cobrado.
   */
  expectedTotal: number;
}

/** Los `billing_*` de `create_order`: con factura, los datos; a consumidor final, nada. */
function billingFields(billing: ChargeBilling | null): CreateOrderPayload {
  if (!billing || billing.type !== "factura") return { billing_type: "consumidor_final" };
  return {
    billing_type: "factura",
    billing_id: billing.id.replace(/\D/g, ""),
    billing_name: billing.name.trim(),
    billing_email: billing.email.trim() || null,
    billing_address: billing.address.trim() || null,
  };
}

/**
 * `p_order` del pedido que registra el admin (docs/03): mismo camino que la
 * web, pero el admin sí fija el estado porque cobra en caja al momento. Desde
 * 3.3, al cobrar lleva el comprobante y la forma de pago del cuadro «Cobrar»
 * (por encima del tope de consumidor final, la base exige los datos). Desde
 * el 28-oct (F-246, decisión del dueño), cobrado o no, va a la cocina: lo
 * entrega quien lo sirve. Desde F-257 (D74), al cobrar lleva también el total
 * que mostró el cuadro (`expected_total`, en texto con centavos).
 */
export function buildAdminOrderPayload(
  details: OrderDetails,
  customer: { name: string; phone: string; loyaltyMemberId?: string | null },
  clientRef: string,
  charge: AdminCharge | null
): CreateOrderPayload {
  const paidNow = charge !== null;
  return {
    client_ref: clientRef,
    customer_name: customer.name.trim(),
    customer_phone: customer.phone.trim() || null,
    order_type: details.orderType,
    // F-246 (28-oct): cobrado o no, empieza preparando; «Entregado» lo marca
    // quien lo sirve (antes, al cobrar nacía entregado y no pasaba por la cocina).
    status: "preparando",
    payment_status: paidNow ? "pagada" : "pendiente",
    // El panel no ofrece la tarjeta en línea (3b): si llegara, va como tarjeta.
    payment_method: charge ? charge.method : paymentMethodOf(details.payment),
    ...billingFields(charge?.billing ?? null),
    people_count: details.orderType === "reserva" ? details.peopleCount : null,
    reservation_at:
      details.orderType === "reserva" ? ecuadorLocalToUTC(details.reservationAt) : null,
    address: details.orderType === "domicilio" ? details.address.trim() : null,
    delivery_reference:
      details.orderType === "domicilio" ? details.reference.trim() || null : null,
    table_number: details.orderType === "restaurante" ? details.tableNumber : null,
    location: locationFor(details),
    // DR22: tarifa a mano del admin; null = la de la distancia (o se acuerda por WhatsApp).
    delivery_fee: manualFeeFor(details),
    // H16: cliente frecuente del local; la base lo ignora sin consentimiento vigente.
    loyalty_member_id: customer.loyaltyMemberId ?? null,
    // D116: la sucursal elegida en «Nueva orden» (null = la principal); la
    // base la valida (abierta, del negocio y con orders.create ahí).
    branch_id: details.branchId,
    // F-257 (D74): la base valida el texto antes de castear (try_numeric).
    ...(charge ? { expected_total: moneyText(charge.expectedTotal) } : {}),
  };
}
