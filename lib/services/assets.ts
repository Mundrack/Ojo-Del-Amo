import type { Json } from "@/lib/database.types";
import { callRpc } from "@/lib/services/rpc";

/**
 * Activos fijos (G15a y G15b, docs/37): cada cambio es una RPC que valida en
 * la base el permiso para todo el negocio, el módulo y las reglas del
 * registro (lo congelado, los meses en orden, la baja con sus meses
 * cerrados). Los archivos van por `asset-documents.ts`.
 */

/** Crear o cambiar un bien. */
export const saveAsset = (p: Json) => callRpc("asset_save", { p });
/** Una categoría con su clase fiscal (R30). */
export const saveAssetCategory = (p: Json) => callRpc("asset_category_save", { p });
/** El primer mes del sistema, la tarifa del diferido y el umbral de capitalización. */
export const saveAssetSettings = (p: Json) => callRpc("asset_settings_save", { p });
/** Cerrar la depreciación del mes que sigue. */
export const closeDepreciationMonth = (period: string) =>
  callRpc("asset_close_month", { p: { period } });
/** Dar de baja un bien. */
export const disposeAsset = (p: Json) => callRpc("asset_dispose", { p });
/** El cierre del ejercicio (impuesto diferido). */
export const closeAssetYear = (fiscalYear: number) =>
  callRpc("asset_close_year", { p: { fiscal_year: fiscalYear } });
/** La toma física: empezar una (una a la vez). */
export const startAssetCount = (p: Json) => callRpc("asset_count_start", { p });
/** Marcar un bien visto en la toma abierta (por código o por id). */
export const scanAsset = (p: Json) => callRpc("asset_count_scan", { p });
/** Cerrar la toma: lo que no se vio queda como faltante. */
export const closeAssetCount = () => callRpc("asset_count_close", { p: {} });
