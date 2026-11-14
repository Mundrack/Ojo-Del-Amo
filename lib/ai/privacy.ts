/**
 * Al proveedor de IA solo van agregados y publicaciones públicas de marcas
 * (H22, docs/21): nunca datos de clientes, comentaristas ni motorizados. Por
 * eso no figura como destinatario en la política. Este módulo limpia el
 * texto público y, antes de cada llamada, revisa que no se cuele nada.
 */

/** Claves que nunca pueden viajar, en cualquier nivel del payload. */
const FORBIDDEN_KEY =
  /^(customer_.*|.*phone.*|.*email.*|.*cedula.*|address|billing_.*|allerg.*|delivery_reference|driver_.*|profile_id|customer_id|full_name|lat|lng)$/i;

/** Valores con forma de dato personal: correo, celular o cédula de 10 dígitos. */
const FORBIDDEN_VALUE: [string, RegExp][] = [
  ["correo", /[^\s@]+@[^\s@]+\.[a-z]{2,}/i],
  ["número de 7 o más dígitos", /\d{7,}/],
];

/**
 * Un texto sin correos ni números largos (teléfonos o cédulas), sin
 * recortarlo: cada uno queda como «[correo]» o «[número]». D85: así se
 * guarda también lo que volvió del modelo (`run-io.ts`).
 */
export function maskPersonalData(text: string): string {
  return text
    .replace(/[^\s@]+@[^\s@]+\.[a-z]{2,}/gi, "[correo]")
    .replace(/\d(?:[\s.-]?\d){6,}/g, "[número]");
}

/**
 * Texto público listo para enviar: sin correos ni números largos (teléfonos o
 * cédulas que una marca haya puesto en su texto) y recortado.
 */
export function sanitizeText(text: string | null | undefined, max = 600): string {
  return maskPersonalData(text ?? "")
    .slice(0, max)
    .trim();
}

/** Rutas del payload con una clave o un valor que parecen datos personales. */
export function personalDataIn(value: unknown, path = "payload"): string[] {
  if (Array.isArray(value)) {
    return value.flatMap((v, i) => personalDataIn(v, `${path}[${i}]`));
  }
  if (value && typeof value === "object") {
    return Object.entries(value).flatMap(([k, v]) => [
      ...(FORBIDDEN_KEY.test(k) ? [`${path}.${k} (clave)`] : []),
      ...personalDataIn(v, `${path}.${k}`),
    ]);
  }
  if (typeof value === "string") {
    return FORBIDDEN_VALUE.filter(([, re]) => re.test(value)).map(
      ([what]) => `${path} (${what})`
    );
  }
  return [];
}
