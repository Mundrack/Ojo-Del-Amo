"use client";

import { useCallback, useEffect, useMemo, useState } from "react";
import type { OrderType } from "@/lib/types";
import { BRAND } from "@/lib/brand";
import { cartTotals, keepAccounts, useCart } from "@/lib/cart-store";
import { buyerRequired, ruleForBranch } from "@/lib/billing-rule-pure";
import { deliveryFeeFor, orderTotal } from "@/lib/delivery-fee-pure";
import {
  firstStepOf,
  stepError,
  stepsFor,
  type GuidedStep,
  type StepError,
} from "@/lib/guided-order-pure";
import { makeDraft, parseDraft } from "@/lib/guided-draft-pure";
import { branchFor, tablesFor } from "@/lib/guided-config-pure";
import {
  advanceAmount,
  DEFAULT_PLAN,
  type ReservationPlan,
} from "@/lib/guided-reservation-pure";
import { useGuidedConfig } from "@/lib/guided-order/use-guided-config";
import { useReservationSubmit } from "@/lib/guided-order/use-reservation-submit";
import { useBillingRule } from "@/lib/order-flow/use-billing-rule";
import { useCheckoutForm } from "@/lib/order-flow/use-checkout-form";
import { useOrderDetails } from "@/lib/order-flow/use-order-details";
import { useOrderHours } from "@/lib/order-flow/use-order-hours";
import { blocksWebOrder, isClosed } from "@/lib/order-hours-pure";
import { useOrderSubmit, type SubmitFailure } from "@/lib/order-flow/use-order-submit";
import { usePaymentOptions } from "@/lib/order-flow/use-payment-options";
import { useReceiptUpload } from "@/lib/order-flow/use-receipt-upload";
import { reservationInstant } from "@/lib/reservation-window-pure";

/** Dónde vive el borrador del pedido en el teléfono (6.3). */
const DRAFT_KEY = `${BRAND.storagePrefix}-pedido-borrador`;

function readDraft() {
  try {
    return parseDraft(JSON.parse(localStorage.getItem(DRAFT_KEY) || "null"), Date.now());
  } catch {
    return null;
  }
}

function writeDraft(value: unknown) {
  try {
    if (value === null) localStorage.removeItem(DRAFT_KEY);
    else localStorage.setItem(DRAFT_KEY, JSON.stringify(value));
  } catch {
    /* modo privado o sin espacio: el pedido sigue en memoria */
  }
}

/**
 * El estado del pedido guiado (6.1, docs/42): el tipo, el paso, los datos del
 * pedido y de quien pide, el carrito y el comprobante. Avanza solo si el paso
 * está completo (`stepError`) y guarda un borrador en el teléfono para que el
 * pedido no se pierda al recargar (6.3), que se borra al crear el pedido. El
 * pedido lo crea `create_order` por `useOrderSubmit`, como siempre (docs/03);
 * la reserva, con sus cuentas y su anticipo, `create_reservation` (6.1 B).
 */
