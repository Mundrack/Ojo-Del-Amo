import { redirect } from "next/navigation";
import { getTranslations } from "next-intl/server";
import { loadDataSheet } from "@/lib/compliance";
import PrintButton from "@/components/admin/PrintButton";
import RrhhTabGate from "@/components/admin/rrhh/RrhhTabGate";
import FilingsNotice from "@/components/admin/rrhh/filings/FilingsNotice";
import DataSheet from "@/components/admin/rrhh/filings/DataSheet";

export const dynamic = "force-dynamic";

/**
 * La hoja de datos de un aviso al IESS o al Ministerio (G14a) para
 * imprimir. Verla deja huella en la bitácora. Sin `obligacion`, vuelve al
 * calendario.
 */
export default async function HojaPage({
  searchParams,
}: {
  searchParams: Promise<{ obligacion?: string }>;
}) {
  const { obligacion } = await searchParams;
  if (!obligacion) redirect("/admin/rrhh/declaraciones?vista=calendario");
  return (
    <RrhhTabGate slug="declaraciones">
      <Hoja id={obligacion} />
    </RrhhTabGate>
  );
}

async function Hoja({ id }: { id: string }) {
  const [t, read] = await Promise.all([
    getTranslations("admin.hr.filings"),
    loadDataSheet(id),
  ]);
  if (!read.data) return <FilingsNotice error={read.error} message={read.message} />;
  return (
    <div className="space-y-6">
      <PrintButton label={t("print")} />
      <DataSheet sheet={read.data.sheet} />
    </div>
  );
}
