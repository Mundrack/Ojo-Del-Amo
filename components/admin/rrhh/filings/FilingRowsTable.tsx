import { useLocale, useTranslations } from "next-intl";
import { formatMoney } from "@/lib/utils";
import Link from "next/link";
import type { FilingKind } from "@/lib/compliance-pure";
import {
  COUNT_COLUMNS,
  FILING_AMOUNTS,
  FILING_TEXT_COLUMNS,
  FLAG_COLUMNS,
} from "@/lib/tax-filings-pure";
import { flattenFilingRows } from "@/lib/tax-filings-pure";

/**
 * Las filas por persona de una declaración (cédula y montos de las nóminas
 * cerradas): lo que se revisa antes de copiar las sumas en el portal.
 */
export default function FilingRowsTable({
  kind,
  rows: raw,
  certificateYear,
}: {
  kind: FilingKind;
  rows: unknown[];
  /** El anexo aprobado: cada fila enlaza a su 107 (G14b). */
  certificateYear?: number | null;
}) {
  const rows = flattenFilingRows(kind, raw);
  const t = useTranslations("admin.hr.filings");
  const locale = useLocale();
  if (rows.length === 0) return null;
  const head = "py-1 pr-2 font-normal";
  const texts = FILING_TEXT_COLUMNS[kind] ?? [];
  const hidden = rows.some((r) => FLAG_COLUMNS.some((k) => r[k] === "hidden"));
  return (
    <div className="overflow-x-auto">
      <table className="w-full min-w-[40rem] text-xs" data-testid="filing-rows">
        <caption className="sr-only">{t("rows_caption")}</caption>
        <thead className="text-left text-ojo-cream/70">
          <tr>
            <th scope="col" className={head}>
              {t("person")}
            </th>
            <th scope="col" className={head}>
              {t("id_number")}
            </th>
            {texts.map((k) => (
              <th key={k} scope="col" className={head}>
                {t(`columns.${k}`)}
              </th>
            ))}
            {FILING_AMOUNTS[kind].map((k) => (
              <th key={k} scope="col" className={`${head} text-right`}>
                {t(`amounts.${k}`)}
              </th>
            ))}
            {certificateYear && (
              <th scope="col" className={head}>
                <span className="sr-only">{t("open_107")}</span>
              </th>
            )}
          </tr>
        </thead>
        <tbody>
          {rows.map((r) => (
            <tr key={r.employee_id} className="border-t border-ojo-line/40">
              <th scope="row" className="py-1 pr-2 text-left font-normal">
                {r.last_names}, {r.first_names}
              </th>
              <td className="py-1 pr-2 tabular-nums">{r.id_number}</td>
              {texts.map((k) => (
                <td key={k} className="py-1 pr-2">
                  {FLAG_COLUMNS.includes(k)
                    ? t(`flags.${String(r[k])}`)
                    : String(r[k] ?? "") || "—"}
                </td>
              ))}
              {FILING_AMOUNTS[kind].map((k) => (
                <td key={k} className="py-1 pr-2 text-right tabular-nums">
                  {COUNT_COLUMNS.includes(k)
                    ? Number(r[k] ?? 0)
                    : formatMoney(Number(r[k] ?? 0), locale)}
                </td>
              ))}
              {certificateYear && (
                <td className="py-1 pr-2 text-right">
                  <Link
                    href={`/admin/rrhh/declaraciones/107?empleado=${r.employee_id}&anio=${certificateYear}`}
                    aria-label={t("open_107_label", {
                      name: `${r.first_names} ${r.last_names}`,
                    })}
                    className="text-ojo-gold underline"
                  >
                    {t("open_107")}
                  </Link>
                </td>
              )}
            </tr>
          ))}
        </tbody>
      </table>
      {hidden && (
        <p className="pt-2 text-xs text-ojo-cream/70">{t("sensitive_hidden")}</p>
      )}
    </div>
  );
}
