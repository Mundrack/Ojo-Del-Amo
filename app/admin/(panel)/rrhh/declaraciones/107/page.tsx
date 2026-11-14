import { redirect } from "next/navigation";
import { getTranslations } from "next-intl/server";
import { loadTaxCertificate } from "@/lib/compliance";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import PrintButton from "@/components/admin/PrintButton";
import RrhhNotice from "@/components/admin/rrhh/RrhhNotice";
import RrhhTabGate from "@/components/admin/rrhh/RrhhTabGate";
import TaxCertificateSheet from "@/components/admin/rrhh/filings/TaxCertificateSheet";

export const dynamic = "force-dynamic";

/**
 * El formulario 107 de una persona (G14b) para entregarlo en enero: RRHH o
 * contabilidad, de un anexo RDEP aprobado. Leerlo queda en la bitácora.
 */
export default async function Formulario107Page({
  searchParams,
}: {
  searchParams: Promise<{ empleado?: string; anio?: string }>;
}) {
  const { empleado, anio } = await searchParams;
  const year = Number(anio);
  if (!empleado || !Number.isInteger(year))
    redirect("/admin/rrhh/declaraciones?vista=rdep");
  return (
    <RrhhTabGate slug="declaraciones">
      <Certificate employee={empleado} year={year} />
    </RrhhTabGate>
  );
}

async function Certificate({ employee, year }: { employee: string; year: number }) {
  const t = await getTranslations("admin.hr.filings.certificate");
  const read = await loadTaxCertificate(employee, year);
  if (!read.data)
    return read.error ? (
      <RrhhNotice error={read.error} message={read.message} />
    ) : (
      <LoadErrorAlert />
    );
  return (
    <div className="space-y-6">
      <h1 className="sr-only">{t("title")}</h1>
      <PrintButton label={t("print")} />
      {read.data.certificates.map((c) => (
        <TaxCertificateSheet key={c.filing_id} cert={c} />
      ))}
    </div>
  );
}
