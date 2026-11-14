import { fetchDailyPointsResult } from "@/lib/finance";
import { netChange } from "@/lib/finance-periods-pure";
import BarsPeriod from "@/components/admin/charts/BarsPeriodLazy";
import DiarioTable from "@/components/admin/finance/DiarioTable";
import ClickableDayStat from "@/components/admin/finance/ClickableDayStat";
import { formatMoney, toEcuadorDateKey } from "@/lib/utils";
import { getLocale, getTranslations } from "next-intl/server";

export const dynamic = "force-dynamic";

export default async function DiarioPage() {
  const [{ points, degraded }, t, ts, locale] = await Promise.all([
    fetchDailyPointsResult(30),
    getTranslations("admin.finance.diary"),
    getTranslations("admin.finance.summary"),
    getLocale(),
  ]);
  const today = points[points.length - 1];
  const yesterday = points[points.length - 2];

  // D111: contra ayer, en dólares (un porcentaje sobre un ayer casi en cero no dice nada).
  const change = netChange(today, yesterday);
  const dateKey = today?.date ?? toEcuadorDateKey(new Date());

  return (
    <div className="space-y-10">
      {degraded && (
        <p
          role="alert"
          className="rounded-xl border border-ojo-ember/50 bg-ojo-ember/10 p-3 text-sm text-ojo-ember"
        >
          {ts("degraded")}
        </p>
      )}
      <section className="grid gap-4 sm:grid-cols-3">
        <ClickableDayStat
          dateKey={dateKey}
          label={t("revenue_today")}
          value={formatMoney(today?.revenue ?? 0, locale)}
          color="text-ojo-gold"
        />
        <ClickableDayStat
          dateKey={dateKey}
          label={t("expenses_today")}
          value={formatMoney(today?.expenses ?? 0, locale)}
          color="text-ojo-ember"
        />
        <ClickableDayStat
          dateKey={dateKey}
          label={
            change
              ? t("net_today", {
                  arrow: change.up ? "▲" : "▼",
                  amount: formatMoney(change.amount, locale),
                })
              : t("net_today_alone")
          }
          value={formatMoney(today?.net ?? 0, locale)}
          color={(today?.net ?? 0) >= 0 ? "text-ojo-ok" : "text-ojo-danger"}
        />
      </section>

      <section className="card-elevated rounded-3xl p-6">
        <h2 className="font-display text-2xl text-ojo-cream mb-4">{t("chart_title")}</h2>
        <BarsPeriod data={points} />
      </section>

      <section className="card-elevated rounded-3xl p-6 overflow-hidden">
        <h2 className="font-display text-2xl text-ojo-cream mb-4">{t("table_title")}</h2>
        <DiarioTable points={points} />
      </section>
    </div>
  );
}
