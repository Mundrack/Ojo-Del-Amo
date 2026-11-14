import { getLocale, getTranslations } from "next-intl/server";
import { fetchPnl } from "@/lib/finance-advanced";
import {
  defaultMonthRange,
  PNL_LINES,
  pnlCsv,
  type PnlLine,
  wholeMonthRange,
} from "@/lib/finance-advanced-pure";
import { parseDateRange } from "@/lib/validation";
import { formatDateKey, toEcuadorDateKey } from "@/lib/utils";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import RangeForm from "@/components/admin/finance/advanced/RangeForm";
import CsvButton from "@/components/admin/CsvButton";
import PnlTable from "@/components/admin/finance/advanced/PnlTable";

export const dynamic = "force-dynamic";

/** Trece meses como mucho (la RPC lo vuelve a exigir). */
const MAX_DAYS = 400;

/**
 * Finanzas → Resultados (H36): el estado de resultados de gestión por mes
 * (`finance_pnl`), con el rango en la dirección y la descarga CSV. D119: por
 * meses completos; si el rango pedido empieza o termina dentro de un mes, se
 * lleva a los meses completos y se avisa.
 */
export default async function ResultadosPage({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const params = await searchParams;
  const one = (k: string) =>
    typeof params[k] === "string" ? (params[k] as string) : null;
  const today = toEcuadorDateKey(new Date());
  const range = wholeMonthRange(
    parseDateRange(one("desde"), one("hasta"), MAX_DAYS) ?? defaultMonthRange(today)
  );
  const [t, tAdv, locale, pnl] = await Promise.all([
    getTranslations("admin.finance.pnl"),
    getTranslations("admin.finance.advanced"),
    getLocale(),
    fetchPnl(range.from, range.to),
  ]);
  const months = pnl.data ?? [];
  const labels = Object.fromEntries(PNL_LINES.map((l) => [l, t(`lines.${l}`)])) as Record<
    PnlLine,
    string
  >;
  return (
    <div className="space-y-6" data-testid="pnl-page">
      <div>
        <h2 className="font-display text-2xl text-ojo-cream">{t("title")}</h2>
        <p className="mt-1 text-sm text-ojo-cream/70 max-w-3xl">{t("hint")}</p>
      </div>
      <RangeForm from={range.from} to={range.to}>
        <CsvButton
          csv={months.length ? pnlCsv(months, labels, t("line")) : ""}
          filename={`resultados-${range.from}-${range.to}.csv`}
        />
      </RangeForm>
      {range.adjusted && (
        <p className="text-xs text-ojo-cream/65" data-testid="whole-months">
          {tAdv("whole_months", {
            from: formatDateKey(range.from, locale),
            to: formatDateKey(range.to, locale),
          })}
        </p>
      )}
      {pnl.degraded && <LoadErrorAlert />}
      {pnl.message && <p className="text-sm text-ojo-ember">{pnl.message}</p>}
      <PnlTable months={months} />
    </div>
  );
}
