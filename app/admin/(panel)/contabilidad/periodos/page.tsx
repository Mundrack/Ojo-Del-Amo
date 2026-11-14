import { loadAccountingOverview } from "@/lib/accounting";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import AccountingTabGate from "@/components/admin/accounting/AccountingTabGate";
import AccountingNotice from "@/components/admin/accounting/AccountingNotice";
import CloseYearPanel from "@/components/admin/accounting/CloseYearPanel";
import PeriodsPanel from "@/components/admin/accounting/PeriodsPanel";

export const dynamic = "force-dynamic";

/**
 * Contabilidad → Periodos (G16a y G16b): la fecha de inicio de los libros,
 * el método de inventario, el plan validado, el cierre de cada mes y el del
 * ejercicio.
 */
export default async function PeriodosPage() {
  return (
    <AccountingTabGate slug="periodos">
      <Periodos />
    </AccountingTabGate>
  );
}

async function Periodos() {
  const read = await loadAccountingOverview();
  if (!read.data)
    return read.error ? (
      <AccountingNotice error={read.error} message={read.message} />
    ) : (
      <LoadErrorAlert />
    );
  return (
    <>
      {read.degraded && <LoadErrorAlert />}
      <PeriodsPanel data={read.data} />
      <CloseYearPanel data={read.data} />
    </>
  );
}
