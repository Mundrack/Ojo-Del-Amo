import { getTranslations } from "next-intl/server";
import { parseBoardRange, toCompetitor } from "@/lib/competition-pure";
import { fetchCompetitorProfiles } from "@/lib/competitor-profiles";
import type { SearchParams } from "@/lib/marketing-pure";
import { fetchCompetitorAccounts, fetchCompetitorBoard } from "@/lib/marketing";
import { fetchSourceRuns } from "@/lib/sources";
import { toEcuadorDateKey } from "@/lib/utils";
import CompetitorBoard from "@/components/admin/marketing/CompetitorBoard";
import CompetitorProfilesPanel from "@/components/admin/marketing/CompetitorProfilesPanel";
import CompetitorsPanel from "@/components/admin/marketing/CompetitorsPanel";
import MarketingDegraded from "@/components/admin/marketing/MarketingDegraded";
import PostCaptureForm from "@/components/admin/marketing/PostCaptureForm";
import SourcesPanel from "@/components/admin/marketing/SourcesPanel";

export const dynamic = "force-dynamic";

/**
 * Marketing → Competencia (H21, docs/16 fase B): cuentas vigiladas, captura
 * asistida de publicaciones y tablero con engagement y outliers calculados
 * en SQL, y las fuentes oficiales (H24: YouTube e Instagram por sus APIs).
 * Sin scraping y sin IA: el lote semanal llega con H22. Desde D87, la
 * ficha de cada competidor (sector, cocina, precios, rating) y el informe
 * para imprimir con el mismo rango del tablero.
 */
export default async function MarketingCompetenciaPage({
  searchParams,
}: {
  searchParams: Promise<SearchParams>;
}) {
  const range = parseBoardRange(await searchParams);
  const [t, competitorsRes, board, runs, profiles] = await Promise.all([
    getTranslations("admin.competition"),
    fetchCompetitorAccounts(),
    fetchCompetitorBoard(range),
    fetchSourceRuns(),
    fetchCompetitorProfiles(),
  ]);
  const { rows, degraded } = competitorsRes;
  const competitors = rows.flatMap((r) => toCompetitor(r) ?? []);
  return (
    <div className="space-y-6">
      {(degraded || board.degraded || profiles.degraded) && (
        <MarketingDegraded message={board.message} />
      )}
      <CompetitorsPanel competitors={competitors} />
      <CompetitorProfilesPanel
        competitors={competitors}
        profiles={profiles.rows}
        today={toEcuadorDateKey(new Date())}
        reportHref={`/admin/marketing/competencia/imprimir?${new URLSearchParams(range)}`}
      />
      <SourcesPanel runs={runs} />
      <PostCaptureForm competitors={competitors} />
      <form method="get" className="flex flex-wrap items-end gap-3 text-sm">
        <label className="block">
          <span className="text-[10px] tracking-[0.2em] uppercase text-ojo-muted mb-1 block">
            {t("from")}
          </span>
          <input
            type="date"
            name="from"
            defaultValue={range.from}
            className="h-10 rounded-xl border border-ojo-line bg-transparent px-3 text-ojo-cream"
          />
        </label>
        <label className="block">
          <span className="text-[10px] tracking-[0.2em] uppercase text-ojo-muted mb-1 block">
            {t("to")}
          </span>
          <input
            type="date"
            name="to"
            defaultValue={range.to}
            className="h-10 rounded-xl border border-ojo-line bg-transparent px-3 text-ojo-cream"
          />
        </label>
        <button
          type="submit"
          className="h-10 rounded-full border border-ojo-line hover:border-ojo-gold px-4 text-ojo-cream/85"
        >
          {t("apply")}
        </button>
      </form>
      <CompetitorBoard rows={board.data} />
    </div>
  );
}
