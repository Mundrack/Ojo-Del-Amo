import Link from "next/link";
import { useTranslations } from "next-intl";

/**
 * Mi ficha (G14b): mis formularios 107, uno por año con el anexo RDEP
 * aprobado por contabilidad.
 */
export default function MyTaxCertificates({ years }: { years: number[] }) {
  const t = useTranslations("admin.hr.filings.certificate");
  if (years.length === 0) return null;
  return (
    <section
      className="card-elevated rounded-3xl p-5 md:p-6 space-y-3"
      data-testid="my-tax-certificates"
    >
      <h2 className="font-display text-xl text-ojo-cream">{t("mine")}</h2>
      <ul className="divide-y divide-ojo-line/60 text-sm">
        {years.map((y) => (
          <li key={y}>
            <Link
              href={`/admin/mi-ficha/107?anio=${y}`}
              className="flex justify-between gap-3 py-2 text-ojo-cream/85 hover:text-ojo-gold"
            >
              <span>{t("year", { year: y })}</span>
              <span>{t("open")}</span>
            </Link>
          </li>
        ))}
      </ul>
    </section>
  );
}
