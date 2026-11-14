"use client";

import { useEffect, useRef } from "react";
import { useLocale, useTranslations } from "next-intl";
import { formatMoney, formatQuantity } from "@/lib/utils";
import { zoneDetail, type CustomersView } from "@/lib/sectors-pure";
import type { ZoneProperties } from "@/lib/zones-pure";
import { useZoneSelection, ZONE_DETAIL_ID } from "./ZoneSelectionProvider";

const DT = "text-xs text-ojo-muted";

/**
 * El detalle de un sector (mapa por sectores): se abre al tocarlo en el mapa
 * o en la comparativa y sigue los filtros de arriba. Pedidos, ventas,
 * ticket, plato más pedido, los clientes del programa (con consentimiento,
 * H19) frecuentes frente a ocasionales, hora pico, minutos hasta la entrega
 * y el costo del motorizado frente a la tarifa. Sin k pedidos de k clientes
 * distintos no hay cifras, y los clientes del programa solo se separan si
 * cada grupo tiene 0 o al menos k: nunca datos de una persona. Al cerrarlo,
 * el foco vuelve a quien lo abrió.
 */
export default function ZoneDetail({
  zones,
  k,
  frequentMin,
  programOn,
}: {
  zones: ZoneProperties[];
  k: number;
  frequentMin: number;
  /** El programa de clientes frecuentes está encendido (`program_on`). */
  programOn: boolean;
}) {
  const t = useTranslations("admin.marketing.sectors");
  const locale = useLocale();
  const { selected, close } = useZoneSelection();
  const heading = useRef<HTMLHeadingElement>(null);
  const zone = zones.find((z) => z.zone_id === selected) ?? null;
  const zoneId = zone?.zone_id ?? null;

  // Al abrir un sector (también desde la tabla, más abajo) el detalle se ve y recibe el foco.
  useEffect(() => {
    if (!zoneId) return;
    heading.current?.focus({ preventScroll: true });
    heading.current?.scrollIntoView({ block: "nearest" });
  }, [zoneId]);

  if (!zone) return null;
  const view = zoneDetail(zone, k, programOn);
  const money = (n: number) => formatMoney(n, locale);
  const customers = (c: CustomersView): string => {
    switch (c.state) {
      case "off":
        return t("detail.customers_off");
      case "hidden":
        return t("detail.customers_hidden", { k });
      case "split":
        return t("detail.customers_split", {
          frequent: c.frequent,
          occasional: c.occasional,
          min: frequentMin,
        });
    }
  };
  return (
    <section
      id={ZONE_DETAIL_ID}
      className="card-elevated rounded-3xl p-5 md:p-6 text-sm"
      aria-labelledby="zone-detail-title"
      data-testid="zone-detail"
    >
      <div className="flex items-center justify-between gap-3">
        <h3
          id="zone-detail-title"
          ref={heading}
          tabIndex={-1}
          className="font-display text-lg text-ojo-cream focus:outline-none"
        >
          {view.name}
        </h3>
        <button
          type="button"
          onClick={close}
          className="text-xs text-ojo-muted hover:text-ojo-cream"
          data-testid="zone-detail-close"
        >
          {t("close")}
        </button>
      </div>
      <p className="mt-1 text-xs text-ojo-muted">{t("detail.hint", { k })}</p>
      {view.shown ? (
        <dl className="mt-3 grid gap-x-6 gap-y-2 sm:grid-cols-2 lg:grid-cols-3">
          <div>
            <dt className={DT}>{t("metric.orders")}</dt>
            <dd data-testid="zone-detail-orders">{view.orders}</dd>
          </div>
          <div>
            <dt className={DT}>{t("detail.revenue")}</dt>
            <dd>{money(view.revenue)}</dd>
          </div>
          <div>
            <dt className={DT}>{t("metric.avg_ticket")}</dt>
            <dd>{money(view.avgTicket)}</dd>
          </div>
          <div>
            <dt className={DT}>{t("detail.top_item")}</dt>
            <dd data-testid="zone-detail-top-item">
              {view.topItem
                ? t("detail.units", {
                    item: view.topItem.item,
                    units: view.topItem.units,
                  })
                : "—"}
            </dd>
          </div>
          <div className="sm:col-span-2">
            <dt className={DT}>{t("detail.customers")}</dt>
            <dd data-testid="zone-detail-customers" data-state={view.customers.state}>
              {customers(view.customers)}
            </dd>
          </div>
          <div>
            <dt className={DT}>{t("peak_hour")}</dt>
            <dd>{view.peakHour === null ? "—" : `${view.peakHour}:00`}</dd>
          </div>
          <div>
            <dt className={DT}>{t("delivery_minutes")}</dt>
            <dd>
              {view.deliveryMinutes === null
                ? "—"
                : formatQuantity(view.deliveryMinutes, locale, "min")}
            </dd>
          </div>
          <div>
            <dt className={DT}>{t("driver_vs_fee")}</dt>
            <dd>
              {money(view.driverCost)} / {money(view.deliveryFee)}
            </dd>
          </div>
          {view.otherItems.length > 0 && (
            <div className="sm:col-span-2 lg:col-span-3">
              <dt className={DT}>{t("detail.other_items")}</dt>
              <dd>
                {view.otherItems
                  .map((i) => t("detail.units", { item: i.item, units: i.units }))
                  .join(" · ")}
              </dd>
            </div>
          )}
        </dl>
      ) : (
        <p className="mt-3 text-ojo-cream/70" data-testid="zone-detail-hidden">
          {t("zone_hidden", { k })}
        </p>
      )}
    </section>
  );
}
