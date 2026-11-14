import { hashSeed, Rng } from "./rng.ts";

/**
 * Ubicaciones de demostración (mapa por sectores, 2026-10-15): el pin de
 * cada domicilio de la semilla (R37) cae en una parroquia del norte de Quito,
 * cerca del local en Carcelén, para que Marketing → Sectores tenga con qué
 * llenarse. Pocos puntos base por barrio y un desvío pequeño. Los puntos se
 * comprobaron contra los polígonos de `delivery_zones` (OpenStreetMap): el
 * punto y las cuatro esquinas del desvío caen en su parroquia, a más de
 * 150 m del borde, y `verify:schema` lo vuelve a comprobar. Determinista:
 * la misma clave da siempre el mismo pin, sin usar el generador de la
 * semilla. Nunca es la ubicación de una persona real.
 */
export interface DemoLocation {
  lat: number;
  lng: number;
  source: "pin";
}

interface DemoBarrio {
  /** Nombre de la parroquia, igual que en `delivery_zones.name`. */
  name: string;
  /** Peso relativo: los barrios más cerca del local piden más. */
  weight: number;
  /** Puntos base [latitud, longitud]. */
  points: readonly (readonly [number, number])[];
}

export const DEMO_BARRIOS: readonly DemoBarrio[] = [
  {
    name: "Carcelén",
    weight: 5,
    points: [
      [-0.085, -78.475],
      [-0.08, -78.47],
      [-0.088, -78.469],
    ],
  },
  {
    name: "Ponceano",
    weight: 3,
    points: [
      [-0.115, -78.488],
      [-0.11, -78.483],
      [-0.106, -78.485],
    ],
  },
  {
    name: "Comité del Pueblo",
    weight: 3,
    points: [
      [-0.112, -78.468],
      [-0.118, -78.472],
    ],
  },
  {
    name: "El Condado",
    weight: 3,
    points: [
      [-0.095, -78.495],
      [-0.092, -78.5],
      [-0.1, -78.505],
    ],
  },
  {
    name: "Calderón",
    weight: 3,
    points: [
      [-0.095, -78.448],
      [-0.088, -78.44],
      [-0.1, -78.43],
    ],
  },
  {
    name: "Cotocollao",
    weight: 2,
    points: [
      [-0.115, -78.5],
      [-0.12, -78.501],
    ],
  },
  {
    name: "Pomasqui",
    weight: 1,
    points: [
      [-0.056, -78.46],
      [-0.05, -78.456],
    ],
  },
  {
    name: "Kennedy",
    weight: 1,
    points: [
      [-0.14, -78.48],
      [-0.135, -78.476],
    ],
  },
];

/** Desvío máximo del punto base, en grados de latitud y de longitud (~130 m en Quito). */
export const DEMO_JITTER_DEG = 0.0012;
/** `create_order` redondea a 4 decimales (~11 m); la demostración también. */
const PIN_SCALE = 10_000;
const BARRIO_WEIGHTS = DEMO_BARRIOS.map((b) => [b, b.weight] as const);

const round = (n: number) => Math.round(n * PIN_SCALE) / PIN_SCALE;

/** Un barrio según su peso, con UNA sola tirada del generador (la semilla sigue igual). */
export function pickDemoBarrio(rng: Rng): string {
  return rng.weighted(BARRIO_WEIGHTS).name;
}

/**
 * El pin de demostración de una clave (el teléfono del invitado o, si el
 * pedido ya se anonimizó, su id): un punto base del barrio dado (o de uno
 * elegido por la clave, según el peso) más un desvío de hasta
 * `DEMO_JITTER_DEG`. Siempre el mismo para la misma clave y el mismo barrio.
 */
export function demoLocationFor(key: string, barrio?: string): DemoLocation {
  const rng = new Rng(hashSeed(`ubicacion:${key}`));
  const fromKey = rng.weighted(BARRIO_WEIGHTS);
  const chosen = DEMO_BARRIOS.find((b) => b.name === barrio) ?? fromKey;
  const [lat, lng] = rng.pick(chosen.points);
  const jitter = () => (rng.next() * 2 - 1) * DEMO_JITTER_DEG;
  return { lat: round(lat + jitter()), lng: round(lng + jitter()), source: "pin" };
}

/**
 * El barrio de una dirección de la semilla («Av. X N12-34, Carcelén»): lo que
 * va después de la última coma, si es uno de `DEMO_BARRIOS`; si no, nada.
 */
export function barrioOfAddress(address: string | null | undefined): string | undefined {
  const tail = address?.split(",").pop()?.trim();
  return DEMO_BARRIOS.find((b) => b.name === tail)?.name;
}
