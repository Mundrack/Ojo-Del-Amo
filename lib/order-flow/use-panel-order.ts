"use client";

import { useCallback, useState } from "react";
import { useRouter } from "next/navigation";
import { useTranslations } from "next-intl";
import { toast } from "sonner";
import { reservationsHref } from "@/lib/admin-orders-pure";
import {
  ruleForBranch,
  serviceChargeNotice,
  type ServiceQuote,
} from "@/lib/billing-rule-pure";
import { cartTotals } from "@/lib/cart-store";
import { friendlyError } from "@/lib/errors";
import { tablesFor } from "@/lib/guided-config-pure";
import { useGuidedConfig } from "@/lib/guided-order/use-guided-config";
import { DEFAULT_PLAN, type ReservationPlan } from "@/lib/guided-reservation-pure";
import type { LoyaltyMember } from "@/lib/loyalty-pure";
import {
  buildAdminOrderPayload,
  cartToItems,
  type AdminCharge,
} from "@/lib/order-payload-pure";
import { useBillingRule } from "@/lib/order-flow/use-billing-rule";
import { useOrderDetails } from "@/lib/order-flow/use-order-details";
import { usePanelBranch } from "@/lib/order-flow/use-panel-branch";
import {
  OUT_OF_STOCK_TOAST_MS,
  SAVE_TOAST_MS,
  usePanelLines,
} from "@/lib/order-flow/use-panel-lines";
import {
  buildStaffReservationPayload,
  firstBlockingStep,
  linesForQuote,
  panelStepError,
  panelSteps,
  staffAdvanceOf,
  type PanelContext,
  type PanelStep,
  type PanelStepError,
  type StaffAdvance,
  type StaffPayment,
} from "@/lib/panel-order-pure";
import { reservationAccounts } from "@/lib/reservation-payload-pure";
import { createOrder, newClientRef, quoteServiceCharge } from "@/lib/services/orders";
import { createReservation } from "@/lib/services/reservations";
import type { OrderType } from "@/lib/types";

const NO_PAYMENT: StaffPayment = { paidNow: false, method: null };

/**
 * El estado de «Nueva orden» del panel con el pedido guiado (6.1, parte C):
 * el tipo, el paso, los datos, las líneas (de esta orden, nunca del carrito
 * del cliente; desde F-247 en `usePanelLines`, que comparte «Agregar
 * platos»), las cuentas de una reserva y lo que se cobró. Guarda por
 * `create_order` (mismo camino que la web, H13b) o, en una reserva,
 * `create_reservation`; la base decide y su `message` se muestra tal cual.
 * `onStockChange` corre después de cada intento de guardar la orden (creada
 * o rechazada, p. ej. por out_of_stock): el panel vuelve a leer lo que queda.
 * Desde F-257 (D74), antes de abrir «Cobrar» la base calcula el servicio de
 * las líneas (`quoteService`): el cuadro muestra y manda el total con él.
 */
