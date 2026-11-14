import { redirect } from "next/navigation";
import { getTranslations } from "next-intl/server";
import { loadTermination } from "@/lib/annual";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import PrintButton from "@/components/admin/PrintButton";
import RrhhTabGate from "@/components/admin/rrhh/RrhhTabGate";
import RrhhNotice from "@/components/admin/rrhh/RrhhNotice";
import SettlementSheet from "@/components/admin/rrhh/annual/SettlementSheet";

export const dynamic = "force-dynamic";

/**
 * La liquidación y el borrador del acta de finiquito para imprimir o
 * guardar en PDF (G13). Sin `salida`, vuelve a la lista. La copia firmada
 * y el comprobante se suben como documentos de la persona (G10).
 */
export default async function FiniquitoPage({
  searchParams,
}: {
  searchParams: Promise<{ salida?: string }>;
}) {
  const { salida } = await searchParams;
  if (!salida) redirect("/admin/rrhh/anual?vista=salidas");
  return (
    <RrhhTabGate slug="anual">
      <Finiquito id={salida} />
    </RrhhTabGate>
  );
}

async function Finiquito({ id }: { id: string }) {
  const [t, read] = await Promise.all([
    getTranslations("admin.hr.annual"),
    loadTermination(id),
  ]);
  if (!read.data)
    return read.error ? (
      <RrhhNotice error={read.error} message={read.message} />
    ) : (
      <LoadErrorAlert />
    );
  return (
    <div className="space-y-6">
      <PrintButton label={t("print")} />
      <SettlementSheet data={read.data} />
    </div>
  );
}
