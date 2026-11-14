import { loadBrowserClient } from "@/lib/supabase/lazy-client";
import {
  extensionFor,
  fitWithin,
  MAX_IMAGE_BYTES,
  MENU_IMAGES_BUCKET,
  storagePathFromUrl,
  WEBP_QUALITY_STEPS,
  type ImageFolder,
} from "@/lib/menu-images";

/**
 * Fotos de platos e ingredientes en el navegador del panel (H05b): se
 * achican a WebP antes de subir y se borran del bucket cuando se reemplazan.
 * Solo el admin puede subir y borrar (policies de la migración 20261009220000).
 * Lo que falla lanza un código, no un texto (F-362): `ImageUploadField` lo
 * cambia por el suyo con `friendlyError`.
 */
const ONE_YEAR_SECONDS = "31536000";

export class ImageTooLargeError extends Error {}

function canvasToBlob(canvas: HTMLCanvasElement, quality: number): Promise<Blob | null> {
  return new Promise((resolve) => canvas.toBlob(resolve, "image/webp", quality));
}

/** Achica la foto al ancho máximo y la pasa a WebP hasta que pese menos del límite. */
export async function resizeForMenu(file: Blob): Promise<Blob> {
  const bitmap = await createImageBitmap(file);
  const { width, height } = fitWithin(bitmap.width, bitmap.height);
  const canvas = document.createElement("canvas");
  canvas.width = width;
  canvas.height = height;
  const ctx = canvas.getContext("2d");
  if (!ctx) throw new Error("canvas_2d_unavailable");
  ctx.drawImage(bitmap, 0, 0, width, height);
  bitmap.close();
  for (const quality of WEBP_QUALITY_STEPS) {
    const blob = await canvasToBlob(canvas, quality);
    if (blob && blob.size <= MAX_IMAGE_BYTES) return blob;
  }
  throw new ImageTooLargeError();
}

/** Sube la foto ya procesada y devuelve su URL pública. */
export async function uploadMenuImage(blob: Blob, folder: ImageFolder): Promise<string> {
  const ext = extensionFor(blob.type);
  if (!ext) throw new Error("unsupported_image_format");
  const path = `${folder}/${crypto.randomUUID()}.${ext}`;
  const supabase = await loadBrowserClient();
  const { error } = await supabase.storage.from(MENU_IMAGES_BUCKET).upload(path, blob, {
    contentType: blob.type,
    upsert: false,
    cacheControl: ONE_YEAR_SECONDS,
  });
  if (error) throw error;
  return supabase.storage.from(MENU_IMAGES_BUCKET).getPublicUrl(path).data.publicUrl;
}

/** Borra una foto del bucket si la URL es suya; las URL manuales de otros sitios no se tocan. */
export async function deleteMenuImage(url: string | null | undefined): Promise<void> {
  const path = storagePathFromUrl(url);
  if (!path) return;
  const supabase = await loadBrowserClient();
  await supabase.storage.from(MENU_IMAGES_BUCKET).remove([path]);
}
