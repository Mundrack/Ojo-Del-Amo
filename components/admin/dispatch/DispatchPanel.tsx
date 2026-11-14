"use client";

import { useState } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { useLocale, useTranslations } from "next-intl";
import { Bike, Loader2, MapPin, MessageCircle, Navigation } from "lucide-react";
import { toast } from "sonner";
import { friendlyError } from "@/lib/errors";
import {
  canDispatch,
  driverMessage,
  mapsHref,
  MAX_DRIVER_COST,
  wazeHref,
  type DeliveredOrder,
  type DispatchContext,
} from "@/lib/dispatch-pure";
import {
  dispatchOrder,
  markDriverPaid,
  type ServiceAction,
} from "@/lib/services/delivery";
import { whatsappMessageHref } from "@/lib/whatsapp";
import { formatDate, formatMoney } from "@/lib/utils";
import { scheduleOrdersRefresh } from "@/lib/order-flow/refresh-orders";
import { useFieldErrors } from "@/lib/use-field-errors";
import FieldMessage from "@/components/admin/FieldMessage";

const LINK =
  "inline-flex items-center gap-1.5 rounded-full border border-ojo-line hover:border-ojo-gold px-3 py-1.5 text-xs text-ojo-cream/85";

/**
 * Envío asistido de un pedido a domicilio (H17): abrir la ubicación en Maps
 * o Waze, mandar el WhatsApp ya escrito, elegir motorizado y costo y pasar a
 * «En camino» en un solo paso (`dispatch_order`), y marcar el pago al
 * motorizado. Solo aparece con `module_envios` encendido. Un costo que no
 * sirve marca su campo y deja el aviso debajo (B9.4, regla F2).
 */
