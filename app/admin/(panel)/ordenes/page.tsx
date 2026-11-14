import Link from "next/link";
import { getLocale, getTranslations } from "next-intl/server";
import { History, Receipt } from "lucide-react";
import { loadAdminOrders, loadOrdersKpis } from "@/lib/admin-orders";
import { countUnseenReservations } from "@/lib/admin-reservations";
import {
  formatOrdersCursor,
  isFromPreviousDay,
  ORDERS_DAY_CHANGE_LABEL,
  ORDERS_PATH,
  parseOrdersCursor,
  parseOrdersFilter,
  RESERVATIONS_TAB,
  sortByKitchenPriority,
} from "@/lib/admin-orders-pure";
import { ORDER_HISTORY_PATH } from "@/lib/order-history-pure";
import NewOrderModal from "@/components/admin/NewOrderModal";
import OrderCard from "@/components/admin/OrderCard";
import SingleOrderView from "@/components/admin/order-card/SingleOrderView";
import OrdersFilter from "@/components/admin/OrdersFilter";
import ReservationsView from "@/components/admin/reservations/ReservationsView";
import RealtimeOrders from "@/components/RealtimeOrders";
import DayPickerButton from "@/components/admin/finance/DayPickerButton";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import { loadDispatchState } from "@/lib/dispatch";
import { loadMenuResult } from "@/lib/menu-loader";
import { loadPanelAccess } from "@/lib/panel-access";
import { can } from "@/lib/panel-sections-pure";
import { formatMoney, formatShortDate, toEcuadorDateKey } from "@/lib/utils";
import { parseUuid } from "@/lib/validation";

export const dynamic = "force-dynamic";

/**
 * Panel → Órdenes. Desde H33 la pestaña (`?estado=`) se filtra en la base, la
 * lista se pagina de a 50 (`?antes=`, la hora de la última orden vista) y los
 * indicadores cuentan todos los pedidos, no solo los que se ven.
 *
 * Desde G03 la abre también el personal con `orders.view` (la base le
 * filtra los pedidos de su sucursal): «Nuevo pedido» pide `orders.create`,
 * las cifras de dinero del día `finance.view`, y el despacho sigue siendo del
 * dueño (desde D118, con Envíos encendido el personal tampoco tiene el botón
 * de cocina «En camino» en un domicilio). Desde D50 (F-260) las cifras las cuenta la base (`orders_kpis`):
 * «Ventas de hoy» y «Cobrado hoy» con la definición de Finanzas, y quien no
 * ve Finanzas sigue viendo «Pagadas hoy».
 *
 * Desde 2.3 es la pantalla del día: lo de hoy, lo abierto de días anteriores
 * (con su fecha a la vista) y las reservas que vienen. El historial completo
 * está en Gerencia → Órdenes, con `orders.history`, y cada fila abre aquí su
 * pedido con sus acciones (`?pedido=<uuid>`, revisión de 2.3; desde B6.6,
 * solo para el dueño). La lista se
 * pagina por hora e id (`?antes=<hora>_<id>`): dos pedidos con la misma hora
 * no se saltan.
 *
 * Desde 6.1 B, la pestaña Reservas (`?estado=reservas`, `&reserva=<uuid>`)
 * muestra las reservas por cuentas en vez de la lista de pedidos, y titila
 * mientras haya una que nadie abrió.
 */
