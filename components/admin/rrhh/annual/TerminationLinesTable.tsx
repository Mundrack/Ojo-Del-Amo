import { useLocale, useTranslations } from "next-intl";
import { formatMoney } from "@/lib/utils";
import { lineGroup, type TerminationLine } from "@/lib/annual-pure";
import TableScroll from "@/components/admin/TableScroll";

const GROUPS = ["proportional", "vacations", "indemnities", "manual"] as const;

/**
 * Los rubros de una liquidación (G13) agrupados como en el acta: décimos
 * proporcionales, vacaciones, indemnizaciones y lo agregado a mano, cada
 * uno con la fórmula con la que lo calculó la base, y los totales.
 */
export default function TerminationLinesTable({
  lines,
  incomeTotal,
  deductionTotal,
  net,
  printable = false,
}: {
  lines: TerminationLine[];
  incomeTotal: number;
  deductionTotal: number;
  net: number;
  /** En el acta impresa no se muestra la fórmula. */
  printable?: boolean;
}) {
  const t = useTranslations("admin.hr.annual");
  const locale = useLocale();
  const money = (n: number) => formatMoney(Number(n), locale);
  return (
    <div className="space-y-4 text-sm" data-testid="termination-lines">
      {GROUPS.map((g) => {
        const rows = lines.filter((l) => lineGroup(l) === g);
        if (rows.length === 0) return null;
        return (
          <TableScroll key={g} label={t(`groups.${g}`)}>
            <table className="w-full">
              <caption className="pb-1 text-left text-xs text-ojo-cream/70 print:text-black/70">
                {t(`groups.${g}`)}
              </caption>
              <tbody>
                {rows.map((l, i) => (
                  <tr
                    key={l.id ?? `${l.concept}-${i}`}
                    className="border-b border-ojo-line/40 print:border-black/15"
                  >
                    <td className="py-1 pr-2">
                      {t(`concepts.${l.concept}`)}
                      {l.side === "deduction" && ` (${t("deduction")})`}
                      {!printable && (
                        <span className="block text-xs text-ojo-cream/70">
                          {l.note ? `${l.formula} · ${l.note}` : l.formula}
                        </span>
                      )}
                    </td>
                    <td className="py-1 text-right tabular-nums">
                      {l.side === "deduction" ? `− ${money(l.amount)}` : money(l.amount)}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </TableScroll>
        );
      })}
      <dl className="grid grid-cols-3 gap-3 border-t border-ojo-line pt-3 text-xs print:border-black/30">
        <div>
          <dt className="text-ojo-cream/70 print:text-black/70">{t("income_total")}</dt>
          <dd className="tabular-nums">{money(incomeTotal)}</dd>
        </div>
        <div>
          <dt className="text-ojo-cream/70 print:text-black/70">
            {t("deduction_total")}
          </dt>
          <dd className="tabular-nums">{money(deductionTotal)}</dd>
        </div>
        <div>
          <dt className="text-ojo-cream/70 print:text-black/70">{t("net")}</dt>
          <dd
            className="font-display text-lg text-ojo-cream tabular-nums print:text-black"
            data-testid="termination-net"
          >
            {money(net)}
          </dd>
        </div>
      </dl>
    </div>
  );
}
