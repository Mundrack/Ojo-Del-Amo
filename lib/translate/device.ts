/**
 * ¿Este equipo traduce los platos solo? (fila 2.4, docs/20). La primera vez
 * el traductor descarga unos 680 MB de modelos (seis pares Opus-MT) y cada
 * modelo cargado ocupa cientos de MB de memoria; en un celular eso no
 * conviene (datos, memoria y un solo hilo), así que ahí el plato queda
 * «pendiente» y lo traduce el panel abierto en una computadora.
 *
 * Criterio, de lo más seguro a lo más fino:
 *   1. Sin Web Worker o sin WebAssembly no hay motor.
 *   2. Un navegador automatizado (`navigator.webdriver`: Playwright, bots)
 *      nunca descarga los modelos: las e2e no dependen de Hugging Face.
 *   3. Celular o tableta: `userAgentData.mobile`, el agente de usuario, un
 *      iPad que se presenta como Mac, o (revisión TR-06, sin mirar el agente)
 *      una pantalla táctil sin ratón ni panel táctil: puntero principal
 *      grueso, ningún puntero fino y más de un punto de toque. Así tampoco
 *      traduce una tableta Android o un celular en «Sitio de escritorio».
 *   4. El modo «ahorro de datos» del navegador (`connection.saveData`).
 *   5. Menos de 4 núcleos o menos de 4 GB de memoria (cuando el navegador
 *      lo dice; Safari y Firefox no dan la memoria): no.
 * Configuración → Idiomas traduce en cualquier equipo: lo pide el dueño a
 * propósito. Módulo puro: `readDeviceSignals` recibe el `navigator` (y
 * `matchMedia`) para probarlo.
 */
export interface DeviceSignals {
  hasWorker: boolean;
  hasWasm: boolean;
  automated: boolean;
  mobile: boolean;
  /** Pantalla táctil sin ratón ni panel táctil (tableta, celular). */
  touchOnly: boolean;
  /** El navegador pidió ahorrar datos. */
  saveData: boolean;
  /** `navigator.hardwareConcurrency`, si el navegador lo da. */
  cores: number | null;
  /** `navigator.deviceMemory` en GB (Chromium; aproximado), si lo da. */
  memoryGb: number | null;
}

/** Núcleos mínimos para traducir sin trabar el panel. */
export const MIN_TRANSLATION_CORES = 4;
/** Memoria mínima (GB) para cargar los modelos. */
export const MIN_TRANSLATION_MEMORY_GB = 4;
/** Un iPad o una tableta dicen tener más de un punto de toque; un ratón, cero. */
const TOUCH_POINTS_TABLET = 1;
const MOBILE_AGENT = /Android|iPhone|iPad|iPod|Mobile/i;
/** Consultas de medios: el puntero principal y si hay alguno fino. */
const PRIMARY_COARSE = "(pointer: coarse)";
const ANY_FINE = "(any-pointer: fine)";

/** Lo que importa del `navigator` para decidir. */
export interface NavigatorLike {
  userAgent?: string;
  webdriver?: boolean;
  hardwareConcurrency?: number;
  deviceMemory?: number;
  maxTouchPoints?: number;
  userAgentData?: { mobile?: boolean };
  connection?: { saveData?: boolean };
}

/** Lo que importa de `globalThis` (o un doble en las pruebas). */
export interface DeviceScope {
  Worker?: unknown;
  WebAssembly?: unknown;
  matchMedia?: (query: string) => { matches: boolean };
}

function positive(value: unknown): number | null {
  return typeof value === "number" && Number.isFinite(value) && value > 0 ? value : null;
}

/** true si la consulta de medios se cumple; sin `matchMedia`, false. */
function media(scope: DeviceScope, query: string): boolean {
  try {
    return scope.matchMedia?.(query).matches === true;
  } catch {
    return false;
  }
}

/** Lee las señales del equipo; `scope` es `globalThis` (o un doble en las pruebas). */
export function readDeviceSignals(
  nav: NavigatorLike,
  scope: DeviceScope = globalThis
): DeviceSignals {
  const agent = nav.userAgent ?? "";
  const touchPoints = nav.maxTouchPoints ?? 0;
  const iPadAsMac = /Macintosh/.test(agent) && touchPoints > TOUCH_POINTS_TABLET;
  return {
    hasWorker: typeof scope.Worker === "function",
    hasWasm: typeof scope.WebAssembly === "object" && scope.WebAssembly !== null,
    automated: nav.webdriver === true,
    mobile: nav.userAgentData?.mobile === true || MOBILE_AGENT.test(agent) || iPadAsMac,
    touchOnly:
      touchPoints > TOUCH_POINTS_TABLET &&
      media(scope, PRIMARY_COARSE) &&
      !media(scope, ANY_FINE),
    saveData: nav.connection?.saveData === true,
    cores: positive(nav.hardwareConcurrency),
    memoryGb: positive(nav.deviceMemory),
  };
}

/** true si este equipo debe traducir los platos solo, al guardar y al abrir el panel. */
export function canTranslateHere(signals: DeviceSignals): boolean {
  if (!signals.hasWorker || !signals.hasWasm) return false;
  if (signals.automated || signals.mobile || signals.touchOnly) return false;
  if (signals.saveData) return false;
  if (signals.cores !== null && signals.cores < MIN_TRANSLATION_CORES) return false;
  if (signals.memoryGb !== null && signals.memoryGb < MIN_TRANSLATION_MEMORY_GB)
    return false;
  return true;
}
