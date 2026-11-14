import { getTranslations } from "next-intl/server";
import { fetchProjection } from "@/lib/finance-advanced";
import { parseMonthKey } from "@/lib/finance-advanced-pure";
import { toEcuadorDateKey } from "@/lib/utils";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import MonthNav from "@/components/admin/finance/advanced/MonthNav";
import ProjectionView from "@/components/admin/finance/advanced/ProjectionView";

export const dynamic = "force-dynamic";

/**
 * Finanzas → Proyección (H36): lo que va del mes más el patrón por día de
 * la semana de las últimas 8 semanas, con su banda (`finance_projection`).
 */
export default async function ProyeccionPage({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const params = await searchParams;
  const month = parseMonthKey(
    typeof params.mes === "string" ? params.mes : null,
    toEcuadorDateKey(new Date())
  );
  const [t, projection] = await Promise.all([
    getTranslations("admin.finance.projection"),
    fetchProjection(month),
  ]);
  return (
    <div className="space-y-6" data-testid="projection-page">
      <div>
        <h2 className="font-display text-2xl text-ojo-cream">{t("title")}</h2>
        <p className="mt-1 text-sm text-ojo-cream/70 max-w-3xl">{t("hint")}</p>
      </div>
      <MonthNav month={month} basePath="/admin/finanzas/proyeccion" />
      {projection.degraded && <LoadErrorAlert />}
      {projection.message && (
        <p className="text-sm text-ojo-ember">{projection.message}</p>
      )}
      {projection.data && <ProjectionView p={projection.data} />}
    </div>
  );
}
