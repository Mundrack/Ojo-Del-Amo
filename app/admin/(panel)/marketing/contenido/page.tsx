import Link from "next/link";
import { getLocale, getTranslations } from "next-intl/server";
import { loadContentWeek } from "@/lib/content";
import { loadRunIo } from "@/lib/content-io";
import { parseWeekParam, purchasesComputedAt } from "@/lib/content-pure";
import type { SearchParams } from "@/lib/marketing-pure";
import { formatDate, formatDateKey, formatMoney } from "@/lib/utils";
import MarketingDegraded from "@/components/admin/marketing/MarketingDegraded";
import PrepareWeekButton from "@/components/admin/marketing/content/PrepareWeekButton";
import ProposalCard from "@/components/admin/marketing/content/ProposalCard";
import ProposalHistory from "@/components/admin/marketing/content/ProposalHistory";
import PurchaseList from "@/components/admin/marketing/content/PurchaseList";

export const dynamic = "force-dynamic";

/**
 * Marketing → Contenido (H23a, docs/16 §4): el resumen de la semana, las
 * propuestas con su evidencia y las decisiones del equipo, los guiones de lo
 * aprobado, las compras sugeridas, el historial y el costo. Todo se lee de
 * SQL; el lote lo prepara la Edge Function `ai-weekly` los lunes o cuando el
 * dueño lo pide desde aquí (H23b). El gasto de la semana y del mes y sus
 * topes salen de `ai_budget_status`, como los mira la base al frenar; el
 * costo de cada semana del historial es lo anotado a esa semana. Junto al
 * estado de la semana va por qué se detuvo la IA en su última corrida
 * (`ai_runs.note`, fila 1.8): un tope, el tiempo o la IA, o que la corrida se
 * cortó sin anotar su costo. Montos y fechas, en el idioma del panel.
 */
