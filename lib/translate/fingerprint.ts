/**
 * Las marcas que comparten el traductor del panel y la cola del servidor
 * (fila 2.4, B7.1 y B7.4): la huella del español de una traducción
 * automática (FNV-1a de 32 bits sobre el UTF-8, en 8 cifras hexadecimales) y
 * el campo donde va la traducción del nombre de una opción. La base calcula
 * lo mismo (`translation_fingerprint`, `translation_option_field`) y
 * `cola-traduccion.test.ts` lo compara. Módulo puro y sin dependencias: lo
 * usan también la carta pública y el espejo de Deno.
 */
const FNV_OFFSET = 0x811c9dc5;
const FNV_PRIME = 0x01000193;
const HEX_RADIX = 16;
const FINGERPRINT_LENGTH = 8;

/**
 * Huella del español del que salió una traducción. Solo sirve para saber si
 * el español cambió (no es seguridad) y ocupa poco en `translations_auto`.
 */
export function sourceFingerprint(text: string): string {
  let hash = FNV_OFFSET;
  for (const byte of new TextEncoder().encode(text)) {
    hash = Math.imul(hash ^ byte, FNV_PRIME) >>> 0;
  }
  return hash.toString(HEX_RADIX).padStart(FINGERPRINT_LENGTH, "0");
}

/** Una clave de opción que puede ir tal cual en el nombre del campo. */
const SAFE_OPTION_KEY = /^[a-z0-9_]{1,32}$/;

/**
 * El campo de la traducción del nombre de una opción: `opt_<clave>`, o la
 * huella de la clave si trae guiones o tildes («papas-fritas»). No es
 * `variant_<clave>`: una opción de clave «title» chocaría con `variant_title`.
 */
export function optionField(key: string): `opt_${string}` {
  return `opt_${SAFE_OPTION_KEY.test(key) ? key : sourceFingerprint(key)}`;
}
