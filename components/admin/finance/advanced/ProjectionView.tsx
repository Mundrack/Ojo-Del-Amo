import { getLocale, getTranslations } from "next-intl/server";
import type { Projection } from "@/lib/finance-advanced-pure";
import { Mini } from "@/components/admin/finance/summary/FinanceAtoms";
import { cn, formatDateKey, formatMoney } from "@/lib/utils";
import TableScroll from "@/components/admin/TableScroll";

const WEEKDAYS = ["1", "2", "3", "4", "5", "6", "0"] as const;
const TH = "py-1 pr-3 font-normal text-left whitespace-nowrap";
const TD = "py-1 pr-3 text-right tabular-nums whitespace-nowrap";

/**
 * La proyección del mes con estacionalidad (H36): lo que va, más el
 * promedio de cada día de la semana de las últimas 8 semanas por los días
 * que faltan, con una banda de ± 1 desviación. Desde D111 es la única
 * proyección al cierre: la meta del Resumen usa esta misma, sin IVA, y la
 * pantalla dice esa cifra para que las dos cuadren.
 */
export default async function ProjectionView({ p }: { p: Projection }) {
  const [t, tw, locale] = await Promise.all([
    getTranslations("admin.finance.projection"),
    getTranslations("admin.marketing.weekdays"),
    getLocale(),
  ]);
  const money = (n: number) => formatMoney(n, locale);
  return (
    <div className="space-y-6" data-testid="projection">
      <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
        <Mini label={t("cards.actual")} value={money(p.actual)} />
        <Mini
          label={t("cards.projected")}
          value={money(p.projected)}
          color="text-ojo-gold"
        />
        <Mini label={t("cards.low")} value={money(p.low)} />
        <Mini label={t("cards.high")} value={money(p.high)} />
      </div>
      <p className="text-xs text-ojo-cream/70" data-testid="projection-ex-vat">
        {t("ex_vat", {
          actual: money(p.actual_ex_vat),
          projected: money(p.projected_ex_vat),
        })}
      </p>
      <p className="text-xs text-ojo-cream/70">
        {p.days_left === 0
          ? t("closed", { cut: formatDateKey(p.cut, locale) })
          : t("days", {
              elapsed: p.days_elapsed,
              left: p.days_left,
              cut: formatDateKey(p.cut, locale),
            })}
      </p>
      <section className="card-elevated rounded-3xl p-4 md:p-6">
        <h2 className="font-display text-xl text-ojo-cream mb-3">
          {t("weekday_title", { weeks: p.weeks })}
        </h2>
        <TableScroll label={t("weekday_title", { weeks: p.weeks })}>
          <table className="w-full text-xs">
            <thead className="text-ojo-cream/65">
              <tr>
                <th className={TH}>{t("columns.weekday")}</th>
                <th className={cn(TH, "text-right")}>{t("columns.avg")}</th>
                <th className={cn(TH, "text-right")}>{t("columns.sd")}</th>
                <th className={cn(TH, "text-right")}>{t("columns.n")}</th>
              </tr>
            </thead>
            <tbody className="text-ojo-cream/85">
              {WEEKDAYS.map((d) => {
                const s = p.by_weekday[d];
                return (
                  <tr key={d} className="border-t border-ojo-line/40">
                    <td className="py-1 pr-3 capitalize">{tw(`d${d}`)}</td>
                    <td className={TD}>{s ? money(s.avg) : "—"}</td>
                    <td className={TD}>{s ? money(s.sd) : "—"}</td>
                    <td className={TD}>{s ? s.n : "—"}</td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </TableScroll>
      </section>
    </div>
  );
}
