/**
 * Política de seguridad de contenido (CSP) en un solo lugar (H06, docs/21).
 * Antes vivía dentro de `next.config.ts`. Se movió tal cual, sin cambiar
 * nada: `tests/unit/csp.test.ts` compara la cadena carácter por carácter con
 * la política anterior. Desde aquí, cada fase que necesite un dominio, WASM
 * o un worker nuevo lo agrega en este archivo (mapas en H15, 3D en H29) y
 * H32 pasa `script-src` a nonces.
 *
 * Módulo puro: recibe el origen de Supabase y el modo, y devuelve la cadena.
 * Desde H10 hay dos políticas: la de la web pública y la del panel, que
 * suma lo que necesita el motor de traducción. Desde H15b las dos admiten el
 * mapa de entregas (mosaicos de OpenFreeMap y los workers de MapLibre, que
 * nacen de un blob): el selector se monta en el checkout y en el panel.
 */
export interface CspOptions {
  /** Origen del proyecto de Supabase (`https://xxx.supabase.co`), o vacío. */
  supabaseOrigin: string;
  /** `npm run dev` necesita `'unsafe-eval'` y no fuerza https. */
  isDev: boolean;
  /**
   * T3 (B9.4): la página se sirve por http en la propia máquina (`next start`
   * de las e2e). Ahí no hay https al que subir: WebKit sí sube las peticiones
   * a 127.0.0.1 y la página se quedaba sin scripts ni estilos. Lo decide
   * `isLocalHttp` (`lib/local-http.ts`) con la URL de la petición; en
   * producción siempre es https.
   */
  localHttp?: boolean;
  /**
   * H32: con un nonce, `script-src` deja `'unsafe-inline'` y pasa a
   * `'nonce-…' 'strict-dynamic'`. Sin nonce la política sale igual que antes.
   */
  nonce?: string;
}

interface CspExtras {
  /** Fuentes extra de `script-src`. */
  script?: string;
  /** Fuentes extra de `connect-src`. */
  connect?: string;
  /** Directiva `worker-src` completa. */
  workers?: string;
}

/**
 * Mapa de entregas (H15b, DR17): estilo, mosaicos, fuentes y sprites de
 * OpenFreeMap, sin clave ni costo. Un solo origen.
 */
export const MAP_HOSTS = "https://tiles.openfreemap.org";
/** MapLibre crea sus workers desde un blob. */
const MAP_WORKERS = "'self' blob:";

/**
 * De dónde descarga el panel los modelos de traducción (H10): el
 * repositorio de Hugging Face y sus CDN, a los que redirige (`*.hf.co`).
 */
export const MODEL_HOSTS =
  "https://huggingface.co https://*.huggingface.co https://*.hf.co";

function buildCsp(
  { supabaseOrigin, isDev, nonce, localHttp = false }: CspOptions,
  extras: CspExtras = {}
): string {
  // https → wss en producción; http → ws con el Supabase local (antes el
  // Realtime local quedaba bloqueado: lo destapó la e2e de H32).
  const supabaseSocket = supabaseOrigin.replace(/^http/, "ws");
  const script = [extras.script, isDev ? "'unsafe-eval'" : ""].filter(Boolean).join(" ");
  // Con nonce solo corren los scripts que lo llevan y los que esos cargan.
  const scriptBase = nonce
    ? `'self' 'nonce-${nonce}' 'strict-dynamic'`
    : "'self' 'unsafe-inline'";
  return [
    "default-src 'self'",
    `script-src ${scriptBase}${script ? ` ${script}` : ""}`,
    "style-src 'self' 'unsafe-inline'",
    `img-src 'self' data: blob: ${supabaseOrigin} ${MAP_HOSTS}`
      .replace(/\s+/g, " ")
      .trim(),
    "font-src 'self' data:",
    `connect-src 'self' ${supabaseOrigin} ${supabaseSocket} ${MAP_HOSTS} ${extras.connect ?? ""}`
      .replace(/\s+/g, " ")
      .trim(),
    `worker-src ${extras.workers ?? MAP_WORKERS}`,
    "frame-ancestors 'none'",
    "base-uri 'self'",
    "form-action 'self'",
    "object-src 'none'",
    ...(isDev || localHttp ? [] : ["upgrade-insecure-requests"]),
  ].join("; ");
}

/**
 * Política de la web pública: la base, más el mapa de entregas (H15b) y,
 * desde H29, `'wasm-unsafe-eval'` para el decodificador Draco del visor 3D
 * (servido desde `/draco/`, mismo origen; sus workers nacen de un blob, que
 * `worker-src` ya admite).
 */
export function publicCsp(options: CspOptions): string {
  return buildCsp(options, { script: "'wasm-unsafe-eval'" });
}

/**
 * Política del panel (`/admin`, H10): la pública más lo que necesita el
 * motor de traducción en su Web Worker. `'wasm-unsafe-eval'` deja correr
 * ONNX Runtime (servido desde `/ort/`, mismo origen), `connect-src` permite
 * bajar los modelos de Hugging Face y `worker-src` admite el worker propio y
 * los hilos que ONNX crea desde un blob. La web pública no recibe nada de
 * esto: el visitante nunca descarga un modelo.
 */
export function adminCsp(options: CspOptions): string {
  return buildCsp(options, {
    script: "'wasm-unsafe-eval'",
    connect: MODEL_HOSTS,
    workers: "'self' blob:",
  });
}

/** Ruta del colector de informes de la CSP (H32). */
export const CSP_REPORT_PATH = "/api/csp-report";

/** ¿La ruta es del panel? Lleva la CSP del panel (con WASM y Hugging Face). */
export function isAdminPath(path: string): boolean {
  return path === "/admin" || path.startsWith("/admin/");
}

/**
 * H32: la CSP obligatoria de cada página, con el nonce de la petición y los
 * informes al colector. El proxy la pone en la respuesta y la misma en la
 * petición (de ahí saca Next el nonce para sus scripts). Tienen que ser
 * iguales: en Vercel, una CSP distinta en la respuesta reemplaza la de la
 * petición y Next se queda sin nonce (vercel/next.js#99360, visto en
 * producción el 2026-10-11).
 */
export function pageCsp(options: CspOptions, nonce: string, path: string): string {
  const withNonce = { ...options, nonce };
  const policy = isAdminPath(path) ? adminCsp(withNonce) : publicCsp(withNonce);
  return `${policy}; report-uri ${CSP_REPORT_PATH}`;
}

/** Nonce de 128 bits en base64, uno nuevo por petición. */
export function createNonce(): string {
  const bytes = crypto.getRandomValues(new Uint8Array(16));
  return btoa(String.fromCharCode(...bytes));
}

/** Origen de una URL (`https://host:puerto`), o vacío si no es válida. */
export function originOf(url: string | undefined): string {
  try {
    return new URL(url ?? "").origin;
  } catch {
    return "";
  }
}
