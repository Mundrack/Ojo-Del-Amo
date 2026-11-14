import { getLocale, getTranslations } from "next-intl/server";
import { ENGAGEMENT_DECIMALS, type BoardRow } from "@/lib/competition-pure";
import { formatDate, formatNumber } from "@/lib/utils";

const TEXT = "text-ojo-cream/85 print:text-black";
const RULE = "border-ojo-line/50 print:border-black/20";

/**
 * Las publicaciones del rango en el informe imprimible de la competencia
 * (D87): las mismas filas del tablero (`mkt_competitor_board`, engagement y
 * outlier calculados en la base), con colores de imprenta. En la pantalla,
 * la tabla se desliza de lado dentro de su caja (fila 2.1).
 */
export default async function CompetitionReportPosts({ rows }: { rows: BoardRow[] }) {
  const [t, tBoard, locale] = await Promise.all([
    getTranslations("admin.competition.report"),
    getTranslations("admin.competition"),
    getLocale(),
  ]);
  const num = { format: (n: number) => formatNumber(n, locale, ENGAGEMENT_DECIMALS) };
  return (
    <section className="space-y-3 text-sm" data-testid="competition-report-posts">
      <h2 className="font-display text-xl text-ojo-cream print:text-black">
        {t("posts_title")}
      </h2>
      {rows.length === 0 ? (
        <p className={TEXT}>{tBoard("board_empty")}</p>
      ) : (
        // En la pantalla (un celular, antes de imprimir) la tabla se desliza de lado
        // dentro de su caja; en el papel se ve entera.
        <div className="overflow-x-auto print:overflow-visible">
          <table className={`w-full text-xs ${TEXT}`}>
            <thead>
              <tr className={`text-left uppercase tracking-widest border-b ${RULE}`}>
                <th className="py-2 pr-2">{tBoard("account")}</th>
                <th className="py-2 pr-2">{tBoard("post_type")}</th>
                <th className="py-2 pr-2">{tBoard("published_at")}</th>
                <th className="py-2 pr-2 text-right">{tBoard("metrics.views")}</th>
                <th className="py-2 pr-2 text-right">{tBoard("metrics.likes")}</th>
                <th className="py-2 pr-2 text-right">{tBoard("metrics.comments")}</th>
                <th className="py-2 text-right">{tBoard("engagement")}</th>
              </tr>
            </thead>
            <tbody>
              {rows.map((r) => (
                <tr key={r.id} className={`border-b break-inside-avoid ${RULE}`}>
                  <td className="py-1.5 pr-2">
                    {r.competitor} · {tBoard(`labels.platform.${r.platform}`)}
                  </td>
                  <td className="py-1.5 pr-2">
                    {tBoard(`labels.post_type.${r.post_type}`)}
                  </td>
                  <td className="py-1.5 pr-2 whitespace-nowrap">
                    {formatDate(r.published_at, locale)}
                  </td>
                  <td className="py-1.5 pr-2 text-right">
                    {r.views == null ? "—" : num.format(r.views)}
                  </td>
                  <td className="py-1.5 pr-2 text-right">{num.format(r.likes)}</td>
                  <td className="py-1.5 pr-2 text-right">{num.format(r.comments)}</td>
                  <td className="py-1.5 text-right">
                    {num.format(Number(r.engagement))}
                    {r.is_outlier ? ` · ${tBoard("outlier")}` : ""}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </section>
  );
}
