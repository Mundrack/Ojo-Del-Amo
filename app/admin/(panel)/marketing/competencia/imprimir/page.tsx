import { getTranslations } from "next-intl/server";
import { parseBoardRange, toCompetitor } from "@/lib/competition-pure";
import { fetchCompetitorProfiles } from "@/lib/competitor-profiles";
import type { SearchParams } from "@/lib/marketing-pure";
import { fetchCompetitorAccounts, fetchCompetitorBoard } from "@/lib/marketing";
import { loadMarketingProfile } from "@/lib/marketing-profile";
import PrintButton from "@/components/admin/PrintButton";
import CompetitionReport from "@/components/admin/marketing/CompetitionReport";
import CompetitionReportPosts from "@/components/admin/marketing/CompetitionReportPosts";
import MarketingDegraded from "@/components/admin/marketing/MarketingDegraded";

export const dynamic = "force-dynamic";

/**
 * El informe de la competencia para imprimir o guardar en PDF (D87; plan
 * maestro §9.4, punto 5): la marca propia, la ficha de cada competidor y las
 * publicaciones del mismo rango del tablero (`?from=&to=`, como Marketing →
 * Competencia). Solo lectura; la cabecera y las pestañas no se imprimen.
 */
export default async function CompetenciaImprimirPage({
  searchParams,
}: {
  searchParams: Promise<SearchParams>;
}) {
  const range = parseBoardRange(await searchParams);
  const [t, accounts, profiles, board, own] = await Promise.all([
    getTranslations("admin.competition.report"),
    fetchCompetitorAccounts(),
    fetchCompetitorProfiles(),
    fetchCompetitorBoard(range),
    loadMarketingProfile(),
  ]);
  const degraded =
    accounts.degraded || profiles.degraded || board.degraded || own.degraded;
  return (
    <div className="space-y-6">
      {degraded && (
        <div className="print:hidden">
          <MarketingDegraded message={board.message} />
        </div>
      )}
      <PrintButton label={t("print")} />
      <CompetitionReport
        range={range}
        own={own.row}
        competitors={accounts.rows.flatMap((r) => toCompetitor(r) ?? [])}
        profiles={profiles.rows}
      />
      <CompetitionReportPosts rows={board.data} />
    </div>
  );
}
