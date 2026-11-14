import Link from "next/link";
import { getLocale, getTranslations } from "next-intl/server";
import { Target, TrendingUp } from "lucide-react";
import { formatMoney, formatNumber, formatPercent } from "@/lib/utils";
import {
  GOOD_MARGIN_PCT,
  tone,
  type FinanceKeys,
  type FinanceSummary,
} from "@/lib/finance-summary-pure";
import ClickableStat from "@/components/admin/finance/ClickableStat";
import { GoalCard } from "./FinanceAtoms";

const ACCENT = {
  good: "from-ojo-ok/30",
  ok: "from-ojo-gold/30",
  bad: "from-ojo-danger/30",
} as const;
const TEXT = {
  good: "text-ojo-ok",
  ok: "text-ojo-warn",
  bad: "text-ojo-danger",
} as const;
const BAR = {
  good: "bg-gradient-to-r from-ojo-ok/70 to-ojo-ok",
  ok: "bg-gradient-to-r from-ojo-warn/70 to-ojo-warn",
  bad: "bg-gradient-to-r from-ojo-gold/70 to-ojo-gold-soft",
} as const;
/** El avance pasa a amarillo desde el 70 % de la meta saludable. */
const PROGRESS_WARN_PCT = 70;
const FULL_PCT = 100;

/**
 * Fila superior: ingresos de hoy y de la semana (con IVA, lo que pagó el
 * cliente), y la utilidad y el margen del mes (D72: sin IVA y con la nómina;
 * la pista dice de qué sale), todos clicables.
 */
export async function MonthStats({ s, keys }: { s: FinanceSummary; keys: FinanceKeys }) {
  const [t, locale] = await Promise.all([
    getTranslations("admin.finance.summary.stats"),
    getLocale(),
  ]);
  return (
    <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
      <ClickableStat
        label={t("today")}
        value={formatMoney(s.revToday, locale)}
        fromKey={keys.today}
        toKey={keys.today}
        metric="revenue"
        title={t("title_today")}
      />
      <ClickableStat
        label={t("week")}
        value={formatMoney(s.revWeek, locale)}
        fromKey={keys.weekStart}
        toKey={keys.today}
        metric="revenue"
        title={t("title_week")}
      />
      <ClickableStat
        label={t("month_profit")}
        value={formatMoney(s.netMonth, locale)}
        hint={t("profit_hint", {
          sales: formatMoney(s.netSalesMonth, locale),
          costs: formatMoney(s.costsMonth, locale),
        })}
        accent={s.netMonth >= 0 ? ACCENT.good : ACCENT.bad}
        fromKey={keys.monthStart}
        toKey={keys.today}
        metric="net"
        title={t("title_month")}
      />
      <ClickableStat
        label={t("month_margin")}
        value={formatPercent(s.marginMonth, locale)}
        hint={t("expenses_hint", { amount: formatMoney(s.costsMonth, locale) })}
        accent={ACCENT[tone(s.marginMonth, GOOD_MARGIN_PCT, 0)]}
        fromKey={keys.monthStart}
        toKey={keys.today}
        metric="expenses"
        title={t("title_month")}
      />
    </div>
  );
}

/**
 * Meta del mes: de dónde sale, las tres metas, el avance y el ritmo. El avance
 * y el ritmo van con las ventas sin IVA (D72), como los costos que cubren.
 */