export default function DispatchPanel({
  order,
  context,
}: {
  order: DeliveredOrder;
  context: DispatchContext;
}) {
  const t = useTranslations("admin.dispatch");
  const locale = useLocale();
  const router = useRouter();
  const active = context.drivers.filter((d) => d.active);
  const delivery = order.delivery ?? null;
  const [driverId, setDriverId] = useState(active[0]?.id ?? "");
  const [cost, setCost] = useState("");
  const [busy, setBusy] = useState(false);
  const errors = useFieldErrors();
  const dispatched = !!delivery?.dispatched_at;
  const assigned = context.drivers.find(
    (d) => d.id === (dispatched ? delivery?.driver_id : driverId)
  );
  const maps = mapsHref(delivery, order.address);
  const waze = wazeHref(delivery, order.address);
  const message = driverMessage(context.template, { ...order, delivery });

  async function run(action: ServiceAction, success: string) {
    setBusy(true);
    const { result, error } = await action();
    setBusy(false);
    if (error) return toast.error(friendlyError(error));
    if (!result?.ok) {
      toast.error(result?.message ?? t("failed"));
      if (result?.error === "invalid_state") router.refresh();
      return;
    }
    toast.success(success);
    scheduleOrdersRefresh(() => router.refresh());
  }

  function send() {
    errors.clear();
    const value = Number(cost.replace(",", "."));
    if (!cost.trim() || !Number.isFinite(value) || value < 0 || value > MAX_DRIVER_COST) {
      return errors.show("cost", t("invalid_cost", { max: MAX_DRIVER_COST }));
    }
    const driver = active.find((d) => d.id === driverId);
    if (!driver) return errors.show("driver", t("choose_driver"));
    return run(
      () => dispatchOrder(order.id, driver.id, value),
      t("sent", { driver: driver.alias })
    );
  }

  return (
    <div
      className="mt-4 rounded-2xl border border-ojo-line/70 p-3 space-y-3"
      data-testid="dispatch-panel"
    >
      <p className="text-[10px] tracking-widest uppercase text-ojo-gold">{t("title")}</p>
      <div className="flex flex-wrap gap-2">
        {maps && (
          <a href={maps} target="_blank" rel="noopener noreferrer" className={LINK}>
            <MapPin className="w-3.5 h-3.5" /> {t("maps")}
          </a>
        )}
        {waze && (
          <a href={waze} target="_blank" rel="noopener noreferrer" className={LINK}>
            <Navigation className="w-3.5 h-3.5" /> {t("waze")}
          </a>
        )}
        {assigned && (
          <a
            href={whatsappMessageHref(assigned.phone, message)}
            target="_blank"
            rel="noopener noreferrer"
            className={LINK}
            data-testid="dispatch-whatsapp"
          >
            <MessageCircle className="w-3.5 h-3.5" /> {t("whatsapp")}
          </a>
        )}
      </div>

      {dispatched && delivery && (
        <div className="text-xs text-ojo-cream/75 space-y-2" data-testid="dispatch-info">
          <p>
            {t("dispatched", {
              driver: assigned?.alias ?? t("removed_driver"),
              cost: formatMoney(Number(delivery.driver_cost ?? 0), locale),
              time: formatDate(delivery.dispatched_at ?? "", locale),
            })}
          </p>
          {delivery.delivered_at && (
            <p>{t("delivered", { time: formatDate(delivery.delivered_at, locale) })}</p>
          )}
          {delivery.driver_paid_at ? (
            <p className="inline-flex items-center gap-2">
              {t("paid", { time: formatDate(delivery.driver_paid_at, locale) })}
              <button
                type="button"
                disabled={busy}
                onClick={() =>
                  run(() => markDriverPaid(order.id, false), t("unpaid_saved"))
                }
                className="text-ojo-gold hover:underline disabled:opacity-50"
              >
                {t("undo_paid")}
              </button>
            </p>
          ) : (
            <button
              type="button"
              disabled={busy}
              onClick={() => run(() => markDriverPaid(order.id, true), t("paid_saved"))}
              className="rounded-full border border-ojo-ok/50 text-ojo-ok hover:bg-ojo-ok/10 px-3 py-1.5 disabled:opacity-50"
            >
              {t("mark_paid")}
            </button>
          )}
        </div>
      )}

      {!dispatched && canDispatch(order) && active.length === 0 && (
        <p className="text-xs text-ojo-cream/70">
          {t.rich("no_drivers", {
            link: (chunks) => (
              <Link
                href="/admin/configuracion/envios"
                className="text-ojo-gold underline"
              >
                {chunks}
              </Link>
            ),
          })}
        </p>
      )}

      {!dispatched && canDispatch(order) && active.length > 0 && (
        <div>
          <div className="flex flex-wrap items-end gap-2">
            <label className="block">
              <span className="text-[10px] tracking-[0.2em] uppercase text-ojo-muted mb-1 block">
                {t("driver")}
              </span>
              <select
                {...errors.field("driver")}
                value={driverId}
                onChange={(e) => setDriverId(e.target.value)}
                className="h-10 rounded-xl border border-ojo-line bg-transparent px-3 text-sm text-ojo-cream"
                data-testid="dispatch-driver"
              >
                {active.map((d) => (
                  <option key={d.id} value={d.id} className="bg-ojo-charcoal">
                    {d.alias}
                  </option>
                ))}
              </select>
            </label>
            <label className="block">
              <span className="text-[10px] tracking-[0.2em] uppercase text-ojo-muted mb-1 block">
                {t("cost")}
              </span>
              <input
                {...errors.field("cost")}
                inputMode="decimal"
                value={cost}
                onChange={(e) => setCost(e.target.value)}
                className="h-10 w-28 rounded-xl border border-ojo-line bg-transparent px-3 text-sm text-ojo-cream"
                data-testid="dispatch-cost"
              />
            </label>
            <button
              type="button"
              onClick={send}
              disabled={busy}
              className="h-10 inline-flex items-center gap-2 rounded-full bg-ojo-gold hover:bg-ojo-gold-soft text-ojo-black px-4 text-sm font-medium disabled:opacity-50"
              data-testid="dispatch-send"
            >
              {busy ? (
                <Loader2 className="w-4 h-4 animate-spin" />
              ) : (
                <Bike className="w-4 h-4" />
              )}
              {t("send")}
            </button>
          </div>
          <FieldMessage message={errors.message("cost")} />
          <FieldMessage message={errors.message("driver")} />
        </div>
      )}
    </div>
  );
}
