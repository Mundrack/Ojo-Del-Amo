import type { OrderType, PaymentOptions } from "@/lib/types";
import type { CartLine } from "@/lib/cart-store";
import type { CheckoutForm } from "@/lib/order-payload-pure";
import { deliveryRejected } from "@/lib/delivery-fee-pure";
import {
  allowedPayments,
  MAX_PEOPLE,
  MIN_PEOPLE,
  TABLES,
  type OrderDetails,
} from "@/lib/order-flow-pure";
import {
  reservationWindowError,
  type ReservationWindowError,
} from "@/lib/reservation-window-pure";
import { isValidCedulaOrRuc, isValidPhone } from "@/lib/validation";
import {
  accountsError,
  type AccountsError,
  type ReservationPlan,
} from "@/lib/guided-reservation-pure";

/**
 * El pedido guiado (6.1, docs/42): los pasos de cada tipo de pedido y cuándo se
 * puede dejar cada uno. El borrador está en `guided-draft-pure.ts`; lo que
 * viaja a `create_order` lo arma `cartToItems`, como en el resto de la web.
 * Sin React ni Supabase; la validación de verdad la hace `create_order` (docs/03).
 */
export type GuidedStep =
  | "tipo"
  | "mesa"
  | "retiro"
  | "direccion"
  | "reserva"
  | "titular"
  | "cuentas"
  | "carta"
  | "pedido"
  | "pago"
  | "anticipo"
  | "comprobante"
  | "confirmar";

/** Los pasos de cada tipo, en orden; el primero siempre es elegir el tipo. */
export const GUIDED_STEPS: Record<OrderType, readonly GuidedStep[]> = {
  restaurante: ["tipo", "mesa", "carta", "pedido", "pago", "comprobante", "confirmar"],
  para_llevar: ["tipo", "retiro", "carta", "pedido", "pago", "comprobante", "confirmar"],
  domicilio: ["tipo", "direccion", "carta", "pedido", "pago", "comprobante", "confirmar"],
  // 6.1 B: la reserva por cuentas; el anticipo reemplaza a la forma de pago
  // (solo transferencia en la web) y la factura de cada cuenta sale en el local.
  reserva: [
    "tipo",
    "reserva",
    "titular",
    "cuentas",
    "carta",
    "pedido",
    "anticipo",
    "comprobante",
    "confirmar",
  ],
};

/** Los pasos que se ven: sin tipo elegido, solo el primero. */
export function stepsFor(orderType: OrderType | null): readonly GuidedStep[] {
  return orderType ? GUIDED_STEPS[orderType] : ["tipo"];
}

/** El paso que sigue al de elegir el tipo. */
export function firstStepOf(orderType: OrderType): GuidedStep {
  return GUIDED_STEPS[orderType][1];
}

/** Dónde se piden el nombre y el teléfono: en la mesa, al confirmar. */
export function asksContactOn(orderType: OrderType | null): GuidedStep {
  if (orderType === "para_llevar") return "retiro";
  if (orderType === "domicilio") return "direccion";
  if (orderType === "reserva") return "titular";
  return "confirmar";
}

/** Por qué todavía no se puede dejar un paso: clave de `guided.errors`. */
export type StepError =
  | "type_required"
  | "table_required"
  | "name_required"
  | "phone_required"
  | "phone_invalid"
  | "address_required"
  | "out_of_delivery_range"
  | ReservationWindowError
  | "people_required"
  | "empty_cart"
  | "allergy_consent_required"
  | "billing_required"
  | "billing_id_required"
  | "invoice_email_required"
  | "invoice_address_required"
  | "consent_required"
  | "degraded_notice"
  // D82 (F-349): la web no puede cobrar ese tipo (sin cuenta para transferir).
  | "payment_unavailable"
  // D123: el local está cerrado ahora (un pedido) o a la hora reservada.
  | "closed_now"
  | "reservation_closed"
  | AccountsError;

export interface StepContext {
  orderType: OrderType | null;
  details: OrderDetails;
  form: CheckoutForm;
  cart: CartLine[];
  /** La carta es el respaldo estático: se mira, no se pide. */
  degraded: boolean;
  /** El pedido pasa del tope de consumidor final (3.3): el comprobante va con datos. */
  overCap: boolean;
  needsConsent: boolean;
  /** Las mesas del local elegido (`branches.table_count`); 9 si no se sabe. */
  tables?: number;
  /** 6.1 B: las cuentas y el anticipo de la reserva. */
  plan?: ReservationPlan;
  /** D82: las formas de pago de la web; sin ninguna para el tipo, no se sigue. */
  paymentOptions?: PaymentOptions;
  /**
   * D123: el local está cerrado ahora y el pedido es para ahora
   * (`blocksWebOrder`): no se sigue al pago. La regla vive en `create_order`.
   */
  closedNow?: boolean;
  /** D123: la hora de la reserva cae fuera del horario de su local. */
  reservationClosed?: boolean;
  now?: Date;
}

function contactError(form: CheckoutForm): StepError | null {
  if (!form.name.trim()) return "name_required";
  if (!form.phone.trim()) return "phone_required";
  if (!isValidPhone(form.phone)) return "phone_invalid";
  return null;
}

/** ¿Algún plato lleva alergias marcadas, o hay alergias escritas? */
export function hasAllergyData(cart: CartLine[], freeText: string): boolean {
  return freeText.trim() !== "" || cart.some((l) => (l.allergens?.length ?? 0) > 0);
}

