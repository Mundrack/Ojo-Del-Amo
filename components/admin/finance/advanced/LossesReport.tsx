import { getLocale, getTranslations } from "next-intl/server";
import { LOSS_KINDS, type LossesReport as Report } from "@/lib/finance-losses-pure";
import { Mini } from "@/components/admin/finance/summary/FinanceAtoms";
import { formatMoney } from "@/lib/utils";
import TableScroll from "@/components/admin/TableScroll";

const TH = "py-1 pr-3 font-normal text-left whitespace-nowrap";
const TD = "py-1 pr-3 text-right tabular-nums whitespace-nowrap";
const CARD = "card-elevated rounded-3xl p-4";

/**
 * Finanzas → Pérdidas (P5b; respuesta 6 del dueño): lo que costaron los
 * platos rehechos y las cortesías, lo devuelto al quitar platos y la merma de
 * los pedidos anulados, por plato, motivo y turno. Los errores por turno son
 * información para RRHH, nunca un descuento del sueldo.
 */
export default async function LossesReport({ report }: { report: Report }) {
  const [t, tr, locale] = await Promise.all([
    getTranslations("admin.finance.losses"),
    getTranslations("admin.orders.reasons"),
    getLocale(),
  ]);
  const money = (n: number) => formatMoney(n, locale);
  const empty =
    report.dishes.length === 0 && report.voids.length === 0 && report.shifts.length === 0;
  return (
    <div className="space-y-6" data-testid="losses-report">
      <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
        {LOSS_KINDS.map((kind) => {
          const k = report.kinds[kind];
          const amount = kind === "removal" ? (k?.refunded ?? 0) : (k?.cost ?? 0);
          return (
            <div key={kind}>
              <Mini label={t(`kinds.${kind}`)} value={money(amount)} />
              <p className="mt-1 pl-1 text-[11px] text-ojo-cream/65">
                {kind === "void"
                  ? t("count_orders", { count: k?.count ?? 0 })
                  : t("count", { count: k?.count ?? 0, units: k?.units ?? 0 })}
              </p>
            </div>
          );
        })}
      </div>
      {empty ? (
        <p className="text-sm text-ojo-cream/70">{t("empty")}</p>
      ) : (
        <>
          {report.dishes.length > 0 && (
            <section className={CARD}>
              <h3 className="font-display text-lg text-ojo-cream">{t("dishes_title")}</h3>
              <TableScroll label={t("dishes_title")} className="mt-2">
                <table className="w-full text-xs">
                  <thead className="text-ojo-cream/70">
                    <tr>
                      <th className={TH}>{t("columns.name")}</th>
                      <th className={TD}>{t("columns.remakes")}</th>
                      <th className={TD}>{t("columns.courtesies")}</th>
                      <th className={TD}>{t("columns.removals")}</th>
                      <th className={TD}>{t("columns.cost")}</th>
                      <th className={TD}>{t("columns.refunded")}</th>
                    </tr>
                  </thead>
                  <tbody>
                    {report.dishes.map((d) => (
                      <tr
                        key={d.menu_item_id ?? d.name}
                        className="border-t border-ojo-line/40"
                      >
                        <td className="py-1 pr-3">{d.name}</td>
                        <td className={TD}>{d.remakes}</td>
                        <td className={TD}>{d.courtesies}</td>
                        <td className={TD}>{d.removals}</td>
                        <td className={TD}>{money(d.cost)}</td>
                        <td className={TD}>{money(d.refunded)}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </TableScroll>
            </section>
          )}
          {report.reasons.length > 0 && (
            <section className={CARD}>
              <h3 className="font-display text-lg text-ojo-cream">
                {t("reasons_title")}
              </h3>
              <TableScroll label={t("reasons_title")} className="mt-2">
                <table className="w-full text-xs">
                  <thead className="text-ojo-cream/70">
                    <tr>
                      <th className={TH}>{t("columns.kind")}</th>
                      <th className={TH}>{t("columns.reason")}</th>
                      <th className={TD}>{t("columns.count")}</th>
                      <th className={TD}>{t("columns.amount")}</th>
                    </tr>
                  </thead>
                  <tbody>
                    {report.reasons.map((r) => (
                      <tr
                        key={`${r.kind}-${r.reason_code}`}
                        className="border-t border-ojo-line/40"
                      >
                        <td className="py-1 pr-3">{t(`kinds.${r.kind}`)}</td>
                        <td className="py-1 pr-3">{tr(r.reason_code)}</td>
                        <td className={TD}>{r.count}</td>
                        <td className={TD}>
                          {money(r.kind === "removal" ? r.refunded : r.cost)}
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </TableScroll>
            </section>
          )}
          {report.shifts.length > 0 && (
            <section className={CARD} data-testid="losses-shifts">
              <h3 className="font-display text-lg text-ojo-cream">{t("shifts_title")}</h3>
              <p className="mt-1 text-xs text-ojo-cream/70">{t("hr_note")}</p>
              <TableScroll label={t("shifts_title")} className="mt-2">
                <table className="w-full text-xs">
                  <thead className="text-ojo-cream/70">
                    <tr>
                      <th className={TH}>{t("columns.shift")}</th>
                      <th className={TD}>{t("columns.errors")}</th>
                      <th className={TD}>{t("columns.units")}</th>
                      <th className={TD}>{t("columns.amount")}</th>
                    </tr>
                  </thead>
                  <tbody>
                    {report.shifts.map((s) => (
                      <tr key={s.shift} className="border-t border-ojo-line/40">
                        <td className="py-1 pr-3">{t(`shifts.${s.shift}`)}</td>
                        <td className={TD}>{s.errors}</td>
                        <td className={TD}>{s.units}</td>
                        <td className={TD}>{money(s.cost)}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </TableScroll>
            </section>
          )}
          {report.voids.length > 0 && (
            <section className={CARD}>
              <h3 className="font-display text-lg text-ojo-cream">{t("voids_title")}</h3>
              <TableScroll label={t("voids_title")} className="mt-2">
                <table className="w-full text-xs">
                  <thead className="text-ojo-cream/70">
                    <tr>
                      <th className={TH}>{t("columns.reason")}</th>
                      <th className={TD}>{t("columns.orders")}</th>
                      <th className={TD}>{t("columns.cost")}</th>
                    </tr>
                  </thead>
                  <tbody>
                    {report.voids.map((v) => (
                      <tr
                        key={v.reason_code ?? "—"}
                        className="border-t border-ojo-line/40"
                      >
                        <td className="py-1 pr-3">
                          {v.reason_code ? tr(v.reason_code) : "—"}
                        </td>
                        <td className={TD}>{v.orders}</td>
                        <td className={TD}>{money(v.cost)}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </TableScroll>
            </section>
          )}
        </>
      )}
    </div>
  );
}
