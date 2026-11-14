import Link from "next/link";
import { redirect } from "next/navigation";
import { getLocale, getTranslations } from "next-intl/server";
import { loadDashboard } from "@/lib/dashboard";
import { loadPanelAccess } from "@/lib/panel-access";
import { panelHome } from "@/lib/panel-sections-pure";
import { orderHref } from "@/lib/admin-orders-pure";
import { ORDER_HISTORY_PATH } from "@/lib/order-history-pure";
import NoPermission from "@/components/admin/NoPermission";
import RealtimeOrders from "@/components/RealtimeOrders";
import {
  formatMoney,
  formatTimeOrDate,
  startOfDay,
  startOfWeek,
  startOfMonth,
  toEcuadorDateKey,
} from "@/lib/utils";
import { financeSummary } from "@/lib/finance-summary-pure";
import { Wallet, Boxes, Receipt, TrendingUp, ArrowUpRight, Clock } from "lucide-react";

export const dynamic = "force-dynamic";

export default async function AdminHomePage() {
  // G03: el inicio (cifras del negocio) es del dueño; el personal entra a la
  // primera sección que le abren sus permisos.
  const access = await loadPanelAccess();
  if (!access.admin) {
    const home = panelHome(access);
    if (home && home !== "/admin") redirect(home);
    return <NoPermission />;
  }
  const [t, tStatus, locale] = await Promise.all([
    getTranslations("admin.home"),
    getTranslations("admin.orders.kitchen_status"),
    getLocale(),
  ]);
  // Las mismas claves que Finanzas → Resumen (finanzas/page.tsx).
  const keys = {
    today: toEcuadorDateKey(startOfDay()),
    weekStart: toEcuadorDateKey(startOfWeek()),
    monthStart: toEcuadorDateKey(startOfMonth()),
  };
  const fromKey = keys.weekStart < keys.monthStart ? keys.weekStart : keys.monthStart;

  // Ingresos = toda orden no cancelada, sin el 10 % de servicio (F-136) y por
  // el día de la venta (order_sale_at: la reserva, el día de la reserva;
  // F-211); cobrado = lo pagado más lo que ya pagó el anticipo de las cuentas
  // sin cobrar (D71). La utilidad es la del Resumen: los mismos puntos y la
  // misma función, financeSummary (D71, D72: sin IVA y con la nómina del mes).
  const dashboard = await loadDashboard(fromKey, keys.today);
  const { activeCount, degraded } = dashboard;
  const s = financeSummary(dashboard.points, 0, keys);

  return (
    <div>
      <RealtimeOrders />
      <header>
        <p className="text-xs tracking-[0.4em] uppercase text-ojo-gold">{t("kicker")}</p>
        <h1 className="mt-2 font-display text-4xl md:text-5xl text-ojo-cream">
          {t("title")}
        </h1>
        <p className="mt-2 text-ojo-cream/70">{t("subtitle")}</p>
        {degraded && (
          <p
            role="alert"
            className="mt-4 rounded-xl border border-ojo-ember/50 bg-ojo-ember/10 p-3 text-sm text-ojo-ember"
          >
            {t("degraded")}
          </p>
        )}
      </header>

      <div className="mt-10 grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
        <Stat
          label={t("revenue_today")}
          value={formatMoney(s.revToday, locale)}
          hint={t("revenue_today_hint")}
          accent="from-ojo-ok/30"
        />
        <Stat
          label={t("revenue_week")}
          value={formatMoney(s.revWeek, locale)}
          hint={t("revenue_week_hint")}
          accent="from-ojo-gold/30"
        />
        <Stat
          label={t("revenue_month")}
          value={formatMoney(s.revMonth, locale)}
          hint={
            s.pendingMonth > 0
              ? t("collected_pending", {
                  collected: formatMoney(s.collectedMonth, locale),
                  pending: formatMoney(s.pendingMonth, locale),
                })
              : t("collected", { collected: formatMoney(s.collectedMonth, locale) })
          }
          accent="from-ojo-gold/30"
        />
        <Stat
          label={t("net_month")}
          value={formatMoney(s.netMonth, locale)}
          hint={t("net_month_hint", {
            revenue: formatMoney(s.netSalesMonth, locale),
            expenses: formatMoney(s.costsMonth, locale),
          })}
          accent={s.netMonth >= 0 ? "from-ojo-ok/30" : "from-ojo-danger/30"}
        />
      </div>

      <div className="mt-8 grid gap-6 lg:grid-cols-[1fr_360px]">
        <div className="card-elevated rounded-3xl p-6">
          <div className="flex items-center justify-between">
            <h2 className="font-display text-2xl text-ojo-cream">{t("recent")}</h2>
            {/* 2.3: todas las órdenes están en el historial; cada fila abre su pedido. */}
            <Link
              href={ORDER_HISTORY_PATH}
              className="text-sm text-ojo-gold hover:underline flex items-center gap-1"
            >
              {t("see_all")} <ArrowUpRight className="w-4 h-4" />
            </Link>
          </div>
          <div className="mt-5 space-y-1.5">
            {dashboard.recent.length === 0 && !dashboard.recentDegraded && (
              <p className="text-sm text-ojo-cream/65 py-6 text-center">
                {t("no_orders")}
              </p>
            )}
            {dashboard.recent.map((o) => {
              const isNew = o.status === "nueva";
              const statusLabel = tStatus.has(o.status)
                ? tStatus(o.status)
                : String(o.status).toUpperCase();
              const statusColor =
                o.status === "entregado"
                  ? "text-ojo-ok"
                  : o.status === "cancelada"
                    ? "text-ojo-danger"
                    : isNew
                      ? "text-ojo-danger"
                      : "text-ojo-gold";
              return (
                <Link
                  key={o.id}
                  href={orderHref(o.id)}
                  // Cada fila es otro pedido: sin prefetch, el inicio no los pide todos al cargar.
                  prefetch={false}
                  className={`py-3 px-3 flex items-center justify-between gap-3 text-sm hover:brightness-125 transition-all rounded-lg border ${
                    isNew
                      ? "border-ojo-danger/60 animate-dashboard-pulse"
                      : "border-transparent"
                  }`}
                >
                  <div className="min-w-0">
                    <p className="text-ojo-cream break-words">{o.customer_name}</p>
                    {/* Los seis más recientes pueden ser de otros días: esos llevan la fecha. */}
                    <p className="text-xs text-ojo-muted">
                      {t(`order_types.${o.order_type}`)} ·{" "}
                      {formatTimeOrDate(o.created_at, locale)}
                    </p>
                  </div>
                  <div className="text-right shrink-0">
                    <p className="text-ojo-gold-soft">{formatMoney(o.total, locale)}</p>
                    <span
                      className={`text-[10px] tracking-widest uppercase font-medium ${statusColor}`}
                    >
                      {statusLabel}
                    </span>
                  </div>
                </Link>
              );
            })}
          </div>
        </div>

        <div className="space-y-4">
          <QuickLink
            href="/admin/ordenes"
            title={t("quick.orders")}
            hint={t("quick.orders_hint", { count: activeCount ?? 0 })}
            Icon={Receipt}
          />
          <QuickLink
            href="/admin/gastos/stock"
            title={t("quick.stock")}
            hint={t("quick.stock_hint")}
            Icon={Wallet}
          />
          <QuickLink
            href="/admin/inventario"
            title={t("quick.inventory")}
            hint={t("quick.inventory_hint")}
            Icon={Boxes}
          />
          <QuickLink
            href="/admin/finanzas"
            title={t("quick.finance")}
            hint={t("quick.finance_hint")}
            Icon={TrendingUp}
          />
        </div>
      </div>
    </div>
  );
}

