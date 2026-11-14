"use client";

import { useTranslations } from "next-intl";
import { useMoney } from "@/lib/i18n/use-format";
import type { TrackedReservation } from "@/lib/order-tracking";
import { cn } from "@/lib/utils";

/**
 * La cuenta de una reserva en el seguimiento (6.1, parte B): de quién es,
 * cuántas cuentas tiene la reserva, cómo va el anticipo, lo que ya pagó y lo
 * que falta pagar en el local. Todo lo calcula la base (`track_orders_v2`).
 * Mientras falta la captura del anticipo de la web (6.4, F-84), en vez de lo
 * que falta en el local dice cuánto transferir.
 */
export default function ReservationAccountBox({ r }: { r: TrackedReservation }) {
  const t = useTranslations("tracking.reservation_account");
  const money = useMoney();
  const tone =
    r.advance === "verificado"
      ? "text-ojo-ok"
      : r.advance === "rechazado"
        ? "text-ojo-danger"
        : r.advance === "devuelto"
          ? "text-ojo-cream/80"
          : "text-ojo-warn";
  const toTransfer =
    r.advance_online && (r.advance === "pendiente" || r.advance === "rechazado")
      ? (r.advance_expected ?? null)
      : null;
  return (
    <div
      className="mt-3 space-y-2 border-t border-ojo-gold/20 pt-3 text-sm"
      data-testid="tracking-reservation"
    >
      <p className="text-ojo-cream [overflow-wrap:anywhere]">
        {t("account", { name: r.account })}
        {r.accounts > 1 && (
          <span className="text-ojo-cream/70">
            {" "}
            · {t("accounts", { count: r.accounts })}
          </span>
        )}
      </p>
      <p className={cn("font-medium", tone)}>{t(`advance.${r.advance}`)}</p>
      <dl className="space-y-1">
        <div className="flex justify-between gap-3 text-ojo-cream/80">
          <dt className="min-w-0">{t("paid")}</dt>
          <dd className="flex-none tabular-nums">{money(r.paid)}</dd>
        </div>
        {toTransfer !== null ? (
          <div className="flex justify-between gap-3 font-semibold text-ojo-warn">
            <dt className="min-w-0">{t("advance_to_transfer")}</dt>
            <dd className="flex-none tabular-nums" data-testid="advance-to-transfer">
              {money(toTransfer)}
            </dd>
          </div>
        ) : (
          <div className="flex justify-between gap-3 font-semibold text-ojo-cream">
            <dt className="min-w-0">{t("due")}</dt>
            <dd className="flex-none tabular-nums">{money(r.due)}</dd>
          </div>
        )}
      </dl>
    </div>
  );
}