export async function MonthGoalSection({ s }: { s: FinanceSummary }) {
  const [t, locale] = await Promise.all([
    getTranslations("admin.finance.summary.goal"),
    getLocale(),
  ]);
  const g = s.goal;
  const pace = tone(g.monthEndProjection, g.healthyGoal, g.breakEven);
  const weekday = g.projectionMethod === "weekday";
  const progress = tone(g.progressPct, FULL_PCT, PROGRESS_WARN_PCT);
  return (
    <section className="card-elevated rounded-3xl p-4 md:p-6 border-ojo-gold/40">
      <div className="flex items-start justify-between flex-wrap gap-3 mb-4">
        <div className="flex items-start gap-3">
          <div className="w-10 h-10 rounded-2xl bg-ojo-gold/10 border border-ojo-gold/40 grid place-items-center text-ojo-gold flex-none">
            <Target className="w-5 h-5" />
          </div>
          <div>
            <h2 className="font-display text-xl md:text-2xl text-ojo-cream">
              {t("title")}
            </h2>
            <p className="text-xs text-ojo-cream/70 mt-1">
              {t("days", { day: g.dayOfMonth, total: g.daysInMonth })}
            </p>
          </div>
        </div>
        {g.fixedMonthly + g.payrollMonthly > 0 && (
          <div className="text-right">
            {/* D111: la misma proyección de Finanzas → Proyección, sin IVA; la
                lineal solo si esa lectura falla. */}
            <p className="text-[10px] tracking-widest uppercase text-ojo-muted">
              {weekday ? t("weekday_label") : t("pace_label")}
            </p>
            <p
              className={`font-display text-2xl md:text-3xl ${TEXT[pace]}`}
              data-testid="goal-projection"
              data-method={g.projectionMethod}
            >
              {formatMoney(g.monthEndProjection, locale)}
            </p>
            <p className="text-[11px] text-ojo-cream/70 flex items-center gap-1 justify-end">
              <TrendingUp className="w-3 h-3" />
              {weekday
                ? t("weekday_hint", { weeks: g.projectionWeeks ?? 0 })
                : t("projection")}
            </p>
          </div>
        )}
      </div>
      {g.totalMonthlyCost === 0 ? (
        <p className="text-sm text-ojo-cream/70">
          {t.rich("empty", {
            rest: (chunks) => (
              <Link
                href="/admin/gastos/restaurante"
                className="text-ojo-gold hover:underline"
              >
                {chunks}
              </Link>
            ),
          })}
        </p>
      ) : (
        <>
          <div className="mb-4 rounded-2xl border border-ojo-line/60 p-4 bg-ojo-graphite/30">
            <p className="text-[10px] tracking-[0.2em] uppercase text-ojo-muted mb-3">
              {t("source")}
            </p>
            {/* Lote 4 (p3): en el celular, una partida por fila (a dos columnas el
                monto se pegaba a la etiqueta de al lado). */}
            <div className="grid grid-cols-1 sm:grid-cols-2 gap-3 text-sm">
              {[
                [t("fixed"), t("fixed_hint"), g.fixedMonthly],
                // F-212: la nómina de RRHH (los sueldos no van en Gastos).
                ...(g.payrollMonthly > 0
                  ? [[t("payroll"), t("payroll_hint"), g.payrollMonthly] as const]
                  : []),
                [
                  t("stock"),
                  t("stock_hint", {
                    amount: formatMoney(g.stockThisMonth, locale),
                    days: Math.max(1, g.dayOfMonth),
                  }),
                  g.stockMonthProjected,
                ],
              ].map(([label, hint, value]) => (
                <div key={String(label)} className="flex justify-between gap-2">
                  <span className="min-w-0 text-ojo-cream/70">
                    {label}
                    <span className="block text-[10px] text-ojo-muted mt-0.5">
                      {hint}
                    </span>
                  </span>
                  <span className="shrink-0 whitespace-nowrap tabular-nums text-ojo-cream font-medium">
                    {formatMoney(Number(value), locale)}
                  </span>
                </div>
              ))}
            </div>
            <div className="mt-3 pt-3 border-t border-ojo-line/40 flex justify-between items-baseline">
              <span className="text-[10px] tracking-widest uppercase text-ojo-muted">
                {t("total")}
              </span>
              <span className="font-display text-xl text-ojo-cream">
                {formatMoney(g.totalMonthlyCost, locale)}
              </span>
            </div>
          </div>
          {s.vatMonth > 0 && (
            <p className="-mt-2 mb-2 text-[11px] text-ojo-cream/65">
              {t("vat_note", { vat: formatMoney(s.vatMonth, locale) })}
            </p>
          )}
          {g.payrollMonthly > 0 && s.payrollMonth === 0 && (
            <p className="-mt-2 mb-4 text-[11px] text-ojo-cream/65">
              {t("payroll_pending")}
            </p>
          )}
          <div className="grid gap-3 sm:grid-cols-3 mb-5">
            <GoalCard
              label={t("break_even")}
              value={formatMoney(g.breakEven, locale)}
              hint={t("break_even_hint")}
              tone="neutral"
            />
            <GoalCard
              label={t("healthy")}
              value={formatMoney(g.healthyGoal, locale)}
              hint={t("healthy_hint")}
              tone="good"
            />
            <GoalCard
              label={t("ambitious")}
              value={formatMoney(g.ambitiousGoal, locale)}
              hint={t("ambitious_hint")}
              tone="great"
            />
          </div>
          <div className="mb-2 flex justify-between items-baseline text-xs">
            <span className="text-ojo-cream/70">
              {t("progress", {
                current: formatMoney(s.netSalesMonth, locale),
                goal: formatMoney(g.healthyGoal, locale),
              })}
            </span>
            <span
              className={
                progress === "bad"
                  ? "text-ojo-cream/70"
                  : `${TEXT[progress]}${progress === "good" ? " font-medium" : ""}`
              }
            >
              {t("progress_pct", { pct: formatNumber(g.progressPct, locale, 0) })}
            </span>
          </div>
          <div className="h-3 rounded-full bg-ojo-graphite overflow-hidden relative">
            <div
              className={`h-full ${BAR[progress]}`}
              style={{ width: `${g.progressPct}%` }}
            />
            {g.projectionPct !== g.progressPct && (
              <div
                className="absolute top-0 bottom-0 w-0.5 bg-ojo-cream/80"
                style={{ left: `${Math.min(FULL_PCT, g.projectionPct)}%` }}
                title={t("projection_title", {
                  pct: formatNumber(g.projectionPct, locale, 0),
                })}
              />
            )}
          </div>
          <p className="mt-2 text-[11px] text-ojo-cream/65">
            {t.rich("pace", {
              pace: formatMoney(g.dailyPace, locale),
              days: g.daysRemaining,
              hl: (chunks) => <span className="text-ojo-cream/80">{chunks}</span>,
            })}
          </p>
        </>
      )}
    </section>
  );
}
