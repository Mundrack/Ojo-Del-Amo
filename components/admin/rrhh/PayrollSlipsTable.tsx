"use client";

import Link from "next/link";
import { Fragment, useState } from "react";
import { useLocale, useTranslations } from "next-intl";
import { ChevronDown, Printer } from "lucide-react";
import { cn, formatMoney, formatNumber } from "@/lib/utils";
import type { PayrollRunDetail } from "@/lib/payroll-pure";
import { PAYROLL_TABLE_TOTALS, slipTotals } from "@/lib/payroll-view-pure";

const SIDES = ["income", "deduction", "employer"] as const;
/** Las columnas antes del dinero: la persona y sus días. */
const INFO_COLUMNS = ["person", "days"] as const;

/**
 * Los roles de la nómina (G12): por persona, lo ganado (la base del IESS),
 * el total de ingresos (con los décimos y los fondos del rol: F-299), los
 * descuentos, el neto y el costo; al abrir una fila, cada rubro con la
 * fórmula con la que lo calculó la base. Las cifras son las del rol impreso y
 * del rol general (D99).
 */
export default function PayrollSlipsTable({ data }: { data: PayrollRunDetail }) {
  const t = useTranslations("admin.hr.payroll");
  const locale = useLocale();
  const [open, setOpen] = useState<string | null>(null);
  const money = (n: number) => formatMoney(Number(n), locale);

  if (data.slips.length === 0)
    return <p className="text-sm text-ojo-cream/70">{t("slips_empty")}</p>;
  const totals = slipTotals(data.slips);
  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 overflow-x-auto"
      data-testid="payroll-slips"
    >
      <table className="w-full text-sm">
        <thead className="text-xs text-ojo-cream/70 text-left">
          <tr>
            <th className="py-2 pr-3 font-normal">{t("person")}</th>
            <th className="py-2 pr-3 font-normal text-right">{t("days")}</th>
            <th className="py-2 pr-3 font-normal text-right">{t("gross")}</th>
            <th className="py-2 pr-3 font-normal text-right">{t("income_total")}</th>
            <th className="py-2 pr-3 font-normal text-right">{t("deductions")}</th>
            <th className="py-2 pr-3 font-normal text-right">{t("net")}</th>
            <th className="py-2 font-normal text-right">{t("cost")}</th>
          </tr>
        </thead>
        <tbody className="divide-y divide-ojo-line/60">
          {data.slips.map((s) => (
            <Fragment key={s.id}>
              <tr className="tabular-nums" data-slip={s.employee_id}>
                <td className="py-2 pr-3">
                  <button
                    type="button"
                    onClick={() => setOpen(open === s.id ? null : s.id)}
                    aria-expanded={open === s.id}
                    className="inline-flex items-center gap-1 text-left text-ojo-cream/85"
                  >
                    <ChevronDown
                      className={cn(
                        "w-4 h-4 transition-transform",
                        open === s.id && "rotate-180"
                      )}
                    />
                    {s.snapshot.first_names} {s.snapshot.last_names}
                  </button>
                </td>
                <td className="py-2 pr-3 text-right">
                  {formatNumber(Number(s.paid_days), locale)}
                </td>
                <td className="py-2 pr-3 text-right">{money(s.gross)}</td>
                <td className="py-2 pr-3 text-right">{money(s.income_total)}</td>
                <td className="py-2 pr-3 text-right">{money(s.deduction_total)}</td>
                <td className="py-2 pr-3 text-right text-ojo-cream">{money(s.net)}</td>
                <td className="py-2 text-right">{money(s.employer_cost)}</td>
              </tr>
              {open === s.id && (
                <tr>
                  <td
                    colSpan={INFO_COLUMNS.length + PAYROLL_TABLE_TOTALS.length}
                    className="pb-4"
                  >
                    <div className="grid gap-4 md:grid-cols-3 text-xs">
                      {SIDES.map((side) => (
                        <div key={side}>
                          <p className="mb-1 text-ojo-cream/70">{t(`sides.${side}`)}</p>
                          <ul className="space-y-1">
                            {s.lines
                              .filter((l) => l.side === side)
                              .map((l) => (
                                <li
                                  key={l.concept}
                                  className="flex justify-between gap-2"
                                >
                                  <span>
                                    {t(`concepts.${l.concept}`)}
                                    <span className="block text-ojo-cream/70">
                                      {l.formula}
                                    </span>
                                  </span>
                                  <span className="tabular-nums">{money(l.amount)}</span>
                                </li>
                              ))}
                          </ul>
                        </div>
                      ))}
                    </div>
                    <Link
                      href={`/admin/rrhh/nomina/imprimir?nomina=${s.run_id}&rol=${s.id}`}
                      className="mt-3 inline-flex items-center gap-1 text-xs text-ojo-gold"
                    >
                      <Printer className="w-3.5 h-3.5" /> {t("print_one")}
                    </Link>
                  </td>
                </tr>
              )}
            </Fragment>
          ))}
        </tbody>
        <tfoot className="text-ojo-cream tabular-nums">
          <tr className="border-t border-ojo-line">
            <td className="py-2 pr-3">{t("totals")}</td>
            <td />
            {PAYROLL_TABLE_TOTALS.map((k) => (
              <td
                key={k}
                className={cn(
                  "py-2 text-right",
                  k !== PAYROLL_TABLE_TOTALS.at(-1) && "pr-3"
                )}
              >
                {money(totals[k])}
              </td>
            ))}
          </tr>
        </tfoot>
      </table>
    </section>
  );
}
