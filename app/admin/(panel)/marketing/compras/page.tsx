import Link from "next/link";
import { getTranslations } from "next-intl/server";
import { COVERAGE_WEEKS, parseCoverageWeeks } from "@/lib/competition-pure";
import type { SearchParams } from "@/lib/marketing-pure";
import { fetchCoverage } from "@/lib/marketing";
import CoverageTable from "@/components/admin/marketing/CoverageTable";
import MarketingDegraded from "@/components/admin/marketing/MarketingDegraded";

export const dynamic = "force-dynamic";

const WEEK_OPTIONS = [2, 4, 8, 12] as const;

/**
 * Marketing → Compras (H21, docs/16 fase B): demanda, cobertura y cantidad
 * sugerida por ingrediente, calculadas en SQL con lo que cada pedido
 * descontó. El plazo de reposición y el margen se cambian en
 * Configuración → Operación (D98, F-340: antes el enlace llevaba a
 * Configuración → Marketing, donde no estaban).
 */
export default async function MarketingComprasPage({
  searchParams,
}: {
  searchParams: Promise<SearchParams>;
}) {
  const weeks = parseCoverageWeeks(await searchParams);
  const [t, coverage] = await Promise.all([
    getTranslations("admin.coverage"),
    fetchCoverage(weeks),
  ]);
  const first = coverage.data[0];
  return (
    <div className="space-y-6">
      {coverage.degraded && <MarketingDegraded message={coverage.message} />}
      <div className="flex flex-wrap items-end justify-between gap-3">
        <p className="text-sm text-ojo-cream/70 max-w-2xl">
          {t.rich("hint", {
            lead: first?.lead_time_days ?? "—",
            safety: first?.safety_margin_days ?? "—",
            link: (chunks) => (
              <Link
                href="/admin/configuracion/operacion"
                className="text-ojo-gold underline"
              >
                {chunks}
              </Link>
            ),
          })}
        </p>
        <form method="get" className="flex items-end gap-2 text-sm">
          <label className="block">
            <span className="text-[10px] tracking-[0.2em] uppercase text-ojo-muted mb-1 block">
              {t("window")}
            </span>
            <select
              name="semanas"
              defaultValue={String(weeks)}
              className="h-10 rounded-xl border border-ojo-line bg-transparent px-3 text-ojo-cream"
            >
              {WEEK_OPTIONS.filter((w) => w <= COVERAGE_WEEKS.max).map((w) => (
                <option key={w} value={w} className="bg-ojo-charcoal">
                  {t("weeks", { weeks: w })}
                </option>
              ))}
            </select>
          </label>
          <button
            type="submit"
            className="h-10 rounded-full border border-ojo-line hover:border-ojo-gold px-4 text-ojo-cream/85"
          >
            {t("apply")}
          </button>
        </form>
      </div>
      <CoverageTable rows={coverage.data} />
    </div>
  );
}
