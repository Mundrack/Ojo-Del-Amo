import { getTranslations } from "next-intl/server";
import { loadMyClockStatus, loadMyEmployeeRecord } from "@/lib/rrhh";
import { loadMyPayslips } from "@/lib/payroll";
import { loadMyVacationBalance } from "@/lib/annual";
import { loadMyTaxCertificates } from "@/lib/compliance";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import ClockButton from "@/components/admin/rrhh/ClockButton";
import MyPayslips from "@/components/admin/rrhh/MyPayslips";
import MyRecordPanel from "@/components/admin/rrhh/MyRecordPanel";
import MyVacationCard from "@/components/admin/rrhh/annual/MyVacationCard";
import MyTaxCertificates from "@/components/admin/rrhh/MyTaxCertificates";

export const dynamic = "force-dynamic";

/**
 * Mi ficha (G09): cualquier persona del panel ve lo que RRHH tiene de ella.
 * No es una sección con permiso: la base solo devuelve lo propio
 * (my_employee_record), y quien no tiene ficha ve un aviso. Con el módulo
 * encendido y una ficha activa, aquí también se marca entrada y salida (G11)
 * y se ven los roles de pago (G12), el saldo de vacaciones (G13) y los
 * formularios 107 (G14b).
 */
export default async function MiFichaPage() {
  const [t, read, clock, payslips, vacations, certificates] = await Promise.all([
    getTranslations("admin.hr.mine"),
    loadMyEmployeeRecord(),
    loadMyClockStatus(),
    loadMyPayslips(),
    loadMyVacationBalance(),
    loadMyTaxCertificates(),
  ]);
  return (
    <div className="space-y-6">
      <header className="print:hidden">
        <h1 className="font-display text-4xl md:text-5xl text-ojo-cream">{t("title")}</h1>
        <p className="mt-2 text-ojo-cream/70">{t("subtitle")}</p>
      </header>
      {(read.degraded || payslips.degraded || vacations.degraded) && <LoadErrorAlert />}
      {clock?.enabled && <ClockButton status={clock} />}
      <MyPayslips payslips={payslips.data?.payslips ?? []} />
      {vacations.data?.balance && <MyVacationCard balance={vacations.data.balance} />}
      <MyTaxCertificates years={certificates.data?.years ?? []} />
      {read.data && (
        <MyRecordPanel
          record={{
            employee:
              (read.data.employee as Record<string, string | null> | null) ?? null,
            payroll: (read.data.payroll as Record<string, unknown> | null) ?? null,
            requests: (read.data.requests as never) ?? [],
          }}
        />
      )}
    </div>
  );
}
