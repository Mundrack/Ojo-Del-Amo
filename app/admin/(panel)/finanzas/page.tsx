import { getTranslations } from "next-intl/server";
import {
  fetchDailyPointsResult,
  fetchExpenseBreakdown,
  fetchMonthlyFixedCosts,
  fetchPayrollEstimate,
} from "@/lib/finance";
import { fetchProjection } from "@/lib/finance-advanced";
import { financeSummary } from "@/lib/finance-summary-pure";
import { loadProductionPossible } from "@/lib/inventory";
import { loadPanelAccess } from "@/lib/panel-access";
import { canOpen, sectionOf } from "@/lib/panel-sections-pure";
import { startOfDay, startOfMonth, startOfWeek, toEcuadorDateKey } from "@/lib/utils";
import DeliveryCostsCard from "@/components/admin/finance/DeliveryCostsCard";
import {
  MonthGoalSection,
  MonthStats,
} from "@/components/admin/finance/summary/MonthSections";
import {
  BalanceSection,
  BreakdownSection,
  HealthSection,
  HouseholdSection,
  RevExpSection,
} from "@/components/admin/finance/summary/OverviewSections";
import ProductionSection from "@/components/admin/finance/summary/ProductionSection";

export const dynamic = "force-dynamic";

/** Días del balance y del gráfico; el desglose mira 30. */
const BALANCE_DAYS = 60;
const BREAKDOWN_DAYS = 30;
const INVENTORY = "/admin/inventario";
/** `YYYY-MM` de una clave `YYYY-MM-DD`. */
const MONTH_KEY_LENGTH = 7;

/**
 * Finanzas → Resumen (H31a partió la página): las cuentas viven en
 * `lib/finance-summary-pure.ts` y cada bloque es una sección con sus textos
 * en `admin.finance.summary`. Los gastos del hogar nunca restan de la
 * utilidad (ETI-07) y solo los ve el dueño (DR34, F-150); el costo de los
 * envíos va aparte (DR22). Desde D48 la producción posible la calcula la base
 * y su detalle vive en Inventario. Desde D72 la utilidad, el margen, la meta y
 * los meses de costos van sin IVA y con la nómina del mes; si cualquiera de
 * las lecturas falla, un solo aviso lo dice (C11, F-309). Desde D111 la
 * proyección al cierre de la meta es la de Finanzas → Proyección (por día de
 * la semana), sin IVA; si esa lectura falla, la lineal, y el aviso lo dice.
 */
export default async function FinanzasResumenPage() {
  const keys = {
    today: toEcuadorDateKey(startOfDay()),
    weekStart: toEcuadorDateKey(startOfWeek()),
    monthStart: toEcuadorDateKey(startOfMonth()),
  };
  const [t, access, daily, breakdown, fixed, payroll, production, projection] =
    await Promise.all([
      getTranslations("admin.finance.summary"),
      loadPanelAccess(),
      fetchDailyPointsResult(BALANCE_DAYS),
      fetchExpenseBreakdown(BREAKDOWN_DAYS),
      fetchMonthlyFixedCosts(),
      // F-212: la última nómina de RRHH entra en la meta.
      fetchPayrollEstimate(),
      loadProductionPossible(),
      // D111: la proyección del mes en curso (`YYYY-MM`).
      fetchProjection(keys.monthStart.slice(0, MONTH_KEY_LENGTH)),
    ]);
  const seasonal = projection.data
    ? { projectedExVat: projection.data.projected_ex_vat, weeks: projection.data.weeks }
    : null;
  const s = financeSummary(
    daily.points,
    fixed.restaurant,
    keys,
    payroll.employerCost,
    seasonal
  );
  const inventory = sectionOf(INVENTORY);
  const degraded =
    daily.degraded ||
    breakdown.degraded ||
    fixed.degraded ||
    payroll.degraded ||
    projection.degraded;
  return (
    <div className="space-y-8">
      {degraded && (
        <p
          role="alert"
          className="rounded-xl border border-ojo-ember/50 bg-ojo-ember/10 p-3 text-sm text-ojo-ember"
        >
          {t("degraded")}
        </p>
      )}
      <MonthStats s={s} keys={keys} />
      <MonthGoalSection s={s} />
      <RevExpSection points={daily.points} />
      {access.admin && <HouseholdSection s={s} monthlyHome={fixed.household} />}
      <BreakdownSection b={breakdown} showHome={access.admin} />
      <ProductionSection
        production={production}
        fixedMonthly={fixed.restaurant}
        payrollMonthly={payroll.employerCost}
        householdMonthly={access.admin ? fixed.household : null}
        inventoryHref={
          inventory && canOpen(access, inventory) ? `${INVENTORY}/produccion` : null
        }
      />
      {s.runwayMonths !== null && <HealthSection runwayMonths={s.runwayMonths} />}
      <BalanceSection s={s} />
      {/* H17: costo de los envíos (aparte; no cambia la utilidad, DR22). */}
      <DeliveryCostsCard />
    </div>
  );
}
