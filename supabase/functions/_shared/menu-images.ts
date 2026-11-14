/**
 * Reglas puras de las fotos de platos e ingredientes (H05b, docs/21). Sin
 * DOM ni Supabase, para poder probarlas: tamaño máximo, calidades a probar,
 * extensión por tipo y ruta dentro del bucket a partir de la URL pública.
 */
export const MENU_IMAGES_BUCKET = "menu-images";
/** Ancho máximo en píxeles: suficiente para la carta en pantallas grandes. */
export const MAX_IMAGE_WIDTH = 1600;
/** Igual al límite del bucket (migración 20261009220000). */
export const MAX_IMAGE_BYTES = 2 * 1024 * 1024;
/** Calidades WebP que se prueban, de mejor a peor, hasta entrar en el límite. */
export const WEBP_QUALITY_STEPS = [0.85, 0.75, 0.65, 0.55, 0.45] as const;

export type ImageFolder = "platos" | "ingredientes";

const EXTENSIONS: Record<string, string> = {
  "image/webp": "webp",
  "image/jpeg": "jpg",
  "image/png": "png",
};

/** Medidas que caben en el ancho máximo sin deformar (nunca agranda). */
export function fitWithin(
  width: number,
  height: number,
  maxWidth: number = MAX_IMAGE_WIDTH
): { width: number; height: number } {
  if (width <= maxWidth) return { width, height };
  const scale = maxWidth / width;
  return { width: maxWidth, height: Math.round(height * scale) };
}

/** Extensión del archivo según su tipo, o `null` si el bucket no lo acepta. */
export function extensionFor(mime: string): string | null {
  return EXTENSIONS[mime] ?? null;
}

/**
 * F-178: ¿la foto se puede mostrar con el optimizador de Next? Solo un
 * archivo propio (`/…`) o uno público del Storage del Supabase configurado,
 * lo mismo que permite `images.remotePatterns` en next.config.ts. Con otro
 * host, `next/image` rompe la página: la carta muestra la silueta.
 */
export function isOptimizableImage(
  url: string | null | undefined,
  supabaseUrl: string | undefined
): boolean {
  if (!url) return false;
  if (url.startsWith("/") && !url.startsWith("//")) return true;
  if (!supabaseUrl) return false;
  try {
    const image = new URL(url);
    return (
      image.origin === new URL(supabaseUrl).origin &&
      image.pathname.startsWith("/storage/v1/object/public/")
    );
  } catch {
    return false;
  }
}

/**
 * Ruta del objeto dentro del bucket (`platos/<uuid>.webp`) a partir de su URL
 * pública. Devuelve `null` si la URL no es de este bucket (p. ej. una URL
 * manual de otro sitio), y entonces nunca se intenta borrar nada.
 */
export function storagePathFromUrl(url: string | null | undefined): string | null {
  if (!url) return null;
  const marker = `/storage/v1/object/public/${MENU_IMAGES_BUCKET}/`;
  const at = url.indexOf(marker);
  if (at < 0) return null;
  const path = decodeURIComponent(url.slice(at + marker.length).split("?")[0]);
  return /^(platos|ingredientes)\/[0-9a-f-]{36}\.(webp|jpg|png)$/.test(path)
    ? path
    : null;
}
