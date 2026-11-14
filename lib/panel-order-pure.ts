import type { QuoteLine } from "@/lib/billing-rule-pure";
import type { CartLine } from "@/lib/cart-store";
import { modifiersPrice } from "@/lib/customization-pure";
import { parseManualFee } from "@/lib/delivery-fee-pure";
import {
  accountsError,
  advanceAmount,
  type AccountsError,
  type ReservationPlan,
} from "@/lib/guided-reservation-pure";
import { roundMoney } from "@/lib/money-pure";
import { MAX_PEOPLE, MIN_PEOPLE, type OrderDetails } from "@/lib/order-flow-pure";
import type { CreateOrderPayload } from "@/lib/order-payload-pure";
import type { OrderType } from "@/lib/types";
import { ecuadorLocalToUTC } from "@/lib/utils";
import { isValidPhone } from "@/lib/validation";

/**
 * «Nueva orden» del panel con el pedido guiado (6.1, parte C, docs/42): los
 * pasos, cuándo se puede seguir y lo que viaja a `create_reservation` en una
 * reserva por teléfono. Lo propio del personal: cualquier forma de pago,
 * guardar sin cobrar o cobrar al momento, y en la reserva el anticipo que ya
 * se pagó (o «todavía no paga»). Sin React ni Supabase; la base decide.
 */
export type PanelStep = "tipo" | "datos" | "cuentas" | "carta" | "pedido" | "cobro";

/** Los pasos de cada tipo; la reserva suma «cuentas». */
export function panelSteps(orderType: OrderType | null): readonly PanelStep[] {
  if (!orderType) return ["tipo"];
  return orderType === "reserva"
    ? ["tipo", "datos", "cuentas", "carta", "pedido", "cobro"]
    : ["tipo", "datos", "carta", "pedido", "cobro"];
}

/** Lo que el personal anota del anticipo de una reserva por teléfono. */
export type StaffAdvance = "total" | "mitad" | "ninguno";
export type StaffMethod = "efectivo" | "tarjeta" | "transferencia";

export interface StaffPayment {
  /** El anticipo ya se pagó (se registra verificado y entra en el turno si es efectivo). */
  paidNow: boolean;
  method: StaffMethod | null;
}

/** Por qué todavía no se puede dejar un paso: clave de `admin.guided_order.errors`. */
export type PanelStepError =
  | "type_required"
  | "name_required"
  | "phone_invalid"
  | "table_required"
  | "address_required"
  | "delivery_fee_invalid"
  | "reservation_required"
  | "empty_cart"
  | "method_required"
  | AccountsError;

export interface PanelContext {
  orderType: OrderType | null;
  details: OrderDetails;
  customer: { name: string; phone: string };
  lines: CartLine[];
  plan: ReservationPlan;
  /** Las mesas del local (`branches.table_count`). */
  tables: number;
  advance: StaffAdvance;
  payment: StaffPayment;
}

function dataError(ctx: PanelContext): PanelStepError | null {
  const d = ctx.details;
  if (!ctx.customer.name.trim()) return "name_required";
  if (ctx.customer.phone.trim() && !isValidPhone(ctx.customer.phone))
    return "phone_invalid";
  if (ctx.orderType === "restaurante" && !(d.tableNumber && d.tableNumber <= ctx.tables))
    return "table_required";
  if (ctx.orderType === "domicilio") {
    if (!d.address.trim()) return "address_required";
    if (parseManualFee(d.manualDeliveryFee) === "invalid") return "delivery_fee_invalid";
  }
  if (
    ctx.orderType === "reserva" &&
    (!d.reservationAt || d.peopleCount < MIN_PEOPLE || d.peopleCount > MAX_PEOPLE)
  )
    return "reservation_required";
  return null;
}

/** El anticipo que se anota: sin platos pedidos al reservar, no hay anticipo. */
export function staffAdvanceOf(advance: StaffAdvance, lines: CartLine[]): StaffAdvance {
  return lines.length === 0 ? "ninguno" : advance;
}

