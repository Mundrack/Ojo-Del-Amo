import { BRAND } from "@/lib/brand";

/**
 * Dirección pública del sitio (H02, docs/21). Módulo puro: no importa nada
 * del servidor, así que lo pueden usar la metadata, el sitemap y el JSON-LD.
 *
 * Orden de prioridad:
 *   1. `NEXT_PUBLIC_SITE_URL` (variable de Vercel; no es secreta). Se cambia
 *      el día que haya dominio propio (paso «Cambio de dominio» de docs/21).
 *   2. `VERCEL_PROJECT_PRODUCTION_URL`, que Vercel define sola con el dominio
 *      de producción (también en los previews, así el canonical nunca apunta
 *      a un preview).
 *   3. El dominio publicado hoy.
 *
 * Cada candidato se valida: un valor sin `https://` se completa y uno
 * inválido se descarta, porque `metadataBase` lanzaría un error en todas las
 * páginas.
 */
const PUBLISHED_SITE_URL = BRAND.publishedUrl;

/** Origen `https://host` de un valor como `host`, `https://host/` o `https://host/x`; si no sirve, `null`. */
export function toSiteOrigin(candidate: string | undefined): string | null {
  const value = candidate?.trim();
  if (!value) return null;
  const withScheme = /^[a-z][a-z\d+.-]*:\/\//i.test(value) ? value : `https://${value}`;
  try {
    const url = new URL(withScheme);
    return url.protocol === "https:" ? url.origin : null;
  } catch {
    return null;
  }
}

function resolveSiteUrl(): string {
  const explicit = process.env.NEXT_PUBLIC_SITE_URL;
  const resolved =
    toSiteOrigin(explicit) ??
    toSiteOrigin(process.env.VERCEL_PROJECT_PRODUCTION_URL) ??
    PUBLISHED_SITE_URL;
  if (explicit?.trim() && toSiteOrigin(explicit) === null) {
    console.warn(`NEXT_PUBLIC_SITE_URL inválida ("${explicit}"); se usa ${resolved}`);
  }
  return resolved;
}

export const SITE_URL = resolveSiteUrl();

/** URL absoluta de una ruta del sitio (`/menu` → `https://…/menu`). */
export function absoluteUrl(path: string): string {
  return `${SITE_URL}${path.startsWith("/") ? path : `/${path}`}`;
}
