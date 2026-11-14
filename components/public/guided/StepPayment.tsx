"use client";

import { useTranslations } from "next-intl";
import { paymentUnavailable } from "@/lib/guided-order-pure";
import type { FlowPayment } from "@/lib/order-flow-pure";
import type { OrderType, PaymentOptions as Options } from "@/lib/types";
import PaymentOptions from "@/components/public/order/PaymentOptions";

/**
 * La forma de pago (6.1): solo las que la web ofrece para el tipo de pedido
 * (1.7, `allowedPayments`, espejo de `create_order`) y la política de
 * devolución, que la ley pide avisar antes de cobrar (R1). Si no se ofrece
 * ninguna (D82: sin cuenta para transferir), lo dice en vez de los botones.
 */
export default function StepPayment({
  orderType,
  payment,
  options,
  onChange,
}: {
  orderType: OrderType;
  payment: FlowPayment;
  options: Options;
  onChange: (p: FlowPayment) => void;
}) {
  const t = useTranslations("checkout");
  const te = useTranslations("guided.errors");
  if (paymentUnavailable(orderType, options)) {
    return (
      <p
        role="status"
        className="rounded-2xl border border-ojo-warn/50 p-4 text-sm text-ojo-warn"
        data-testid="payment-unavailable"
      >
        {te("payment_unavailable")}
      </p>
    );
  }
  return (
    <div className="space-y-5">
      <PaymentOptions
        orderType={orderType}
        payment={payment}
        options={options}
        onChange={onChange}
      />
      <p
        className="rounded-2xl border border-ojo-line p-4 text-sm text-ojo-cream/75"
        data-testid="refund-policy-note"
      >
        {t("refund_policy_note")}
      </p>
    </div>
  );
}
