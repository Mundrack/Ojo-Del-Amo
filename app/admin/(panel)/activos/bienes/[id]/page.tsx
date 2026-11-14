import { loadAsset, loadAssets, loadAssetsOverview } from "@/lib/assets";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import AssetsTabGate from "@/components/admin/assets/AssetsTabGate";
import AssetsNotice from "@/components/admin/assets/AssetsNotice";
import AssetDetailView from "@/components/admin/assets/AssetDetailView";
import AssetForm from "@/components/admin/assets/AssetForm";

export const dynamic = "force-dynamic";

const UUID = /^[0-9a-f-]{36}$/i;

/**
 * Activos fijos → un bien (G15a y G15b): su ficha, su calendario, su
 * historia, sus documentos y su baja; `?editar=1` abre el formulario.
 */
export default async function BienPage({
  params,
  searchParams,
}: {
  params: Promise<{ id: string }>;
  searchParams: Promise<{ editar?: string }>;
}) {
  const { id } = await params;
  const search = await searchParams;
  return (
    <AssetsTabGate slug="bienes">
      <Bien id={id} editing={search.editar === "1"} />
    </AssetsTabGate>
  );
}

async function Bien({ id, editing }: { id: string; editing: boolean }) {
  if (!UUID.test(id)) return <AssetsNotice error="not_found" />;
  const [overview, detail] = await Promise.all([loadAssetsOverview(), loadAsset(id)]);
  if (!overview.data || !detail.data) {
    const error = overview.error ?? detail.error;
    return error ? (
      <AssetsNotice error={error} message={overview.message ?? detail.message} />
    ) : (
      <LoadErrorAlert />
    );
  }
  if (editing && overview.data.can_manage && detail.data.editable) {
    const list = await loadAssets({ status: "active" });
    const parents = (list.data?.assets ?? []).filter(
      (a) => !a.parent_asset_id && a.id !== id
    );
    return (
      <AssetForm
        overview={overview.data}
        parents={parents}
        asset={detail.data.asset}
        frozen={detail.data.frozen}
      />
    );
  }
  return (
    <>
      {(overview.degraded || detail.degraded) && <LoadErrorAlert />}
      <AssetDetailView data={detail.data} overview={overview.data} />
    </>
  );
}
