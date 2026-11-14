import { getLocale, getTranslations } from "next-intl/server";
import { formatDate, formatMoney, formatNumber } from "@/lib/utils";
import type { ZoneStatsData } from "@/lib/zones-pure";
import CsvButton from "@/components/admin/CsvButton";
import { toCsv } from "@/lib/marketing-pure";
import RefreshZonesButton from "./RefreshZonesButton";
import ZoneRowButton from "./ZoneRowButton";

const TH = "py-1 pr-2 font-normal text-left text-xs text-ojo-muted";
const TD_NUM = "py-1 pr-2 text-right tabular-nums";

/**
 * La comparativa por sector (H20), desde los agregados por día y sector que
 * se refrescan cada madrugada (o a pedido): pedidos, ingreso, ticket,
 * minutos hasta la entrega y el costo del motorizado frente a la tarifa
 * cobrada. Un sector con menos de k pedidos no sale. CSV. Solo usa el rango:
 * los demás filtros van al mapa y al detalle, que se abre al tocar un sector.
 */
export default async function ZoneTable({
  stats,
  from,
  to,
}: {
  stats: ZoneStatsData;
  from: string;
  to: string;
}) {
  const t = await getTranslations("admin.marketing.sectors");
  const locale = await getLocale();
  const money = (n: number | null) => (n === null ? "—" : formatMoney(Number(n), locale));
  const headers = [
    t("col_zone"),
    t("metric.orders"),
    t("metric.revenue"),
    t("metric.avg_ticket"),
    t("delivery_minutes"),
    t("driver_cost"),
    t("delivery_fee"),
    t("col_days"),
  ];
  const csvRows = stats.data.map((r) => [
    r.name,
    r.orders,
    r.revenue,
    r.avg_ticket,
    r.delivery_minutes ?? "",
    r.driver_cost,
    r.delivery_fee,
    r.days,
  ]);
  return (
    <section className="card-elevated rounded-3xl p-5 md:p-6" data-testid="zone-table">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h2 className="font-display text-xl text-ojo-cream">{t("table_title")}</h2>
          <p className="mt-1 text-xs text-ojo-muted">
            {stats.refreshed_at
              ? t("refreshed_at", { date: formatDate(stats.refreshed_at, locale) })
              : t("never_refreshed")}
            {/* D110: una frase aparte, con su punto (no « · » tras el punto final). */}
            {stats.hidden > 0 && ` ${t("hidden", { n: stats.hidden, k: stats.k })}`}
          </p>
          <p className="mt-1 text-xs text-ojo-muted">{t("table_hint")}</p>
        </div>
        <div className="flex gap-2">
          <RefreshZonesButton />
          <CsvButton
            filename={`sectores-${from}-${to}.csv`}
            csv={toCsv(headers, csvRows)}
            disabled={csvRows.length === 0}
          />
        </div>
      </div>
      {stats.data.length === 0 ? (
        <p className="mt-4 text-sm text-ojo-cream/70">{t("empty", { k: stats.k })}</p>
      ) : (
        <div className="mt-4 overflow-x-auto">
          <table className="w-full text-sm">
            <thead>
              <tr>
                <th className={TH}>{t("col_zone")}</th>
                <th className={`${TH} text-right`}>{t("metric.orders")}</th>
                <th className={`${TH} text-right`}>{t("metric.revenue")}</th>
                <th className={`${TH} text-right`}>{t("metric.avg_ticket")}</th>
                <th className={`${TH} text-right`}>{t("delivery_minutes")}</th>
                <th className={`${TH} text-right`}>{t("driver_cost")}</th>
                <th className={`${TH} text-right`}>{t("delivery_fee")}</th>
                <th className={`${TH} text-right`}>{t("col_days")}</th>
              </tr>
            </thead>
            <tbody>
              {stats.data.map((r) => (
                <tr key={r.zone_id} className="border-t border-ojo-line/30">
                  <td className="py-1 pr-2">
                    <ZoneRowButton zoneId={r.zone_id} name={r.name} />
                  </td>
                  <td className={TD_NUM}>{r.orders}</td>
                  <td className={TD_NUM}>{money(r.revenue)}</td>
                  <td className={TD_NUM}>{money(r.avg_ticket)}</td>
                  <td className={TD_NUM}>
                    {r.delivery_minutes == null
                      ? "—"
                      : formatNumber(r.delivery_minutes, locale)}
                  </td>
                  <td className={TD_NUM}>{money(r.driver_cost)}</td>
                  <td className={TD_NUM}>{money(r.delivery_fee)}</td>
                  <td className={TD_NUM}>{r.days}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </section>
  );
}