export function usePanelOrder(onSaved: () => void, onStockChange?: () => void) {
  const t = useTranslations("admin.guided_order");
  const router = useRouter();
  const order = useOrderDetails("restaurante", { payment: "efectivo" });
  const { setOrderType, reset } = order;
  const config = useGuidedConfig();
  // D116: la sucursal de la orden (los datos ya la traen).
  const { branches, branchId, branch, details, chooseBranch } = usePanelBranch(
    order.details,
    order.patch
  );
  const [orderType, setType] = useState<OrderType | null>(null);
  const [step, setStep] = useState<PanelStep>("tipo");
  const [customer, setCustomer] = useState({ name: "", phone: "" });
  const [member, setMember] = useState<LoyaltyMember | null>(null);
  const { lines, setLines, addLine, actions } = usePanelLines();
  const [plan, setPlanState] = useState<ReservationPlan>(DEFAULT_PLAN);
  const [advance, setAdvance] = useState<StaffAdvance>("total");
  const [payment, setPayment] = useState<StaffPayment>(NO_PAYMENT);
  const [saving, setSaving] = useState(false);
  const [quoting, setQuoting] = useState(false);
  // Clave de idempotencia (DR42): se renueva después de cada orden creada.
  const [clientRef, setClientRef] = useState<string>(newClientRef);

  const steps = panelSteps(orderType);
  const index = Math.max(0, steps.indexOf(step));
  // Mientras la lista no llega, las mesas de la principal (get_guided_config).
  const tables = tablesFor(
    branches.length > 0 ? { ...config, branches } : config,
    branchId
  );
  const total = cartTotals(lines).total;
  // F-136: el servicio que se suma en el local, para avisarlo en «Tu pedido».
  const billingRule = ruleForBranch(useBillingRule(true), branch);
  const servicePct = serviceChargeNotice(billingRule, orderType);
  const ctx: PanelContext = {
    orderType,
    details,
    customer,
    lines,
    plan,
    tables,
    advance,
    payment,
  };

  const chooseType = useCallback(
    (type: OrderType) => {
      setType(type);
      setOrderType(type);
      setStep("datos");
    },
    [setOrderType]
  );

  /** Las cuentas de la reserva: con menos, lo de las que se van pasa a la primera. */
  const setPlan = useCallback(
    (next: ReservationPlan) => {
      setPlanState(next);
      const count = next.split ? next.accounts.length : 1;
      setLines((l) =>
        l.map((x) => ((x.account ?? 0) >= count ? { ...x, account: 0 } : x))
      );
    },
    [setLines]
  );

  /** Pasa al paso siguiente si este está completo; si no, devuelve el motivo. */
  function next(): PanelStepError | null {
    const error = panelStepError(step, ctx);
    if (error) return error;
    const following = steps[index + 1];
    if (following) setStep(following);
    return null;
  }
  function back() {
    const previous = steps[index - 1];
    if (previous) setStep(previous);
  }

  function clear() {
    setType(null);
    setStep("tipo");
    setCustomer({ name: "", phone: "" });
    setMember(null);
    setLines([]);
    setPlanState(DEFAULT_PLAN);
    setAdvance("total");
    setPayment(NO_PAYMENT);
    setClientRef(newClientRef());
    reset();
  }

  /** Antes de guardar: el primer paso con algo pendiente (y se vuelve a él). */
  function blocked(): string | null {
    const found = firstBlockingStep(ctx);
    if (!found) return null;
    setStep(found.step);
    return t(`errors.${found.error}`);
  }

  /**
   * F-257 (D74): el servicio de estas líneas, calculado por la base
   * (`quote_service_charge`, la regla de `create_order`), para abrir «Cobrar»
   * con el total que se va a cobrar. null si falta algo o la base no lo dio
   * (avisa con su mensaje): sin servicio confiable no se abre el cuadro.
   */
  async function quoteService(): Promise<ServiceQuote | null> {
    const missing = blocked();
    if (missing || !orderType) {
      toast.error(missing ?? t("errors.type_required"));
      return null;
    }
    setQuoting(true);
    const res = await quoteServiceCharge(orderType, linesForQuote(lines), branchId);
    setQuoting(false);
    if (!res.ok) {
      toast.error(res.message ?? t("errors.quote_failed"), { duration: SAVE_TOAST_MS });
      return null;
    }
    return res.quote;
  }

  /** Guarda la orden sin cobrar o cobrada con lo del cuadro «Cobrar»; las dos van a la cocina (F-246). */
  async function saveOrder(charge: AdminCharge | null): Promise<string | null> {
    const missing = blocked();
    if (missing) return missing;
    setSaving(true);
    const { result, error } = await createOrder(
      buildAdminOrderPayload(
        details,
        { ...customer, loyaltyMemberId: member?.id ?? null },
        clientRef,
        charge
      ),
      cartToItems(lines)
    );
    setSaving(false);
    onStockChange?.();
    // Error técnico (red, permisos): nunca el texto crudo del servidor (C6).
    const failure = error
      ? friendlyError(error, t("errors.failed"))
      : !result || !result.ok
        ? (result?.message ?? t("errors.failed"))
        : null;
    if (failure) {
      if (!charge)
        toast.error(failure, {
          duration:
            result && !result.ok && result.error === "out_of_stock"
              ? OUT_OF_STOCK_TOAST_MS
              : SAVE_TOAST_MS,
        });
      return failure;
    }
    toast.success(charge ? t("saved_paid") : t("saved"));
    clear();
    onSaved();
    router.refresh();
    return null;
  }

  /** Guarda la reserva por teléfono con sus cuentas y lo que ya se pagó; abre su detalle. */
  async function saveReservation(): Promise<void> {
    const missing = blocked();
    if (missing) return void toast.error(missing);
    setSaving(true);
    const { result, error } = await createReservation(
      buildStaffReservationPayload(
        details,
        customer,
        staffAdvanceOf(advance, lines),
        payment,
        clientRef
      ),
      reservationAccounts(plan, customer.name, lines)
    );
    setSaving(false);
    if (error || !result)
      return void toast.error(friendlyError(error, t("errors.failed")));
    if (!result.ok) {
      const message = result.account
        ? `${result.account}: ${result.message}`
        : result.message;
      return void toast.error(message, { duration: SAVE_TOAST_MS });
    }
    toast.success(t("saved_reservation"));
    clear();
    onSaved();
    router.push(reservationsHref(result.reservation_id));
  }

  return {
    orderType,
    step,
    steps,
    progress: { current: index + 1, total: steps.length },
    chooseType,
    next,
    back,
    goTo: setStep,
    order,
    branches,
    branchId,
    chooseBranch,
    billingRule,
    customer,
    setCustomer,
    member,
    setMember,
    lines,
    addLine,
    actions,
    total,
    servicePct,
    plan,
    setPlan,
    advance,
    setAdvance,
    payment,
    setPayment,
    tables,
    config,
    saving,
    quoting,
    quoteService,
    saveOrder,
    saveReservation,
  };
}

export type PanelOrderState = ReturnType<typeof usePanelOrder>;
