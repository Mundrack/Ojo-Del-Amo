import { loadAssetsOverview } from "@/lib/assets";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import AssetsTabGate from "@/components/admin/assets/AssetsTabGate";
import AssetsNotice from "@/components/admin/assets/AssetsNotice";
import AssetsSummary from "@/components/admin/assets/AssetsSummary";

export const dynamic = "force-dynamic";

/**
 * Activos fijos → Resumen (G15a, docs/37): el mes que sigue por cerrar, lo
 * cerrado, los bienes por clase y lo que falta para empezar.
 */
export default async function ActivosPage() {
  return (
    <AssetsTabGate slug="">
      <Resumen />
    </AssetsTabGate>
  );
}

async function Resumen() {
  const read = await loadAssetsOverview();
  if (!read.data)
    return read.error ? (
      <AssetsNotice error={read.error} message={read.message} />
    ) : (
      <LoadErrorAlert />
    );
  return (
    <>
      {read.degraded && <LoadErrorAlert />}
      <AssetsSummary data={read.data} />
    </>
  );
}
