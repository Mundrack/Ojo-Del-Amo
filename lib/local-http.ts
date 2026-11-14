/** Las direcciones de la propia máquina, como las escribe `URL.hostname`. */
const LOOPBACK_HOSTS = new Set(["localhost", "127.0.0.1", "[::1]"]);

/**
 * ¿La petición llega por http a la propia máquina? (T3, B9.4): `next start`
 * en la laptop, para las e2e. Ahí no hay https, así que la CSP no sube las
 * peticiones a https (`lib/csp.ts`) y la cookie del idioma no se marca
 * `secure` (WebKit no guarda una cookie `secure` que llega por http). Con
 * cualquier otro host, o por https, responde false: en producción no cambia.
 */
export function isLocalHttp(url: { protocol: string; hostname: string }): boolean {
  return url.protocol === "http:" && LOOPBACK_HOSTS.has(url.hostname);
}
