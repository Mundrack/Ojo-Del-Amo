import {
  tiersError,
  type BeyondMode,
  type DeliveryQuote,
  type FeeTier,
} from "@/lib/delivery-fee-pure";

/**
 * D107.2: gemelos del pedido, escritos aparte para comprobar lo que manda la
 * base o para armar datos de prueba. Estaban en `lib/` (último commit con
 * ellos: `68c0a3bd`) y solo los usaban las pruebas. No es una suite: lo
 * importan las pruebas.
 */

/**
 * La tarifa de una distancia, como la calcula `create_order` (un tramo
 * incluye su límite). Usa `tiersError`, la regla viva de los tramos
 * (`FeeTiersForm`). Estaba en `lib/delivery-fee-pure.ts`.
 */
export function quoteForDistance(
  distanceM: number,
  tiers: readonly FeeTier[],
  beyond: BeyondMode
): DeliveryQuote {
  if (tiers.length === 0 || tiersError(tiers)) return { status: "off" };
  const tier = tiers.find((t) => distanceM <= t.upToM);
  return tier
    ? { status: "quoted", fee: tier.fee, distanceM }
    : { status: "beyond", mode: beyond, distanceM };
}

/** El módulo 10 de la cédula: pesos 2 y 1 alternados. */
const CEDULA_WEIGHTS = [2, 1] as const;
const MOD10 = 10;
/** Un producto de dos cifras se reduce restándole 9 (es la suma de sus dígitos). */
const TWO_DIGITS_REDUCTION = 9;

/**
 * El dígito verificador que completa los nueve primeros dígitos de una
 * cédula, para armar números de prueba que no son de nadie. Escrito de nuevo
 * y por separado de `isValidCedula` (`lib/validation.ts`): si las pruebas
 * usaran la misma suma que valida, un error en ella pasaría sin que nadie lo
 * viera. Estaba en `lib/validation.ts` como `cedulaCheckDigit`.
 */
export function cedulaCheckDigit(firstNine: string): number {
  const sum = [...firstNine].reduce((total, digit, i) => {
    const product = Number(digit) * CEDULA_WEIGHTS[i % CEDULA_WEIGHTS.length];
    return (
      total + (product > TWO_DIGITS_REDUCTION ? product - TWO_DIGITS_REDUCTION : product)
    );
  }, 0);
  return (MOD10 - (sum % MOD10)) % MOD10;
}
