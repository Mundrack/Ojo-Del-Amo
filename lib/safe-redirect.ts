/**
 * Devuelve `value` solo si es una ruta interna de la app; si no, `fallback`.
 *
 * Evita el "open redirect": sin esto, `/login?next=https://otro.sitio` llevaría
 * al usuario, ya autenticado, a un dominio ajeno que imita al nuestro.
 * Se aceptan únicamente rutas que empiezan por una sola barra ("/pedido",
 * "/mis-pedidos?x=1"); se rechazan "//evil.com", "/\evil.com", esquemas y
 * cualquier carácter de control.
 */
const MAX_LENGTH = 500;

/** `value` si es una ruta interna segura; si no, `fallback` (ver arriba). */
export function safeInternalPath(
  value: string | null | undefined,
  fallback = "/"
): string {
  if (!value) return fallback;
  const v = value.trim();
  if (v.length === 0 || v.length > MAX_LENGTH) return fallback;
  if (!v.startsWith("/") || v.startsWith("//") || v.startsWith("/\\")) return fallback;
  if (/[\u0000-\u001f\u007f\s]/.test(v)) return fallback;
  return v;
}
