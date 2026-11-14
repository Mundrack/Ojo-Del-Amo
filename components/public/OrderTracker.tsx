"use client";

import { useSearchParams } from "next/navigation";
import { isFinalStatus } from "@/lib/order-tracking";
import { useTrackedOrder } from "@/lib/use-tracked-order";
import TrackingActions from "./tracking/TrackingActions";
import TrackingCard from "./tracking/TrackingCard";
import {
  TrackingConfirmation,
  TrackingLoading,
  TrackingMissing,
} from "./tracking/TrackingStates";

/**
 * Seguimiento de un pedido (H31b): la consulta en vivo y los avisos están en
 * `useTrackedOrder`, los pasos en `lib/tracking-steps-pure.ts` y cada bloque
 * en `components/public/tracking/`.
 */
export default function OrderTracker({ orderId }: { orderId: string }) {
  const isNew = useSearchParams().get("nuevo") === "1";
  const { order, state, retry } = useTrackedOrder(orderId);

  if (state === "loading") return <TrackingLoading />;
  if (state !== "ok" || !order) {
    return <TrackingMissing failed={state === "error"} onRetry={retry} />;
  }
  return (
    <div className="max-w-2xl mx-auto">
      {isNew && order.status !== "cancelada" && <TrackingConfirmation order={order} />}
      <TrackingCard order={order} />
      <TrackingActions
        active={!isFinalStatus(order.status)}
        orderId={order.id}
        orderType={order.order_type}
      />
    </div>
  );
}
