import { redirect } from "next/navigation";
import { getTranslations } from "next-intl/server";
import { loadPayrollRun, loadPayslip } from "@/lib/payroll";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import PrintButton from "@/components/admin/PrintButton";
import RrhhTabGate from "@/components/admin/rrhh/RrhhTabGate";
import RrhhNotice from "@/components/admin/rrhh/RrhhNotice";
import PayslipSheet from "@/components/admin/rrhh/PayslipSheet";

export const dynamic = "force-dynamic";

/**
 * Los roles de pago para imprimir o guardar en PDF (G12): todos los de una
 * nómina (una hoja por persona) o uno solo con `rol`. Lo que no es el rol
 * se esconde al imprimir. Sin nómina ni rol, vuelve a la lista.
 */
export default async function ImprimirRolesPage({
  searchParams,
}: {
  searchParams: Promise<{ nomina?: string; rol?: string }>;
}) {
  const { nomina, rol } = await searchParams;
  if (!nomina && !rol) redirect("/admin/rrhh/nomina");
  return (
    <RrhhTabGate slug="nomina">
      <Roles runId={nomina ?? null} slipId={rol ?? null} />
    </RrhhTabGate>
  );
}

async function Roles({ runId, slipId }: { runId: string | null; slipId: string | null }) {
  const t = await getTranslations("admin.hr.payroll");
  if (slipId) {
    const one = await loadPayslip(slipId);
    if (!one.data)
      return one.error ? (
        <RrhhNotice error={one.error} message={one.message} />
      ) : (
        <LoadErrorAlert />
      );
    return (
      <div className="space-y-6">
        <PrintButton label={t("print")} />
        <PayslipSheet
          slip={one.data.slip}
          period={one.data.period}
          draft={one.data.status !== "closed"}
        />
      </div>
    );
  }
  const all = await loadPayrollRun(runId ?? "");
  if (!all.data)
    return all.error ? (
      <RrhhNotice error={all.error} message={all.message} />
    ) : (
      <LoadErrorAlert />
    );
  const { run, slips } = all.data;
  if (slips.length === 0)
    return <p className="text-sm text-ojo-cream/70">{t("slips_empty")}</p>;
  return (
    <div className="space-y-6">
      <PrintButton label={t("print")} />
      {slips.map((s) => (
        <PayslipSheet
          key={s.id}
          slip={s}
          period={run.period}
          draft={run.status !== "closed"}
        />
      ))}
    </div>
  );
}
