"use client";

import { useTranslations } from "next-intl";
import { Clock } from "lucide-react";
import { isClosed, type OrderHours } from "@/lib/order-hours-pure";
import { useOpeningText } from "@/lib/order-flow/use-opening-text";
import { cn } from "@/lib/utils";

/**
 * «Cerrado ahora · abrimos hoy a las 18:00» (D123): la carta y el carrito lo
 * muestran fuera del horario del local. Con `hint`, dice además que se puede
 * armar el pedido para enviarlo al abrir y que las reservas sí se reciben.
 * Es una ayuda: la regla la aplica `create_order` en la base. Abierto, sin
 * horario o sin dato, no muestra nada.
 */
export default function OrderHoursNotice({
  hours,
  hint = false,
  className,
}: {
  hours: OrderHours | null;
  hint?: boolean;
  className?: string;
}) {
  const t = useTranslations("order_hours");
  const opening = useOpeningText();
  if (!hours || !isClosed(hours)) return null;
  const text = hours.nextOpenAt
    ? t(hours.reason === "holiday" ? "closed_holiday" : "closed_now", {
        when: opening(hours.nextOpenAt),
      })
    : t("closed_no_opening");
  return (
    <div
      role="status"
      data-testid="order-hours-notice"
      className={cn(
        "flex items-start gap-3 rounded-2xl border border-ojo-warn/50 bg-ojo-warn/10 p-3 text-sm text-ojo-warn",
        className
      )}
    >
      <Clock className="mt-0.5 h-5 w-5 flex-none" aria-hidden />
      <p>
        <span className="font-medium">{text}</span>
        {hint && <span className="block text-ojo-cream/80">{t("closed_hint")}</span>}
      </p>
    </div>
  );
}
