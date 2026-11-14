import type { DeliveryLocation } from "@/lib/order-flow-pure";

/**
 * Reglas puras del mapa de entregas (H15b): dónde arranca, cómo se arma la
 * ubicación desde el GPS o el pin y qué estilo de mapa se usa. Sin React ni
 * MapLibre, para probarlas.
 */
/** Estilo de OpenFreeMap (DR17): sin clave ni costo; mismo origen que la CSP. */
export const MAP_STYLE_URL = "https://tiles.openfreemap.org/styles/liberty";
/** Centro de Quito (La Mariscal) mientras no haya pin. */
export const QUITO_CENTER: [number, number] = [-78.4678, -0.1807];
export const START_ZOOM = 12;
export const PIN_ZOOM = 16;
/** Se espera este tiempo tras mover el pin antes de preguntar la zona. */
export const ZONE_DEBOUNCE_MS = 500;
/** Límites de la precisión que acepta la base (0–10000 m). */
const MAX_ACCURACY_M = 10000;
const COORD_DECIMALS = 6;

function roundTo(value: number, decimals: number): number {
  const f = 10 ** decimals;
  return Math.round(value * f) / f;
}

/** Ubicación a partir del GPS del navegador (la base redondea a 4 decimales). */
export function locationFromGps(coords: {
  latitude: number;
  longitude: number;
  accuracy?: number;
}): DeliveryLocation {
  const location: DeliveryLocation = {
    lat: roundTo(coords.latitude, COORD_DECIMALS),
    lng: roundTo(coords.longitude, COORD_DECIMALS),
    source: "gps",
  };
  if (typeof coords.accuracy === "number" && Number.isFinite(coords.accuracy)) {
    location.accuracy_m = Math.min(
      MAX_ACCURACY_M,
      Math.max(0, Math.round(coords.accuracy))
    );
  }
  return location;
}

/** Ubicación a partir del pin movido a mano. */
export function locationFromPin(lng: number, lat: number): DeliveryLocation {
  return {
    lat: roundTo(lat, COORD_DECIMALS),
    lng: roundTo(lng, COORD_DECIMALS),
    source: "pin",
  };
}

/** Centro inicial del mapa: el pin ya marcado o el centro de Quito. */
export function initialCenter(location: DeliveryLocation | null): {
  center: [number, number];
  zoom: number;
} {
  return location
    ? { center: [location.lng, location.lat], zoom: PIN_ZOOM }
    : { center: QUITO_CENTER, zoom: START_ZOOM };
}
