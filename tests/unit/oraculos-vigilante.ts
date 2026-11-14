import { findNorms, normalizeText } from "@/lib/legal-watch-pure";

/**
 * D107.2 y D107.3: lo que las pruebas del vigilante legal usan para comparar
 * y que la app no usa. Las cuentas del aviso estaban en
 * `lib/legal-watch-validate-pure.ts`, `decodeRoToken` en
 * `lib/legal-watch-sources-pure.ts` y `normalizeNorm` en
 * `lib/legal-watch-pure.ts` (último commit con ellos: `68c0a3bd`); el
 * vigilante (`scripts/vigilante.mjs`) usa `compareValue` y
 * `expectedBasicFraction`, que se quedan. No es una suite: lo importan las
 * pruebas.
 */

/** Dos decimales, como el dinero. */
function round2(n: number): number {
  return Math.round(n * 100) / 100;
}

/** El salario digno: la canasta promedio del año entre los perceptores por hogar. */
export function dignifiedWage(annualAverageBasket: number, earners: number): number {
  return round2(annualAverageBasket / earners);
}

/** Un aporte al IESS sobre un sueldo (para comparar en el aviso). */
export function iessContribution(salary: number, pct: number): number {
  return round2((salary * pct) / 100);
}

/** El tope de la rebaja por gastos personales: un % de N canastas. */
export function personalExpenseCap(basket: number, baskets: number, pct: number): number {
  return round2((basket * baskets * pct) / 100);
}

/**
 * Lo que dice el token de un PDF del Registro Oficial: base64 de
 * {"carpeta":"ro","uuid":"<uuid>.pdf"}. null si no es un PDF del R.O.
 */
export function decodeRoToken(url: string): { carpeta: string; uuid: string } | null {
  const m = /\/storage\/api\/v1\/10_DWL_FL\/([A-Za-z0-9+/=_-]+)$/.exec(url);
  if (!m) return null;
  try {
    const json = JSON.parse(
      Buffer.from(m[1].replace(/-/g, "+").replace(/_/g, "/"), "base64").toString("utf8")
    ) as {
      carpeta?: unknown;
      uuid?: unknown;
    };
    if (
      json.carpeta !== "ro" ||
      typeof json.uuid !== "string" ||
      !/\.pdf$/i.test(json.uuid)
    )
      return null;
    return { carpeta: json.carpeta, uuid: json.uuid };
  } catch {
    return null;
  }
}

/**
 * El número de una norma en su forma única: el primero que encuentra
 * `findNorms` en el texto normalizado (`normalizeText`), las dos funciones
 * vivas del vigilante. Sin número, null.
 */
export function normalizeNorm(text: string): string | null {
  return findNorms(normalizeText(text))[0]?.norm ?? null;
}
