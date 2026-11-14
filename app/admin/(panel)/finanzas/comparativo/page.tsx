import {
  fetchPeriodComparison,
  fetchCalendarComparison,
  fetchCustomRangeComparison,
  groupByMonth,
  groupByWeek,
  type DayPoint,
} from "@/lib/finance";
import type { ComparisonResult } from "@/lib/finance-periods-pure";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import BarsPeriod from "@/components/admin/charts/BarsPeriodLazy";
import AreaRevExp from "@/components/admin/charts/AreaRevExpLazy";
import ClickableRangeStat from "@/components/admin/finance/ClickableRangeStat";
import {
  formatMoney,
  formatNumber,
  formatShortDate,
  toEcuadorDateKey,
} from "@/lib/utils";
import CustomRangePicker from "@/components/admin/finance/CustomRangePicker";
import { parseDateRange } from "@/lib/validation";
import SectionTabs from "@/components/admin/SectionTabs";
import { getLocale, getTranslations } from "next-intl/server";
import { DAY_MS } from "@/lib/time-pure";

export const dynamic = "force-dynamic";

/** Periodos del Contraste; sus nombres en `admin.finance.compare_modes.*`. */
const MODES = ["7d", "30d", "90d", "365d", "month", "year", "custom"] as const;
type Mode = (typeof MODES)[number];

/**
 * Finanzas → Contraste: el período elegido contra el anterior del mismo
 * tamaño. Los gráficos usan los puntos que trae la misma comparación
 * (`current`, F-308: un rango pasado ya no sale vacío) y, si una lectura
 * falla, el aviso lo dice (C11, F-309). La utilidad del Contraste es ventas −
 * compras − fijos por día (con IVA, sin nómina); la del Resumen y el Inicio es
 * la de D72 (sin IVA y con la nómina del mes).
 */