export default async function OrdenesPage({
  searchParams,
}: {
  searchParams: Promise<{
    estado?: string;
    antes?: string;
    pedido?: string;
    reserva?: string;
  }>;
}) {
  const { estado, antes, pedido, reserva } = await searchParams;
  const reservations = estado === RESERVATIONS_TAB;
  const filter = parseOrdersFilter(estado);
  const before = parseOrdersCursor(antes);
  const orderId = parseUuid(pedido);
  const [t, locale, access] = await Promise.all([
    getTranslations("admin.orders"),
    getLocale(),
    loadPanelAccess(),
  ]);
  // Un pedido de cualquier día, por su id (un valor raro se ignora, S11).
  if (orderId) return <SingleOrderView id={orderId} access={access} />;
  const todayKey = toEcuadorDateKey(new Date());
  const [page, kpis, menu, dispatch, unseen] = await Promise.all([
    // H17: con ubicación y despacho (lib/admin-orders.ts). En Reservas no hace falta.
    reservations
      ? { rows: [], degraded: false, nextCursor: null }
      : loadAdminOrders(filter, before),
    loadOrdersKpis(),
    loadMenuResult(),
    // D118: si Envíos está encendido, para todos; el panel de envío (sus
    // funciones validan is_admin()), solo para el dueño.
    loadDispatchState(access.admin),
    countUnseenReservations(),
  ]);
  const menuItems = menu.items;
  // F-247: «Agregar platos» de cada tarjeta usa la misma carta de «Nueva
  // orden», sin otra lectura ni acción de servidor: el RSC la manda una sola
  // vez aunque la reciban todas. Solo a quien registra pedidos (la cocina no
  // la descarga) y nunca la de respaldo, que sirve para mirar (C11).
  const appendMenu = can(access, "orders.create") && !menu.degraded ? menuItems : null;
  const list = filter === "activas" ? sortByKitchenPriority(page.rows) : page.rows;
  const tab: Record<string, string> = filter === "activas" ? {} : { estado: filter };
  const moreHref = page.nextCursor
    ? `${ORDERS_PATH}?${new URLSearchParams({
        ...tab,
        antes: formatOrdersCursor(page.nextCursor),
      }).toString()}`
    : null;
  const firstQuery = new URLSearchParams(tab).toString();
  const firstHref = firstQuery ? `${ORDERS_PATH}?${firstQuery}` : ORDERS_PATH;
  const previousDay = (createdAt: string) =>
    isFromPreviousDay(createdAt, todayKey)
      ? t("previous_day", { date: formatShortDate(createdAt, locale) })
      : null;

  return (
    <div>
      <RealtimeOrders />
      <div className="flex items-start justify-between gap-4 flex-wrap">
        <div>
          <p className="text-xs tracking-[0.4em] uppercase text-ojo-gold">
            {t("kicker")}
          </p>
          <h1 className="mt-2 font-display text-4xl md:text-5xl text-ojo-cream">
            {t("title")}
          </h1>
          <p className="mt-2 text-ojo-cream/70">{t("subtitle")}</p>
        </div>
        {can(access, "orders.create") && <NewOrderModal items={menuItems} />}
      </div>
      {(page.degraded || kpis.degraded) && <LoadErrorAlert />}

      <div className="mt-8 grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
        <SmallStat
          testId="orders-stat-active"
          label={t("stats.active")}
          value={String(kpis.active)}
          accent="from-ojo-gold/30"
        />
        <SmallStat
          testId="orders-stat-unpaid"
          label={t("stats.unpaid")}
          value={String(kpis.unpaid)}
          accent="from-ojo-warn/30"
        />
        {/* D50 (F-260): el dinero, con la definición de Finanzas, solo a quien la ve. */}
        {can(access, "finance.view") ? (
          <>
            <SmallStat
              testId="orders-stat-sales"
              label={t("stats.sales_today")}
              value={moneyOrDash(kpis.salesToday, locale)}
              hint={t("stats.sales_today_hint")}
              accent="from-ojo-ok/30"
            />
            <SmallStat
              testId="orders-stat-collected"
              label={t("stats.collected_today")}
              value={moneyOrDash(kpis.collectedToday, locale)}
              hint={
                kpis.degraded
                  ? undefined
                  : t("stats.collected_today_hint", { count: kpis.paidCountToday })
              }
              accent="from-ojo-ok/20"
            />
          </>
        ) : (
          <SmallStat
            testId="orders-stat-paid"
            label={t("stats.paid_today")}
            value={String(kpis.paidCountToday)}
            accent="from-ojo-ok/20"
          />
        )}
      </div>

      <div className="mt-8 space-y-4">
        <DayPickerButton />
        <OrdersFilter unseenReservations={unseen} />
        <p className="text-xs text-ojo-cream/70" data-testid="orders-scope">
          {t("scope_hint", { hour: ORDERS_DAY_CHANGE_LABEL })}
        </p>
      </div>

      {reservations ? (
        <div className="mt-6">
          <ReservationsView
            reservationId={parseUuid(reserva)}
            menu={menuItems}
            access={access}
          />
        </div>
      ) : (
        <div className="mt-6 space-y-3">
          {list.length === 0 && !page.degraded && (
            <div className="card-elevated rounded-3xl p-12 text-center">
              <div className="w-14 h-14 mx-auto rounded-2xl bg-ojo-gold/10 border border-ojo-gold/30 grid place-items-center text-ojo-gold">
                <Receipt className="w-6 h-6" />
              </div>
              <p className="mt-4 text-ojo-cream/70">
                {t(before ? "empty_more" : "empty")}
              </p>
              {before && (
                <Link
                  href={firstHref}
                  className="mt-3 inline-block text-sm text-ojo-gold hover:underline"
                >
                  {t("first_page")}
                </Link>
              )}
            </div>
          )}
          {list.map((o) => (
            <OrderCard
              key={o.id}
              order={o}
              dispatch={dispatch}
              previousDay={previousDay(o.created_at)}
              menu={appendMenu}
            />
          ))}
        </div>
      )}

      <div className="mt-6 flex flex-wrap items-center justify-center gap-3">
        {moreHref && !reservations && (
          <Link
            href={moreHref}
            className="inline-flex items-center rounded-full border border-ojo-line px-5 py-2 text-sm text-ojo-cream/80 hover:border-ojo-gold hover:text-ojo-gold"
            data-testid="orders-more"
          >
            {t("load_more")}
          </Link>
        )}
        {can(access, "orders.history") && (
          <Link
            href={ORDER_HISTORY_PATH}
            className="inline-flex items-center gap-2 rounded-full border border-ojo-line px-5 py-2 text-sm text-ojo-cream/80 hover:border-ojo-gold hover:text-ojo-gold"
            data-testid="orders-history"
          >
            <History className="w-4 h-4" aria-hidden />
            {t("history_link")}
          </Link>
        )}
      </div>
    </div>
  );
}

/** Un monto, o «—» si la base no lo da a quien mira (sin Finanzas) o no respondió. */
function moneyOrDash(value: number | null, locale: string): string {
  return value === null ? "—" : formatMoney(value, locale);
}

function SmallStat({
  testId,
  label,
  value,
  hint,
  accent,
}: {
  testId: string;
  label: string;
  value: string;
  hint?: string;
  accent?: string;
}) {
  return (
    <div
      className="relative overflow-hidden card-elevated rounded-2xl p-5"
      data-testid={testId}
    >
      <div
        className={`absolute -top-12 -right-12 w-32 h-32 rounded-full bg-gradient-to-br ${accent ?? "from-ojo-gold/30"} to-transparent blur-2xl`}
      />
      <p className="relative text-[10px] tracking-[0.3em] uppercase text-ojo-muted">
        {label}
      </p>
      <p className="relative mt-2 font-display text-2xl gradient-text-gold" data-value>
        {value}
      </p>
      {hint && <p className="relative mt-1 text-xs text-ojo-cream/70">{hint}</p>}
    </div>
  );
}
