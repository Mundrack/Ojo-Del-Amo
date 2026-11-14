"use client";

import { useEffect, useState } from "react";
import Link from "next/link";
import { Loader2, ChevronRight, Receipt } from "lucide-react";
import { useTranslations } from "next-intl";
import { trackOrders } from "@/lib/services/orders";
import { useDate, useMoney } from "@/lib/i18n/use-format";
import { INLINE_LINK } from "@/lib/link-styles";
import { useHydrated } from "@/lib/use-hydrated";
import { cn } from "@/lib/utils";
import {
  type TrackedOrder,
  trackedOrderIds,
  kitchenStatusKey,
  paymentStatusKey,
  orderTypeKey,
  shortCode,
  showsPaymentBadge,
} from "@/lib/order-tracking";
import { receiptAsk } from "@/lib/receipt-later-pure";

/**
 * "Mis pedidos" para visitantes SIN cuenta: lista los pedidos hechos desde
 * este dispositivo (guardados en localStorage) leyendo su estado fresco
 * vía la RPC `track_orders_v2` (la v1 salió de la API en la revisión de 2.3).
 */
export default function GuestOrdersView() {
  const t = useTranslations("my_orders");
  const tt = useTranslations("tracking");
  const money = useMoney();
  const date = useDate();
  const [fetched, setFetched] = useState<TrackedOrder[] | null>(null);
  // Los pedidos recordados viven en este dispositivo: se saben recién en el
  // navegador (`useHydrated`); hasta entonces, se cargan.
  const hydrated = useHydrated();
  const hasLocal = !hydrated || trackedOrderIds().length > 0;
  const orders = hasLocal ? fetched : [];

  useEffect(() => {
    const ids = trackedOrderIds();
    if (ids.length === 0) return;
    (async () => {
      const result = await trackOrders(ids);
      setFetched(result.ok ? result.orders : []);
    })();
  }, []);

  return (
    <div className="pt-28 md:pt-36 pb-24">
      <div className="mx-auto max-w-4xl px-5 md:px-8">
        <div className="mb-10">
          <p className="text-xs tracking-[0.4em] uppercase text-ojo-gold">
            {t("kicker")}
          </p>
          <h1 className="mt-3 font-display text-4xl md:text-5xl text-ojo-cream">
            {t("title")}
          </h1>
          <p className="mt-2 text-sm text-ojo-cream/70">
            {t.rich("guest_hint", {
              link: (chunks) => (
                <Link href="/login?next=/mis-pedidos" className={INLINE_LINK}>
                  {chunks}
                </Link>
              ),
            })}
          </p>
        </div>

        {orders === null && (
          <div className="py-16 text-center">
            <Loader2 className="w-7 h-7 animate-spin text-ojo-gold mx-auto" />
          </div>
        )}

        {orders !== null && orders.length === 0 && (
          <div className="card-elevated rounded-3xl p-10 text-center">
            <div className="w-14 h-14 mx-auto rounded-2xl bg-ojo-gold/10 border border-ojo-gold/30 grid place-items-center text-ojo-gold">
              <Receipt className="w-6 h-6" />
            </div>
            <p className="mt-4 text-ojo-cream/70">
              {hasLocal ? t("load_failed") : t("none_on_device")}
            </p>
            <Link
              href="/pedido"
              className="mt-6 inline-flex rounded-full bg-ojo-gold text-ojo-black px-6 py-3 font-medium hover:bg-ojo-gold-soft"
            >
              {t("place_order")}
            </Link>
          </div>
        )}

        <div className="space-y-4">
          {(orders ?? []).map((o) => {
            const cancelled = o.status === "cancelada";
            const paid = o.payment_status === "pagada";
            return (
              <Link
                key={o.id}
                href={`/pedido/${o.id}`}
                className="block card-elevated rounded-3xl p-6 hover:border-ojo-gold/50 border border-transparent transition-colors group"
              >
                <div className="flex justify-between items-start flex-wrap gap-3">
                  <div>
                    <p className="text-xs uppercase tracking-[0.3em] text-ojo-gold">
                      #{shortCode(o.id)} · {tt(`type.${orderTypeKey(o.order_type)}`)}
                      {o.table_number != null &&
                        ` · ${tt("table_n", { n: o.table_number })}`}
                    </p>
                    <p className="mt-1 text-sm text-ojo-cream/70">{date(o.created_at)}</p>
                  </div>
                  <div className="flex flex-col items-end gap-1.5">
                    <div className="flex gap-1.5 flex-wrap justify-end">
                      <span
                        className={cn(
                          "text-[10px] tracking-widest uppercase px-2 py-0.5 rounded-full border",
                          cancelled
                            ? "border-ojo-danger/40 text-ojo-danger bg-ojo-danger/10"
                            : o.status === "entregado" || o.status === "pagada"
                              ? "border-ojo-ok/40 text-ojo-ok bg-ojo-ok/10"
                              : "border-ojo-gold/40 text-ojo-gold bg-ojo-gold/10"
                        )}
                      >
                        {tt(
                          `status.${kitchenStatusKey(o.status, o.order_type, o.not_picked_up)}`
                        )}
                      </span>
                      {showsPaymentBadge(o) && !receiptAsk(o) && (
                        <span
                          className={cn(
                            "text-[10px] tracking-widest uppercase px-2 py-0.5 rounded-full border",
                            paid
                              ? "border-ojo-ok/40 text-ojo-ok bg-ojo-ok/10"
                              : "border-ojo-warn/50 text-ojo-warn bg-ojo-warn/10"
                          )}
                        >
                          {tt(
                            `payment.${paymentStatusKey(o.payment_status, o.payment_method)}`
                          )}
                        </span>
                      )}
                      {/* 6.4: falta la captura; se sube en el seguimiento. */}
                      {receiptAsk(o) && (
                        <span
                          className="text-[10px] tracking-widest uppercase px-2 py-0.5 rounded-full border border-ojo-warn/50 text-ojo-warn bg-ojo-warn/10"
                          data-testid="receipt-missing-badge"
                        >
                          {t("receipt_missing")}
                        </span>
                      )}
                    </div>
                    <p className="font-display text-xl gradient-text-gold tabular-nums">
                      {money(o.total)}
                    </p>
                  </div>
                </div>
                <div className="mt-3 flex items-center justify-between">
                  <p className="text-sm text-ojo-cream/70 truncate">
                    {o.items.map((it) => `${it.quantity} × ${it.name}`).join(" · ")}
                  </p>
                  <ChevronRight className="w-4 h-4 text-ojo-muted group-hover:text-ojo-gold flex-none ml-3" />
                </div>
              </Link>
            );
          })}
        </div>
      </div>
    </div>
  );
}
