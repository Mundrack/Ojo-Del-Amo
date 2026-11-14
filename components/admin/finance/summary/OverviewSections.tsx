import Link from "next/link";
import { getLocale, getTranslations } from "next-intl/server";
import { formatMoney, formatNumber } from "@/lib/utils";
import type { DayPoint } from "@/lib/finance-periods-pure";
import type { ExpenseBreakdown } from "@/lib/finance-totals-pure";
import { sharePct } from "@/lib/finance-modal-pure";
import {
  HEALTHY_RUNWAY_MONTHS,
  MIN_RUNWAY_MONTHS,
  tone,
  type FinanceSummary,
} from "@/lib/finance-summary-pure";
import AreaRevExp from "@/components/admin/charts/AreaRevExpLazy";
import ExpenseDonut from "@/components/admin/charts/ExpenseDonutLazy";
import { Cell, Mini, SectionHeader, Split } from "./FinanceAtoms";

const TEXT = {
  good: "text-ojo-ok",
  ok: "text-ojo-warn",
  bad: "text-ojo-danger",
} as const;
const SIGN = (n: number) => (n >= 0 ? "text-ojo-ok" : "text-ojo-danger");

/**
 * Ingresos contra gastos de los últimos 60 días. Lote 4 (p3): la leyenda es
 * solo la del gráfico, como en el Contraste (había otra arriba, en orden
 * inverso).
 */
export async function RevExpSection({ points }: { points: DayPoint[] }) {
  const t = await getTranslations("admin.finance.summary.chart");
  return (
    <section className="card-elevated rounded-3xl p-4 md:p-6">
      <SectionHeader title={t("title")} hint={t("hint")} />
      <AreaRevExp data={points} />
    </section>
  );
}

/** El hogar aparte de la utilidad (ETI-07): meta personal del dueño. */
export async function HouseholdSection({
  s,
  monthlyHome,
}: {
  s: FinanceSummary;
  monthlyHome: number;
}) {
  const [t, locale] = await Promise.all([
    getTranslations("admin.finance.summary.household"),
    getLocale(),
  ]);
  return (
    <section className="card-elevated rounded-3xl p-4 md:p-6">
      <SectionHeader title={t("title")} hint={t("hint")}>
        <Link
          href="/admin/gastos/hogar"
          className="text-xs text-ojo-gold hover:underline"
        >
          {t("edit")}
        </Link>
      </SectionHeader>
      <div className="grid gap-3 sm:grid-cols-3">
        <Mini label={t("month")} value={formatMoney(s.householdMonth, locale)} />
        <Mini label={t("fixed")} value={formatMoney(monthlyHome, locale)} />
        <Mini
          label={t("after")}
          value={formatMoney(s.afterHousehold, locale)}
          color={SIGN(s.afterHousehold)}
        />
      </div>
    </section>
  );
}

/** A dónde se va el dinero en 30 días: stock, restaurante y hogar. */
export async function BreakdownSection({
  b,
  showHome = true,
}: {
  b: ExpenseBreakdown;
  /** El hogar es solo del dueño (DR34, F-150): a los demás no se les muestra. */
  showHome?: boolean;
}) {
  const [t, locale] = await Promise.all([
    getTranslations("admin.finance.summary.breakdown"),
    getLocale(),
  ]);
  const share = (v: number) =>
    t("share", { pct: formatNumber(sharePct(v, b.total), locale, 1, 1) });
  return (
    <section className="card-elevated rounded-3xl p-4 md:p-6">
      <SectionHeader title={t("title")} hint={t("hint")}>
        <p className="font-display text-xl md:text-2xl text-ojo-ember">
          {formatMoney(b.total, locale)}
        </p>
      </SectionHeader>
      <div className="grid gap-6 md:grid-cols-[1fr_1fr] items-center">
        <ExpenseDonut stock={b.stock} restaurante={b.restaurante} hogar={b.hogar} />
        <div className="grid grid-cols-1 gap-2 text-xs">
          <Split
            label={t("stock")}
            value={formatMoney(b.stock, locale)}
            share={share(b.stock)}
            color="text-ojo-gold"
          />
          <Split
            label={t("restaurant")}
            value={formatMoney(b.restaurante, locale)}
            share={share(b.restaurante)}
            color="text-ojo-ember"
          />
          {showHome && (
            <Split
              label={t("home")}
              value={formatMoney(b.hogar, locale)}
              share={share(b.hogar)}
              color="text-ojo-ok"
            />
          )}
        </div>
      </div>
    </section>
  );
}

/**
 * «Meses de costos cubiertos» (D72, F-306): a cuántos meses de gastos fijos
 * vigentes y nómina equivale el resultado de 60 días (sin IVA y con la
 * nómina). No es la caja: la pista lo dice.
 */
export async function HealthSection({ runwayMonths }: { runwayMonths: number }) {
  const [t, locale] = await Promise.all([
    getTranslations("admin.finance.summary.health"),
    getLocale(),
  ]);
  return (
    <section className="card-elevated rounded-3xl p-4 md:p-6">
      <SectionHeader title={t("title")} hint={t("hint")}>
        <span
          className={`font-display text-3xl md:text-4xl ${TEXT[tone(runwayMonths, HEALTHY_RUNWAY_MONTHS, MIN_RUNWAY_MONTHS)]}`}
        >
          {runwayMonths >= 0
            ? t("months", { months: formatNumber(runwayMonths, locale, 1, 1) })
            : t("negative")}
        </span>
      </SectionHeader>
    </section>
  );
}

/**
 * Balance de 60 días (D72): ventas sin IVA, gastos y nómina, y el neto, que
 * es la resta de los dos.
 */
export async function BalanceSection({ s }: { s: FinanceSummary }) {
  const [t, locale] = await Promise.all([
    getTranslations("admin.finance.summary.balance"),
    getLocale(),
  ]);
  return (
    <section className="card-elevated rounded-3xl p-4 md:p-6">
      <SectionHeader
        title={t("title")}
        hint={t.rich("hint", { b: (chunks) => <b>{chunks}</b> })}
      />
      {/* Lote 4 (p3): en el celular, apilados (en fila, los montos se tocaban). */}
      <div className="grid grid-cols-1 sm:grid-cols-3 gap-4 text-center">
        <Cell
          label={t("revenue")}
          value={formatMoney(s.totalNetSales, locale)}
          color="text-ojo-gold"
        />
        <Cell
          label={t("expenses")}
          value={formatMoney(s.totalCosts, locale)}
          color="text-ojo-ember"
        />
        <Cell
          label={t("net")}
          value={formatMoney(s.totalNet, locale)}
          color={SIGN(s.totalNet)}
        />
      </div>
    </section>
  );
}
