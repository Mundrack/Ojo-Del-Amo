/**
 * Dirección del worker de MapLibre en el mismo origen. Lo copia
 * `scripts/copiar-maplibre.mjs` antes de `next dev` y de `next build`.
 */
const WORKER_URL = "/maplibre/maplibre-gl-worker.mjs";

/**
 * Carga MapLibre (bajo demanda, pesa) y le indica dónde está su worker.
 *
 * MapLibre 6 calcula esa dirección a partir de su propio archivo; una vez
 * empaquetada la web el cálculo sale vacío, el navegador intentaba cargar la
 * página como worker («Worker failed to load») y el mapa aparecía sin calles.
 * Todos los mapas (domicilio, pin del local y sectores) entran por aquí.
 */
export async function loadMapLibre(): Promise<typeof import("maplibre-gl")> {
  const maplibre = await import("maplibre-gl");
  maplibre.setWorkerUrl(WORKER_URL);
  return maplibre;
}
