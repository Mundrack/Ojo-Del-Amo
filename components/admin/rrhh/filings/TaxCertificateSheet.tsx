import { useLocale, useTranslations } from "next-intl";
import { formatMoney } from "@/lib/utils";
import { RDEP_LINES, type TaxCertificate } from "@/lib/tax-filings-pure";

/**
 * El formulario 107 de una persona (G14b): las mismas casillas del anexo
 * RDEP aprobado, congeladas al calcularlo, para imprimir o guardar en PDF.
 * Lo entrega el empleador en enero; cada persona ve el suyo en Mi ficha.
 */
export default function TaxCertificateSheet({ cert }: { cert: TaxCertificate }) {
  const t = useTranslations("admin.hr.filings.certificate");
  const locale = useLocale();
  const r = cert.row;
  return (
    <article
      className="card-elevated rounded-3xl p-6 md:p-8 text-sm text-ojo-cream/85 break-after-page print:rounded-none print:text-black print:p-0"
      data-testid="tax-certificate"
    >
      <header className="flex flex-wrap justify-between gap-4 border-b border-ojo-line pb-4 print:border-black/30">
        <div>
          <p className="font-display text-2xl text-ojo-cream print:text-black">
            {cert.legal_name}
          </p>
          <p className="text-xs">{t("ruc", { ruc: cert.ruc })}</p>
        </div>
        <div className="text-right">
          <h2 className="font-display text-xl text-ojo-cream print:text-black">
            {t("title")}
          </h2>
          <p>{t("year", { year: cert.year })}</p>
          {cert.filing_status === "approved" && (
            <p className="text-xs text-ojo-ember">{t("not_filed_yet")}</p>
          )}
        </div>
      </header>
      <dl className="grid grid-cols-2 md:grid-cols-4 gap-3 py-4 text-xs">
        <div>
          <dt className="opacity-80">{t("person")}</dt>
          <dd>
            {r.firstNames} {r.lastNames}
          </dd>
        </div>
        <div>
          <dt className="opacity-80">{t("id_number")}</dt>
          <dd>{r.id}</dd>
        </div>
        <div>
          <dt className="opacity-80">{t("establishment")}</dt>
          <dd>{r.establishment}</dd>
        </div>
        <div>
          <dt className="opacity-80">{t("version")}</dt>
          <dd>{cert.version}</dd>
        </div>
      </dl>
      <table className="w-full text-xs">
        <tbody>
          {RDEP_LINES.map((k) => (
            <tr key={k} className="border-t border-ojo-line/40 print:border-black/20">
              <th scope="row" className="py-1 text-left font-normal">
                {t(`lines.${k}`)}
              </th>
              <td className="py-1 text-right tabular-nums">
                {formatMoney(Number(r.amounts[k] ?? 0), locale)}
              </td>
            </tr>
          ))}
        </tbody>
      </table>
      <p className="pt-4 text-xs opacity-80">{t("note")}</p>
      <div className="grid grid-cols-2 gap-8 pt-12 text-xs">
        <p className="border-t border-ojo-line pt-2 text-center print:border-black/40">
          {t("sign_employer")}
        </p>
        <p className="border-t border-ojo-line pt-2 text-center print:border-black/40">
          {t("sign_employee")}
        </p>
      </div>
    </article>
  );
}
