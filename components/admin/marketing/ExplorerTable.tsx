import { getLocale, getTranslations } from "next-intl/server";
import { formatMoney, formatNumber } from "@/lib/utils";
import {
  dimensionText,
  explorerDateLabels,
  MONEY_METRICS,
  type ExplorerResult,
  type ExplorerSample,
} from "@/lib/explorer-pure";
import CsvButton from "@/components/admin/CsvButton";
import { toCsv } from "@/lib/marketing-pure";

/** Resultado del explorador (H12): una columna por dimensión y por métrica; exporta a CSV. */
export default async function ExplorerTable({
  result,
  sample,
  from,
  to,
}: {
  result: ExplorerResult;
  sample?: ExplorerSample;
  from: string;
  to: string;
}) {
  const t = await getTranslations("admin.marketing");
  const te = await getTranslations("admin.marketing.explorer");
  const locale = await getLocale();
  const weekday = (d: number) => t(`weekdays.d${d}`);
  // La pantalla escribe las fechas para leer; el CSV las deja en ISO.
  const tw = await getTranslations("admin.content");
  const dates = explorerDateLabels(locale, (week) => tw("week_of", { week }));
  const isMoney = (m: string) => (MONEY_METRICS as readonly string[]).includes(m);
  const metricText = (m: string, value: string | number | null) =>
    value === null || value === undefined
      ? "—"
      : isMoney(m)
        ? formatMoney(Number(value), locale)
        : formatNumber(Number(value), locale);
  const headers = [
    ...result.dimensions.map((d) => te(`dim.${d}`)),
    ...result.metrics.map((m) => te(`metric.${m}`)),
  ];
  const csvRows = result.data.map((row) => [
    ...result.dimensions.map((d) => dimensionText(d, row[d] ?? null, weekday)),
    ...result.metrics.map((m) => row[m] ?? ""),
  ]);
  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6"
      data-testid="explorer-table"
    >
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h2 className="font-display text-xl text-ojo-cream">{te("results")}</h2>
          {sample && (
            <p className="mt-1 text-xs text-ojo-muted">
              {t("sample", { orders: sample.orders ?? 0, days: sample.days ?? 0 })}
            </p>
          )}
        </div>
        <CsvButton
          filename={`explorador-${from}-${to}.csv`}
          csv={toCsv(headers, csvRows)}
          disabled={csvRows.length === 0}
        />
      </div>
      {result.truncated && (
        <p className="mt-3 text-xs text-ojo-warn" data-testid="explorer-truncated">
          {te("truncated", { rows: result.data.length })}
        </p>
      )}
      {result.data.length === 0 ? (
        <p className="mt-4 text-sm text-ojo-cream/70">{te("empty")}</p>
      ) : (
        <div className="mt-4 overflow-x-auto">
          <table className="w-full text-sm">
            <thead>
              <tr className="text-left text-[10px] tracking-[0.2em] uppercase text-ojo-muted">
                {result.dimensions.map((d) => (
                  <th key={d} className="py-2 pr-3">
                    {te(`dim.${d}`)}
                  </th>
                ))}
                {result.metrics.map((m) => (
                  <th key={m} className="py-2 pr-3 text-right">
                    {te(`metric.${m}`)}
                  </th>
                ))}
              </tr>
            </thead>
            <tbody>
              {result.data.map((row, i) => (
                <tr key={i} className="border-t border-ojo-line/60">
                  {result.dimensions.map((d) => (
                    <td key={d} className="py-2 pr-3 text-ojo-cream">
                      {dimensionText(d, row[d] ?? null, weekday, dates)}
                    </td>
                  ))}
                  {result.metrics.map((m) => (
                    <td key={m} className="py-2 pr-3 text-right text-ojo-cream">
                      {metricText(m, row[m] ?? null)}
                    </td>
                  ))}
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </section>
  );
}