export function useGuidedOrder(initialType: OrderType | null, degraded: boolean) {
  const paymentOptions = usePaymentOptions();
  const order = useOrderDetails(initialType ?? "restaurante", {
    paymentOptions,
    reservationStart: "empty",
  });
  const { details, setOrderType, patch } = order;
  const [orderType, setType] = useState<OrderType | null>(initialType);
  const [step, setStep] = useState<GuidedStep>(
    initialType ? firstStepOf(initialType) : "tipo"
  );
  const checkout = useCheckoutForm(true);
  const { form, set: setField, needsConsent, userId } = checkout;
  const receipt = useReceiptUpload();
  const submitOrder = useOrderSubmit(receipt);
  const submitReservation = useReservationSubmit(receipt);
  // 6.1 B: las cuentas de la reserva y el anticipo.
  const [plan, setPlanState] = useState<ReservationPlan>(DEFAULT_PLAN);
  const baseRule = useBillingRule(true);
  const cart = useCart();
  const config = useGuidedConfig();
  // Hasta leer el borrador no se guarda nada: si no, se pisaría con el pedido vacío.
  const [ready, setReady] = useState(false);

  const itemsTotal = cartTotals(cart).total;
  const total = orderTotal(itemsTotal, deliveryFeeFor(details));
  const advance = advanceAmount(itemsTotal, plan.advance);
  const steps = stepsFor(orderType);
  const index = Math.max(0, steps.indexOf(step));
  const branch = branchFor(config, details.branchId);
  const tables = tablesFor(config, details.branchId);
  // D116: el servicio y el tope son los de la sucursal elegida; a domicilio
  // la base elige el local más cercano, y rige el de la principal.
  const rule = ruleForBranch(baseRule, orderType === "domicilio" ? null : branch);
  const overCap = buyerRequired(rule, total);
  // Los especiales para reservas salen en una reserva desde N personas (6.1).
  const specialsOpen =
    orderType === "reserva" && details.peopleCount >= config.specialsMinPeople;
  // D123: el horario del local, como ayuda (la regla vive en la base). Para
  // ahora; a domicilio, el de la principal (la base elige el que entrega). La
  // reserva se juzga por su hora, en su local.
  const hours = useOrderHours({
    branchId: orderType === "domicilio" ? null : branch?.id,
  });
  const reservationAt =
    orderType === "reserva"
      ? (reservationInstant(details.reservationAt)?.toISOString() ?? null)
      : null;
  const reservationHours = useOrderHours({
    branchId: branch?.id,
    at: reservationAt,
    enabled: reservationAt !== null,
  });
  const closedNow = blocksWebOrder(hours, orderType);
  const reservationClosed = reservationAt !== null && isClosed(reservationHours);

  // El borrador se lee del teléfono como una fuente externa, después del
  // primer pintado (el servidor no tiene localStorage), igual que el perfil en
  // `useCheckoutForm`. Si la dirección trae `?tipo=`, manda la dirección.
  useEffect(() => {
    let active = true;
    const draft = initialType ? null : readDraft();
    void Promise.resolve(draft).then((d) => {
      if (!active) return;
      if (d) {
        patch({ ...d.details, ...(d.orderType ? { orderType: d.orderType } : {}) });
        if (d.name) setField("name", d.name);
        if (d.phone) setField("phone", d.phone);
        setPlanState(d.plan);
        setType(d.orderType);
        setStep(d.step);
      }
      setReady(true);
    });
    return () => {
      active = false;
    };
  }, [initialType, patch, setField]);

  // Cada cambio se guarda, ya con el borrador recuperado.
  useEffect(() => {
    if (!ready) return;
    writeDraft(makeDraft(orderType, step, details, form, plan, Date.now()));
  }, [ready, orderType, step, details, form, plan]);

  const chooseType = useCallback(
    (type: OrderType) => {
      setType(type);
      setOrderType(type);
      setStep(firstStepOf(type));
      // Fuera de una reserva no hay cuentas: todo a la primera.
      if (type !== "reserva") keepAccounts(1);
    },
    [setOrderType]
  );

  /** Las cuentas de la reserva: con menos, lo pedido de las que se van pasa a la primera. */
  const setPlan = useCallback((next: ReservationPlan) => {
    setPlanState(next);
    keepAccounts(next.split ? next.accounts.length : 1);
  }, []);

  /** Cambia de local: la mesa es de un local, así que se vuelve a elegir. */
  const chooseBranch = useCallback(
    (id: string) => {
      if (id !== branch?.id) patch({ branchId: id, tableNumber: null });
    },
    [branch?.id, patch]
  );

  const errorOf = useCallback(
    (at: GuidedStep): StepError | null =>
      stepError(at, {
        orderType,
        details,
        form,
        cart,
        degraded,
        overCap,
        needsConsent,
        tables,
        plan,
        paymentOptions,
        closedNow,
        reservationClosed,
      }),
    [
      orderType,
      details,
      form,
      cart,
      degraded,
      overCap,
      needsConsent,
      tables,
      plan,
      paymentOptions,
      closedNow,
      reservationClosed,
    ]
  );

  /** Pasa al paso siguiente si este está completo; si no, devuelve el motivo. */
  const next = useCallback((): StepError | null => {
    const error = errorOf(step);
    if (error) return error;
    const following = steps[index + 1];
    if (following) setStep(following);
    return null;
  }, [errorOf, step, steps, index]);

  const back = useCallback(() => {
    const previous = steps[index - 1];
    if (previous) setStep(previous);
  }, [steps, index]);

  /** Crea el pedido. Si entra, se borra el borrador y `useOrderSubmit` lleva al seguimiento. */
  const submit = useCallback(async (): Promise<SubmitFailure | StepError | null> => {
    const error = errorOf("confirmar");
    if (error) return error;
    const failure =
      orderType === "reserva"
        ? await submitReservation(details, form, plan, cart, userId, needsConsent)
        : await submitOrder(details, form, cart, userId, needsConsent);
    if (!failure) writeDraft(null);
    return failure;
  }, [
    errorOf,
    orderType,
    details,
    cart,
    plan,
    submitOrder,
    submitReservation,
    form,
    userId,
    needsConsent,
  ]);

  const progress = useMemo(
    () => ({ current: index + 1, total: steps.length }),
    [index, steps.length]
  );

  return {
    orderType,
    step,
    steps,
    progress,
    chooseType,
    config,
    branch,
    tables,
    specialsOpen,
    chooseBranch,
    goTo: setStep,
    next,
    back,
    submit,
    order,
    checkout,
    receipt,
    paymentOptions,
    rule,
    cart,
    itemsTotal,
    total,
    overCap,
    plan,
    setPlan,
    advance,
    hours,
    reservationHours,
  };
}

export type GuidedOrderState = ReturnType<typeof useGuidedOrder>;
