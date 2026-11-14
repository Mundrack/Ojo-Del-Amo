import { loadAssetsOverview } from "@/lib/assets";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import AssetsTabGate from "@/components/admin/assets/AssetsTabGate";
import AssetsNotice from "@/components/admin/assets/AssetsNotice";
import AssetSettingsForm from "@/components/admin/assets/AssetSettingsForm";
import AssetCategoriesPanel from "@/components/admin/assets/AssetCategoriesPanel";

export const dynamic = "force-dynamic";

/**
 * Activos fijos → Ajustes (G15a): el primer mes que deprecia el sistema, la
 * tarifa del impuesto diferido, el umbral de capitalización y las
 * categorías (cada una con su clase fiscal, R30).
 */
export default async function AjustesPage() {
  return (
    <AssetsTabGate slug="ajustes">
      <Ajustes />
    </AssetsTabGate>
  );
}

async function Ajustes() {
  const read = await loadAssetsOverview();
  if (!read.data)
    return read.error ? (
      <AssetsNotice error={read.error} message={read.message} />
    ) : (
      <LoadErrorAlert />
    );
  return (
    <div className="space-y-6">
      {read.degraded && <LoadErrorAlert />}
      <AssetSettingsForm
        settings={read.data.settings}
        canManage={read.data.can_manage}
        today={read.data.today}
      />
      <AssetCategoriesPanel
        categories={read.data.categories}
        canManage={read.data.can_manage}
      />
    </div>
  );
}
