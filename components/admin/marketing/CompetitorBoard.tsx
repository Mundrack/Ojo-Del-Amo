import { getLocale, getTranslations } from "next-intl/server";
import { Flame } from "lucide-react";
import { ENGAGEMENT_DECIMALS, type BoardRow } from "@/lib/competition-pure";
import { formatDate, formatNumber } from "@/lib/utils";

/**
 * Tablero de competencia (H21): publicaciones del rango ordenadas por
 * comentarios, con el engagement y el outlier que calcula la base (media +
 * 2σ del mismo competidor en 8 semanas; con menos de 5, sin decidir).
 */
export default async function CompetitorBoard({ rows }: { rows: BoardRow[] }) {
  const [t, locale] = await Promise.all([
    getTranslations("admin.competition"),
    getLocale(),
  ]);
  // B7.6: los números con el formato del idioma del panel.
  const num = { format: (n: number) => formatNumber(n, locale, ENGAGEMENT_DECIMALS) };
  if (rows.length === 0) {
    return (
      <p className="card-elevated rounded-3xl p-6 text-sm text-ojo-cream/70">
        {t("board_empty")}
      </p>
    );
  }
  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 overflow-x-auto"
      data-testid="competitor-board"
    >
      <h2 className="font-display text-xl text-ojo-cream">{t("board_title")}</h2>
      <p className="mt-1 text-xs text-ojo-cream/70">{t("board_hint")}</p>
      <table className="mt-4 w-full text-sm">
        <thead>
          <tr className="text-left text-[10px] tracking-widest uppercase text-ojo-muted">
            <th className="py-2 pr-3">{t("account")}</th>
            <th className="py-2 pr-3">{t("post_type")}</th>
            <th className="py-2 pr-3">{t("published_at")}</th>
            <th className="py-2 pr-3 text-right">{t("metrics.views")}</th>
            <th className="py-2 pr-3 text-right">{t("metrics.likes")}</th>
            <th className="py-2 pr-3 text-right">{t("metrics.comments")}</th>
            <th className="py-2 pr-3 text-right">{t("engagement")}</th>
            <th className="py-2">{t("labels_title")}</th>
          </tr>
        </thead>
        <tbody className="divide-y divide-ojo-line/50">
          {rows.map((r) => (
            <tr key={r.id} className="text-ojo-cream/85" data-testid="board-row">
              <td className="py-2 pr-3">
                <a
                  href={r.url}
                  target="_blank"
                  rel="noopener noreferrer"
                  className="hover:text-ojo-gold"
                >
                  {r.competitor}
                </a>
                <span className="block text-[11px] text-ojo-muted">
                  {t(`labels.platform.${r.platform}`)}
                </span>
              </td>
              <td className="py-2 pr-3">{t(`labels.post_type.${r.post_type}`)}</td>
              <td className="py-2 pr-3 whitespace-nowrap">
                {formatDate(r.published_at, locale)}
              </td>
              <td className="py-2 pr-3 text-right">
                {r.views == null ? "—" : num.format(r.views)}
              </td>
              <td className="py-2 pr-3 text-right">{num.format(r.likes)}</td>
              <td className="py-2 pr-3 text-right">{num.format(r.comments)}</td>
              <td className="py-2 pr-3 text-right">
                {num.format(Number(r.engagement))}
                {r.is_outlier && (
                  <span
                    className="ml-1.5 inline-flex items-center gap-0.5 rounded-full border border-ojo-ember/50 px-1.5 text-[10px] text-ojo-ember"
                    data-testid="outlier-badge"
                  >
                    <Flame className="w-3 h-3" /> {t("outlier")}
                  </span>
                )}
              </td>
              <td className="py-2 text-xs text-ojo-cream/70">
                {[
                  r.topic && t(`labels.topic.${r.topic}`),
                  r.hook_type && t(`labels.hook_type.${r.hook_type}`),
                  r.tone && t(`labels.tone.${r.tone}`),
                ]
                  .filter(Boolean)
                  .join(" · ") || "—"}
              </td>
            </tr>
          ))}
        </tbody>
      </table>
    </section>
  );
}
