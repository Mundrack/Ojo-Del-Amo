import { loadAssets, loadAssetsOverview } from "@/lib/assets";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import AssetsTabGate from "@/components/admin/assets/AssetsTabGate";
import AssetsNotice from "@/components/admin/assets/AssetsNotice";
import AssetsFilters from "@/components/admin/assets/AssetsFilters";
import AssetsList from "@/components/admin/assets/AssetsList";
import AssetForm from "@/components/admin/assets/AssetForm";

export const dynamic = "force-dynamic";

type Search = {
  estado?: string;
  sucursal?: string;
  categoria?: string;
  q?: string;
  nuevo?: string;
};

const UUID = /^[0-9a-f-]{36}$/i;

/**
 * Activos fijos → Bienes (G15a): la lista con sus filtros y el formulario
 * de un bien nuevo (`?nuevo=1`). Cada bien se abre en su propia página.
 */
export default async function BienesPage({
  searchParams,
}: {
  searchParams: Promise<Search>;
}) {
  const search = await searchParams;
  return (
    <AssetsTabGate slug="bienes">
      <Bienes search={search} />
    </AssetsTabGate>
  );
}

async function Bienes({ search }: { search: Search }) {
  const status = ["active", "disposed", "all"].includes(search.estado ?? "")
    ? (search.estado as string)
    : "active";
  const branch = UUID.test(search.sucursal ?? "") ? (search.sucursal as string) : null;
  const category = UUID.test(search.categoria ?? "")
    ? (search.categoria as string)
    : null;
  const q = (search.q ?? "").slice(0, 80) || null;
  const [overview, list] = await Promise.all([
    loadAssetsOverview(),
    loadAssets({ status, branch_id: branch, category_id: category, q }),
  ]);
  if (!overview.data)
    return overview.error ? (
      <AssetsNotice error={overview.error} message={overview.message} />
    ) : (
      <LoadErrorAlert />
    );
  const creating = search.nuevo === "1" && overview.data.can_manage;
  const parents = (list.data?.assets ?? []).filter(
    (a) => a.status === "active" && !a.parent_asset_id
  );
  return (
    <div className="space-y-6">
      {(overview.degraded || list.degraded) && <LoadErrorAlert />}
      {creating && <AssetForm overview={overview.data} parents={parents} />}
      <AssetsFilters
        overview={overview.data}
        status={status}
        branch={branch}
        category={category}
        q={q}
      />
      {list.data ? (
        <AssetsList data={list.data} canManage={overview.data.can_manage} />
      ) : (
        list.error && <AssetsNotice error={list.error} message={list.message} />
      )}
    </div>
  );
}
