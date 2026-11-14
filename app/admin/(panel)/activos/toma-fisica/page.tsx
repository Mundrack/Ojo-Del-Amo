import { loadAssetCount, loadAssets, loadAssetsOverview } from "@/lib/assets";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import AssetsTabGate from "@/components/admin/assets/AssetsTabGate";
import AssetsNotice from "@/components/admin/assets/AssetsNotice";
import AssetCountPanel from "@/components/admin/assets/AssetCountPanel";
import AssetLabels from "@/components/admin/assets/AssetLabels";

export const dynamic = "force-dynamic";

const UUID = /^[0-9a-f-]{36}$/i;
const CODE = /^AF-\d{4}$/i;

type Search = { codigo?: string; etiquetas?: string };

/**
 * Activos fijos → Toma física (G15b): la toma anual (empezar, marcar lo
 * visto, cerrar) y las etiquetas con código QR (`?etiquetas=all` o un id).
 * El QR de una etiqueta abre `?codigo=AF-0001` y marca el bien visto.
 */
export default async function TomaFisicaPage({
  searchParams,
}: {
  searchParams: Promise<Search>;
}) {
  const search = await searchParams;
  return (
    <AssetsTabGate slug="toma-fisica">
      <TomaFisica search={search} />
    </AssetsTabGate>
  );
}

async function TomaFisica({ search }: { search: Search }) {
  const overview = await loadAssetsOverview();
  if (!overview.data)
    return overview.error ? (
      <AssetsNotice error={overview.error} message={overview.message} />
    ) : (
      <LoadErrorAlert />
    );
  const labels =
    search.etiquetas === "all"
      ? "all"
      : UUID.test(search.etiquetas ?? "")
        ? search.etiquetas
        : null;
  if (labels) {
    const list = await loadAssets({ status: "active" });
    const assets = (list.data?.assets ?? []).filter(
      (a) => labels === "all" || a.id === labels
    );
    return (
      <>
        {list.degraded && <LoadErrorAlert />}
        <AssetLabels
          assets={assets.map((a) => ({
            id: a.id,
            code: a.code,
            name: a.name,
            branch: a.branch,
          }))}
        />
      </>
    );
  }
  const count = await loadAssetCount(null);
  if (!count.data)
    return count.error ? (
      <AssetsNotice error={count.error} message={count.message} />
    ) : (
      <LoadErrorAlert />
    );
  return (
    <>
      {(overview.degraded || count.degraded) && <LoadErrorAlert />}
      <AssetCountPanel
        data={count.data}
        branches={overview.data.branches}
        today={overview.data.today}
        autoCode={
          CODE.test(search.codigo ?? "") ? (search.codigo as string).toUpperCase() : null
        }
      />
    </>
  );
}
