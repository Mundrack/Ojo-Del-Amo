/**
 * Las validaciones aritméticas del vigilante (G08; vigilancia-normativa.md
 * §5): lo que se puede deducir de otros datos publicados se recalcula y se
 * compara con lo que dice la norma. Si no cuadra, es un «dato inesperado»
 * (value_mismatch) para revisar, nunca un valor que se aplica solo. Las
 * cuentas que solo usaban las pruebas (salario digno, aporte al IESS, tope
 * de gastos personales) están en `tests/unit/oraculos-vigilante.ts` (D107.2).
 */

/**
 * La fracción básica del IR del año siguiente: la vigente por (1 + la
 * inflación anual de noviembre). LRTI art. 36: 12.081 × 1,0105 ≈ 12.208.
 */
export function expectedBasicFraction(previous: number, ipcNovemberPct: number): number {
  return Math.round(previous * (1 + ipcNovemberPct / 100));
}

/** Lo que se guarda de una validación (legal_change_detections.validation). */
export interface ValueCheck {
  check: string;
  expected: number;
  published: number;
  ok: boolean;
}

/** ¿Lo publicado cuadra con lo esperado, dentro de la tolerancia? */
export function compareValue(
  check: string,
  expected: number,
  published: number,
  tolerance: number
): ValueCheck {
  return { check, expected, published, ok: Math.abs(expected - published) <= tolerance };
}