function Stat({
  label,
  value,
  hint,
  accent,
}: {
  label: string;
  value: string;
  hint?: string;
  accent?: string;
}) {
  return (
    <div className="relative overflow-hidden card-elevated rounded-3xl p-6">
      <div
        className={`absolute -top-16 -right-16 w-40 h-40 rounded-full bg-gradient-to-br ${accent ?? "from-ojo-gold/30"} to-transparent blur-2xl opacity-70`}
      />
      <p className="text-xs tracking-[0.3em] uppercase text-ojo-muted">{label}</p>
      <p className="mt-3 font-display text-3xl md:text-4xl text-ojo-cream">{value}</p>
      {hint && (
        <p className="mt-2 text-xs text-ojo-cream/70 flex items-center gap-1">
          <Clock className="w-3 h-3" /> {hint}
        </p>
      )}
    </div>
  );
}

function QuickLink({
  href,
  title,
  hint,
  Icon,
}: {
  href: string;
  title: string;
  hint: string;
  Icon: React.ComponentType<{ className?: string }>;
}) {
  return (
    <Link
      href={href}
      className="group flex items-center gap-4 p-4 rounded-2xl card-elevated hover:border-ojo-gold/50 transition-all"
    >
      <div className="w-11 h-11 rounded-2xl bg-ojo-gold/10 border border-ojo-gold/30 grid place-items-center text-ojo-gold">
        <Icon className="w-4 h-4" />
      </div>
      <div className="flex-1">
        <p className="text-sm text-ojo-cream">{title}</p>
        <p className="text-xs text-ojo-muted">{hint}</p>
      </div>
      <ArrowUpRight className="w-4 h-4 text-ojo-muted group-hover:text-ojo-gold" />
    </Link>
  );
}
