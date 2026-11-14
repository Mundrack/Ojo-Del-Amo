import { loadAssetPeriodLines, loadAssetsOverview } from "@/lib/assets";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import AssetsTabGate from "@/components/admin/assets/AssetsTabGate";
import AssetsNotice from "@/components/admin/assets/AssetsNotice";
import DepreciationPanel from "@/components/admin/assets/DepreciationPanel";

export const dynamic = "force-dynamic";

const MONTH = /^\d{4}-\d{2}$/;

/**
 * Activos fijos → Depreciación (G15a): los meses cerrados con sus totales,
 * el que sigue por cerrar y las líneas de un mes (`?mes=AAAA-MM`).
 */
export default async function DepreciacionPage({
  searchParams,
}: {
  searchParams: Promise<{ mes?: string }>;
}) {
  const search = await searchParams;
  return (
    <AssetsTabGate slug="depreciacion">
      <Depreciacion
        month={MONTH.test(search.mes ?? "") ? (search.mes as string) : null}
      />
    </AssetsTabGate>
  );
}

async function Depreciacion({ month }: { month: string | null }) {
  const [overview, lines] = await Promise.all([
    loadAssetsOverview(),
    month ? loadAssetPeriodLines(`${month}-01`) : Promise.resolve(null),
  ]);
  if (!overview.data)
    return overview.error ? (
      <AssetsNotice error={overview.error} message={overview.message} />
    ) : (
      <LoadErrorAlert />
    );
  return (
    <>
      {(overview.degraded || lines?.degraded) && <LoadErrorAlert />}
      <DepreciationPanel
        overview={overview.data}
        month={month}
        lines={lines?.data ?? null}
      />
    </>
  );
}
