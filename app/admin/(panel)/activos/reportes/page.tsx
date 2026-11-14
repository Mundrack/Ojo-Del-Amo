import { getTranslations } from "next-intl/server";
import { loadAssetReports, loadAssetsOverview } from "@/lib/assets";
import LoadErrorAlert from "@/components/admin/LoadErrorAlert";
import AssetsTabGate from "@/components/admin/assets/AssetsTabGate";
import AssetsNotice from "@/components/admin/assets/AssetsNotice";
import ReportsView from "@/components/admin/assets/ReportsView";
import { BUTTON, FIELD, LABEL } from "@/components/admin/accounting/ui";

export const dynamic = "force-dynamic";

const UUID = /^[0-9a-f-]{36}$/i;
const YEAR = /^\d{4}$/;
const MIN_YEAR = 2000;
const MAX_YEAR = 2100;

/**
 * Activos fijos → Reportes (G15b): el movimiento del año por clase, la
 * conciliación tributaria, las bajas, el cierre del ejercicio (impuesto
 * diferido) y la base para el 1,5 por mil.
 */
export default async function ReportesPage({
  searchParams,
}: {
  searchParams: Promise<{ anio?: string; ruc?: string }>;
}) {
  const search = await searchParams;
  return (
    <AssetsTabGate slug="reportes">
      <Reportes search={search} />
    </AssetsTabGate>
  );
}

async function Reportes({ search }: { search: { anio?: string; ruc?: string } }) {
  const t = await getTranslations("admin.assets.reports");
  const overview = await loadAssetsOverview();
  if (!overview.data)
    return overview.error ? (
      <AssetsNotice error={overview.error} message={overview.message} />
    ) : (
      <LoadErrorAlert />
    );
  const thisYear = Number(overview.data.today.slice(0, 4));
  const year =
    YEAR.test(search.anio ?? "") &&
    Number(search.anio) >= MIN_YEAR &&
    Number(search.anio) <= MAX_YEAR
      ? Number(search.anio)
      : thisYear;
  const entity = UUID.test(search.ruc ?? "") ? (search.ruc as string) : null;
  const report = await loadAssetReports(year, entity);
  return (
    <div className="space-y-6">
      {(overview.degraded || report.degraded) && <LoadErrorAlert />}
      <form
        className="flex flex-wrap items-end gap-3 print:hidden"
        data-testid="assets-reports-form"
      >
        <label className={LABEL}>
          {t("year")}
          <input
            type="number"
            name="anio"
            defaultValue={year}
            min={MIN_YEAR}
            max={MAX_YEAR}
            className={FIELD}
          />
        </label>
        {overview.data.entities.length > 1 && (
          <label className={LABEL}>
            {t("entity")}
            <select name="ruc" defaultValue={entity ?? ""} className={FIELD}>
              {overview.data.entities.map((e) => (
                <option key={e.id} value={e.id}>
                  {e.legal_name}
                </option>
              ))}
            </select>
          </label>
        )}
        <button type="submit" className={BUTTON}>
          {t("show")}
        </button>
      </form>
      {report.data ? (
        <ReportsView data={report.data} canClose={overview.data.can_close} />
      ) : (
        report.error && <AssetsNotice error={report.error} message={report.message} />
      )}
    </div>
  );
}
