import { readRrhh } from "@/lib/rrhh";
import type { AssetDetailData, AssetListData, AssetsOverview } from "@/lib/assets-pure";
import type {
  AssetCountData,
  AssetPeriodLinesData,
  AssetReportsData,
} from "@/lib/assets-reports-pure";

/**
 * Activos fijos (G15a y G15b, docs/37): las lecturas del servidor. Cada una
 * es una RPC que devuelve {ok, …} o {ok:false, error, message}; la base pide
 * el permiso para todo el negocio y el módulo encendido.
 */

/** El resumen: ajustes, el mes que sigue, lo cerrado, los bienes por clase y los catálogos. */
export const loadAssetsOverview = () =>
  readRrhh<AssetsOverview>("asset_overview", undefined, "activos.resumen");

/** La lista de bienes con sus filtros. */
export const loadAssets = (p: {
  status?: string | null;
  branch_id?: string | null;
  category_id?: string | null;
  legal_entity_id?: string | null;
  q?: string | null;
}) => readRrhh<AssetListData>("asset_list", { p }, "activos.bienes");

/** Un bien con su calendario, su historia, sus documentos y su baja. */
export const loadAsset = (id: string) =>
  readRrhh<AssetDetailData>("asset_detail", { p: { id } }, "activos.bien");

/** Las líneas de un mes cerrado (qué bien aportó cuánto). */
export const loadAssetPeriodLines = (period: string) =>
  readRrhh<AssetPeriodLinesData>("asset_period_lines", { p: { period } }, "activos.mes");

/** Los reportes de un ejercicio. */
export const loadAssetReports = (fiscalYear: number, entityId: string | null) =>
  readRrhh<AssetReportsData>(
    "asset_reports",
    { p: { fiscal_year: fiscalYear, legal_entity_id: entityId } },
    "activos.reportes"
  );

/** La toma física abierta (o una por id) y las últimas. */
export const loadAssetCount = (id: string | null) =>
  readRrhh<AssetCountData>("asset_count_detail", { p: { id } }, "activos.toma");