export default async function MarketingContenidoPage({
  searchParams,
}: {
  searchParams: Promise<SearchParams>;
}) {
  const week = parseWeekParam((await searchParams).semana);
  const [t, locale, data] = await Promise.all([
    getTranslations("admin.content"),
    getLocale(),
    loadContentWeek(week),
  ]);
  // D85: lo que se mandó a la IA y lo que volvió en las corridas de la semana.
  const io = data.week ? await loadRunIo(data.week.week_start) : [];
  // D110: la lista de compras es la foto de cuando se preparó la semana.
  const purchasesAt = purchasesComputedAt(data.purchases);
  const money = (usd: number) => formatMoney(usd, locale);
  const scriptOf = (id: string) => data.scripts.find((s) => s.proposal_id === id) ?? null;
  return (
    <div className="space-y-6">
      {data.degraded && <MarketingDegraded />}
      <PrepareWeekButton hasWeek={data.week?.status === "listo"} />
      {data.budget && (
        // Lo gastado en la semana real y en el mes, y los topes recortados: lo mismo con que frena la base.
        <p className="text-xs text-ojo-muted" data-testid="ai-budget">
          {t("budget", {
            spent: money(data.budget.spent),
            cap: money(data.budget.cap),
            month_spent: money(data.budget.monthSpent),
            month_cap: money(data.budget.monthCap),
          })}
        </p>
      )}
      {!data.week ? (
        <p
          className="card-elevated rounded-3xl p-6 text-sm text-ojo-cream/70"
          data-testid="content-empty"
        >
          {t("empty")}
        </p>
      ) : (
        <>
          <section
            className="card-elevated rounded-3xl p-5 md:p-6 space-y-3"
            data-testid="weekly-brief"
          >
            <div className="flex flex-wrap items-baseline justify-between gap-2">
              <h2 className="font-display text-xl text-ojo-cream">
                {t("week_of", { week: formatDateKey(data.week.week_start, locale) })}
              </h2>
              <p className="text-xs text-ojo-muted">
                {t(`brief_status.${data.week.status}`)} ·{" "}
                {t("cost", { cost: money(data.cost) })} ·{" "}
                {/* D85: el informe de la semana para imprimir o guardar como PDF. */}
                <Link
                  href={`/admin/marketing/contenido/imprimir?semana=${data.week.week_start}`}
                  className="text-ojo-gold hover:underline print:hidden"
                  data-testid="content-print-link"
                >
                  {t("print.open")}
                </Link>
              </p>
            </div>
            {data.runNote && (
              <p className="text-xs text-ojo-warn" data-testid="ai-run-note">
                {t("run_note", {
                  when: formatDate(data.runNote.at, locale),
                  // El motivo anotado viene de la base, tal cual; el de una
                  // corrida cortada (reserva huérfana) es un texto del panel.
                  note: data.runNote.kind === "note" ? data.runNote.note : t("run_cut"),
                })}
              </p>
            )}
            <ol className="list-decimal pl-5 space-y-1 text-sm text-ojo-cream/85">
              {data.week.summary.map((line, i) => (
                <li key={i}>{line}</li>
              ))}
            </ol>
          </section>
          <section className="space-y-3">
            <h2 className="font-display text-xl text-ojo-cream">{t("proposals")}</h2>
            {data.proposals.length === 0 ? (
              <p className="text-sm text-ojo-cream/70">{t("no_proposals")}</p>
            ) : (
              <div className="grid gap-4 lg:grid-cols-2">
                {data.proposals.map((p) => (
                  <ProposalCard
                    key={p.id}
                    proposal={p}
                    script={scriptOf(p.id)}
                    media={data.media[p.id] ?? []}
                    posts={data.posts}
                    dishes={data.dishes}
                  />
                ))}
              </div>
            )}
          </section>
          {/* B8.3: lo que rechazó la rúbrica y lo reemplazado al rehacer, plegado; D85: los
              patrones que vio la IA y lo que se le mandó y volvió. */}
          <ProposalHistory
            rejected={data.rejected}
            superseded={data.superseded}
            patterns={data.week.patterns}
            dataQualityNote={data.week.data_quality_note}
            io={io}
          />
          <section className="card-elevated rounded-3xl p-5 md:p-6 space-y-2">
            <h2 className="font-display text-xl text-ojo-cream">{t("purchases")}</h2>
            {purchasesAt && (
              <p className="text-xs text-ojo-muted">
                {t("purchases_as_of", { date: formatDate(purchasesAt, locale) })}{" "}
                <Link
                  href="/admin/marketing/compras"
                  className="text-ojo-gold hover:underline"
                >
                  {t("purchases_live")}
                </Link>
              </p>
            )}
            <PurchaseList purchases={data.purchases} />
          </section>
        </>
      )}
      {data.history.length > 0 && (
        <section
          className="card-elevated rounded-3xl p-5 md:p-6 overflow-x-auto"
          data-testid="content-history"
        >
          <h2 className="font-display text-xl text-ojo-cream">{t("history")}</h2>
          <table className="mt-3 w-full text-sm">
            <thead>
              <tr className="text-left text-[10px] tracking-widest uppercase text-ojo-muted">
                <th className="py-2 pr-3">{t("week")}</th>
                <th className="py-2 pr-3 text-right">{t("status.aprobada")}</th>
                <th className="py-2 pr-3 text-right">{t("status.enviada")}</th>
                <th className="py-2 pr-3 text-right">{t("status.publicada")}</th>
                <th className="py-2 pr-3 text-right">{t("status.descartada")}</th>
                <th className="py-2 pr-3 text-right">{t("status.propuesta")}</th>
                <th className="py-2 text-right">{t("cost_column")}</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-ojo-line/50">
              {data.history.map((h) => (
                <tr key={h.week_start} className="text-ojo-cream/85">
                  <td className="py-2 pr-3">
                    <Link
                      href={`/admin/marketing/contenido?semana=${h.week_start}`}
                      className="hover:text-ojo-gold"
                    >
                      {formatDateKey(h.week_start, locale)}
                    </Link>
                  </td>
                  <td className="py-2 pr-3 text-right">{h.approved}</td>
                  <td className="py-2 pr-3 text-right">{h.sent}</td>
                  <td className="py-2 pr-3 text-right">{h.published}</td>
                  <td className="py-2 pr-3 text-right">{h.discarded}</td>
                  <td className="py-2 pr-3 text-right">{h.pending}</td>
                  <td className="py-2 text-right">{money(h.cost)}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </section>
      )}
    </div>
  );
}
