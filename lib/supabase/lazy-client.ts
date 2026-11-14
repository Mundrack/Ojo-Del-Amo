import type { createClient } from "./client";
import type { createIsolatedClient } from "./isolated-client";

type ClientModule = typeof import("./client");
type IsolatedModule = typeof import("./isolated-client");

/** Si el navegador no avisa cuándo queda libre, la precarga espera esto. */
const IDLE_FALLBACK_MS = 1500;

let loading: Promise<ClientModule> | null = null;

/** Una sola descarga compartida; si falla (sin red), la próxima vuelve a intentar. */
function loadModule(): Promise<ClientModule> {
  loading ??= import("./client").catch((err: unknown) => {
    loading = null;
    throw err;
  });
  return loading;
}

/**
 * El cliente de Supabase del navegador, descargado aparte (H33). Los
 * componentes y servicios lo piden al usarlo (cerrar sesión, guardar, abrir
 * un modal): así la librería, unos 60 kB gzip, no entra en el JavaScript
 * inicial de la página.
 */
export async function loadBrowserClient(): Promise<ReturnType<typeof createClient>> {
  const { createClient } = await loadModule();
  return createClient();
}

let loadingIsolated: Promise<IsolatedModule> | null = null;

/**
 * Un cliente de Supabase NUEVO y aislado (en memoria, sin cookies) para la
 * reautenticación fuerte de 2.5 (`lib/services/strong-auth.ts`): se descarga
 * aparte, como el del navegador, y cada llamada devuelve uno distinto. Si la
 * descarga falla (sin red), la próxima vuelve a intentar.
 */
export async function loadIsolatedClient(): Promise<
  ReturnType<typeof createIsolatedClient>
> {
  loadingIsolated ??= import("./isolated-client").catch((err: unknown) => {
    loadingIsolated = null;
    throw err;
  });
  const { createIsolatedClient } = await loadingIsolated;
  return createIsolatedClient();
}

/**
 * Descarga el cliente cuando el navegador queda libre después del primer
 * pintado (lo llama `BrowserClientPreload` en el layout raíz). Así el primer
 * clic que lo necesita no espera la descarga ni depende de la red en ese
 * momento, igual que cuando venía en la carga inicial.
 */
export function preloadBrowserClient(): void {
  const start = () => void loadModule().catch(() => undefined);
  // Safari no tiene requestIdleCallback (los tipos de TS dicen que siempre existe).
  if (typeof window.requestIdleCallback === "function") window.requestIdleCallback(start);
  else setTimeout(start, IDLE_FALLBACK_MS);
}
