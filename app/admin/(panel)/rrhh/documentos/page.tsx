import { getTranslations } from "next-intl/server";
import { loadEmployeeDocuments, loadEmployeesOverview } from "@/lib/rrhh";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import RrhhTabGate from "@/components/admin/rrhh/RrhhTabGate";
import RrhhNotice from "@/components/admin/rrhh/RrhhNotice";
import EmployeePicker from "@/components/admin/rrhh/EmployeePicker";
import DocumentUploadForm from "@/components/admin/rrhh/DocumentUploadForm";
import DocumentsList from "@/components/admin/rrhh/DocumentsList";

export const dynamic = "force-dynamic";

/**
 * RRHH → Documentos (G10): contratos, certificados y demás papeles de cada
 * persona. El archivo vive en un bucket privado sin acceso por la API; se
 * abre por 60 segundos, con motivo y huella. Los de salud, solo con
 * hr.sensitive.
 */
export default async function DocumentosPage({
  searchParams,
}: {
  searchParams: Promise<{ empleado?: string }>;
}) {
  const { empleado } = await searchParams;
  return (
    <RrhhTabGate slug="documentos">
      <Documentos employeeId={empleado ?? null} />
    </RrhhTabGate>
  );
}

async function Documentos({ employeeId }: { employeeId: string | null }) {
  const [t, staff, docs] = await Promise.all([
    getTranslations("admin.hr.documents"),
    loadEmployeesOverview(),
    employeeId ? loadEmployeeDocuments(employeeId) : null,
  ]);
  if (!staff.data)
    return staff.error ? <RrhhNotice error={staff.error} /> : <LoadErrorAlert />;
  return (
    <div className="space-y-6" data-testid="documents-page">
      {(staff.degraded || docs?.degraded) && <LoadErrorAlert />}
      <p className="text-sm text-ojo-cream/70">{t("intro")}</p>
      <EmployeePicker
        employees={staff.data.employees}
        selected={employeeId}
        basePath="/admin/rrhh/documentos"
      />
      {docs?.error && <RrhhNotice error={docs.error} />}
      {employeeId && docs?.data && (
        <>
          <DocumentUploadForm employeeId={employeeId} types={docs.data.types} />
          <DocumentsList data={docs.data} />
        </>
      )}
    </div>
  );
}
