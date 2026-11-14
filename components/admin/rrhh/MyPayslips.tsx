import Link from "next/link";
import { useLocale, useTranslations } from "next-intl";
import { formatMoney } from "@/lib/utils";
import { formatPeriod, type MyPayslip } from "@/lib/payroll-pure";

/** Mi ficha (G12): mis roles de pago de nóminas cerradas, para verlos e imprimirlos. */
export default function MyPayslips({ payslips }: { payslips: MyPayslip[] }) {
  const t = useTranslations("admin.hr.payroll");
  const locale = useLocale();
  if (payslips.length === 0) return null;
  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-3"
      data-testid="my-payslips"
    >
      <h2 className="font-display text-xl text-ojo-cream">{t("my_payslips")}</h2>
      <ul className="divide-y divide-ojo-line/60 text-sm">
        {payslips.map((p) => (
          <li key={p.id}>
            <Link
              href={`/admin/mi-ficha/rol?id=${p.id}`}
              className="flex justify-between gap-3 py-2 text-ojo-cream/85 hover:text-ojo-gold"
            >
              <span>{formatPeriod(p.period, locale)}</span>
              <span className="tabular-nums">
                {t("net")} {formatMoney(Number(p.net), locale)}
              </span>
            </Link>
          </li>
        ))}
      </ul>
    </section>
  );
}
