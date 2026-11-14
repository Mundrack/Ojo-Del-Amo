"use client";

import { useTranslations } from "next-intl";
import { useSearchParams } from "next/navigation";
import SectionTabs from "@/components/admin/SectionTabs";
import {
  ORDERS_FILTERS,
  ordersFilterHref,
  parseOrdersFilter,
  RESERVATIONS_TAB,
  reservationsHref,
} from "@/lib/admin-orders-pure";

/**
 * Filtros de Órdenes por estado (`?estado=`). Desde la fila 2.2 son enlaces
 * que bajan a otra fila en la PC y un selector en el celular: antes eran una
 * barra deslizable que en el celular escondía la mitad sin avisar.
 *
 * Desde 6.1 B, al final, «Reservas» (las reservas por cuentas): con las que
 * nadie abrió todavía, lleva cuántas son y titila.
 */
export default function OrdersFilter({
  unseenReservations = 0,
}: {
  unseenReservations?: number;
}) {
  const t = useTranslations("admin.orders");
  const params = useSearchParams();
  const query = params.toString();
  const reservations = params.get("estado") === RESERVATIONS_TAB;
  const current = reservations
    ? null
    : parseOrdersFilter(params.get("estado") ?? undefined);
  const tabs = [
    ...ORDERS_FILTERS.map((k) => ({
      key: k,
      href: ordersFilterHref(query, k),
      label: t(`filters.${k}`),
      active: current === k,
    })),
    {
      key: RESERVATIONS_TAB,
      href: reservationsHref(),
      label: t(`filters.${RESERVATIONS_TAB}`),
      active: reservations,
      count: unseenReservations,
      alert: unseenReservations > 0,
    },
  ];
  return (
    <SectionTabs
      label={t("filters_label")}
      groups={[{ key: "filters", tabs }]}
      variant="chips"
      testId="orders-filters"
    />
  );
}
