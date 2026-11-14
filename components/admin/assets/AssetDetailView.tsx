import Link from "next/link";
import { getLocale, getTranslations } from "next-intl/server";
import { formatDate, formatDateKey, formatMoney, formatPercent } from "@/lib/utils";
import { type AssetDetailData, type AssetsOverview } from "@/lib/assets-pure";
import { assetEventSummary, formatMonth } from "@/lib/assets-calc-pure";
import ScheduleTable from "@/components/admin/assets/ScheduleTable";
import AssetDocumentsPanel from "@/components/admin/assets/AssetDocumentsPanel";
import DisposeForm from "@/components/admin/assets/DisposeForm";
import { BUTTON, CARD, TH } from "@/components/admin/accounting/ui";
import TableScroll from "@/components/admin/TableScroll";

/**
 * Un bien (G15a y G15b): la ficha, lo acumulado, la baja si la tuvo, sus
 * componentes, el calendario completo, los documentos y la historia.
 */
export default async function AssetDetailView({
  data,
  overview,
}: {
  data: AssetDetailData;
  overview: AssetsOverview;
}) {
  const t = await getTranslations("admin.assets.detail");
  const tc = await getTranslations("admin.assets.classes");
  const tk = await getTranslations("admin.assets.dispose.kinds");
  const te = await getTranslations("admin.assets.events");
  const locale = await getLocale();
  const a = data.asset;
  const money = (n: number | null) => (n === null ? "—" : formatMoney(Number(n), locale));
  const day = (d: string | null) => (d ? formatDateKey(d, locale) : "—");
  const rows: [string, string][] = [
    [
      t("category"),
      `${a.category} · ${tc(a.fiscal_class)}${a.cap_pct !== null ? ` (${formatPercent(a.cap_pct, locale, 2, 0)})` : ""}`,
    ],
    [t("branch"), `${a.branch} · ${a.legal_entity}`],
    [t("responsible"), a.responsible ?? "—"],
    [t("available_for_use_on"), day(a.available_for_use_on)],
    [t("purchased_on"), day(a.purchased_on)],
    [t("cost"), money(a.cost)],
    [t("residual_value"), money(a.residual_value)],
    [t("revaluation_amount"), money(a.revaluation_amount)],
    [
      t("useful_life_months"),
      a.useful_life_months ? String(a.useful_life_months) : t("no_depreciation"),
    ],
    [t("first_period"), a.first_period ? formatMonth(a.first_period, locale) : "—"],
    [t("serial_number"), a.serial_number ?? "—"],
    [t("location"), a.location ?? "—"],
    [t("supplier_name"), a.supplier_name ?? "—"],
    [
      t("invoice"),
      [a.invoice_number, a.invoice_access_key].filter(Boolean).join(" · ") || "—",
    ],
    [t("parent"), a.parent ? `${a.parent.code} · ${a.parent.name}` : "—"],
  ];
  if (a.vehicle_appraisal !== null)
    rows.push([t("vehicle_appraisal"), money(a.vehicle_appraisal)]);
  return (
    <div className="space-y-6" data-testid="asset-detail">
      <section className={`${CARD} space-y-3`}>
        <div className="flex flex-wrap items-start justify-between gap-3">
          <div>
            <p className="text-xs tracking-[0.3em] uppercase text-ojo-gold">{a.code}</p>
            <h2 className="font-display text-2xl text-ojo-cream">{a.name}</h2>
            {a.status === "disposed" && (
              <p className="mt-1 text-xs text-ojo-ember">
                {t("disposed", { date: day(a.disposed_on) })}
              </p>
            )}
          </div>
          <div className="flex gap-2">
            {overview.can_manage && data.editable && (
              <Link
                href={`/admin/activos/bienes/${a.id}?editar=1`}
                className={`${BUTTON} inline-flex items-center`}
              >
                {t("edit")}
              </Link>
            )}
            <Link
              href={`/admin/activos/toma-fisica?etiquetas=${a.id}`}
              className={`${BUTTON} inline-flex items-center`}
            >
              {t("label")}
            </Link>
          </div>
        </div>
        {a.description && <p className="text-sm text-ojo-cream/80">{a.description}</p>}
        <dl className="grid gap-x-6 gap-y-2 text-sm sm:grid-cols-2 lg:grid-cols-3">
          {rows.map(([k, v]) => (
            <div key={k}>
              <dt className="text-xs text-ojo-cream/70">{k}</dt>
              <dd className="text-ojo-cream">{v}</dd>
            </div>
          ))}
        </dl>
        {a.notes && (
          <p className="text-xs text-ojo-cream/70">
            {t("notes")}: {a.notes}
          </p>
        )}
      </section>
      <section className={`${CARD} space-y-2`} data-testid="asset-balances">
        <h3 className="font-display text-xl text-ojo-cream">{t("balances_title")}</h3>
        <dl className="grid gap-x-6 gap-y-2 text-sm sm:grid-cols-2 lg:grid-cols-4">
          {data.balances.opening_book > 0 && (
            <div>
              <dt className="text-xs text-ojo-cream/70">
                {t("opening", {
                  month: data.balances.start_period
                    ? formatMonth(data.balances.start_period, locale)
                    : "",
                })}
              </dt>
              <dd className="text-ojo-cream">{money(data.balances.opening_book)}</dd>
            </div>
          )}
          <div>
            <dt className="text-xs text-ojo-cream/70">
              {t("book_accumulated", { months: data.balances.months_closed })}
            </dt>
            <dd className="text-ojo-cream">{money(data.balances.book_accumulated)}</dd>
          </div>
          <div>
            <dt className="text-xs text-ojo-cream/70">{t("deductible_accumulated")}</dt>
            <dd className="text-ojo-cream">
              {money(data.balances.deductible_accumulated)}
            </dd>
          </div>
          <div>
            <dt className="text-xs text-ojo-cream/70">{t("net_value")}</dt>
            <dd className="text-ojo-cream">{money(data.balances.net_value)}</dd>
          </div>
        </dl>
        {data.frozen && <p className="text-xs text-ojo-cream/70">{t("frozen")}</p>}
      </section>
      {data.disposal && (
        <section className={`${CARD} space-y-2`} data-testid="asset-disposal">
          <h3 className="font-display text-xl text-ojo-cream">{t("disposal_title")}</h3>
          <p className="text-sm text-ojo-cream/80">
            {t("disposal_line", {
              kind: tk(data.disposal.kind),
              date: day(data.disposal.disposed_on),
              price: money(data.disposal.sale_price),
              book: money(data.disposal.book_value),
              result: money(data.disposal.book_gain_loss),
              fiscal: money(data.disposal.fiscal_gain_loss),
            })}
          </p>
          {data.disposal.police_report && (
            <p className="text-xs text-ojo-cream/70">
              {t("police_report")}: {data.disposal.police_report}
            </p>
          )}
          {data.disposal.notes && (
            <p className="text-xs text-ojo-cream/70">{data.disposal.notes}</p>
          )}
        </section>
      )}
      {data.components.length > 0 && (
        <section className={`${CARD} space-y-2`}>
          <h3 className="font-display text-xl text-ojo-cream">{t("components")}</h3>
          <ul className="text-sm text-ojo-cream/80">
            {data.components.map((c) => (
              <li key={c.id}>
                <Link
                  href={`/admin/activos/bienes/${c.id}`}
                  className="text-ojo-gold hover:underline"
                >
                  {c.code}
                </Link>{" "}
                · {c.name} · {money(c.cost)}
              </li>
            ))}
          </ul>
        </section>
      )}
      {overview.can_manage && data.editable && (
        <DisposeForm
          assetId={a.id}
          code={a.code}
          today={overview.today}
          accounts={data.accounts}
        />
      )}
      <ScheduleTable rows={data.schedule} />
      <AssetDocumentsPanel
        assetId={a.id}
        documents={data.documents}
        canManage={overview.can_manage}
        canRelease={data.can_release}
      />
      <section className={`${CARD} space-y-2`}>
        <h3 className="font-display text-xl text-ojo-cream">{t("history")}</h3>
        <TableScroll label={t("history")}>
          <table className="w-full text-sm">
            <thead className="text-xs text-ojo-cream/70">
              <tr>
                <th className={TH}>{t("col_when")}</th>
                <th className={TH}>{t("col_event")}</th>
                <th className={TH}>{t("col_detail")}</th>
                <th className={TH}>{t("col_who")}</th>
              </tr>
            </thead>
            <tbody>
              {data.events.map((e) => (
                <tr key={e.id} className="border-t border-ojo-line/30">
                  <td className="py-1 pr-2 text-xs text-ojo-cream/70">
                    {formatDate(e.at, locale)}
                  </td>
                  <td className="py-1 pr-2">{te(e.event)}</td>
                  <td className="py-1 pr-2 text-ojo-cream/80">{assetEventSummary(e)}</td>
                  <td className="py-1 pr-2 text-xs text-ojo-cream/70">
                    {e.actor ?? "—"}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </TableScroll>
      </section>
    </div>
  );
}
