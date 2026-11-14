/**
 * Reglas puras del comprobante de transferencia (H06d, docs/21). Sin DOM ni
 * Supabase, para poder probarlas: tipos aceptados, tamaño máximo y la
 * extensión que sale del tipo MIME y no del nombre del archivo («comprobante»
 * sin punto o «foto.jfif» rompían la policy del bucket; hallazgo
 * validacion-entradas-8 de docs/26). Desde F-174 la ruta la da la base
 * (`reserve_receipt_upload`).
 */
export const RECEIPT_MAX_MB = 5;
export const RECEIPT_MAX_BYTES = RECEIPT_MAX_MB * 1024 * 1024;

const RECEIPT_EXTENSIONS: Record<string, string> = {
  "image/jpeg": "jpg",
  "image/png": "png",
  "image/webp": "webp",
  "application/pdf": "pdf",
};

/** Tipos MIME que acepta el bucket `payment-receipts` (misma lista que su policy). */
export const RECEIPT_TYPES = Object.keys(RECEIPT_EXTENSIONS);

/** Extensión que exige la policy del bucket para ese tipo, o `null` si no se acepta. */
export function receiptExtensionFor(mime: string): string | null {
  return RECEIPT_EXTENSIONS[mime] ?? null;
}

const RECEIPT_PATH_RE =
  /^[0-9]{4}-[0-9]{2}-[0-9]{2}\/[0-9a-f-]{8,40}\.(jpg|jpeg|png|webp|pdf)$/;
const PUBLIC_PREFIX = "/storage/v1/object/public/payment-receipts/";

/**
 * Ruta del objeto dentro del bucket a partir de la referencia que guarda el
 * pedido (`payment_receipt_url`, la URL canónica), o null si no tiene la
 * forma esperada. Espejo de `receipt_path` en la base. Desde H14 el bucket
 * es privado: con esta ruta el panel pide una URL firmada de vida corta.
 */
export function receiptPathFromUrl(url: string | null | undefined): string | null {
  if (!url) return null;
  const i = url.indexOf(PUBLIC_PREFIX);
  if (i < 0) return null;
  const path = url.slice(i + PUBLIC_PREFIX.length);
  return RECEIPT_PATH_RE.test(path) ? path : null;
}