function billingError(ctx: StepContext): StepError | null {
  const { form } = ctx;
  // Con cuentas separadas, cada factura sale en el local, al pagar esa cuenta.
  if (ctx.orderType === "reserva" && ctx.plan?.split) return null;
  if (ctx.overCap && form.billingType !== "factura") return "billing_required";
  if (form.billingType !== "factura") return null;
  if (!isValidCedulaOrRuc(form.billingId)) return "billing_id_required";
  if (!form.email.trim() || !form.email.includes("@")) return "invoice_email_required";
  if (!form.billingAddr.trim()) return "invoice_address_required";
  return null;
}

function reservationError(d: OrderDetails, now: Date): StepError | null {
  const dateError = reservationWindowError(d.reservationAt, now);
  if (dateError) return dateError;
  return d.peopleCount >= MIN_PEOPLE && d.peopleCount <= MAX_PEOPLE
    ? null
    : "people_required";
}

function cartError(ctx: StepContext): StepError | null {
  if (ctx.cart.length === 0) return "empty_cart";
  return hasAllergyData(ctx.cart, ctx.details.allergyNotes) && !ctx.details.healthConsent
    ? "allergy_consent_required"
    : null;
}

/**
 * Lo que se vuelve a revisar justo antes de crear el pedido: el reloj avanzó
 * (la reserva) y el carrito pudo cambiar (el tope de consumidor final). Desde
 * 6.4 (B6.1) la captura de la transferencia ya no se exige aquí: se puede
 * subir después, desde el seguimiento (docs/03).
 */
function confirmError(ctx: StepContext): StepError | null {
  const now = ctx.now ?? new Date();
  if (ctx.degraded) return "degraded_notice";
  const checks: (StepError | null)[] = [
    cartError(ctx),
    ctx.closedNow ? "closed_now" : null,
    ctx.orderType === "reserva" ? reservationError(ctx.details, now) : null,
    ctx.orderType === "reserva" && ctx.reservationClosed ? "reservation_closed" : null,
    billingError(ctx),
    contactError(ctx.form),
  ];
  const first = checks.find((e) => e !== null);
  if (first) return first;
  if (ctx.needsConsent && !ctx.form.consentChecked) return "consent_required";
  return null;
}

/**
 * D82 (F-349): la web no tiene cómo cobrar este tipo de pedido (ninguna forma
 * se ofrece: sin cuenta para transferir, la reserva, y el domicilio sin
 * contra entrega ni tarjeta en línea). «¿Cómo quieres tu pedido?» lo apaga y
 * el pedido guiado no deja seguir; `create_order` lo rechazaría igual.
 */
export function paymentUnavailable(
  orderType: OrderType,
  options: PaymentOptions
): boolean {
  return allowedPayments(orderType, options).length === 0;
}

/**
 * El primer motivo por el que no se puede dejar este paso, o null. D82
 * (F-349): si la web no puede cobrar el tipo elegido (sin cuenta para
 * transferir, a domicilio sin contra entrega ni tarjeta en línea, o una
 * reserva), ningún paso después de elegirlo deja seguir; el aviso sale desde
 * el primero, también si el tipo llegó por la dirección (`?tipo=`).
 */
export function stepError(step: GuidedStep, ctx: StepContext): StepError | null {
  const { details: d } = ctx;
  if (
    step !== "tipo" &&
    ctx.orderType &&
    ctx.paymentOptions &&
    paymentUnavailable(ctx.orderType, ctx.paymentOptions)
  )
    return "payment_unavailable";
  switch (step) {
    case "tipo":
      return ctx.orderType ? null : "type_required";
    case "mesa":
      return d.tableNumber && d.tableNumber <= (ctx.tables ?? TABLES)
        ? null
        : "table_required";
    case "retiro":
    case "titular":
      return contactError(ctx.form);
    case "direccion":
      if (!d.address.trim()) return "address_required";
      if (deliveryRejected(d)) return "out_of_delivery_range";
      return contactError(ctx.form);
    case "reserva":
      return (
        reservationError(d, ctx.now ?? new Date()) ??
        (ctx.reservationClosed ? "reservation_closed" : null)
      );
    case "cuentas":
      return ctx.plan ? accountsError(ctx.plan) : null;
    case "carta":
      return ctx.cart.length > 0 ? null : "empty_cart";
    case "pedido":
      // D123: fuera del horario se puede armar el pedido, pero no seguir al pago.
      return cartError(ctx) ?? (ctx.closedNow ? "closed_now" : null);
    case "pago":
    case "anticipo":
      return null;
    case "comprobante":
      return billingError(ctx);
    case "confirmar":
      return confirmError(ctx);
  }
}

/**
 * B6.8 (i18n-a11y-perf-15): el campo que muestra el aviso de cada error de
 * un paso, para marcarlo (`aria-invalid`, el mensaje debajo) y llevar el foco
 * ahí. null: el error no es de un campo (el tipo, la carta, las cuentas…) y
 * se avisa como siempre.
 */
export type GuidedFieldKey =
  | "name"
  | "phone"
  | "address"
  | "reservation_at"
  | "billing_id"
  | "billing_email"
  | "billing_address"
  | "consent";

const FIELD_OF: Partial<Record<StepError, GuidedFieldKey>> = {
  name_required: "name",
  phone_required: "phone",
  phone_invalid: "phone",
  address_required: "address",
  out_of_delivery_range: "address",
  reservation_datetime_required: "reservation_at",
  reservation_datetime_invalid: "reservation_at",
  reservation_closed: "reservation_at",
  billing_id_required: "billing_id",
  invoice_email_required: "billing_email",
  invoice_address_required: "billing_address",
  consent_required: "consent",
};

/** El campo del aviso de `error`, o null si no es de un campo. */
export function stepErrorField(error: StepError): GuidedFieldKey | null {
  return FIELD_OF[error] ?? null;
}