export default async function ComparativoPage({
  searchParams,
}: {
  searchParams: Promise<{ modo?: string; desde?: string; hasta?: string }>;
}) {
  const params = await searchParams;
  const modo = params.modo;
  const mode: Mode = MODES.some((k) => k === modo) ? (modo as Mode) : "30d";
  const [tModes, t, locale] = await Promise.all([
    getTranslations("admin.finance.compare_modes"),
    getTranslations("admin.finance.compare"),
    getLocale(),
  ]);
  /** Un día `YYYY-MM-DD` corto («12 oct»), en el idioma del panel. */
  const shortDay = (key: string) => formatShortDate(key + "T12:00:00-05:00", locale);

  let points: DayPoint[] = [];
  let cmp: ComparisonResult;
  let contextLabel = "";
  let chartMode: "day" | "week" | "month" = "day";
  let currentFromKey = "";
  let currentToKey = "";
  let previousFromKey = "";
  let previousToKey = "";

  const today = toEcuadorDateKey(new Date());

  if (mode === "custom") {
    // `?desde` y `?hasta` son entrada externa (regla S11): fechas reales, en
    // orden y como máximo 400 días; si no, el mes en curso (rutas-errores-3).
    const range = parseDateRange(params.desde, params.hasta);
    if (!range) {
      currentFromKey = `${today.slice(0, 7)}-01`;
      currentToKey = today;
    } else {
      currentFromKey = range.from;
      currentToKey = range.to;
    }
    const custom = await fetchCustomRangeComparison(currentFromKey, currentToKey);
    cmp = custom;
    previousFromKey = custom.prevFromKey;
    previousToKey = custom.prevToKey;
    // F-308: los puntos del rango elegido, aunque sea pasado.
    points = custom.current;
    const daysBetween =
      Math.round(
        (new Date(currentToKey + "T00:00:00-05:00").getTime() -
          new Date(currentFromKey + "T00:00:00-05:00").getTime()) /
          DAY_MS
      ) + 1;
    contextLabel = t("context_custom", {
      from: shortDay(currentFromKey),
      to: shortDay(currentToKey),
      days: daysBetween,
    });
    chartMode = daysBetween <= 40 ? "day" : daysBetween <= 200 ? "week" : "month";
  } else if (mode === "month" || mode === "year") {
    const calCmp = await fetchCalendarComparison(mode, locale);
    cmp = calCmp;
    currentFromKey = calCmp.period.currentStart;
    currentToKey = calCmp.period.currentEnd;
    previousFromKey = calCmp.period.previousStart;
    previousToKey = calCmp.period.previousEnd;
    points = calCmp.current;
    contextLabel = t(mode === "month" ? "context_month" : "context_year", {
      label: calCmp.period.label,
    });
    chartMode = mode === "month" ? "day" : "month";
  } else {
    const n = mode === "7d" ? 7 : mode === "30d" ? 30 : mode === "90d" ? 90 : 365;
    cmp = await fetchPeriodComparison(n);
    points = cmp.current;
    contextLabel = t("context_last", { days: n });
    // Los últimos N días — hoy es toKey, fromKey = hoy - (n-1)
    const [y, m, d] = today.split("-").map(Number);
    const fromT = new Date(Date.UTC(y, m - 1, d - (n - 1)));
    currentFromKey = fromT.toISOString().slice(0, 10);
    currentToKey = today;
    const prevTo = new Date(Date.UTC(y, m - 1, d - n));
    const prevFrom = new Date(Date.UTC(y, m - 1, d - 2 * n + 1));
    previousFromKey = prevFrom.toISOString().slice(0, 10);
    previousToKey = prevTo.toISOString().slice(0, 10);
    chartMode = n <= 40 ? "day" : n <= 200 ? "week" : "month";
  }

  // F-308: el margen sale de la misma comparación, no de la suma del gráfico.
  const rawMargin =
    cmp.currentRevenue > 0 ? (cmp.currentNet / cmp.currentRevenue) * 100 : 0;
  const margin = Number.isFinite(rawMargin) ? rawMargin : 0;

  const chartData: DayPoint[] =
    chartMode === "week"
      ? groupByWeek(points)
      : chartMode === "month"
        ? groupByMonth(points)
        : points;

  return (
    <div className="space-y-8">
      {/* Selector — funciona con searchParam ?modo=... */}
      <div>
        {/* Fila 2.2: los periodos bajan a otra fila en la PC y son un selector en el celular. */}
        <SectionTabs
          label={tModes("label")}
          groups={[
            {
              key: "modes",
              tabs: MODES.map((k) => ({
                key: k,
                href: `/admin/finanzas/comparativo?modo=${k}`,
                label: tModes(k),
                active: mode === k,
              })),
            },
          ]}
          variant="chips"
          testId="compare-modes"
        />
        <p className="mt-3 text-sm text-ojo-cream/70">{contextLabel}</p>
        {/* C11 (F-309): un fallo de la base no se pinta como ceros reales. */}
        {cmp.degraded && <LoadErrorAlert />}

        {mode === "custom" && (
          <div className="mt-4">
            <CustomRangePicker initialFrom={currentFromKey} initialTo={currentToKey} />
          </div>
        )}
      </div>

      {/* Tres cards CLICABLES: ingresos, gastos, utilidad */}
      <section className="grid gap-4 sm:grid-cols-3">
        <ClickableRangeStat
          label={t("revenue")}
          current={cmp.currentRevenue}
          previous={cmp.previousRevenue}
          delta={cmp.revenueDelta}
          positiveIsGood
          color="text-ojo-gold"
          fromKey={currentFromKey}
          toKey={currentToKey}
          metric="revenue"
          title={contextLabel}
        />
        <ClickableRangeStat
          label={t("expenses")}
          current={cmp.currentExpenses}
          previous={cmp.previousExpenses}
          delta={cmp.expensesDelta}
          positiveIsGood={false}
          color="text-ojo-ember"
          fromKey={currentFromKey}
          toKey={currentToKey}
          metric="expenses"
          title={contextLabel}
        />
        <ClickableRangeStat
          label={t("profit", { pct: formatNumber(margin, locale, 1, 1) })}
          current={cmp.currentNet}
          previous={cmp.previousNet}
          delta={cmp.netDelta}
          positiveIsGood
          color={cmp.currentNet >= 0 ? "text-ojo-ok" : "text-ojo-danger"}
          fromKey={currentFromKey}
          toKey={currentToKey}
          metric="net"
          title={contextLabel}
        />
      </section>

      {/* Rango previo — informativo */}
      {previousFromKey && (
        <p className="text-[11px] text-ojo-cream/65">
          {t("previous_range", {
            from: shortDay(previousFromKey),
            to: shortDay(previousToKey),
          })}
        </p>
      )}

      {/* Mejor y peor día */}
      {(cmp.bestDay || cmp.worstDay) && (
        <section className="grid gap-4 sm:grid-cols-2">
          {cmp.bestDay && (
            <div className="card-elevated rounded-3xl p-5 border-ojo-ok/30">
              <p className="text-[10px] tracking-[0.3em] uppercase text-ojo-ok mb-2">
                {t("best_day")}
              </p>
              <p className="font-display text-2xl text-ojo-cream">
                {shortDay(cmp.bestDay.date)}
              </p>
              <p className="mt-2 font-display text-lg gradient-text-gold">
                {t("day_net", { amount: formatMoney(cmp.bestDay.net, locale) })}
              </p>
              <p className="text-xs text-ojo-cream/70 mt-1">
                {t("day_detail", {
                  revenue: formatMoney(cmp.bestDay.revenue, locale),
                  expenses: formatMoney(cmp.bestDay.expenses, locale),
                })}
              </p>
            </div>
          )}
          {cmp.worstDay && (
            <div className="card-elevated rounded-3xl p-5 border-ojo-danger/30">
              <p className="text-[10px] tracking-[0.3em] uppercase text-ojo-danger mb-2">
                {t("worst_day")}
              </p>
              <p className="font-display text-2xl text-ojo-cream">
                {shortDay(cmp.worstDay.date)}
              </p>
              <p
                className={`mt-2 font-display text-lg ${
                  cmp.worstDay.net >= 0 ? "text-ojo-cream" : "text-ojo-danger"
                }`}
              >
                {t("day_net", { amount: formatMoney(cmp.worstDay.net, locale) })}
              </p>
              <p className="text-xs text-ojo-cream/70 mt-1">
                {t("day_detail", {
                  revenue: formatMoney(cmp.worstDay.revenue, locale),
                  expenses: formatMoney(cmp.worstDay.expenses, locale),
                })}
              </p>
            </div>
          )}
        </section>
      )}

      <section className="card-elevated rounded-3xl p-4 md:p-6">
        <h2 className="font-display text-xl md:text-2xl text-ojo-cream mb-4">
          {t("chart_title")}
        </h2>
        <AreaRevExp data={points} />
      </section>

      {/* Lote 4 (p3): «Cada barra = 1 …» va con el gráfico de barras, que es
          el que se agrupa por día, semana o mes (el de áreas va siempre por día). */}
      <section className="card-elevated rounded-3xl p-4 md:p-6">
        <div className="flex items-baseline justify-between flex-wrap gap-2 mb-4">
          <h2 className="font-display text-xl md:text-2xl text-ojo-cream">
            {t(`net_by_${chartMode}`)}
          </h2>
          <p className="text-xs text-ojo-cream/65">{t(`bar_${chartMode}`)}</p>
        </div>
        <BarsPeriod data={chartData} mode={chartMode} />
      </section>
    </div>
  );
}
