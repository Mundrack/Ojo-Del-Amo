import Link from "next/link";
import { redirect } from "next/navigation";
import { getTranslations } from "next-intl/server";
import { loadTaxCertificate } from "@/lib/compliance";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import PrintButton from "@/components/admin/PrintButton";
import RrhhNotice from "@/components/admin/rrhh/RrhhNotice";
import TaxCertificateSheet from "@/components/admin/rrhh/filings/TaxCertificateSheet";

export const dynamic = "force-dynamic";

/**
 * Mi formulario 107 (G14b): la persona ve e imprime el suyo, de un anexo
 * RDEP aprobado. La base decide (tax_certificate); aquí no se filtra nada.
 */
export default async function Mi107Page({
  searchParams,
}: {
  searchParams: Promise<{ anio?: string }>;
}) {
  const { anio } = await searchParams;
  const year = Number(anio);
  if (!Number.isInteger(year)) redirect("/admin/mi-ficha");
  const t = await getTranslations("admin.hr.filings.certificate");
  const read = await loadTaxCertificate(null, year);
  // D110 (hallazgo 61): la página dice dónde está y cómo volver, también
  // cuando la base no la puede mostrar (sin ficha, sin anexo aprobado).
  const back = (
    <Link
      href="/admin/mi-ficha"
      className="text-sm text-ojo-gold hover:underline print:hidden"
    >
      {t("back")}
    </Link>
  );
  if (!read.data)
    return (
      <div className="space-y-4">
        {back}
        <h1 className="font-display text-2xl text-ojo-cream">{t("mine")}</h1>
        {read.error ? (
          <RrhhNotice error={read.error} message={read.message} />
        ) : (
          <LoadErrorAlert />
        )}
      </div>
    );
  return (
    <div className="space-y-6">
      {back}
      <h1 className="sr-only">{t("title")}</h1>
      <PrintButton label={t("print")} />
      {read.data.certificates.map((c) => (
        <TaxCertificateSheet key={c.filing_id} cert={c} />
      ))}
    </div>
  );
}