/** El primer motivo por el que no se puede dejar este paso, o null. */
export function panelStepError(
  step: PanelStep,
  ctx: PanelContext
): PanelStepError | null {
  switch (step) {
    case "tipo":
      return ctx.orderType ? null : "type_required";
    case "datos":
      return dataError(ctx);
    case "cuentas":
      return accountsError(ctx.plan);
    case "carta":
    case "pedido":
      // La reserva por teléfono puede guardarse sin platos (solo la mesa).
      return ctx.orderType !== "reserva" && ctx.lines.length === 0 ? "empty_cart" : null;
    case "cobro":
      return ctx.orderType === "reserva" &&
        staffAdvanceOf(ctx.advance, ctx.lines) !== "ninguno" &&
        ctx.payment.paidNow &&
        !ctx.payment.method
        ? "method_required"
        : null;
  }
}

/** El primer paso con algo pendiente antes de guardar (para volver a él), o null. */
export function firstBlockingStep(
  ctx: PanelContext
): { step: PanelStep; error: PanelStepError } | null {
  for (const step of panelSteps(ctx.orderType)) {
    const error = panelStepError(step, ctx);
    if (error) return { step, error };
  }
  return null;
}

/** Lo que se paga ahora en una reserva por teléfono, orientativo (la base lo calcula). */
export function staffAdvanceAmount(total: number, advance: StaffAdvance): number {
  return advance === "ninguno" ? 0 : advanceAmount(total, advance);
}

/**
 * El `p_reservation` de `create_reservation` desde el panel: el titular, la
 * fecha (hora de Ecuador a UTC), las personas, el anticipo y, si ya se pagó,
 * cómo. Con una sola cuenta no viajan datos de factura: se dan al cobrarla.
 */
export function buildStaffReservationPayload(
  details: OrderDetails,
  customer: { name: string; phone: string },
  advance: StaffAdvance,
  payment: StaffPayment,
  clientRef: string
): CreateOrderPayload {
  const paid = advance !== "ninguno" && payment.paidNow;
  return {
    client_ref: clientRef,
    customer_name: customer.name.trim(),
    customer_phone: customer.phone.trim() || null,
    reservation_at: ecuadorLocalToUTC(details.reservationAt),
    people_count: details.peopleCount,
    branch_id: details.branchId,
    advance_plan: advance,
    paid_now: paid,
    payment_method: paid ? payment.method : null,
    notes: details.notes.trim() || null,
    allergy_notes: details.allergyNotes.trim() || null,
    health_consent: details.healthConsent,
  };
}

/**
 * F-257 (D74): las líneas que cobraría `create_order`, para que la base
 * calcule su servicio (`quote_service_charge`) antes de abrir «Cobrar»: cada
 * plato con su precio (la variante, el combo y los cambios de ingredientes,
 * como `unit_price` de la base) por su cantidad y, aparte, cada porción de
 * «Agrégale» con su cantidad por la del plato, como las líneas hijas de la
 * base (con su propio plato, que fija su tarifa de IVA). Los precios son los
 * de la carta en pantalla: al crear, la base vuelve a sumar y no cobra si el
 * total no coincide. Una línea sin plato no cuenta (la base la rechaza).
 */
export function linesForQuote(lines: CartLine[]): QuoteLine[] {
  return lines.flatMap((l) => {
    if (!l.menu_item_id) return [];
    const unit = roundMoney(
      l.unit_price +
        (l.combo ? l.combo_extra_price : 0) +
        modifiersPrice(l.modifiers ?? [])
    );
    return [
      {
        menu_item_id: l.menu_item_id,
        quantity: l.quantity,
        subtotal: roundMoney(unit * l.quantity),
      },
      ...(l.addons ?? []).map((a) => ({
        menu_item_id: a.menu_item_id,
        quantity: a.quantity * l.quantity,
        subtotal: roundMoney(roundMoney(a.unit_price) * a.quantity * l.quantity),
      })),
    ];
  });
}
