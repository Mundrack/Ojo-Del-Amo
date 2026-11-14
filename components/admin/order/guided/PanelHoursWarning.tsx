"use client";

import { useTranslations } from "next-intl";
import { Clock } from "lucide-react";
import { isClosed } from "@/lib/order-hours-pure";
import { useOpeningText } from "@/lib/order-flow/use-opening-text";
import { useOrderHours } from "@/lib/order-flow/use-order-hours";
import { reservationInstant } from "@/lib/reservation-window-pure";
import type { OrderType } from "@/lib/types";

/**
 * D123: «Nueva orden» del panel no se frena fuera del horario (el personal
 * registra la venta del cierre, el pedido que tomó por teléfono o un evento),
 * pero avisa: ahora, o a la hora de la reserva. La web sí se frena, en la
 * base (`create_order`).
 */
export default function PanelHoursWarning({
  branchId,
  orderType,
  reservationAt,
}: {
  branchId: string | null;
  orderType: OrderType | null;
  /** La fecha y hora de la reserva como se escribió (hora de Ecuador). */
  reservationAt: string;
}) {
  const t = useTranslations("admin.guided_order");
  const opening = useOpeningText();
  const reserva = orderType === "reserva";
  const at = reserva ? (reservationInstant(reservationAt)?.toISOString() ?? null) : null;
  const hours = useOrderHours({ branchId, at, enabled: !reserva || at !== null });
  if (!hours || !isClosed(hours)) return null;
  const text = reserva
    ? t("hours_reservation")
    : hours.nextOpenAt
      ? t("hours_closed", { when: opening(hours.nextOpenAt) })
      : t("hours_closed_no_opening");
  return (
    <p
      role="status"
      data-testid="panel-hours-warning"
      className="flex items-start gap-2 rounded-2xl border border-ojo-warn/50 bg-ojo-warn/10 p-3 text-sm text-ojo-warn"
    >
      <Clock className="mt-0.5 h-4 w-4 flex-none" aria-hidden />
      <span>{text}</span>
    </p>
  );
}
