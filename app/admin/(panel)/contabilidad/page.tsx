import { loadAccountingOverview } from "@/lib/accounting";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import AccountingTabGate from "@/components/admin/accounting/AccountingTabGate";
import AccountingNotice from "@/components/admin/accounting/AccountingNotice";
import AccountingSummary from "@/components/admin/accounting/AccountingSummary";

export const dynamic = "force-dynamic";

/**
 * Contabilidad → Resumen (G16a, docs/36): lo que falta para llevar los
 * libros, los borradores por aprobar y lo que está por clasificar.
 */
export default async function ContabilidadPage() {
  return (
    <AccountingTabGate slug="">
      <Resumen />
    </AccountingTabGate>
  );
}

async function Resumen() {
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
      <AccountingSummary data={read.data} />
    </>
  );
}
