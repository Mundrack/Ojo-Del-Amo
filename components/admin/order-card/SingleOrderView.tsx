import Link from "next/link";
import { getLocale, getTranslations } from "next-intl/server";
import { ArrowLeft, History } from "lucide-react";
import OrderCard from "@/components/admin/OrderCard";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import RealtimeOrders from "@/components/RealtimeOrders";
import { loadAdminOrder } from "@/lib/admin-orders";
import { isFromPreviousDay, ORDERS_PATH } from "@/lib/admin-orders-pure";
import { loadDispatchState } from "@/lib/dispatch";
import { loadMenuResult } from "@/lib/menu-loader";
import { ORDER_HISTORY_PATH } from "@/lib/order-history-pure";
import { can, type PanelAccess } from "@/lib/panel-sections-pure";
import { formatShortDate, toEcuadorDateKey } from "@/lib/utils";

const LINK =
  "inline-flex items-center gap-2 rounded-full border border-ojo-line px-4 py-2 text-sm text-ojo-cream/80 hover:border-ojo-gold hover:text-ojo-gold";

/**
 * Un solo pedido en Panel → Órdenes (`?pedido=<uuid>`, revisión de 2.3): la
 * misma tarjeta, abierta y con sus acciones, para un pedido de cualquier día.
 * La abren las filas del historial (Gerencia → Órdenes) y del inicio: sin
 * esto, lo cerrado de días anteriores (pagar al motorizado, revertir un
 * cobro, facturar, reactivar o eliminar) se había quedado sin pantalla. La
 * base decide si quien pide lo ve y vuelve a validar cada cambio; cada botón
 * aparece con su permiso, como en la lista. La carta, como en la lista, es
 * la de «Agregar platos» (F-247): solo si la tarjeta lo ofrece y nunca la de
 * respaldo (C11).
 */
export default async function SingleOrderView({
  id,
  access,
}: {
  id: string;
  access: PanelAccess;
}) {
  const [t, locale, { order, degraded }, dispatch] = await Promise.all([
    getTranslations("admin.orders"),
    getLocale(),
    loadAdminOrder(id),
    // El despacho, como en la lista (D118): Envíos para todos, el panel solo el dueño.
    loadDispatchState(access.admin),
  ]);
  // La carta solo si la tarjeta ofrece «Agregar platos» (la columna calculada
  // `accepts_items` de lib/admin-orders.ts); la caché de un minuto la comparte.
  const accepts = !!order && "accepts_items" in order && order.accepts_items === true;
  const menu = accepts ? await loadMenuResult() : null;
  const previousDay =
    order && isFromPreviousDay(order.created_at, toEcuadorDateKey(new Date()))
      ? t("previous_day", { date: formatShortDate(order.created_at, locale) })
      : null;

  return (
    <div data-testid="single-order">
      <RealtimeOrders />
      <p className="text-xs tracking-[0.4em] uppercase text-ojo-gold">{t("kicker")}</p>
      <h1 className="mt-2 font-display text-4xl md:text-5xl text-ojo-cream">
        {t("title")}
      </h1>
      <p className="mt-2 text-ojo-cream/70">{t("single.subtitle")}</p>
      <div className="mt-6 flex flex-wrap items-center gap-3">
        <Link href={ORDERS_PATH} className={LINK} data-testid="single-order-back">
          <ArrowLeft className="w-4 h-4" aria-hidden />
          {t("single.back")}
        </Link>
        {can(access, "orders.history") && (
          <Link href={ORDER_HISTORY_PATH} className={LINK}>
            <History className="w-4 h-4" aria-hidden />
            {t("single.history")}
          </Link>
        )}
      </div>
      {degraded && <LoadErrorAlert />}
      <div className="mt-6">
        {order ? (
          <OrderCard
            order={order}
            dispatch={dispatch}
            previousDay={previousDay}
            initiallyOpen
            menu={menu && !menu.degraded ? menu.items : null}
          />
        ) : (
          !degraded && (
            <p
              className="card-elevated rounded-3xl p-8 text-center text-sm text-ojo-cream/70"
              data-testid="single-order-missing"
            >
              {t("single.not_found")}
            </p>
          )
        )}
      </div>
    </div>
  );
}
